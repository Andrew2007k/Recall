import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

enum Page: String, CaseIterable {
    case today = "Today", browse = "Card browser", stars = "Starred", weak = "Difficult", stats = "Statistics"
    var icon: String {
        switch self {
        case .today: "sun.max"
        case .browse: "rectangle.stack"
        case .stars: "star"
        case .weak: "scope"
        case .stats: "chart.bar.xaxis"
        }
    }
}
enum Sheet: Identifiable {
    case editor(Card?), deck(String?), settings, practice([Card]), importer(URL)
    var id: String {
        switch self {
        case .editor: "editor"
        case .deck: "deck"
        case .settings: "settings"
        case .practice: "practice"
        case .importer: "import"
        }
    }
}
struct Run {
    var order: [String]
    var practice: Bool
    var label: String
    var deck: String
    var index = 0
    var shown = false
    var started = Date()
    var results = [Grade]()
    var missed = [String]()
    var undo = [UndoStep]()
    var learning = Set<String>()
    mutating func remember(_ step: UndoStep) {
        if undo.count == 50 { undo.removeFirst() }
        undo.append(step)
    }
    struct UndoStep {
        let card: Card
        let logged: Bool
        let graded: Bool
        var inserted = 0
    }
}

@MainActor final class Workspace: ObservableObject {
    static let shared = Workspace()
    let storage: Storage
    // Yield in-place mutations so publishing one grade doesn't copy the card array.
    private var library = Library()
    var lib: Library {
        get { library }
        set { objectWillChange.send(); library = newValue }
        _modify { objectWillChange.send(); yield &library }
    }
    private var slots = [String:Int]()
    private func indexCards() {
        slots.removeAll(keepingCapacity:true)
        for (index,card) in lib.cards.enumerated() { slots[card.id] = index }
    }
    @Published var page = Page.today
    @Published var selected = ""
    @Published var sheet: Sheet?
    @Published var run: Run?
    @Published var now = Date()
    @Published var busy = false
    @Published var error: String?
    @Published var notice: String?
    @Published var search = ""
    @Published var filter = "All"
    @Published var tag = ""
    @Published var preview = ""
    @Published var confirm: Card?
    @Published var deleteDeck: String?
    @Published var collapsed = Set<String>()
    private var loaded = false
    private var blocked = false
    private var keyMonitor: Any?
    private var voice: AVSpeechSynthesizer?
    private var audio: AVAudioPlayer?
    private var toastID = UUID()

