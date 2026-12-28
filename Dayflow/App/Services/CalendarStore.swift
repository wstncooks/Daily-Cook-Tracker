import EventKit
import Observation
import SwiftUI

struct EventItem: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var tint: String
    var calendarID: String
    var calendarName = ""
    var location = ""
    var notes = ""
    var isEditable = true
    var isRecurring = false
    /// Set when Dayflow made this event for a task.
    var taskID: UUID?
    var source: EKEvent?
}

struct CalendarInfo: Identifiable, Equatable {
    var id: String
    var key: String
    var name: String
    var account: String
    var tint: String
    var isWritable: Bool
}

struct EventDraft: Identifiable {
    var id = UUID()
    var existing: EventItem?
    var title = ""
    var start: Date
    var end: Date
    var isAllDay = false
    var calendarID: String?
    var location = ""
    var notes = ""
}

enum CalendarError: LocalizedError {
    case noAccess, noCalendar, missing
    var errorDescription: String? {
        switch self {
        case .noAccess: "Dayflow doesn't have access to your calendar yet."
        case .noCalendar: "There's no calendar to save to. Add one in Settings."
        case .missing: "That event is no longer on your calendar."
        }
    }
}

/// Live, two-way access to the calendars set up in iOS or macOS Settings, Google included.
@MainActor @Observable
final class CalendarStore {
    enum Access { case unknown, granted, denied }
    private(set) var access = Access.unknown
    private(set) var calendars: [CalendarInfo] = []
    private(set) var events: [EventItem] = []
    /// Events Dayflow created for tasks, in every calendar.
    private(set) var linked: [UUID: EventItem] = [:]
    var hidden: Set<String> = [] { didSet { if hidden != oldValue { reload() } } }
    var defaultKey = ""
    @ObservationIgnored var onChange: () -> Void = {}

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var range = DateInterval(start: DayMath.adding(-45, to: Date()), end: DayMath.adding(75, to: Date()))
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private let isDemo: Bool
    @ObservationIgnored private var demoEvents: [EventItem] = []
    nonisolated private static let marker = "Dayflow task: "

