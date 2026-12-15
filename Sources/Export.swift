import Foundation
import CryptoKit

enum Export {
    static func write(_ cards: [Card], to url: URL, storage: Storage, backup: Library? = nil) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:dir) }
        if let backup {
            try JSONEncoder().encode(backup).write(to:dir.appendingPathComponent("library"))
        } else {
            try database(cards,try SQL(dir.appendingPathComponent("collection.anki2"),write:true))
        }
        var media = [String:String]()
        for card in cards {
            for name in (card.front+" "+card.back+" "+card.extra).filenames {
                guard let file = storage.mediaURL(name), fm.fileExists(atPath:file.path), !media.values.contains(name) else { continue }
                let n = String(media.count)
                try fm.copyItem(at:file,to:dir.appendingPathComponent(n))
                media[n] = name
            }
        }
        try JSONSerialization.data(withJSONObject:media).write(to:dir.appendingPathComponent("media"))
        let zip = Process()
        zip.currentDirectoryURL = dir
        zip.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
        zip.arguments = ["-q","-0","-r","out.zip","."]
        try zip.run(); zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw Problem("Could not create the archive.") }
        try Data(contentsOf:dir.appendingPathComponent("out.zip"),options:.mappedIfSafe).write(to:url,options:.atomic)
    }

    static func database(_ cards: [Card], _ db: SQL) throws {
        func q(_ str: String) -> String { "'" + str.replacingOccurrences(of:"'",with:"''").replacingOccurrences(of:"\0",with:"") + "'" }
        func json(_ obj: Any) throws -> String { q(String(decoding:try JSONSerialization.data(withJSONObject:obj),as:UTF8.self)) }
        let time = Int(Date().timeIntervalSince1970), base = time * 1000, mid = 1781000000001
        try db.exec("""
        BEGIN;
        CREATE TABLE col (id integer primary key, crt integer, mod integer, scm integer, ver integer, dty integer, usn integer, ls integer, conf text, models text, decks text, dconf text, tags text);
        CREATE TABLE notes (id integer primary key, guid text, mid integer, mod integer, usn integer, tags text, flds text, sfld integer, csum integer, flags integer, data text);
        CREATE TABLE cards (id integer primary key, nid integer, did integer, ord integer, mod integer, usn integer, type integer, queue integer, due integer, ivl integer, factor integer, reps integer, lapses integer, left integer, odue integer, odid integer, flags integer, data text);
        CREATE TABLE revlog (id integer primary key, cid integer, usn integer, ease integer, ivl integer, lastIvl integer, factor integer, time integer, type integer);
        CREATE TABLE graves (usn integer, oid integer, type integer);
        """)
        let fields: [[String:Any]] = ["Front","Back","Extra"].enumerated().map { i,name in
            ["name":name,"ord":i,"font":"Arial","size":20,"rtl":false,"sticky":false,"media":[]]
        }
        let template: [String:Any] = ["name":"Recall","ord":0,"qfmt":"{{Front}}","afmt":"{{FrontSide}}<hr id=answer>{{Back}}{{#Extra}}<br><br><small>{{Extra}}</small>{{/Extra}}","bqfmt":"","bafmt":"","did":NSNull()]
        let model: [String:Any] = ["id":mid,"name":"Recall • Basic","type":0,"mod":time,"usn":-1,"sortf":0,"did":1,"tmpls":[template],"flds":fields,"css":".card {font-family: -apple-system, Arial; font-size: 21px; text-align: left} img {max-width:100%}","latexPre":"","latexPost":"","req":[[0,"any",[0]]]]
        var decks = [String:Any](), ids = [String:Int]()
        var lib = Library(cards:cards); lib.rebuild()
        for (i,name) in (["Default"]+lib.decks.filter { $0 != "Default" }).enumerated() {
            let id = i == 0 ? 1 : base+i
            ids[name] = id
            let info: [String:Any] = ["id":id,"name":name,"mod":time,"usn":-1,"lrnToday":[0,0],"revToday":[0,0],"newToday":[0,0],"timeToday":[0,0],"collapsed":false,"browserCollapsed":false,"desc":"","dyn":0,"conf":1,"extendNew":0,"extendRev":0]
            decks[String(id)] = info
        }
        let start = Int(Calendar.current.startOfDay(for:Date()).timeIntervalSince1970)
        try db.exec("INSERT INTO col VALUES(1,\(start),\(base),\(base),11,0,0,0,'{}',\(try json([String(mid):model])),\(try json(decks)),'{}','{}')")
        for (i,c) in cards.enumerated() {
            let id = base+i, guid = String(c.id.digest.prefix(16))
            let checksum = Insecure.SHA1.hash(data:Data(c.title.utf8)).prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            let text = [c.front,c.back,c.extra].map { $0.sanitized.replacingOccurrences(of:"\n",with:"<br>") }.joined(separator:"\u{1f}")
            let tags = " "+c.tags.joined(separator:" ")+" "
            try db.exec("""
            INSERT INTO notes VALUES(\(id),\(q(guid)),\(mid),\(time),-1,\(q(tags)),\(q(text)),\(q(c.title)),\(checksum),0,'');
            INSERT INTO cards VALUES(\(id),\(id),\(ids[c.deck] ?? 1),0,\(time),-1,0,0,\(i+1),0,0,0,0,0,0,0,\(c.starred ? 1 : 0),'');
            """)
        }
        try db.exec("COMMIT")
    }
}