    init(root: URL? = nil) {
        storage = Storage(root:root ?? URL.applicationSupportDirectory.appendingPathComponent("RecallCards",isDirectory:true))
    }
    func load() {
        guard !loaded else { return }
        loaded = true
        do {
            lib = try storage.load()
            indexCards()
        } catch {
            blocked = true
            self.error = "Recall could not load the library. The existing file is protected from changes. \(error.localizedDescription)"
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, self.run != nil, self.sheet == nil, self.error == nil, !self.busy,
                  NSApp.keyWindow?.sheetParent == nil, NSApp.modalWindow == nil else { return event }
            let flags = event.modifierFlags.intersection([.command,.control,.option])
            if event.keyCode == 53 { self.end(); return nil }
            if flags == [.command], event.charactersIgnoringModifiers == "z", !(NSApp.keyWindow?.firstResponder is NSTextView) { self.undo(); return nil }
            guard flags.isEmpty, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
            if event.isARepeat { return nil }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case " ", "\r": self.advance()
            case "1","2","3","4":
                if let n = Int(event.charactersIgnoringModifiers ?? ""), let grade = Grade(rawValue:n) { self.rate(grade) }
            case "s": if let c = self.current { self.star(c) }
            case "e": if let c = self.current { self.sheet = .editor(c) }
            case "b": self.skip(false)
            case "r": if let c = self.current { self.speak(self.run?.shown == true ? c.back : c.front) }
            default: return event
            }
            return nil
        }
    }
    func save() {
        guard !blocked else { error = "Restore a backup before making changes to this library."; return }
        do {
            try storage.save(lib)
            indexCards()
        } catch {
            // A structural edit changes slot numbers. Never issue a partial update
            // against the old slots if that transaction failed.
            let reason = error.localizedDescription
            do { lib = try storage.load(); indexCards() }
            catch { blocked = true }
            self.error = "The library change could not be saved. \(reason)"
        }
    }
    func saveSettings() {
        guard !blocked else { return }
        do { try storage.savePreferences(lib) }
        catch { self.error = error.localizedDescription }
    }
    // The transaction succeeds before advancing the session or modifying undo.
    @discardableResult private func commit(_ card: Card, review: Review? = nil, undo: Bool = false) -> Bool {
        guard !blocked, let i = slots[card.id], lib.cards.indices.contains(i), lib.cards[i].id == card.id else {
            error = "The card is unavailable. Please reopen Recall."
            return false
        }
        do {
            try storage.updateCard(card,slot:i,review:review,logCount:lib.log.count,undo:undo)
            lib.cards[i] = card
            if let review { lib.log.append(review) }
            if undo { _ = lib.log.popLast() }
            return true
        } catch { self.error = "Could not save the change. " + error.localizedDescription; return false }
    }
    func tick(_ date: Date) {
        if !Calendar.current.isDate(date,inSameDayAs:now) { now = date; return }
        if run != nil && current != nil { return }
        if page == .stats && run == nil { return }
        let changed = lib.cards.contains { c in
            if let d = c.due, d > now && d <= date { return true }
            if let d = c.buried, d > now && d <= date { return true }
            return false
        }
        if changed || ((page == .today || run != nil) && date.timeIntervalSince(now) >= 60) { now = date }
    }
    func toast(_ text: String) {
        notice = text
        let id = UUID(); toastID = id
        Task {
            try? await Task.sleep(for:.seconds(3))
            if toastID == id { notice = nil }
        }
    }
    func go(_ target: Page, _ deck: String = "") {
        stopAudio(); run = nil; page = target; selected = deck
        search = ""; filter = "All"; tag = ""; preview = ""; now = Date()
    }
    var scope: [Card] { selected.isEmpty ? lib.cards : lib.cards.filter { $0.deck.under(selected) } }
    var queue: [Card] { lib.queue(run?.deck ?? selected,now) }
    var current: Card? {
        guard let r = run, r.order.indices.contains(r.index) else { return nil }
        guard let index = slots[r.order[r.index]], lib.cards.indices.contains(index) else { return nil }
        return lib.cards[index]
    }
    private func applyCards(_ next: Library) -> Bool {
        guard !blocked else { error = "Restore a backup before making changes to this library."; return false }
        do {
            try storage.saveCards(next,replacing:lib)
            lib = next
            indexCards()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    @discardableResult func update(_ card: Card) -> Bool {
        if let i = slots[card.id] {
            if lib.cards[i] == card { return true }
            if lib.cards[i].deck == card.deck { return commit(card) }
            var next = lib
            next.cards[i] = card
            next.rebuild()
            return applyCards(next)
        }
        return add([card])
    }
    func add(_ cards: [Card]) -> Bool {
        var next = lib
        next.cards.append(contentsOf:cards)
        next.rebuild()
        return applyCards(next)
    }
    func star(_ card: Card) {
        var c = card; c.starred.toggle(); update(c)
    }
    func suspend(_ card: Card) {
        var c = card; c.suspended.toggle(); update(c)
    }
    func remove(_ card: Card) {
        var next = lib
        next.cards.removeAll { $0.id == card.id }
        if applyCards(next) { toast("Card deleted") }
    }
    func rename(_ old: String?, _ name: String) {
        var next = lib
        if let old {
            func moved(_ d: String) -> String { d.under(old) ? name + String(d.dropFirst(old.count)) : d }
            next.decks = next.decks.map(moved)
            for i in next.cards.indices { next.cards[i].deck = moved(next.cards[i].deck) }
        } else { next.decks.append(name) }
        next.rebuild()
        if applyCards(next) { go(.today,name) }
    }
    func removeDeck(_ deck: String) {
        var next = lib
        next.decks.removeAll { $0.under(deck) }
        next.cards.removeAll { $0.deck.under(deck) }
        if applyCards(next) { go(.today) }
    }
    func start(_ cards: [Card], practice: Bool = false, title: String? = nil, deck: String? = nil) {
        guard !cards.isEmpty else { return }
        stopAudio(); now = Date()
        run = Run(order:cards.map(\.id),practice:practice,label:title ?? (selected.isEmpty ? "All decks" : selected.leaf),deck:deck ?? selected)
    }
    func end() { stopAudio(); run = nil; now = Date() }
    func reveal() {
        stopAudio()
        NSApp.keyWindow?.makeFirstResponder(nil)
        now = Date(); run?.shown = true
    }
    func advance() {
        guard current != nil else { end(); return }
        if run?.shown == true { rate(.good) } else { reveal() }
    }
    func rate(_ grade: Grade) {
        guard var r = run, r.shown, let card = current else { return }
        stopAudio(); now = Date()
        r.remember(.init(card:card,logged:!r.practice,graded:true))
        if !r.practice {
            let next = card.forecast(grade,at:now,target:lib.retention).card
            let review = Review(id:card.id,date:now,grade:grade,seconds:max(1,min(120,Int(now.timeIntervalSince(r.started)))),introduced:card.due == nil)
            guard commit(next,review:review) else { return }
            if next.interval == 0 { r.learning.insert(next.id) }
        }
        if grade == .again || grade == .hard { r.missed.append(card.id) }
        r.results.append(grade)
        r.index += 1; r.shown = false; r.started = now
        if !r.practice && !r.learning.isEmpty {
            // Only cards still in short learning steps can reappear this session.
            let ready = r.learning.compactMap { slots[$0] }.filter {
                let c = lib.cards[$0]
                return !c.hidden(now) && (c.due ?? .distantFuture) <= now
            }.sorted { (lib.cards[$0].due ?? now) < (lib.cards[$1].due ?? now) }
            if !ready.isEmpty {
                let again = ready.map { lib.cards[$0].id }
                r.learning.subtract(again)
                r.order.insert(contentsOf:again,at:r.index)
                r.undo[r.undo.count-1].inserted = again.count
            }
        }
        run = r
    }
    func skip(_ suspend: Bool) {
        guard var r = run, var c = current else { return }
        stopAudio(); now = Date()
        r.remember(.init(card:c,logged:false,graded:false))
        if suspend { c.suspended = true }
        else { c.buried = Calendar.current.date(byAdding:.day,value:1,to:Calendar.current.startOfDay(for:now)) }
        guard commit(c) else { return }
        r.index += 1; r.shown = false; r.started = now; run = r
    }
    func undo() {
        guard var r = run, let previous = r.undo.popLast() else { return }
        stopAudio()
        if previous.graded, let grade = r.results.popLast(), grade == .again || grade == .hard { _ = r.missed.popLast() }
        if (previous.logged || !previous.graded), let slot = slots[previous.card.id] {
            var c = lib.cards[slot]
            let old = previous.card
            c.reps = old.reps; c.lapses = old.lapses; c.interval = old.interval; c.ease = old.ease; c.due = old.due
            c.step = old.step; c.lastGrade = old.lastGrade; c.buried = old.buried; c.suspended = old.suspended
            c.memory = old.memory
            guard commit(c,undo:previous.logged) else { return }
        }
        if previous.inserted > 0 {
            let span = r.index..<r.index+previous.inserted
            r.learning.formUnion(r.order[span])
            r.order.removeSubrange(span)
        }
        r.learning.remove(previous.card.id)
        r.index -= 1; r.shown = previous.graded; r.started = Date(); run = r
    }
    func stopAudio() { voice?.stopSpeaking(at:.immediate); audio?.stop(); audio = nil }
    func speak(_ html: String) {
        stopAudio()
        let speech = AVSpeechUtterance(string:html.plain)
        if voice == nil { voice = AVSpeechSynthesizer() }
        speech.rate = 0.48; voice?.speak(speech)
    }
    func play(_ url: URL) {
        stopAudio()
        do { audio = try AVAudioPlayer(contentsOf:url); audio?.play() }
        catch { self.error = error.localizedDescription }
    }

    func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["apkg","colpkg","anki2","anki21","anki21b","txt","tsv","csv","recall"].compactMap { UTType(filenameExtension:$0) }
        if panel.runModal() == .OK, let url = panel.url { sheet = .importer(url) }
    }
    func receive(_ url: URL) {
        load()
        guard !busy && sheet == nil else { return }
        sheet = .importer(url)
    }
    func read(_ url: URL, keep: Bool) {
        busy = true
        let store = storage
        Task {
            defer { busy = false }
            do {
                if url.pathExtension.lowercased() == "recall" {
                    let restored = try await Task.detached { try DeckImport(storage:store).restore(url) }.value
                    if !blocked && !lib.cards.isEmpty {
                        try Export.write(lib.cards,to:storage.root.appendingPathComponent("Before restore.recall"),storage:storage,backup:lib)
                    }
                    var next = restored
                    next.initializeMemory()
                    try storage.save(next)
                    lib = next; indexCards(); blocked = false; toast("Backup restored")
                } else {
                    let cards = try await Task.detached { try DeckImport(storage:store).read(url,scheduling:keep) }.value
                    var next = lib
                    let added = next.merge(cards)
                    if added > 0 {
                        next.initializeMemory()
                        guard applyCards(next) else { return }
                    }
                    toast("\(added) added  ·  \(cards.count-added) already in library")
                }
                go(.today)
            } catch { self.error = error.localizedDescription }
        }
    }
    func export(backup: Bool, deck: String? = nil) {
        let panel = NSSavePanel()
        let name = deck ?? selected
        let title = name.isEmpty ? "Recall" : name.leaf.replacingOccurrences(of:"/",with:"-")
        panel.nameFieldStringValue = backup ? "Library.recall" : title + ".apkg"
        panel.allowedContentTypes = [UTType(filenameExtension:backup ? "recall" : "apkg") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let library = lib, store = storage
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached {
                    try Export.write(backup ? library.cards : library.cards.filter { $0.deck.under(name) },to:url,storage:store,backup:backup ? library : nil)
                }.value
                toast("Saved \(url.lastPathComponent)")
            } catch { self.error = error.localizedDescription }
        }
    }
}
