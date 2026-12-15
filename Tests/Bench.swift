import AppKit

// Measure the production review path, including each local save, without UI drawing.
@main struct Bench {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let n = Int(CommandLine.arguments[1])!
        let count = Int(CommandLine.arguments[2])!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let model = Workspace(root:root)
        var input = Library()
        for i in 0..<n {
            input.cards.append(Card(id:"id\(i)",deck:"Terms::\(i%12)",front:"Term \(i)",back:String(repeating:"Definition \(i). ",count:12),tags:["tag_\(i % 10)"]))
        }
        input.daily = n; input.rebuild()
        try model.storage.save(input)
        input = Library()
        model.load()
        model.start(model.queue)
        var times = [Double]()
        for i in 0..<count {
            let t = DispatchTime.now().uptimeNanoseconds
            autoreleasepool {
                model.reveal()
                model.rate(i % 3 == 0 ? .easy : .good)
            }
            times.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
        }
        precondition(model.lib.log.count == count && model.error == nil)
        times.sort()
        var stats = rusage()
        getrusage(RUSAGE_SELF,&stats)
        print("\(n) cards, \(count) ratings. Median \(times[count/2]) ms, p95 \(times[Int(Double(count)*0.95)]) ms, peak RSS \(Double(stats.ru_maxrss)/1048576) MiB")
    }
}
