import Foundation

@main struct Checks {
    static func main() throws {
        let urls = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = Storage(root:root)
        let reader = DeckImport(storage:store)
        let blank = try store.load()
        precondition(blank.cards.isEmpty && blank.log.isEmpty)
        var lib = Library()
        for url in urls {
            let cards = try reader.read(url)
            print(url.lastPathComponent, cards.count, Set(cards.map(\.deck)).count)
            if url.lastPathComponent == "Spanish.tsv" {
                precondition(cards.count == 24 && cards[0].title == "La ventana")
                precondition(cards.allSatisfy { !$0.tags.isEmpty && !$0.back.plain.isEmpty })
            }
            let added = lib.merge(cards)
            print("Added",added)
            precondition(lib.merge(cards) == 0)
        }
        let tsv = root.appendingPathComponent("study.tsv")
        try "#separator:tab\n#html:false\nFront\tBack\tTags\tDeck\nX < Y\t3\tone two\tScience::Basics\n".write(to:tsv,atomically:true,encoding:.utf8)
        let t = try reader.read(tsv)
        precondition(t.count == 1 && t[0].front == "X &lt; Y" && t[0].tags == ["one","two"] && t[0].deck == "Science::Basics")
        let csv = root.appendingPathComponent("study.csv")
        try "Front,Back,Extra\n\"x,y\",\"1\n2\",hint".write(to:csv,atomically:true,encoding:.utf8)
        let csvCards = try reader.read(csv)
        precondition(csvCards.count == 1 && csvCards[0].front == "x,y" && csvCards[0].back == "1\n2" && csvCards[0].extra == "hint")
        let broken = root.appendingPathComponent("broken.apkg")
        try Data([0,1,2,3]).write(to:broken)
        do { _ = try reader.read(broken); preconditionFailure("Invalid archive accepted") } catch {}
        let now = Date()
        precondition(lib.queue("",now).count == 20)
        let c = lib.cards[0].forecast(.good,at:now).card
        precondition(c.due == now.addingTimeInterval(600))
        let d = c.forecast(.good,at:now).card
        precondition(d.interval == 2 && d.forecast(.again,at:now).card.lapses == 1)
        try schedulerTests(root,lib.cards[0])
        try store.save(lib)
        let saved = try store.load()
        precondition(saved.cards == lib.cards)
        let exportURL = URL(fileURLWithPath:"work/roundtrip.apkg")
        try Export.write(lib.cards,to:exportURL,storage:store)
        let again = try reader.read(exportURL)
        precondition(again.count == lib.cards.count)
        let backup = root.appendingPathComponent("full.recall")
        try Export.write(lib.cards,to:backup,storage:store,backup:lib)
        let restored = try reader.restore(backup)
        precondition(restored.cards == lib.cards)
        print("Checks passed.")
    }

    static func schedulerTests(_ root: URL,_ original: Card) throws {
        let calendar = Calendar.current
        var date = calendar.date(from:DateComponents(year:2026,month:3,day:6,hour:12))!
        let initial = date
        var c = original
        // FSRS-6 reference values for short-term learning, recall, failure and recovery.
        let expected: [(Int,Grade,Double,Double)] = [
            (0,.good,2.3065,2.118103970459015),
            (0,.good,2.3065,2.1112142357853942),
            (2,.good,10.971048263078137,2.1043313908464474),
            (12,.hard,33.5768313077682,4.743715608383524),
            (50,.again,2.5679746041332066,8.257523432506366),
            (0,.good,2.5679746041332066,8.244494278370697),
            (1,.easy,5.475253797481408,7.64311444206565)
        ]
        var fixture = Library(cards:[original])
        for (i,row) in expected.enumerated() {
            let (days,grade,s,d) = row
            date = calendar.date(byAdding:.day,value:days,to:date)!
            c = c.forecast(grade,at:date).card
            precondition(abs(c.memory!.stability-s) < 1e-10 && abs(c.memory!.difficulty-d) < 1e-10)
            if i == 4 { precondition(c.lapses == 1 && c.step == 2 && c.due == date.addingTimeInterval(600)) }
            fixture.log.append(Review(id:c.id,date:date,grade:grade,seconds:3,introduced:i == 0))
        }
        precondition(c.memory!.interval(target:95) < c.memory!.interval(target:85))
        let later = calendar.date(byAdding:.day,value:25,to:date)!
        precondition(c.forecast(.good,at:later).card.interval > c.forecast(.good,at:date).card.interval)
        precondition(fixture.missedToday(date).isEmpty && fixture.missedToday(calendar.date(byAdding:.day,value:-1,to:date)!).contains(c.id))
        let memory = c.memory
        c.memory = nil
        fixture.cards[0] = c; fixture.rebuild()
        let local = Storage(root:root.appendingPathComponent("migration"))
        try local.prepare()
        try JSONEncoder().encode(fixture).write(to:local.legacy)
        var converted = try local.load()
        fixture.cards[0].memory = memory
        precondition(converted == fixture)
        converted.retention = 94
        try local.savePreferences(converted)
        let reopened = try Storage(root:local.root).load()
        precondition(reopened == converted)
        let review = Review(id:c.id,date:later,grade:.hard,seconds:4,introduced:false)
        let after = c.forecast(.hard,at:later).card
        // Force a duplicate review key. SQLite must roll the card change back too.
        do { try local.updateCard(after,slot:0,review:review,logCount:0); preconditionFailure("Expected conflict") } catch {}
        let rollback = try local.load()
        precondition(rollback == converted)
        try local.updateCard(after,slot:0,review:review,logCount:converted.log.count)
        let committed = try local.load()
        precondition(committed.cards == [after] && committed.log.last == review)
        try local.updateCard(converted.cards[0],slot:0,logCount:committed.log.count,undo:true)
        let undone = try local.load()
        precondition(undone == converted)
        var original = original
        original.sibling = "shared"
        var new = original
        new.id = "other"; new.sibling = original.sibling
        var test = Library(cards:[original,new])
        test.daily = 2
        precondition(test.queue("",initial).count == 1)
        test.burySiblings = false
        precondition(test.queue("",initial).count == 2)
        print("FSRS reference values, target, overdue, history replay, transactional rollback and undo passed.")
    }
}
