import Foundation
import SwiftData

// CloudKit needs every value to have a default, every relationship to be optional, and no unique rules.

@Model
final class TodoItem {
    var uuid: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var priorityRaw: Int = 0
    var categoryRaw: String = ""
    var dueDate: Date?
    var dueHasTime: Bool = false
    var durationMinutes: Int = 30
    var isDone: Bool = false
    var completedAt: Date?
    var createdAt: Date = Date()
    /// Set while the task has a block (and so a real event) on the calendar.
    var scheduledStart: Date?
    @Relationship(deleteRule: .cascade, inverse: \Subtask.parent) var subtasks: [Subtask]? = []

    init(title: String) { self.title = title }

    var priority: Priority { get { Priority(rawValue: priorityRaw) ?? .none } set { priorityRaw = newValue.rawValue } }
    var category: TaskCategory? { get { TaskCategory(rawValue: categoryRaw) } set { categoryRaw = newValue?.rawValue ?? "" } }
    var steps: [Subtask] { (subtasks ?? []).sorted { $0.order < $1.order } }
    var scheduledEnd: Date? { scheduledStart?.addingTimeInterval(Double(durationMinutes) * 60) }

    /// Whether the task counts toward a day's plan.
    func belongs(to day: Date, today: Date = Date()) -> Bool {
        let cal = Calendar.current
        if let completedAt, isDone, cal.isDate(completedAt, inSameDayAs: day) { return true }
        if let scheduledStart { if cal.isDate(scheduledStart, inSameDayAs: day) { return true } }
        else if let dueDate, cal.isDate(dueDate, inSameDayAs: day) { return true }
        guard !isDone, cal.isDate(day, inSameDayAs: today) else { return false }
        return (scheduledStart ?? dueDate).map { $0 < cal.startOfDay(for: today) } ?? false
    }
    var isOverdue: Bool {
        guard !isDone, let dueDate else { return false }
        return dueHasTime ? dueDate < Date() : dueDate < Calendar.current.startOfDay(for: Date())
    }
}

@Model
final class Subtask {
    var title: String = ""
    var isDone: Bool = false
    var order: Int = 0
    var parent: TodoItem?
    init(title: String, order: Int) { self.title = title; self.order = order }
}

/// One finished-work tally per day. It outlives deleted tasks, so streaks do too.
@Model
final class DayRecord {
    var dayKey: String = ""
    var completed: Int = 0
    var total: Int = 0
    init(dayKey: String) { self.dayKey = dayKey }
}

@Model
final class AppPreferences {
    var updatedAt: Date = Date()
    /// Calendars are saved by account and name, because their identifiers differ between devices.
    var hiddenCalendars: String = ""
    var defaultCalendar: String = ""
    var appearance: String = Appearance.dark.rawValue
    var remindEvents: Bool = true
    var remindTasks: Bool = true
    var leadMinutes: Int = 10
    var dayStartHour: Int = 8
    var dayEndHour: Int = 21
    init() {}

    var hiddenSet: Set<String> {
        get { Set(hiddenCalendars.split(separator: "\n").map(String.init)) }
        set { hiddenCalendars = newValue.sorted().joined(separator: "\n") }
    }
}

enum Appearance: String, CaseIterable, Identifiable { case dark, light, system; var id: String { rawValue } }

enum Priority: Int, CaseIterable, Identifiable {
    case none, low, medium, high
    var id: Int { rawValue }
    var label: String { ["None", "Low", "Medium", "High"][rawValue] }
}

enum TaskCategory: String, CaseIterable, Identifiable {
    case work, personal, home, health, errands, money
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .work: "briefcase.fill"
        case .personal: "person.fill"
        case .home: "house.fill"
        case .health: "heart.fill"
        case .errands: "bag.fill"
        case .money: "dollarsign.circle.fill"
        }
    }
}

enum Storage {
    static let schema = Schema([TodoItem.self, Subtask.self, DayRecord.self, AppPreferences.self])

    /// iCloud when the app is signed for it, otherwise this device only.
    static func makeContainer(inMemory: Bool) -> ModelContainer {
        if inMemory { return try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)) }
        if let c = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)) { return c }
        do { return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none)) }
        catch { fatalError("Dayflow can't open its data store: \(error)") }
    }
}
