import CoreData
import Observation
import SwiftData
import SwiftUI
import WidgetKit

enum PlanMode: String, CaseIterable, Identifiable {
    case day = "Day", threeDay = "3 Days", week = "Week", month = "Month"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .day: "rectangle.portrait"
        case .threeDay: "rectangle.split.3x1"
        case .week: "calendar.day.timeline.left"
        case .month: "calendar"
        }
    }
}

/// The main areas. On the Mac, tasks sit beside the calendar.
enum AppSection: Hashable { case calendar, tasks, money, progress }

enum DragItem { case task(TodoItem), event(EventItem) }

/// A quick-add or edit panel.
enum Panel: Identifiable {
    case quickAdd(Date?)
    case task(TodoItem)
    case event(EventDraft)
    case note(TodoItem)
    case focus(TodoItem?)
    case expense(Expense?)
    case budgets
    case bills
    case backTap
    case settings
    var id: String {
        switch self {
        case .quickAdd: "add"
        case .task(let t): "task-\(t.uuid)"
        case .event(let d): "event-\(d.id)"
        case .note(let t): "note-\(t.uuid)"
        case .focus: "focus"
        case .expense(let e): "expense-\(e?.uuid.uuidString ?? "new")"
        case .budgets: "budgets"
        case .bills: "bills"
        case .backTap: "backTap"
        case .settings: "settings"
        }
    }
}

/// Joins tasks, calendar, reminders and widgets. Views read from it and send every change through it.
@MainActor @Observable
final class Planner {
    let container: ModelContainer
    let calendar: CalendarStore
    #if os(macOS)
    var mode = PlanMode.week { didSet { section = .calendar } }
    #else
    var mode = PlanMode.day { didSet { section = .calendar } }
    #endif
    var section = AppSection.calendar
    /// Times suggested by `suggestPlan`, shown on the calendar but not saved.
    var proposal: [Proposed] = []
    var day = Calendar.current.startOfDay(for: Date()) { didSet { calendar.show(day) } }
    var panel: Panel?
    var message: String?
    /// Goes up each time a day is finished, which starts the confetti.
    var celebrations = 0
    /// Points, level, quests and badges, worked out from every win.
    private(set) var score = Scoreboard()
    var gain: Gain?
    var celebration: Celebration?
    private(set) var focus: FocusSession?
    var focusResult: FocusResult?
    @ObservationIgnored private var focusTimer: Task<Void, Never>?
    @ObservationIgnored var drag: DragItem?
    @ObservationIgnored let reminders = Reminders()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var outputs: Task<Void, Never>?
    @ObservationIgnored private var lastSnapshot: WidgetSnapshot?
    @ObservationIgnored private let isDemo: Bool

    var context: ModelContext { container.mainContext }

