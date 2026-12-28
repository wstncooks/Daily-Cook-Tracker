#if DEBUG
import CoreData
import SwiftData
import SwiftUI

/// Launch with `-demo YES` to open the app on made-up data, without touching your calendar or iCloud.
@MainActor
enum Demo {
    nonisolated static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    nonisolated static var screen: String? { UserDefaults.standard.string(forKey: "screen") }

    static func planner() -> Planner {
        let container = Storage.makeContainer(inMemory: true), context = container.mainContext
        let today = Calendar.current.startOfDay(for: Date())
        let now = DayMath.minutes(Date(), on: today)
        // Centered on the current time, so the screen looks lived-in whenever it is opened.
        let base = min(max(now / 60 * 60, 11 * 60), 16 * 60)
        func at(_ m: Int, _ day: Int = 0) -> Date { DayMath.date(minutes: m, on: DayMath.adding(day, to: today)) }
        func event(_ title: String, _ start: Int, _ minutes: Int, _ day: Int = 0, home: Bool = false, place: String = "") -> EventItem {
            EventItem(id: UUID().uuidString, title: title, start: at(start, day), end: at(start + minutes, day), tint: home ? "B58BF0" : "5B8DEF",
                      calendarID: home ? "home" : "work", calendarName: home ? "Family" : "Work", location: place)
        }
        var events = [event("Team standup", base - 150, 30), event("Design review", base - 60, 45, place: "Studio B"), event("Lunch with Sam", base + 60, 60, home: true, place: "Fork"),
                      event("Supplier call", base + 75, 30), event("Pick up kids", base + 210, 30, home: true),
                      event("Dentist", 840, 60, 1, home: true), event("Planning", 600, 90, 2), event("Gym", 1080, 60, 2, home: true), event("1:1", 660, 30, -1), event("Dinner out", 1140, 120, 4, home: true)]
        for d in [-9, -6, -3, 6, 7, 9, 12, 14] { events.append(event("Studio time", 600, 120, d)) }
        func task(_ title: String, _ c: TaskCategory, _ p: Priority = .none, due: Int? = nil, minutes: Int = 30, start: Int? = nil, done: Bool = false) -> TodoItem {
            let t = TodoItem(title: title)
            t.category = c; t.priority = p; t.durationMinutes = minutes; t.isDone = done; t.completedAt = done ? Date() : nil
            t.dueDate = due.map { DayMath.adding($0, to: today) }
            context.insert(t)
            defer { if done { context.insert(Win(finished: t)) } }
            if let start {
                t.scheduledStart = at(start)
                var e = event(title, start, minutes); e.taskID = t.uuid; events.append(e)
            }
            return t
        }
        let all = screen == "complete"
        _ = task("Pack morning orders", .work, .high, minutes: 60, start: base - 120, done: true)
        _ = task("Write product notes", .work, minutes: 45, start: base + 135, done: all)
        _ = task("Buy shipping labels", .errands, .high, due: 0, done: all)
        _ = task("Water the plants", .home, due: 0, done: true)
        let trip = task("Plan spring trip", .personal, .medium, due: 3, minutes: 60)
        for (i, s) in ["Pick dates", "Compare flights", "Book the cabin"].enumerated() {
            let step = Subtask(title: s, order: i); step.isDone = i == 0; context.insert(step); step.parent = trip
        }
        _ = task("Renew car registration", .money, .low, due: 8)
        _ = task("Stretch for ten minutes", .health, minutes: 15)
        for d in 1..<6 {
            for (m, p) in [(500, 14), (700, 14), (900, 13)] { context.insert(Win(.task, points: p, sourceID: UUID(), date: at(m, -d))) }
            context.insert(Win(.focus, points: 25, minutes: 25, sourceID: nil, date: at(640, -d)))
        }
        let prefs = AppPreferences()
        if UserDefaults.standard.string(forKey: "look") == "light" { prefs.appearance = Appearance.light.rawValue }
        context.insert(prefs)
        try? context.save()
        let p = Planner(container: container, calendar: CalendarStore(demo: events), isDemo: true)
        switch screen {
        case "today", "complete": p.mode = .day
        case "three": p.mode = .threeDay
        case "week": p.mode = .week
        case "month": p.mode = .month
        case "plan": p.mode = .day; p.suggestPlan()
        case "add": p.panel = .quickAdd(nil)
        case "task": p.panel = .task(trip)
        case "focus": p.showDemoFocus(FocusSession(taskID: trip.uuid, title: trip.title, minutes: 25, started: Date().addingTimeInterval(-620)))
        case "progress":
            #if os(macOS)
            p.panel = .progress
            #endif
        case "settings": p.panel = .settings
        default: break
        }
        return p
    }
}

/// Launch once with `-initCloudKitSchema YES` to create every iCloud record type, before copying the schema to Production.
enum SchemaSetup {
    static func runIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema"), let id = Bundle.main.bundleIdentifier,
              let model = NSManagedObjectModel.makeManagedObjectModel(for: [TodoItem.self, Subtask.self, Win.self, AppPreferences.self]) else { return }
        let store = NSPersistentStoreDescription(url: FileManager.default.temporaryDirectory.appendingPathComponent("schema.sqlite"))
        store.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: "iCloud." + id)
        store.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "Dayflow", managedObjectModel: model)
        container.persistentStoreDescriptions = [store]
        container.loadPersistentStores { _, error in if let error { print("Dayflow: couldn't open the schema store: \(error)") } }
        do { try container.initializeCloudKitSchema(); print("Dayflow: iCloud schema is ready.") }
        catch { print("Dayflow: iCloud schema setup failed: \(error)") }
    }
}
#endif
