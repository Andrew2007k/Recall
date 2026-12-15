import Foundation
import SQLite3

/// The main actor owns the write connection. Package I/O only uses media URLs.
/// Slot numbers preserve the user's order. A bulk change rebuilds the slots.
private final class WriteRow {
    let statement: OpaquePointer
    let database: SQL
    let encoder = JSONEncoder()

    init(_ database: SQL, _ text: String) throws {
        self.database = database
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(database.db,text,-1,&pointer,nil) == SQLITE_OK, let pointer else {
            throw Problem(String(cString:sqlite3_errmsg(database.db)))
        }
        statement = pointer
    }
    deinit { sqlite3_finalize(statement) }
    func write<T: Encodable>(_ value: T, at index: Int) throws {
        let data = try encoder.encode(value)
        let ok = data.withUnsafeBytes { bytes in
            defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
            return sqlite3_bind_int64(statement,1,Int64(index)) == SQLITE_OK &&
                sqlite3_bind_blob64(statement,2,bytes.baseAddress,UInt64(bytes.count),nil) == SQLITE_OK &&
                sqlite3_step(statement) == SQLITE_DONE
        }
        guard ok else { throw Problem(String(cString:sqlite3_errmsg(database.db))) }
    }
}

extension Storage {
    private func database() throws -> SQL {
        if let connection { return connection }
        try prepare()
        let db = try SQL(file,write:true)
        sqlite3_busy_timeout(db.db,1000)
        try db.exec("""
        PRAGMA journal_mode=WAL;
        PRAGMA synchronous=FULL;
        PRAGMA cache_size=-1024;
        PRAGMA wal_autocheckpoint=256;
        PRAGMA journal_size_limit=2097152;
        CREATE TABLE IF NOT EXISTS preferences (slot INTEGER PRIMARY KEY, value BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS cards (slot INTEGER PRIMARY KEY, value BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS reviews (slot INTEGER PRIMARY KEY, value BLOB NOT NULL);
        """)
        connection = db
        return db
    }

    private func transaction(_ change: (SQL) throws -> Void) throws {
        let db = try database()
        try db.exec("BEGIN IMMEDIATE")
        do { try change(db); try db.exec("COMMIT") }
        catch { try? db.exec("ROLLBACK"); throw error }
    }

    func updateCard(_ card: Card, slot: Int, review: Review? = nil, logCount: Int, undo: Bool = false) throws {
        try transaction { db in
            try WriteRow(db,"UPDATE cards SET value=?2 WHERE slot=?1").write(card,at:slot)
            guard sqlite3_changes(db.db) == 1 else { throw Problem("Could not update the saved card.") }
            if let review {
                try WriteRow(db,"INSERT INTO reviews VALUES (?,?)").write(review,at:logCount)
            } else if undo {
                try db.exec("DELETE FROM reviews WHERE slot=\(logCount-1)")
                guard sqlite3_changes(db.db) == 1 else { throw Problem("Could not undo the last review.") }
            }
        }
    }

    private func preferences(_ library: Library, in db: SQL) throws {
        var settings = Library()
        settings.goal = library.goal; settings.daily = library.daily
        settings.burySiblings = library.burySiblings; settings.targetPercent = library.targetPercent
        settings.decks = library.decks
        try WriteRow(db,"INSERT OR REPLACE INTO preferences VALUES (?,?)").write(settings,at:0)
    }
    func savePreferences(_ library: Library) throws {
        try transaction { db in try preferences(library,in:db) }
    }
    // Structural edits keep history intact. A new card normally costs one insert.
    // For removals only the slots whose positions shifted need to be updated.
    func saveCards(_ next: Library, replacing previous: Library) throws {
        guard previous.log == next.log else { throw Problem("Unexpected review history change.") }
        try transaction { db in
            let rows = try WriteRow(db,"INSERT INTO cards VALUES (?,?) ON CONFLICT(slot) DO UPDATE SET value=excluded.value")
            for (i,card) in next.cards.enumerated() {
                if previous.cards.indices.contains(i) && previous.cards[i] == card { continue }
                try rows.write(card,at:i)
            }
            if next.cards.count < previous.cards.count {
                try db.exec("DELETE FROM cards WHERE slot >= \(next.cards.count)")
            }
            if previous.decks != next.decks { try preferences(next,in:db) }
        }
    }

    func save(_ library: Library) throws {
        try transaction { db in
            try db.exec("DELETE FROM cards; DELETE FROM reviews;")
            let cards = try WriteRow(db,"INSERT INTO cards VALUES (?,?)")
            let reviews = try WriteRow(db,"INSERT INTO reviews VALUES (?,?)")
            for (i,c) in library.cards.enumerated() { try cards.write(c,at:i) }
            for (i,r) in library.log.enumerated() { try reviews.write(r,at:i) }
            try preferences(library,in:db)
        }
    }
    func load() throws -> Library {
        let db = try database()
        let decoder = JSONDecoder()
        var settings: Library?
        try db.rows("SELECT value FROM preferences WHERE slot=0") { settings = try decoder.decode(Library.self,from:$0.data(0)) }
        guard var lib = settings else {
            // Atomic bootstrap. Never write to the previous version's JSON file.
            var old = Library()
            if FileManager.default.fileExists(atPath:legacy.path) {
                old = try decoder.decode(Library.self,from:Data(contentsOf:legacy,options:.mappedIfSafe))
                old.initializeMemory()
            }
            try save(old)
            return old
        }
        try db.rows("SELECT slot,value FROM cards ORDER BY slot") { r in
            guard r.int(0) == lib.cards.count else { throw Problem("The card index is incomplete.") }
            lib.cards.append(try decoder.decode(Card.self,from:r.data(1)))
        }
        try db.rows("SELECT slot,value FROM reviews ORDER BY slot") { r in
            guard r.int(0) == lib.log.count else { throw Problem("The review history is incomplete.") }
            lib.log.append(try decoder.decode(Review.self,from:r.data(1)))
        }
        return lib
    }
}