    init(demo: [EventItem]? = nil) {
        isDemo = demo != nil
        demoEvents = demo ?? []
        updateAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.changed() }
        }
    }

    private func updateAccess() {
        if isDemo { access = .granted; return }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() async {
        if !isDemo { _ = try? await store.requestFullAccessToEvents() }
        updateAccess()
        store.reset()
        reload()
        onChange()
    }

    /// Asks the system to fetch from Google now, and rereads what is on the device.
    func refresh() {
        updateAccess()
        if access == .granted, !isDemo { store.refreshSourcesIfNecessary() }
        reload()
        onChange()
    }

    private func changed() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.updateAccess()
            self.reload()
            self.onChange()
        }
    }

    /// Makes sure events around `date` are loaded.
    func show(_ date: Date) {
        let need = DateInterval(start: DayMath.adding(-45, to: date), end: DayMath.adding(45, to: date))
        if need.start < range.start || need.end > range.end {
            range = DateInterval(start: min(need.start, range.start), end: max(need.end, range.end))
            // EventKit looks at four years at most.
            if range.duration > 3 * 365 * 86400 { range = need }
            reload()
        }
    }

    func reload() {
        guard access == .granted else { events = []; calendars = []; linked = [:]; return }
        if isDemo {
            calendars = [CalendarInfo(id: "work", key: "work", name: "Work", account: "Google", tint: "5B8DEF", isWritable: true),
                         CalendarInfo(id: "home", key: "home", name: "Family", account: "Google", tint: "B58BF0", isWritable: true)]
            events = demoEvents.filter { !hidden.contains($0.calendarID) }.sorted { $0.start < $1.start }
            linked = Dictionary(demoEvents.compactMap { e in e.taskID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
            return
        }
        let all = store.calendars(for: .event)
        calendars = all.map(Self.info).sorted { ($0.account, $0.name) < ($1.account, $1.name) }
        let shown = Set(calendars.filter { !hidden.contains($0.key) }.map(\.id))
        let items = store.events(matching: store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil))
            .filter { $0.status != .canceled }.map(Self.item)
        events = items.filter { shown.contains($0.calendarID) }.sorted { $0.start < $1.start }
        linked = Dictionary(items.compactMap { e in e.taskID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
    }

    func events(on day: Date) -> [EventItem] {
        let start = Calendar.current.startOfDay(for: day), end = DayMath.adding(1, to: start)
        return events.filter { $0.start < end && ($0.end > start || ($0.start == $0.end && $0.start >= start)) }
    }

    var defaultCalendar: CalendarInfo? {
        let writable = calendars.filter(\.isWritable)
        if let c = writable.first(where: { $0.key == defaultKey }) { return c }
        let system = isDemo ? nil : store.defaultCalendarForNewEvents?.calendarIdentifier
        return writable.first { $0.id == system } ?? writable.first
    }
    func hasCalendar(_ id: String) -> Bool { calendars.contains { $0.id == id } }
    func covers(_ date: Date) -> Bool { range.contains(date) }

    // MARK: Changes

    @discardableResult
    func save(_ draft: EventDraft, taskID: UUID? = nil, allFuture: Bool = false) throws -> EventItem {
        guard access == .granted else { throw CalendarError.noAccess }
        guard let target = calendars.first(where: { $0.id == draft.calendarID }) ?? defaultCalendar else { throw CalendarError.noCalendar }
        let link = taskID ?? draft.existing?.taskID
        if isDemo {
            var e = draft.existing ?? EventItem(id: UUID().uuidString, title: "", start: draft.start, end: draft.end, tint: target.tint, calendarID: target.id)
            e.title = draft.title; e.start = draft.start; e.end = draft.end; e.isAllDay = draft.isAllDay
            e.location = draft.location; e.notes = draft.notes; e.taskID = link
            demoEvents.removeAll { $0.id == e.id }
            demoEvents.append(e)
            reload(); onChange()
            return e
        }
        let event: EKEvent
        if let old = draft.existing {
            guard let source = old.source, source.refresh() else { reload(); throw CalendarError.missing }
            event = source
        } else {
            event = EKEvent(eventStore: store)
        }
        event.title = draft.title
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = max(draft.end, draft.start)
        event.location = draft.location.isEmpty ? nil : draft.location
        // Notes travel with the event through Google, so the link works on every device.
        let mark = link.map { Self.marker + $0.uuidString }
        let notes = [draft.notes, mark ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        event.notes = notes.isEmpty ? nil : notes
        if event.calendar?.calendarIdentifier != target.id, let cal = store.calendar(withIdentifier: target.id) { event.calendar = cal }
        do { try store.save(event, span: allFuture ? .futureEvents : .thisEvent, commit: true) }
        catch { event.reset(); throw error }
        let item = Self.item(event)
        reload(); onChange()
        return item
    }

    func delete(_ item: EventItem, allFuture: Bool = false) throws {
        if isDemo { demoEvents.removeAll { $0.id == item.id }; reload(); onChange(); return }
        // Already gone is what the person wanted.
        if let source = item.source, source.refresh() { try store.remove(source, span: allFuture ? .futureEvents : .thisEvent, commit: true) }
        reload(); onChange()
    }

    // MARK: Conversion

    private static func info(_ c: EKCalendar) -> CalendarInfo {
        let account = c.source?.title ?? ""
        return CalendarInfo(id: c.calendarIdentifier, key: account + "|" + c.title, name: c.title, account: account,
                            tint: Color.hex(from: c.cgColor), isWritable: c.allowsContentModifications)
    }

    private static func item(_ e: EKEvent) -> EventItem {
        var notes = e.notes ?? "", link: UUID?
        if let r = notes.range(of: marker) {
            link = UUID(uuidString: String(notes[r.upperBound...].prefix(36)))
            if link != nil { notes = String(notes[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let start: Date = e.startDate, end: Date = e.endDate
        return EventItem(id: (e.eventIdentifier ?? e.calendarItemIdentifier) + "|\(start.timeIntervalSince1970)",
                         title: (e.title ?? "").isEmpty ? "Untitled" : e.title, start: start, end: end, isAllDay: e.isAllDay,
                         tint: Color.hex(from: e.calendar?.cgColor), calendarID: e.calendar?.calendarIdentifier ?? "",
                         calendarName: e.calendar?.title ?? "", location: e.location ?? "", notes: notes,
                         isEditable: e.calendar?.allowsContentModifications ?? false, isRecurring: e.hasRecurrenceRules || e.isDetached,
                         taskID: link, source: e)
    }
}
