import Foundation
import SQLite3

private let invalid = Problem("This package is damaged or uses an unsupported format.")
private let limit = 512 * 1024 * 1024

func decompress(_ bytes: Data) throws -> Data {
    guard bytes.starts(with:[0x28,0xb5,0x2f,0xfd]) else { return bytes }
    guard let stream = ZSTD_createDStream() else { throw invalid }
    defer { ZSTD_freeDStream(stream) }
    guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else { throw invalid }
    return try bytes.withUnsafeBytes { raw in
        var input = ZSTD_inBuffer(src:raw.baseAddress,size:raw.count,pos:0)
        var buffer = Data(count:131072), data = Data()
        while true {
            let old = input.pos
            let (status,count) = buffer.withUnsafeMutableBytes { dest -> (Int,Int) in
                var out = ZSTD_outBuffer(dst:dest.baseAddress,size:dest.count,pos:0)
                let status = ZSTD_decompressStream(stream,&out,&input)
                return (status,out.pos)
            }
            guard ZSTD_isError(status) == 0, data.count+count <= limit else { throw invalid }
            data.append(buffer.prefix(count))
            if status == 0 && input.pos == input.size { return data }
            if count == 0 && old == input.pos { throw invalid }
        }
    }
}

// Accept only known database names, the media manifest and numeric media entries.
private func unpack(_ url: URL, _ folder: URL) throws {
    guard let reader = archive_read_new() else { throw invalid }
    defer { archive_read_free(reader) }
    archive_read_support_format_zip(reader)
    guard archive_read_open_filename(reader,url.path,65536) == 0 else { throw invalid }
    var budget = 4 * 1024 * 1024 * 1024
    var entry: OpaquePointer?
    var buffer = Data(count:65536)
    while true {
        let status = archive_read_next_header(reader,&entry)
        if status == 1 { break }
        guard status == 0, let path = archive_entry_pathname(entry) else { throw invalid }
        let name = String(cString:path)
        guard ["collection.anki2","collection.anki21","collection.anki21b","media","library"].contains(name)
            || name.wholeMatch(of:/[0-9]{1,12}/) != nil else { continue }
        var data = Data()
        while true {
            let size = buffer.withUnsafeMutableBytes { archive_read_data(reader,$0.baseAddress,$0.count) }
            guard size >= 0, data.count + size <= limit else { throw invalid }
            if size == 0 { break }
            data.append(buffer.prefix(size))
        }
        if name == "collection.anki21b" || name == "media" { data = try decompress(data) }
        budget -= data.count
        guard budget >= 0 else { throw invalid }
        try data.write(to:folder.appendingPathComponent(name))
    }
}

struct Wire {
    var fields = [Int:[Data]]()
    init(_ data: Data) throws {
        var i = data.startIndex
        func number() throws -> Int {
            var value = 0
            for shift in stride(from:0,through:63,by:7) {
                guard i < data.endIndex else { throw invalid }
                let byte = data[i]; i += 1
                value |= Int(byte & 127) << shift
                if byte < 128 { return value }
            }
            throw invalid
        }
        while i < data.endIndex {
            let tag = try number()
            switch tag & 7 {
            case 0: _ = try number()
            case 1: i += 8
            case 2:
                let length = try number()
                guard length >= 0 && length <= data.endIndex-i else { throw invalid }
                fields[tag >> 3,default:[]].append(data.subdata(in:i..<i+length))
                i += length
            case 5: i += 4
            default: throw invalid
            }
        }
    }
    func string(_ key: Int) -> String { String(decoding:fields[key]?.first ?? Data(),as:UTF8.self) }
}

final class SQL {
    var db: OpaquePointer?
    init(_ url: URL, write: Bool = false) throws {
        let mode = write ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        guard sqlite3_open_v2(write ? url.path : url.absoluteString + "?immutable=1",&db,mode,nil) == SQLITE_OK else { throw invalid }
        sqlite3_create_collation(db,"unicase",SQLITE_UTF8,nil,{ _,l,a,r,b in
            let v = memcmp(a!,b!,Int(min(l,r)))
            return v == 0 ? l-r : v
        })
        try exec("PRAGMA trusted_schema=OFF;")
        if !write { try exec("PRAGMA query_only=ON;") }
    }
    deinit { sqlite3_close(db) }
    func exec(_ sql: String) throws {
        if sqlite3_exec(db,sql,nil,nil,nil) != SQLITE_OK { throw Problem(String(cString:sqlite3_errmsg(db))) }
    }
    func rows(_ sql: String, _ body: (Row) throws -> Void) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&s,nil) == SQLITE_OK, let s else { throw invalid }
        defer { sqlite3_finalize(s) }
        while true {
            let status = sqlite3_step(s)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW else { throw invalid }
            try body(Row(s:s))
        }
    }
    struct Row {
        let s: OpaquePointer
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(s,i)) }
        func str(_ i: Int32) -> String { sqlite3_column_text(s,i).map { String(cString:$0) } ?? "" }
        func data(_ i: Int32) -> Data {
            guard let bytes = sqlite3_column_blob(s,i) else { return Data() }
            return Data(bytes:bytes,count:Int(sqlite3_column_bytes(s,i)))
        }
    }
}

