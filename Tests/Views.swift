import SwiftUI
import SQLite3

@main struct CheckViews {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let model = Workspace(root:root)
        let cards = try DeckImport(storage:model.storage).read(URL(fileURLWithPath:CommandLine.arguments[1]))
        for c in cards {
            for text in [c.front,c.back,c.extra] {
                let strings = Rich.parse(text,size:18,weight:.regular).compactMap { part -> String? in
                    if case .text(let s) = part { return String(s.characters) }
                    return nil
                }.joined()
                func compact(_ s: String) -> String { s.replacingOccurrences(of:"• ",with:"").tokens.joined(separator:" ") }
                precondition(compact(strings) == compact(text.plain))
            }
        }
        _ = model.lib.merge(cards)
        model.save()
        let host = NSHostingView(rootView:Root(m:model))
        let frame = NSRect(x:0,y:0,width:1160,height:780)
        let window = NSWindow(contentRect:frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = host
        window.appearance = NSAppearance(named:.darkAqua)
        host.frame = frame
        window.setFrame(frame,display:true)
        func capture(_ file: String) throws {
            RunLoop.current.run(until:Date().addingTimeInterval(0.25))
            host.layoutSubtreeIfNeeded()
            window.display()
            let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"work/\(file).png"))
        }
        try capture("home")
        let counts = DeckCounts.aggregate(cards,names:model.lib.decks,now:model.now)
        precondition(counts["Spanish"]?.fresh == 24)
        model.start(model.queue)
        precondition(model.current?.id == cards[0].id)
        try capture("front")
        model.reveal()
        try capture("answer")
        model.rate(.good)
        precondition(model.lib.log.count == 1 && model.queue.count == 19 && model.lib.cards[0].step == 1)
        model.undo()
        precondition(model.lib.log.isEmpty && model.lib.cards[0].due == nil)
        model.skip(true)
        precondition(model.lib.cards[0].suspended)
        model.undo()
        precondition(!model.lib.cards[0].suspended)
        model.start(Array(cards.prefix(3)))
        model.reveal(); model.rate(.again)
        model.lib.cards[0].due = Date().addingTimeInterval(-1)
        model.reveal(); model.rate(.easy)
        precondition(model.current?.id == cards[0].id && model.run?.order.count == 4)
        model.undo()
        precondition(model.run?.order.count == 3 && model.current?.id == cards[1].id)
        model.undo()
        model.start([cards[0]],practice:true)
        model.reveal(); model.rate(.again)
        precondition(model.lib.log.isEmpty && model.lib.cards[0] == cards[0])
        let reopened = try Storage(root:root).load()
        precondition(reopened == model.lib)
        model.go(.browse)
        try capture("browse")
        model.go(.stats)
        try capture("stats")
        let settings = NSHostingView(rootView:Preferences(m:model))
        let options = NSHostingView(rootView:Practice(m:model,cards:cards))
        print("Preferences",settings.fittingSize,"Practice",options.fittingSize)
        precondition(settings.fittingSize.height <= 650 && options.fittingSize.width < 700)
        model.start([cards[0]])
        model.reveal(); model.rate(.good); model.end()
        let logged = model.lib.log
        let db = model.storage.connection!.db
        let writes = sqlite3_total_changes(db)
        let extra = Card(deck:cards[0].deck,front:"Sample",back:"Term")
        precondition(model.update(extra))
        precondition(sqlite3_total_changes(db) == writes + 1)
        precondition(model.update(extra))
        precondition(sqlite3_total_changes(db) == writes + 1)
        var moved = extra; moved.deck = "List"
        precondition(model.update(moved))
        model.rename("List","New list")
        model.remove(cards[1])
        model.removeDeck("New list")
        let edited = try Storage(root:root).load()
        precondition(edited == model.lib && edited.log == logged && edited.cards.count == cards.count-1)
        print("One-row insert, unchanged edit, move, rename, deletion and review history passed.")
        print("Review, practice, undo, suspending and window rendering passed.")
    }
}
