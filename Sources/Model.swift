import Foundation
import CryptoKit

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var leaf: String { components(separatedBy: "::").last ?? self }
    var pathLabel: String { replacingOccurrences(of: "::", with: "  ›  ") }
    func under(_ parent: String) -> Bool {
        parent.isEmpty || self == parent || hasPrefix(parent + "::")
    }
    func replacing(_ pattern: String, _ replacement: String) -> String {
        replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
    func matches(_ pattern: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let value = self as NSString
        return regex.matches(in:self,range:NSRange(location:0,length:value.length)).map { match in
            (0..<match.numberOfRanges).map { match.range(at:$0).location == NSNotFound ? "" : value.substring(with:match.range(at:$0)) }
        }
    }
    var decoded: String {
        var s = self
        for (key,value) in ["nbsp":" ","lt":"<","gt":">","quot":"\"","apos":"'","ndash":"–","mdash":"—","rsquo":"’","ldquo":"“","rdquo":"”","rarr":"→","times":"×","le":"≤","ge":"≥","copy":"©","deg":"°","hellip":"…"] where s.contains("&") {
            s = s.replacingOccurrences(of:"&\(key);",with:value)
        }
        for m in matches("&#(x?[a-fA-F0-9]+);") {
            let n = m[1].hasPrefix("x") ? UInt32(m[1].dropFirst(),radix:16) : UInt32(m[1])
            if let n, let u = UnicodeScalar(n) { s = s.replacingOccurrences(of:m[0],with:String(u)) }
        }
        return s.replacingOccurrences(of:"&amp;",with:"&")
    }
    var sanitized: String {
        replacing("(?is)<(script|style|iframe|object)\\b[^>]*>.*?</\\1\\s*>","")
          .replacing("(?s)<!--.*?-->","")
    }
    var plain: String {
        sanitized.replacing("(?i)<br\\s*/?>|</?(div|li|p|tr|hr)\\b[^>]*>", "\n")
          .replacing("</?[A-Za-z!][^>]*>","").replacing("\\[sound:[^\\]]+\\]","").decoded.clean
    }
    var escaped: String {
        replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }
    var digest: String { Data(utf8).digest }
    var tokens: [String] { split(whereSeparator: { $0.isWhitespace }).map(String.init) }
}
extension Data {
    var digest: String { SHA256.hash(data:self).map { String(format:"%02x",$0) }.joined() }
}

enum Grade: Int, Codable, CaseIterable {
    case again = 1, hard, good, easy
    var title: String { ["Again","Hard","Good","Easy"][rawValue-1] }
}

struct Card: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var deck: String
    var front: String
    var back: String
    var extra = ""
    var tags = [String]()
    var starred = false
    var suspended = false
    var buried: Date?
    var due: Date?
    var interval = 0
    var ease = 2.5
    var reps = 0
    var lapses = 0
    var step = 0
    var lastGrade: Grade?
    var sibling: String?
    var title: String { let text = front.plain; return text.isEmpty ? "Media card" : text }
    var weak: Bool { lastGrade == .again || lastGrade == .hard || lapses >= 3 }
    func hidden(_ now: Date) -> Bool { suspended || (buried ?? .distantPast) > now }
    func state(_ now: Date) -> String {
        if suspended { return "Suspended" }
        if hidden(now) { return "Buried" }
        guard let due else { return "New" }
        if due <= now { return interval == 0 ? "Learn" : "Due" }
        if Calendar.current.isDate(due, inSameDayAs:now) { return due.formatted(date:.omitted,time:.shortened) }
        return due.formatted(.dateTime.month(.abbreviated).day())
    }
    var memory: Memory?
}
struct Review: Codable, Equatable {
    let id: String
    let date: Date
    let grade: Grade
    let seconds: Int
    let introduced: Bool
}
struct Library: Codable, Equatable {
    var cards = [Card]()
    var decks = [String]()
    var log = [Review]()
    var daily = 20
    var goal = 30
    var burySiblings = true
    var targetPercent: Int?

    mutating func rebuild() {
        var all = Set<String>()
        for name in Set(decks + cards.map(\.deck)) {
            var current = ""
            for part in name.components(separatedBy:"::") where !part.isEmpty {
                current += (current.isEmpty ? "" : "::") + part
                all.insert(current)
            }
        }
        decks = all.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    mutating func merge(_ imported: [Card]) -> Int {
        var seen = Set(cards.map(\.id))
        let additions = imported.filter { seen.insert($0.id).inserted }
        cards += additions
        rebuild()
        return additions.count
    }
    func today(_ now: Date) -> [Review] {
        let cal = Calendar.current
        let start = cal.startOfDay(for:now)
        let end = cal.date(byAdding:.day,value:1,to:start) ?? now
        return log.reversed().prefix { $0.date >= start }.filter { $0.date < end }.reversed()
    }
    func missedToday(_ now: Date) -> Set<String> {
        Set(today(now).lazy.filter { $0.grade == .again }.map(\.id))
    }
    func queue(_ deck: String, _ now: Date) -> [Card] {
        let reviews = today(now)
        let remaining = max(0, daily - reviews.filter(\.introduced).count)
        var seen = Set<String>()
        if burySiblings {
            let ids = Set(reviews.map(\.id))
            if !ids.isEmpty { seen = Set(cards.lazy.filter { ids.contains($0.id) }.compactMap(\.sibling)) }
            // One sibling may repeat its learning steps within the day.
        }
        let reviewed = Set(reviews.map(\.id))
        var due = [Card](), fresh = [Card]()
        for c in cards where c.deck.under(deck) && !c.hidden(now) {
            if let date = c.due, date > now { continue }
            if c.due == nil && fresh.count >= remaining { continue }
            if burySiblings, let group = c.sibling, !reviewed.contains(c.id), !seen.insert(group).inserted { continue }
            if c.due == nil { fresh.append(c) } else { due.append(c) }
        }
        return due.sorted { ($0.due ?? now) < ($1.due ?? now) } + fresh
    }
}
final class Storage {
    let root: URL
    init(root: URL) { self.root = root }
    var file: URL { root.appendingPathComponent("Library.sqlite3") }
    var legacy: URL { root.appendingPathComponent("Library.json") }
    var connection: SQL?
    var media: URL { root.appendingPathComponent("Media", isDirectory:true) }
    func prepare() throws { try FileManager.default.createDirectory(at:media,withIntermediateDirectories:true) }
    func mediaURL(_ name: String) -> URL? {
        guard name.wholeMatch(of:/[0-9a-f]{64}\.[a-z0-9]{1,8}/) != nil else { return nil }
        return media.appendingPathComponent(name)
    }
    func addMedia(_ data: Data, name: String) throws -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        let key = data.digest + "." + (ext.wholeMatch(of:/[a-z0-9]{1,8}/) != nil ? ext : "bin")
        guard let url = mediaURL(key) else { throw Problem("Unsupported media name.") }
        if !FileManager.default.fileExists(atPath:url.path) { try data.write(to:url,options:.atomic) }
        return key
    }
}