struct DeckImport {
    let storage: Storage
    func read(_ url: URL, scheduling: Bool = false) throws -> [Card] {
        try storage.prepare()
        let ext = url.pathExtension.lowercased()
        if ["txt","csv","tsv"].contains(ext) { return try TextFile.read(url) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        var names = [String:String]()
        let db: URL
        if ["anki2","anki21","anki21b"].contains(ext) {
            db = dir.appendingPathComponent("collection.anki2")
            try decompress(Data(contentsOf:url,options:.mappedIfSafe)).write(to:db)
            let folder = url.deletingPathExtension().appendingPathExtension("media")
            for file in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [] {
                guard (try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])).map({ $0.isRegularFile == true && $0.isSymbolicLink != true }) == true else { continue }
                names[file.lastPathComponent] = try storage.addMedia(Data(contentsOf:file),name:file.lastPathComponent)
            }
        } else {
            try unpack(url,dir)
            guard let found = ["collection.anki21b","collection.anki21","collection.anki2"].map({ dir.appendingPathComponent($0) }).first(where:{ FileManager.default.fileExists(atPath:$0.path) }) else { throw invalid }
            db = found
            if let map = try? Data(contentsOf:dir.appendingPathComponent("media")), !map.isEmpty {
                var entries = [String:String]()
                if let json = try? JSONSerialization.jsonObject(with:map) as? [String:String] {
                    entries = json
                } else {
                    for (index,item) in (try Wire(map).fields[1] ?? []).enumerated() {
                        entries[String(index)] = try Wire(item).string(1)
                    }
                }
                var remaining = 4 * 1024 * 1024 * 1024
                for (index,name) in entries where index.wholeMatch(of:/[0-9]{1,12}/) != nil {
                    let file = dir.appendingPathComponent(index)
                    guard FileManager.default.fileExists(atPath:file.path) else { continue }
                    let bytes = try decompress(Data(contentsOf:file))
                    remaining -= bytes.count
                    guard remaining >= 0 else { throw invalid }
                    names[name] = try storage.addMedia(bytes,name:name)
                }
            }
        }
        let result = try parse(SQL(db),names,scheduling)
        if result.isEmpty { throw Problem("No cards were found in this collection.") }
        return result
    }

    private func parse(_ db: SQL, _ media: [String:String], _ scheduling: Bool) throws -> [Card] {
        var decks = [Int:String](), fields = [Int:[Int:String]](), templates = [Int:[Int:(String,String)]]()
        var creation = Date(), modern = false
        try db.rows("select 1 from sqlite_master where type='table' and name='notetypes'") { _ in modern = true }
        try db.rows("select crt,decks,models from col") { row in
            creation = Date(timeIntervalSince1970:Double(row.int(0)))
            if modern { return }
            typealias Dict = [String:Any]
            let d = try JSONSerialization.jsonObject(with:row.data(1)) as? [String:Dict] ?? [:]
            for (key,obj) in d { decks[Int(key) ?? 0] = obj["name"] as? String }
            let m = try JSONSerialization.jsonObject(with:row.data(2)) as? [String:Dict] ?? [:]
            for (key,obj) in m {
                let id = Int(key) ?? 0
                for (i,f) in (obj["flds"] as? [Dict] ?? []).enumerated() {
                    fields[id,default:[:]][f["ord"] as? Int ?? i] = f["name"] as? String
                }
                for (i,t) in (obj["tmpls"] as? [Dict] ?? []).enumerated() {
                    templates[id,default:[:]][t["ord"] as? Int ?? i] = (t["qfmt"] as? String ?? "", t["afmt"] as? String ?? "")
                }
            }
        }
        if modern {
            try db.rows("select id,name from decks") { decks[$0.int(0)] = $0.str(1).replacingOccurrences(of:"\u{1f}",with:"::") }
            try db.rows("select ntid,ord,name from fields") { fields[$0.int(0),default:[:]][$0.int(1)] = $0.str(2) }
            try db.rows("select ntid,ord,config from templates") { row in
                let wire = try Wire(row.data(2))
                templates[row.int(0),default:[:]][row.int(1)] = (wire.string(1),wire.string(2))
            }
        }
        var result = [Card]()
        try db.rows("""
        select n.guid,n.mid,n.flds,n.tags,c.ord,c.did,c.queue,c.due,c.ivl,c.factor,c.reps,c.lapses,c.flags,c.type
        from cards c join notes n on n.id=c.nid order by case when c.queue=0 then c.due else 0 end,c.id
        """) { row in
            let guid = row.str(0), mid = row.int(1), ord = row.int(4)
            let deck = decks[row.int(5)] ?? "Imported"
            let parts = row.str(2).components(separatedBy:"\u{1f}").map { $0.localMedia(media) }
            let tags = row.str(3).tokens
            var values = ["Deck":deck,"Subdeck":deck.leaf,"Tags":tags.joined(separator:" "),"FrontSide":""]
            for (i,name) in fields[mid] ?? [:] where parts.indices.contains(i) { values[name] = parts[i] }
            let fmt = templates[mid]?[ord] ?? templates[mid]?[0]
            var front = parts.first ?? "", back = parts.dropFirst().first ?? "", extra = ""
            if let fmt, !fmt.0.isEmpty {
                // The study header already displays the deck. Keep notes separate from the answer.
                if !fmt.0.contains("{{Extra}}"), fmt.1.contains("{{Extra}}") {
                    extra = values["Extra"] ?? ""; values["Extra"] = ""
                }
                if fmt.1.contains("{{Back Extra}}") && !fmt.0.contains("{{Back Extra}}") {
                    extra = values["Back Extra"] ?? ""; values["Back Extra"] = ""
                }
                let q = fmt.0.replacing("(?is)<div[^>]*class=[\"']deck-badge[\"'][^>]*>.*?</div>", "")
                front = Template.render(q, values, ord+1, false)
                back = Template.render(fmt.1, values, ord+1, true)
                // Avoid exposing template-only wrappers in the native editor.
                front = front.replacing(#"(?s)^<div class=["']front["']>(.*)</div>$"#,"$1")
                back = back.replacing(#"(?s)^<div class=["']back["']>(.*)</div>$"#,"$1")
                if front.plain.isEmpty && !front.contains("<img") && !front.contains("[sound:") { front = parts.first ?? "" }
                if back.plain.isEmpty && !back.contains("<img") && !back.contains("[sound:") { back = parts.dropFirst().first ?? "" }
            } else { extra = parts.dropFirst(2).joined(separator:"<br>") }
            var c = Card(id:"anki-\(guid)-\(ord)",deck:deck,front:front,back:back,extra:extra,tags:tags)
            c.sibling = guid
            c.starred = row.int(12) & 7 != 0
            if scheduling {
                let queue = row.int(6), due = row.int(7), type = row.int(13)
                c.suspended = queue == -1
                if queue < -1 { c.buried = Calendar.current.date(byAdding:.day,value:1,to:Calendar.current.startOfDay(for:Date())) }
                if type != 0 {
                    c.interval = type == 2 ? max(1,min(36500,row.int(8))) : 0
                    c.reps = min(1000000,max(0,row.int(10))); c.lapses = min(1000000,max(0,row.int(11)))
                    if row.int(9) > 0 { c.ease = max(1.3,min(3.5,Double(row.int(9))/1000)) }
                    if due > 1000000000 { c.due = Date(timeIntervalSince1970:Double(due)) }
                    else { c.due = Calendar.current.date(byAdding:.day,value:min(100000,max(0,due)),to:Calendar.current.startOfDay(for:creation)) ?? Date() }
                }
            }
            result.append(c)
        }
        return result
    }
}

extension DeckImport {
    func restore(_ url: URL) throws -> Library {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        try unpack(url,dir)
        let lib = try JSONDecoder().decode(Library.self,from:Data(contentsOf:dir.appendingPathComponent("library")))
        guard Set(lib.cards.map(\.id)).count == lib.cards.count, lib.cards.allSatisfy({ (0...36500).contains($0.interval) && (1...4).contains($0.ease) && (0...100000000).contains($0.reps) && (0...100000000).contains($0.lapses) }), (0...100000).contains(lib.daily), (1...100000).contains(lib.goal) else { throw invalid }
        guard lib.cards.allSatisfy({ card in
            guard let m = card.memory else { return true }
            return (0.001...1e8).contains(m.stability) && (1...10).contains(m.difficulty)
        }) else { throw invalid }
        let files = try JSONDecoder().decode([String:String].self,from:Data(contentsOf:dir.appendingPathComponent("media")))
        for (i,name) in files {
            guard Int(i) != nil, let file = storage.mediaURL(name) else { throw invalid }
            let bytes = try Data(contentsOf:dir.appendingPathComponent(i))
            guard name.hasPrefix(bytes.digest) else { throw invalid }
            try bytes.write(to:file,options:.atomic)
        }
        return lib
    }
}
