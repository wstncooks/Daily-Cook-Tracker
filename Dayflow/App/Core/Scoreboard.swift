import Foundation

/// One finished task or focus session. Everything on the scoreboard is worked out from these,
/// so points can't drift between devices and unchecking a task takes its points back.
struct WinFact: Equatable {
    enum Kind: String { case task, focus }
    var day: String
    var kind: Kind
    var points = 0
    var minutes = 0
    var isHighPriority = false
    var hour = 12
}

enum Scoring {
    static let shortestFocus = 5
    static let questBonus = 20
    static func points(priority: Int, isPlanned: Bool) -> Int { 10 + (priority >= 3 ? 10 : priority == 2 ? 5 : 0) + (isPlanned ? 5 : 0) }

    /// Points needed to reach a level: 0, 100, 300, 600, 1000…
    static func threshold(_ level: Int) -> Int { 50 * level * (level - 1) }
    static func level(_ points: Int) -> Int {
        var n = 1
        while points >= threshold(n + 1) { n += 1 }
        return n
    }
    static func title(_ level: Int) -> String {
        let names = ["Starter", "Planner", "Doer", "Builder", "Achiever", "Pro", "Expert", "Master"]
        return level <= names.count ? names[max(level, 1) - 1] : "Legend"
    }
}

enum Quest: String, CaseIterable, Identifiable {
    case tasks, priority, focus
    var id: String { rawValue }
    var target: Int { switch self { case .tasks: 3; case .priority: 1; case .focus: 25 } }
    var title: String {
        switch self {
        case .tasks: "Finish 3 tasks"
        case .priority: "Finish a high-priority task"
        case .focus: "Focus for 25 minutes"
        }
    }
    var symbol: String { switch self { case .tasks: "checkmark.circle.fill"; case .priority: "flag.fill"; case .focus: "timer" } }
    func progress(_ wins: [WinFact]) -> Int {
        switch self {
        case .tasks: wins.filter { $0.kind == .task }.count
        case .priority: wins.filter { $0.kind == .task && $0.isHighPriority }.count
        case .focus: wins.filter { $0.kind == .focus }.reduce(0) { $0 + $1.minutes }
        }
    }
}

struct Badge: Identifiable, Equatable {
    var id: String
    var title: String
    var detail: String
    var symbol: String
    var value: Int
    var target: Int
    var isEarned: Bool { value >= target }
}

struct DayTally: Equatable { var day: Date; var tasks: Int; var isActive: Bool }

struct Scoreboard: Equatable {
    private(set) var points = 0
    private(set) var pointsToday = 0
    private(set) var questsToday: [Quest: Int] = [:]
    private(set) var streak = 0
    private(set) var bestStreak = 0
    private(set) var tasksThisWeek = 0
    private(set) var tasksLastWeek = 0
    private(set) var focusThisWeek = 0
    /// The last seven days, oldest first, and how many tasks each finished.
    private(set) var week: [DayTally] = []
    private(set) var badges: [Badge] = []

    var level: Int { Scoring.level(points) }
    var title: String { Scoring.title(level) }
    var nextLevelAt: Int { Scoring.threshold(level + 1) }
    var levelFraction: Double {
        let start = Scoring.threshold(level)
        return Double(points - start) / Double(nextLevelAt - start)
    }
    func isDone(_ q: Quest) -> Bool { (questsToday[q] ?? 0) >= q.target }

    init(_ wins: [WinFact] = [], today: Date = Date(), calendar cal: Calendar = .current) {
        let days = Dictionary(grouping: wins, by: \.day)
        func total(_ wins: [WinFact]) -> Int {
            wins.reduce(0) { $0 + $1.points } + Quest.allCases.filter { $0.progress(wins) >= $0.target }.count * Scoring.questBonus
        }
        points = days.values.reduce(0) { $0 + total($1) }
        let now = days[DayMath.key(today, cal)] ?? []
        pointsToday = total(now)
        for q in Quest.allCases { questsToday[q] = q.progress(now) }

        let active = Set(days.keys)
        streak = DayMath.streak(activeDays: active, today: today, cal)
        bestStreak = active.map { key -> Int in Self.date(key, cal).map { DayMath.streak(activeDays: active, today: $0, cal) } ?? 0 }.max() ?? 0

        func tasks(_ ago: Int) -> Int { Quest.tasks.progress(days[DayMath.key(DayMath.adding(-ago, to: today, cal), cal)] ?? []) }
        tasksThisWeek = (0..<7).reduce(0) { $0 + tasks($1) }
        tasksLastWeek = (7..<14).reduce(0) { $0 + tasks($1) }
        focusThisWeek = (0..<7).reduce(0) { $0 + Quest.focus.progress(days[DayMath.key(DayMath.adding(-$1, to: today, cal), cal)] ?? []) }
        week = (0..<7).reversed().map { ago in
            let d = DayMath.adding(-ago, to: cal.startOfDay(for: today), cal)
            return DayTally(day: d, tasks: tasks(ago), isActive: active.contains(DayMath.key(d, cal)))
        }

        let finished = wins.filter { $0.kind == .task }, focus = Quest.focus.progress(wins)
        let longest = wins.filter { $0.kind == .focus }.map(\.minutes).max() ?? 0
        let perfect = days.values.filter { w in Quest.allCases.allSatisfy { $0.progress(w) >= $0.target } }.count
        badges = [
            Badge(id: "first", title: "First win", detail: "Finish a task", symbol: "star.fill", value: finished.count, target: 1),
            Badge(id: "early", title: "Early start", detail: "Finish a task before 9 AM", symbol: "sunrise.fill", value: finished.filter { (4..<9).contains($0.hour) }.count, target: 1),
            Badge(id: "perfect", title: "Clean sweep", detail: "Finish all three daily quests", symbol: "sparkles", value: perfect, target: 1),
            Badge(id: "deep", title: "Deep work", detail: "Focus for 50 minutes in one go", symbol: "brain.head.profile", value: longest, target: 50),
            Badge(id: "streak7", title: "Full week", detail: "Keep a 7-day streak", symbol: "flame.fill", value: bestStreak, target: 7),
            Badge(id: "tasks50", title: "Fifty done", detail: "Finish 50 tasks", symbol: "checkmark.seal.fill", value: finished.count, target: 50),
            Badge(id: "focus10", title: "Ten hours in", detail: "Focus for 10 hours", symbol: "timer", value: focus, target: 600),
            Badge(id: "streak30", title: "Unbroken month", detail: "Keep a 30-day streak", symbol: "calendar", value: bestStreak, target: 30),
            Badge(id: "tasks250", title: "Heavy lifter", detail: "Finish 250 tasks", symbol: "trophy.fill", value: finished.count, target: 250),
        ]
    }

    private static func date(_ key: String, _ cal: Calendar) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
}

/// A running focus timer. Worked out from clock times, so it stays right while the app is closed.
struct FocusSession: Codable, Equatable {
    var taskID: UUID?
    var title: String
    var minutes: Int
    var started: Date
    var pausedAt: Date?
    var paused: TimeInterval = 0

    var length: TimeInterval { Double(minutes) * 60 }
    func elapsed(at now: Date) -> TimeInterval { min(max((pausedAt ?? now).timeIntervalSince(started) - paused, 0), length) }
    func remaining(at now: Date) -> TimeInterval { length - elapsed(at: now) }
    /// When it ends if it isn't paused again.
    var end: Date { started.addingTimeInterval(length + paused) }
    mutating func togglePause(at now: Date) {
        if let p = pausedAt { paused += now.timeIntervalSince(p); pausedAt = nil } else { pausedAt = now }
    }
}
