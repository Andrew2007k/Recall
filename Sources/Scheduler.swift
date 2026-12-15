import Foundation

/// FSRS-6, standard 21 weights. Equations and constants from the public FSRS
/// algorithm and the open-spaced-repetition/py-fsrs scheduler. No model runtime.
struct Memory: Codable, Equatable {
    let stability: Double
    let difficulty: Double
    let reviewed: Date

    private static let decay = -0.1542
    private static let factor = expm1(log(0.9) / decay)
    private static let first = [0.212, 1.2931, 2.3065, 8.2956]
    private static func initialDifficulty(_ grade: Grade) -> Double {
        7.4133 - exp(0.8334 * Double(grade.rawValue - 1))
    }
    private init(_ s: Double, _ d: Double, _ when: Date) {
        stability = min(1e8, max(0.001, s))
        difficulty = max(1, min(10, d))
        reviewed = when
    }
    static func first(_ grade: Grade, at now: Date) -> Memory {
        Memory(first[grade.rawValue-1], initialDifficulty(grade), now)
    }

    // For imports lacking review history, use the previous interval as the
    // approximate time to 90% recall. Never advance a due date during migration.
    static func estimate(_ card: Card) -> Memory? {
        guard card.interval > 0, let due = card.due else { return nil }
        let date = Calendar.current.date(byAdding:.day,value:-card.interval,to:due) ?? due
        return Memory(Double(card.interval), initialDifficulty(.good), date)
    }

    func elapsed(_ now: Date) -> Int {
        let cal = Calendar.current
        return max(0, cal.dateComponents([.day],from:cal.startOfDay(for:reviewed),to:cal.startOfDay(for:now)).day ?? 0)
    }
    func recall(after days: Int) -> Double {
        pow(1 + Self.factor * Double(max(days,0)) / stability, Self.decay)
    }
    func interval(target: Int) -> Int {
        let retention = Double(max(85,min(target,95))) / 100
        let days = stability * expm1(log(retention) / Self.decay) / Self.factor
        return Int(min(36500,max(1,days.rounded(.toNearestOrEven))))
    }

    func updated(_ grade: Grade, at now: Date) -> Memory {
        let days = elapsed(now)
        let s = stability, d = difficulty, g = Double(grade.rawValue-3)
        let shift = -3.0194 * g * (10-d) / 9
        let difficultyAfter = 0.999 * (d + shift) + 0.001 * Self.initialDifficulty(.easy)
        let newStability: Double
        if days == 0 {
            let multiplier = exp(0.5425 * (g + 0.0912)) * pow(s,-0.0658)
            newStability = s * (grade == .again ? multiplier : max(1,multiplier))
        } else {
            let forgotten = 1 - recall(after:days)
            if grade == .again {
                let afterLapse = 1.4835 * pow(d,-0.0614) * expm1(0.2629 * log1p(s)) * exp(1.6483 * forgotten)
                newStability = min(afterLapse, s / exp(0.5425 * 0.0912))
            } else {
                let bonus = grade == .hard ? 0.6014 : grade == .easy ? 1.8729 : 1
                let growth = exp(1.8722) * (11-d) * pow(s,-0.1666) * expm1(0.796 * forgotten)
                newStability = s * (1 + growth * bonus)
            }
        }
        return Memory(newStability, difficultyAfter, now)
    }
}

extension Card {
    func forecast(_ grade: Grade, at now: Date, target: Int = 90) -> (card: Card, label: String) {
        var next = self
        let state = (memory ?? Memory.estimate(self))?.updated(grade,at:now) ?? Memory.first(grade,at:now)
        next.memory = state
        next.lastGrade = grade
        next.reps += 1
        var minutes = 0
        if grade == .again {
            if interval > 0 { next.lapses += 1 }
            // One short relearning step on a lapse. Keep memory even after a miss.
            next.step = interval > 0 || step == 2 ? 2 : 0
            minutes = next.step == 2 ? 10 : 1
        } else if interval == 0 {
            if grade == .hard { minutes = step == 0 ? 6 : 10 }
            if grade == .good && step == 0 { minutes = 10; next.step = 1 }
        }
        if minutes > 0 {
            next.interval = 0
            next.due = now.addingTimeInterval(Double(minutes*60))
            return (next,"\(minutes)m")
        }
        next.step = 0
        next.interval = state.interval(target:target)
        let cal = Calendar.current
        next.due = cal.date(byAdding:.day,value:next.interval,to:cal.startOfDay(for:now))
        return (next,"\(next.interval)d")
    }
}

extension Library {
    var retention: Int {
        get { max(85,min(95,targetPercent ?? 90)) }
        set { targetPercent = max(85,min(95,newValue)) }
    }

    mutating func initializeMemory() {
        var missing = [String:Int]()
        for i in cards.indices where cards[i].memory == nil && cards[i].reps > 0 {
            missing[cards[i].id] = i
        }
        if missing.isEmpty { return }
        // Recall writes reviews in chronological order. Rebuild only memory,
        // keeping steps, counts, intervals, marks and due dates exactly intact.
        for entry in log {
            guard let i = missing[entry.id] else { continue }
            let memory = cards[i].memory
            cards[i].memory = memory?.updated(entry.grade,at:entry.date) ?? .first(entry.grade,at:entry.date)
        }
        for i in missing.values where cards[i].memory == nil { cards[i].memory = Memory.estimate(cards[i]) }
    }
}
