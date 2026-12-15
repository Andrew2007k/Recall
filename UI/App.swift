import SwiftUI

struct Root: View {
    @ObservedObject var m: Workspace
    @AppStorage("appearance") var appearance = Appearance.glass
    @State private var dropping = false
    @Environment(\.scenePhase) var phase
    var body: some View {
        ZStack {
            if let run = m.run { Study(m:m,r:run) }
            else {
                HStack(spacing:0) {
                    Sidebar(m:m)
                    Divider()
                    Group {
                        switch m.page {
                        case .today: Today(m:m).id(m.selected)
                        case .stats: Stats(m:m)
                        default: Browser(m:m)
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
        }
        .disabled(m.busy)
        .frame(minWidth:975,minHeight:650)
        .background {
            ZStack {
                WindowMaterial(appearance:appearance)
                Color(red:0.045,green:0.06,blue:0.09).opacity(appearance == .glass ? 0.36 : 0.08)
                RadialGradient(colors:[Palette.teal.opacity(0.065),.clear],center:.topLeading,startRadius:10,endRadius:690)
                RadialGradient(colors:[Palette.blue.opacity(0.065),.clear],center:.bottomTrailing,startRadius:10,endRadius:630)
            }.ignoresSafeArea()
        }
        .preferredColorScheme(.dark).tint(Palette.teal)
        .overlay(alignment:.bottom) {
            if let notice = m.notice {
                Text(notice).font(.headline).padding(.horizontal,20).padding(.vertical,12).background(.regularMaterial,in:Capsule()).padding(.bottom,22).allowsHitTesting(false)
            }
        }
        .overlay {
            if dropping || m.busy {
                VStack(spacing:16) {
                    if m.busy { ProgressView() }
                    else { Image(systemName:"square.and.arrow.down").font(.largeTitle) }
                    Text(m.busy ? "Preparing cards…" : "Drop a deck to import").font(.headline)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.regularMaterial)
            }
        }
        .dropDestination(for:URL.self) { files,_ in
            guard let url = files.first, url.isFileURL else { return false }
            m.receive(url); return true
        } isTargeted:{ dropping = $0 }
        .onAppear { m.load() }
        .task(id:phase) {
            guard phase == .active else { return }
            m.now = Date()
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(15),tolerance:.seconds(2)) }
                catch { break }
                m.tick(Date())
            }
        }
        .onOpenURL { m.receive($0) }
        .sheet(item:$m.sheet) { sheet in SheetView(m:m,sheet:sheet) }
        .alert("Recall",isPresented:Binding(get:{ m.error != nil },set:{ if !$0 { m.error = nil } })) {
            Button("OK") { m.error = nil }
        } message: { Text(m.error ?? "") }
        .confirmationDialog("Delete this card?",isPresented:Binding(get:{ m.confirm != nil },set:{ if !$0 { m.confirm = nil } }),titleVisibility:.visible,presenting:m.confirm) { card in
            Button("Delete card",role:.destructive) { m.remove(card) }
        } message: { Text($0.title) }
        .confirmationDialog("Delete this deck and all its subdecks?",isPresented:Binding(get:{ m.deleteDeck != nil },set:{ if !$0 { m.deleteDeck = nil } }),titleVisibility:.visible,presenting:m.deleteDeck) { deck in
            Button("Delete deck and cards",role:.destructive) { m.removeDeck(deck) }
        } message: { deck in Text("\(deck.pathLabel) contains \(m.lib.cards.filter { $0.deck.under(deck) }.count) cards. This cannot be undone.") }
    }
}

#if !CHECKS
@main struct RecallApp: App {
    @StateObject private var m = Workspace.shared
    var body: some Scene {
        Window("Recall",id:"main") {
            Root(m:m)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width:1170,height:790)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("Add Card…") { m.sheet = .editor(nil) }.keyboardShortcut("n")
                Button("New Deck…") { m.sheet = .deck(nil) }.keyboardShortcut("n",modifiers:[.command,.shift])
                Divider()
                Button("Import…") { m.open() }.keyboardShortcut("o")
                Button("Export Anki Deck…") { m.export(backup:false) }.keyboardShortcut("e",modifiers:[.command,.shift])
                Button("Back Up Library…") { m.export(backup:true) }
            }
            CommandGroup(replacing:.appSettings) {
                Button("Settings…") { m.sheet = .settings }.keyboardShortcut(",")
            }
            CommandMenu("Study") {
                Button("Today") { m.go(.today) }.keyboardShortcut("1")
                Button("Browse Cards") { m.go(.browse) }.keyboardShortcut("2")
                Button("Statistics") { m.go(.stats) }.keyboardShortcut("3")
                Button("Find…") {
                    if m.page != .browse && m.page != .stars && m.page != .weak { m.go(.browse) }
                    DispatchQueue.main.async { NotificationCenter.default.post(name:.init("RecallFocus"),object:nil) }
                }.keyboardShortcut("f")
                Divider()
                Button("Study Now") { m.start(m.queue) }.keyboardShortcut("r")
                Button("Practice…") { m.sheet = .practice(m.scope) }.keyboardShortcut("p")
            }
        }
    }
}
#endif
