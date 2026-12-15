import Foundation

extension String {
    func localMedia(_ map: [String:String]) -> String {
        guard !map.isEmpty else { return self }
        var s = self
        for match in matches(#"(?i)(?:\bsrc\s*=\s*["']?|\[sound:)([^"'\]>]+)"#) {
            let key = match[1].decoded
            if let file = map[key] ?? map[key.removingPercentEncoding ?? ""] {
                s = s.replacingOccurrences(of:match[0],with:String(match[0].dropLast(match[1].count)) + file)
            }
        }
        return s
    }
    var filenames: [String] { matches(#"(?i)([a-f0-9]{64}\.[a-z0-9]{1,8})"#).map { $0[1] } }
}

enum Template {
    static let deletion = #"\{\{c([0-9]+)::((?:(?!\{\{|\}\})[\s\S])*)\}\}"#
    static func cloze(_ input: String, _ number: Int, _ answer: Bool) -> String {
        var result = input
        for _ in 0..<12 {
            let matches = result.matches(deletion)
            if matches.isEmpty { break }
            for m in matches {
                let parts = m[2].components(separatedBy:"::")
                var text = parts[0]
                if Int(m[1]) == number {
                    if !answer { text = "[" + (parts.count > 1 ? parts[1] : "…") + "]" }
                    text = "<mark>" + text + "</mark>"
                }
                result = result.replacingOccurrences(of:m[0],with:text)
            }
        }
        return result
    }
    static func render(_ html: String, _ fields: [String:String], _ ord: Int, _ answer: Bool) -> String {
        var s = html.sanitized
        for _ in 0..<16 {
            let groups = s.matches(#"\{\{([#^])([^{}]+)\}\}((?:(?!\{\{[#^])[\s\S])*?)\{\{/\2\}\}"#)
            if groups.isEmpty { break }
            for g in groups {
                let empty = fields[g[2]]?.clean.isEmpty ?? true
                s = s.replacingOccurrences(of:g[0],with:(empty == (g[1] == "^")) ? g[3] : "")
            }
        }
        let pattern = try! NSRegularExpression(pattern:#"\{\{([^{}]+)\}\}"#)
        let out = NSMutableString(string:s)
        for m in pattern.matches(in:s,range:NSRange(location:0,length:out.length)).reversed() {
            let parts = out.substring(with:m.range(at:1)).components(separatedBy:":")
            var value = fields[parts.last?.clean ?? ""] ?? ""
            if parts.contains("cloze") { value = cloze(value,ord,answer) }
            if parts.contains("text") { value = value.plain.escaped }
            if parts.contains("type") && !answer { value = "" }
            out.replaceCharacters(in:m.range,with:value)
        }
        return (out as String).replacing("(?i)<hr\\b[^>]*>","").clean
    }
}

enum TextFile {
    static func read(_ url: URL) throws -> [Card] {
        let src = try String(contentsOf:url,encoding:.utf8).replacingOccurrences(of:"\u{feff}",with:"").replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        var lines = src.components(separatedBy:"\n")[...]
        var options = [String:String]()
        while let line = lines.first, line.hasPrefix("#") {
            let pair = line.dropFirst().split(separator:":",maxSplits:1)
            if pair.count == 2 { options[pair[0].lowercased()] = String(pair[1]).clean }
            lines = lines.dropFirst()
        }
        let first = lines.first ?? ""
        let separators: [String:Character] = ["tab":"\t","comma":",","semicolon":";","pipe":"|","space":" ","colon":":"]
        let sep = separators[options["separator"]?.lowercased() ?? ""] ?? (first.contains("\t") ? "\t" : first.contains(";") && !first.contains(",") ? ";" : ",")
        var rows = [[String]](), row = [String](), field = "", quoted = false
        let chars = Array(lines.joined(separator:"\n")+"\n")
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"", quoted || field.isEmpty {
                if quoted && i+1 < chars.count && chars[i+1] == "\"" { field.append(ch); i += 1 }
                else { quoted.toggle() }
            } else if !quoted && (ch == sep || ch == "\n") {
                row.append(field); field = ""
                if ch == "\n" { if row.count >= 2 { rows.append(row) }; row = [] }
            } else { field.append(ch) }
            i += 1
        }
        guard !quoted else { throw Problem("A quoted field is missing its closing quote.") }
        var columns = options["columns"]?.components(separatedBy:String(sep)).map { $0.clean.lowercased() } ?? []
        if let header = rows.first?.map({ $0.clean.lowercased() }), header.contains("front") && header.contains("back") {
            columns = header; rows.removeFirst()
        }
        func index(_ name: String) -> Int? {
            if let v = Int(options[name+" column"] ?? ""), v > 0 { return v-1 }
            return columns.firstIndex(of:name)
        }
        let special = ["tags","deck","guid","notetype"].compactMap(index)
        let cards = rows.compactMap { r -> Card? in
            let basic = r.indices.filter { !special.contains($0) }
            func get(_ name: String,_ fallback: Int? = nil) -> String {
                guard let idx = index(name) ?? fallback, r.indices.contains(idx) else { return "" }
                return r[idx].clean
            }
            func html(_ s: String) -> String { options["html"]?.lowercased() == "false" ? s.escaped : s }
            let front = html(get("front",basic.first)), back = html(get("back",basic.dropFirst().first))
            if front.isEmpty || back.isEmpty { return nil }
            let deck = get("deck").isEmpty ? options["deck"] ?? url.deletingPathExtension().lastPathComponent : get("deck")
            let id = get("guid").isEmpty ? "text-" + (deck+"\u{1f}"+front+"\u{1f}"+back).digest : "anki-"+get("guid")+"-0"
            return Card(id:id,deck:deck,front:front,back:back,extra:html(get("extra",basic.dropFirst(2).first)),tags:get("tags").tokens)
        }
        guard !cards.isEmpty else { throw Problem("Expected at least two columns with a question and answer in UTF-8 text.") }
        return cards
    }
}