    init(container: ModelContainer, calendar: CalendarStore, isDemo: Bool = false) {
        self.container = container
        self.calendar = calendar
        self.isDemo = isDemo
        applyPreferences()
        calendar.onChange = { [weak self] in self?.reconcile(); self?.updateScore(); self?.checkFocus(); self?.postBills(); self?.publish() }
        calendar.reload()
        if !isDemo { reminders.activate() }
        // Changes that arrive from the other device through iCloud.
        observers.append(NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applyPreferences(); self?.updateScore(); self?.publish() }
        })
        reconcile()
        updateScore()
        if !isDemo, let data = UserDefaults.standard.data(forKey: "focus") { focus = try? JSONDecoder().decode(FocusSession.self, from: data) }
        checkFocus()
        Ledger.postBills(in: context)
        publish()
    }

    // MARK: Moving around

    /// The days on screen, first to last.
    var visibleDays: [Date] {
        let start = Calendar.current.startOfDay(for: day)
        return switch mode {
        case .day, .month: [start]
        case .threeDay: (0..<3).map { DayMath.adding($0, to: start) }
        case .week: DayMath.week(containing: start)
        }
    }

    func step(_ n: Int) {
        switch mode {
        case .day: day = DayMath.adding(n, to: day)
        case .threeDay: day = DayMath.adding(3 * n, to: day)
        case .week: day = DayMath.adding(7 * n, to: day)
        case .month: day = Calendar.current.date(byAdding: .month, value: n, to: day) ?? day
        }
    }

    // MARK: Rewards

    struct Gain: Equatable { var id = UUID(); var points: Int; var quest: String? }
    struct Celebration: Equatable { var id = UUID(); var title: String; var detail: String; var symbol: String }

    private func updateScore() {
        let wins = (try? context.fetch(FetchDescriptor<Win>())) ?? []
        let new = Scoreboard(wins.map(\.fact))
        if new != score { score = new }
    }

    private func award(_ win: Win) {
        let before = score
        context.insert(win)
        save()
        updateScore()
        let quests = Quest.allCases.filter { score.isDone($0) && !before.isDone($0) }
        let badge = zip(before.badges, score.badges).first { !$0.isEarned && $1.isEarned }?.1
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            gain = Gain(points: score.points - before.points, quest: quests.first?.title)
            if score.level > before.level {
                celebration = Celebration(title: "Level \(score.level)", detail: "You’re now a \(score.title)." + (badge.map { " You also earned \($0.title)." } ?? ""), symbol: "arrow.up")
            } else if let badge {
                celebration = Celebration(title: badge.title, detail: badge.detail, symbol: badge.symbol)
            }
            if celebration != nil { celebrations += 1 }
        }
        if celebration != nil { Haptics.success() }
    }

    /// Unchecking a task returns its points.
    private func takeBack(_ id: UUID) {
        let wins = (try? context.fetch(FetchDescriptor<Win>())) ?? []
        for w in wins where w.sourceID == id && w.kindRaw == WinFact.Kind.task.rawValue { context.delete(w) }
        save()
        updateScore()
    }

    // MARK: Money

    private func postBills() { Ledger.postBills(in: context) }

    func saveExpense(_ old: Expense?, cents: Int, category: ExpenseCategory, note: String, date: Date, monthly: Bool) {
        withAnimation(.snappy) {
            if let old {
                old.cents = cents; old.category = category; old.note = note; old.date = date
            } else {
                let e = Expense(cents: cents, category: category, note: note, date: date)
                if monthly {
                    // This expense is the first month's payment.
                    let b = Bill(name: note, cents: cents, category: category, day: Calendar.current.component(.day, from: date), lastMonth: Money.monthKey(date))
                    context.insert(b)
                    e.billKey = b.uuid.uuidString + b.lastMonth
                }
                context.insert(e)
            }
        }
        save(); Haptics.check(); postBills()
    }

    func deleteExpense(_ e: Expense) {
        withAnimation(.snappy) { context.delete(e) }
        save(); Haptics.warning()
    }

    // MARK: Focus

    struct FocusResult: Equatable { var taskID: UUID?; var minutes: Int; var points: Int }

    func startFocus(_ task: TodoItem?, minutes: Int) {
        focusResult = nil
        setFocus(FocusSession(taskID: task?.uuid, title: task?.title ?? "Focus session", minutes: minutes, started: Date()))
        Haptics.check()
        if !isDemo { Task { if await reminders.requestAccess() { remindFocus() } } }
    }

    func toggleFocusPause() {
        guard var s = focus else { return }
        s.togglePause(at: Date())
        setFocus(s)
        Haptics.tap()
    }

    /// Stops the timer and counts the minutes worked so far.
    func endFocus() {
        guard let s = focus else { return }
        let minutes = Int(s.elapsed(at: Date()) / 60)
        setFocus(nil)
        guard minutes >= Scoring.shortestFocus else {
            message = "Sessions under \(Scoring.shortestFocus) minutes don’t earn points."
            if case .focus? = panel { panel = nil }
            return
        }
        // Counts toward the day it ended, even if the app was closed then.
        award(Win(.focus, points: minutes, minutes: minutes, sourceID: s.taskID, date: min(Date(), s.pausedAt ?? s.end)))
        focusResult = FocusResult(taskID: s.taskID, minutes: minutes, points: minutes)
        Haptics.success()
        if panel == nil { panel = .focus(nil) }
        publish()
    }

    private func setFocus(_ s: FocusSession?) {
        focus = s
        if !isDemo { UserDefaults.standard.set(s.flatMap { try? JSONEncoder().encode($0) }, forKey: "focus") }
        remindFocus()
        checkFocus()
    }
    private func remindFocus() {
        guard !isDemo else { return }
        reminders.setFocus(focus.flatMap { s in
            s.pausedAt == nil ? ReminderRequest(id: Reminders.focusID, title: "Focus session done", body: "\(s.title): \(DayMath.durationLabel(s.minutes))", date: s.end) : nil
        })
    }

    /// Finishes a session whose time is up, or waits for it.
    private func checkFocus() {
        focusTimer?.cancel()
        guard let s = focus, s.pausedAt == nil else { return }
        let left = s.remaining(at: Date())
        if left <= 0 { endFocus(); return }
        focusTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left + 0.1))
            if !Task.isCancelled { self?.checkFocus() }
        }
    }

    #if DEBUG
    func showDemoFocus(_ s: FocusSession) { setFocus(s); panel = .focus(nil) }
    #endif

    // MARK: Suggested plan

    struct Proposed: Identifiable, Equatable {
        var id: UUID
        var title: String
        var tint: Color
        var start: Date
        var minutes: Int
    }

    /// Finds times for up to five open tasks around what is already booked: due first, then by priority.
    func suggestPlan() {
        guard calendar.access == .granted else { message = CalendarError.noAccess.errorDescription; return }
        let today = Calendar.current.startOfDay(for: Date()), first = max(Calendar.current.startOfDay(for: day), today)
        let open = tasks.filter { !$0.isDone && $0.scheduledStart == nil }
        guard !open.isEmpty else { message = "No open tasks to plan."; return }
        let hours = (preferences?.dayStartHour ?? 8) * 60..<(preferences?.dayEndHour ?? 21) * 60
        // Late in the evening the plan moves to tomorrow.
        for d in [first, DayMath.adding(1, to: first)] {
            let due = open.filter { $0.dueDate.map { $0 < DayMath.adding(1, to: d) } ?? false }
            let rest = open.filter { t in !due.contains { $0.uuid == t.uuid } }
            let queue = Array((Self.sorted(due) + Self.sorted(rest)).prefix(5))
            let from = d == today ? max(hours.lowerBound, DayMath.minutes(Date(), on: d)) : hours.lowerBound
            guard from < hours.upperBound else { continue }
            let starts = DayLayout.plan(queue.map(\.durationMinutes), busy: blocks(on: d).map(\.minutes), within: from..<hours.upperBound)
            let found = zip(queue, starts).compactMap { t, m in
                m.map { Proposed(id: t.uuid, title: t.title, tint: Theme.accent, start: DayMath.date(minutes: $0, on: d), minutes: t.durationMinutes) }
            }
            guard !found.isEmpty else { continue }
            Haptics.tap()
            withAnimation(.snappy) {
                proposal = found
                section = .calendar
                if mode == .month { mode = .day }
                if !visibleDays.contains(d) || mode == .day { day = d }
            }
            return
        }
        message = "Your open tasks don't fit today or tomorrow."
    }

    func acceptPlan() {
        let plan = proposal
        withAnimation(.snappy) { proposal = [] }
        var added = 0
        for p in plan {
            // It may have been finished, scheduled or deleted since.
            guard let t = tasks.first(where: { $0.uuid == p.id }), !t.isDone, t.scheduledStart == nil else { continue }
            schedule(t, at: p.start)
            if t.scheduledStart == nil { return }
            added += 1
        }
        if added > 0 { message = "Added \(added) \(added == 1 ? "task" : "tasks") to your calendar" }
    }

    // MARK: Reading

    var tasks: [TodoItem] { (try? context.fetch(FetchDescriptor<TodoItem>())) ?? [] }

    /// The most recently changed settings win if two devices made their own.
    var preferences: AppPreferences? {
        var d = FetchDescriptor<AppPreferences>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    func updatePreferences(_ change: (AppPreferences) -> Void) {
        let p = preferences ?? { let n = AppPreferences(); context.insert(n); return n }()
        change(p)
        p.updatedAt = Date()
        save()
        applyPreferences()
        publish()
    }

    private func applyPreferences() {
        let p = preferences
        calendar.defaultKey = p?.defaultCalendar ?? ""
        calendar.hidden = p?.hiddenSet ?? []
    }

    static func sorted(_ tasks: [TodoItem]) -> [TodoItem] {
        tasks.sorted {
            if $0.isDone != $1.isDone { return !$0.isDone }
            if $0.priorityRaw != $1.priorityRaw { return $0.priorityRaw > $1.priorityRaw }
            let a = $0.dueDate ?? .distantFuture, b = $1.dueDate ?? .distantFuture
            return a == b ? $0.createdAt < $1.createdAt : a < b
        }
    }

    static func progress(_ tasks: [TodoItem], on day: Date) -> (done: Int, total: Int) {
        let mine = tasks.filter { $0.belongs(to: day) }
        return (mine.filter(\.isDone).count, mine.count)
    }

    // MARK: Tasks

    /// Returns the task, or nil when an event was made instead.
    @discardableResult
    func add(_ entry: QuickEntry, on fallback: Date?, note: String = "") -> TodoItem? {
        let minutes = entry.duration ?? (entry.kind == .event ? 60 : 30)
        if entry.kind == .event {
            let base = entry.day ?? fallback ?? Date()
            var draft: EventDraft
            if let m = entry.startMinute {
                let start = DayMath.date(minutes: m, on: base)
                draft = EventDraft(start: start, end: start.addingTimeInterval(Double(minutes) * 60))
            } else {
                let start = Calendar.current.startOfDay(for: base)
                draft = EventDraft(start: start, end: start, isAllDay: true)
            }
            draft.title = entry.title
            draft.notes = note
            attempt { try calendar.save(draft); Haptics.success(); if !Calendar.current.isDate(draft.start, inSameDayAs: day) { message = "Added to \(draft.start.formatted(.dateTime.weekday(.wide).month().day()))" } }
            return nil
        }
        let t = TodoItem(title: entry.title)
        t.notes = note
        t.priorityRaw = entry.priority
        t.category = entry.category.flatMap { TaskCategory(rawValue: $0) }
        t.durationMinutes = minutes
        if let d = entry.day {
            t.dueDate = entry.startMinute.map { DayMath.date(minutes: $0, on: d) } ?? Calendar.current.startOfDay(for: d)
            t.dueHasTime = entry.startMinute != nil
        }
        context.insert(t)
        save(); Haptics.tap(); publish()
        return t
    }

    func toggle(_ task: TodoItem) {
        let before = Self.progress(tasks, on: Date())
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
            task.isDone.toggle()
            task.completedAt = task.isDone ? Date() : nil
        }
        if task.isDone { award(Win(finished: task)) } else { takeBack(task.uuid) }
        let after = Self.progress(tasks, on: Date())
        if task.isDone, after.total > 0, after.done == after.total, before.done < after.done {
            Haptics.success()
            withAnimation(.spring) { celebrations += 1 }
        } else if task.isDone { Haptics.check() } else { Haptics.tap() }
        publish()
    }

    /// Puts the task on the calendar as a real event, or moves the one it has.
    func schedule(_ task: TodoItem, at start: Date, notes: String? = nil) {
        var draft = EventDraft(existing: calendar.linked[task.uuid], start: start, end: start.addingTimeInterval(Double(task.durationMinutes) * 60))
        draft.title = task.title
        draft.notes = notes ?? draft.existing?.notes ?? task.notes
        draft.location = draft.existing?.location ?? ""
        draft.calendarID = draft.existing?.calendarID
        attempt {
            try calendar.save(draft, taskID: task.uuid)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { task.scheduledStart = start; proposal.removeAll { $0.id == task.uuid } }
            save(); Haptics.tap(); publish()
        }
    }

    func scheduleNext(_ task: TodoItem) {
        guard calendar.access == .granted else { message = CalendarError.noAccess.errorDescription; return }
        guard let start = nextOpenSlot(for: task.durationMinutes) else { message = "No open slot in the next two weeks."; return }
        schedule(task, at: start)
        if let s = task.scheduledStart { message = "Scheduled \(s.formatted(.dateTime.weekday().hour().minute()))" }
    }

    func nextOpenSlot(for duration: Int) -> Date? {
        let open = (preferences?.dayStartHour ?? 8) * 60, close = (preferences?.dayEndHour ?? 21) * 60
        for offset in 0..<14 {
            let d = DayMath.adding(offset, to: Calendar.current.startOfDay(for: Date()))
            let from = offset == 0 ? max(open, DayMath.minutes(Date(), on: d)) : open
            guard from < close else { continue }
            if let m = DayLayout.firstSlot(busy: blocks(on: d).map(\.minutes), within: from..<close, duration: duration) { return DayMath.date(minutes: m, on: d) }
        }
        return nil
    }

    func unschedule(_ task: TodoItem) {
        attempt {
            if let e = calendar.linked[task.uuid] { try calendar.delete(e) }
            forget(task.uuid)
            withAnimation(.spring) { task.scheduledStart = nil }
            save(); publish()
        }
    }

    func delete(_ task: TodoItem) {
        attempt {
            if let e = calendar.linked[task.uuid] { try calendar.delete(e) }
            forget(task.uuid)
            withAnimation(.spring) { context.delete(task) }
            save(); Haptics.warning(); publish()
        }
    }

    /// Call after editing a task, so its calendar event matches.
    /// Notes are only sent when they changed here, so text added in Google Calendar isn't lost by opening a task.
    func finishEditing(_ task: TodoItem, notesBefore: String? = nil) {
        let newNotes = notesBefore.map { $0 != task.notes } ?? false ? task.notes : nil
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if task.title.isEmpty { task.title = "Untitled" }
        if let s = task.scheduledStart, let e = calendar.linked[task.uuid],
           e.title != task.title || e.start != s || Int(e.end.timeIntervalSince(e.start) / 60) != task.durationMinutes || (newNotes.map { $0 != e.notes } ?? false) { schedule(task, at: s, notes: newNotes) }
        save(); publish()
    }

    func move(_ item: DragItem, to start: Date) {
        switch item {
        case .task(let t): schedule(t, at: start)
        case .event(let e):
            attempt {
                try calendar.save(EventDraft(existing: e, title: e.title, start: start, end: start.addingTimeInterval(e.end.timeIntervalSince(e.start)),
                                             calendarID: e.calendarID, location: e.location, notes: e.notes))
                Haptics.tap()
            }
        }
    }

    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { message = error.localizedDescription; Haptics.warning() }
    }

    private func save() { do { try context.save() } catch { message = "Couldn't save: \(error.localizedDescription)" } }

    // MARK: Blocks on the timeline

    struct Block: Identifiable {
        enum Kind { case event(EventItem), task(TodoItem) }
        var id: String
        var kind: Kind
        var title: String
        var start: Date
        var end: Date
        var tint: Color
        var minutes: Range<Int>
    }

    func blocks(on day: Date) -> [Block] { blocks(on: day, tasks: tasks) }

    func blocks(on day: Date, tasks: [TodoItem]) -> [Block] {
        func span(_ s: Date, _ e: Date) -> Range<Int> {
            let a = min(DayMath.minutes(s, on: day), 1425)
            return a..<max(a + 15, DayMath.minutes(e, on: day))
        }
        let known = Set(tasks.filter { $0.scheduledStart != nil }.map(\.uuid))
        var out: [Block] = calendar.events(on: day).filter { !$0.isAllDay && !($0.taskID.map(known.contains) ?? false) }.map {
            Block(id: $0.id, kind: .event($0), title: $0.title, start: $0.start, end: $0.end, tint: Theme.shade($0.tint), minutes: span($0.start, $0.end))
        }
        for t in tasks {
            guard let s = t.scheduledStart, let e = t.scheduledEnd, Calendar.current.isDate(s, inSameDayAs: day) else { continue }
            out.append(Block(id: t.uuid.uuidString, kind: .task(t), title: t.title, start: s, end: e, tint: Theme.accent, minutes: span(s, e)))
        }
        return out.sorted { $0.start < $1.start }
    }

    // MARK: Keeping task blocks and calendar events the same

    /// Which calendar this device last saw each task's event in. Kept per device on purpose:
    /// iCloud can deliver a task before Google delivers its event, and that must not look like a deletion.
    private var seen: [String: String] {
        get { isDemo ? [:] : UserDefaults.standard.dictionary(forKey: "seenEvents") as? [String: String] ?? [:] }
        set { if !isDemo { UserDefaults.standard.set(newValue, forKey: "seenEvents") } }
    }
    private func forget(_ id: UUID) { seen[id.uuidString] = nil }

    /// Applies moves, renames and deletions made in Google Calendar or another calendar app.
    private func reconcile() {
        guard calendar.access == .granted else { return }
        var known = seen, changed = false
        for t in tasks {
            guard let start = t.scheduledStart else { continue }
            let id = t.uuid.uuidString
            if let e = calendar.linked[t.uuid] {
                known[id] = e.calendarID
                let minutes = max(5, Int(e.end.timeIntervalSince(e.start) / 60))
                if e.start != start { t.scheduledStart = e.start; changed = true }
                if minutes != t.durationMinutes, !e.isAllDay { t.durationMinutes = minutes; changed = true }
                if e.title != t.title { t.title = e.title; changed = true }
            } else if let cal = known[id], calendar.hasCalendar(cal), calendar.covers(start) {
                t.scheduledStart = nil
                known[id] = nil
                changed = true
            }
        }
        if known != seen { seen = known }
        if changed { save() }
    }

    // MARK: Reminders and widgets

    func publish() {
        outputs?.cancel()
        outputs = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.publishNow()
        }
    }

    private func publishNow() {
        guard !isDemo else { return }
        let all = tasks, p = preferences, today = Calendar.current.startOfDay(for: Date())
        let lead = Double(p?.leadMinutes ?? 10) * 60
        var snap = WidgetSnapshot(), alerts: [ReminderRequest] = []
        for offset in 0..<7 {
            let d = DayMath.adding(offset, to: today), progress = Self.progress(all, on: d)
            snap.progress[DayMath.key(d)] = .init(done: progress.done, total: progress.total)
            for b in blocks(on: d, tasks: all) where Calendar.current.isDate(b.start, inSameDayAs: d) {
                var isTask = false, wanted = p?.remindEvents ?? true
                if case .task(let t) = b.kind { if t.isDone { continue }; isTask = true; wanted = p?.remindTasks ?? true }
                snap.items.append(.init(id: b.id, title: b.title, start: b.start, end: b.end, isTask: isTask))
                if wanted {
                    let when = b.start.formatted(date: .omitted, time: .shortened)
                    alerts.append(.init(id: "block-" + b.id, title: b.title, body: lead > 0 ? "Starts at \(when)" : "Starting now", date: b.start.addingTimeInterval(-lead)))
                }
            }
        }
        if p?.remindTasks ?? true {
            for t in all where !t.isDone && t.scheduledStart == nil {
                guard let due = t.dueDate else { continue }
                let at = t.dueHasTime ? due : DayMath.date(minutes: 9 * 60, on: due)
                alerts.append(.init(id: "due-" + t.uuid.uuidString, title: t.title, body: t.dueHasTime ? "Due now" : "Due today", date: at))
            }
        }
        snap.streak = score.streak
        reminders.replace(with: alerts)
        if snap != lastSnapshot { lastSnapshot = snap; snap.save(); WidgetCenter.shared.reloadAllTimelines() }
    }
}
