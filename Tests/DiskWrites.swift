import AppKit
import SQLite3
import Darwin

func io() -> UInt64 {
    var r = rusage_info_v4()
    let status = withUnsafeMutablePointer(to:&r) { p in
        p.withMemoryRebound(to:rusage_info_t?.self, capacity:1) { proc_pid_rusage(getpid(),RUSAGE_INFO_V4,$0) }
    }
    precondition(status == 0)
    return r.ri_diskio_byteswritten
}
func pages(_ store: Storage) -> Int {
    var n: Int32 = 0, high: Int32 = 0
    precondition(sqlite3_db_status(store.connection!.db,SQLITE_DBSTATUS_CACHE_WRITE,&n,&high,0) == SQLITE_OK)
    return Int(n)
}
@main struct Bench {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let m = Workspace(root:root)
        let sample = try DeckImport(storage:m.storage).read(URL(fileURLWithPath:CommandLine.arguments[1]))
        guard !sample.isEmpty else { throw Problem("Provide a nonempty sample deck.") }
        let input = (0..<400).map { i -> Card in
            var c = sample[i % sample.count]
            c.id = String(i)
            c.sibling = nil
            return c
        }
        _ = m.lib.merge(input); m.lib.daily = input.count
        m.save(); m.load()
        let db = m.storage.connection!
        try db.exec("PRAGMA wal_checkpoint(TRUNCATE)")
        try db.rows("PRAGMA page_size") { print("page size",$0.int(0)) }
        func settle() { RunLoop.current.run(until:Date().addingTimeInterval(0.6)) }
        settle()
        func test(_ label:String, _ body:() throws->Void) throws {
            let p = pages(m.storage), start = io()
            try body()
            var checkpoint = 0
            try db.rows("PRAGMA wal_checkpoint(PASSIVE)") { checkpoint = $0.int(2) }
            settle()
            print(label, "cache writes",pages(m.storage)-p,"disk IO bytes",io() - start,"last checkpoint frames",checkpoint)
        }
        try test("idle (simulate 1h in 15s ticks)") {
            let now=Date()
            for i in 1...240 { m.tick(now.addingTimeInterval(Double(i)*15)) }
        }
        try test("practice (100)") {
            m.start(Array(input.prefix(100)),practice:true)
            for _ in 0..<100 { m.reveal(); m.rate(.good) }
            m.end()
        }
        m.start(m.queue)
        for n in [100,200] {
            try test("rated (\(n))") {
                for i in 0..<n {
                    m.reveal()
                    m.rate(i%10 == 0 ? .again : i%10 == 1 ? .hard : i%10 == 2 ? .easy : .good)
                }
            }
        }
        precondition(m.lib.log.count == 300 && m.error == nil)
        try test("100 existing cards") {
            m.start(Array(m.lib.cards.prefix(100)))
            for _ in 0..<100 { m.reveal(); m.rate(.good) }
        }
        precondition(m.lib.log.count == 400 && m.error == nil)
        try test("one new card") { m.update(Card(deck:"New",front:"test",back:"test")) }
    }
}
