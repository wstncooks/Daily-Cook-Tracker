import SwiftData
import SwiftUI

struct TaskRow: View {
    @Bindable var task: TodoItem
    @Environment(Planner.self) private var planner
    @State private var confirmDelete = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckButton(isDone: task.isDone, size: 20) { planner.toggle(task) }
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title).font(.subheadline.weight(.medium)).strikethrough(task.isDone).foregroundStyle(task.isDone ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { planner.panel = .task(task) }
                if !task.isDone { details }
                if !task.notes.isEmpty {
                    Button { planner.panel = .note(task) } label: {
                        Text(task.notes).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Note: \(task.notes)")
                }
            }
            if !task.isDone {
                HStack(spacing: 0) {
                    action("play.circle", "Start a focus session") { planner.panel = .focus(task) }
                    if task.scheduledStart == nil { action("calendar.badge.plus", "Schedule in the next open slot") { planner.scheduleNext(task) } }
                }
                .padding(.trailing, -4)
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .modifier(Draggable(item: task.isDone ? nil : .task(task), title: task.title))
        .contextMenu {
            Button("Edit", systemImage: "pencil") { planner.panel = .task(task) }
            Button(task.notes.isEmpty ? "Add a note" : "Edit note", systemImage: "note.text") { planner.panel = .note(task) }
            if task.scheduledStart == nil { Button("Schedule next open slot", systemImage: "calendar.badge.plus") { planner.scheduleNext(task) } }
            Button("Delete", systemImage: "trash", role: .destructive) { if task.scheduledStart == nil { planner.delete(task) } else { confirmDelete = true } }
        }
        .confirmationDialog("This also deletes its calendar event.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete task and event", role: .destructive) { planner.delete(task) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 1) }
    }

    private var details: some View {
        FlowLayout(spacing: 8) {
            if task.priority != .none { meta(task.priority.label, "flag.fill", strong: task.priority == .high) }
            if let due = task.dueDate { meta(dueLabel(due), "calendar", strong: task.isOverdue) }
            if let c = task.category { meta(c.label, c.symbol) }
            if !task.steps.isEmpty { meta("\(task.steps.filter(\.isDone).count)/\(task.steps.count)", "checklist") }
            if task.notes.isEmpty {
                Button { planner.panel = .note(task) } label: { meta("Note", "plus").contentShape(Rectangle().inset(by: -6)) }.buttonStyle(.plain).accessibilityLabel("Add a note")
            }
        }
    }
    private func meta(_ text: String, _ symbol: String, strong: Bool = false) -> some View {
        HStack(spacing: 3) { Image(systemName: symbol).font(.system(size: 9, weight: .semibold)); Text(text) }
            .font(.caption.weight(strong ? .bold : .medium)).foregroundStyle(strong ? .primary : .secondary).lineLimit(1)
    }
    private func action(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).font(.subheadline).foregroundStyle(.secondary).frame(width: 30, height: 24).contentShape(Rectangle().inset(by: -6)) }
            .buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
    private func dueLabel(_ d: Date) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(d) ? "Today" : cal.isDateInTomorrow(d) ? "Tomorrow" : cal.isDateInYesterday(d) ? "Yesterday" : d.formatted(.dateTime.month(.abbreviated).day())
        return task.dueHasTime ? "\(day) \(d.formatted(date: .omitted, time: .shortened))" : day
    }
}

/// Every task without a time, grouped by when it is due. Drag one onto the calendar to block time for it.
struct InboxView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    @State private var category: TaskCategory?
    @State private var draft = ""

    var body: some View {
        let open = tasks.filter { $0.scheduledStart == nil && (!$0.isDone || ($0.completedAt.map(Calendar.current.isDateInToday) ?? false)) }
        let shown = Planner.sorted(open.filter { category == nil || $0.category == category })
        let used = TaskCategory.allCases.filter { c in open.contains { $0.category == c } }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                #if os(iOS)
                Text("Tasks").font(.title2.weight(.bold))
                #else
                Text("Tasks").font(.title3.weight(.semibold))
                #endif
                addField
                if used.count > 1 {
                    SideScroll {
                        HStack(spacing: 6) {
                            filter(nil, "All")
                            ForEach(used) { filter($0, $0.label) }
                        }
                    }
                }
                if shown.isEmpty {
                    ContentUnavailableView("No open tasks", systemImage: "checklist", description: Text("Tasks you add without a time land here."))
                        .padding(.top, 40)
                }
                ForEach(groups(shown)) { g in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(g.name).foregroundStyle(g.name == "Overdue" ? .primary : .secondary)
                            Text("\(g.tasks.count)").foregroundStyle(.tertiary).monospacedDigit()
                        }
                        .font(.caption.weight(.semibold)).padding(.top, 4)
                        ForEach(g.tasks) { TaskRow(task: $0) }
                    }
                }
            }
            .padding(.horizontal, sidePadding).padding(.top, 10).padding(.bottom, 96)
        }
        #if os(macOS)
        .scrollIndicators(.never)
        #endif
    }

    #if os(iOS)
    private let sidePadding: CGFloat = 16
    #else
    private let sidePadding: CGFloat = 12
    #endif

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            TextField("Add a task", text: $draft).textFieldStyle(.plain).submitLabel(.done).onSubmit(add).accessibilityIdentifier("task-field")
        }
        .padding(.horizontal, 12).frame(height: fieldHeight)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    #if os(iOS)
    private let fieldHeight: CGFloat = 40
    #else
    private let fieldHeight: CGFloat = 30
    #endif

    private func add() {
        var e = QuickParser().parse(draft)
        guard !e.title.isEmpty else { return }
        e.kind = .task
        if e.category == nil { e.category = category?.rawValue }
        withAnimation(.snappy) { _ = planner.add(e, on: nil) }
        draft = ""
    }

    private struct Group: Identifiable { var name: String; var tasks: [TodoItem]; var id: String { name } }
    private func groups(_ tasks: [TodoItem]) -> [Group] {
        let cal = Calendar.current, open = tasks.filter { !$0.isDone }
        let today = open.filter { !$0.isOverdue && ($0.dueDate.map(cal.isDateInToday) ?? false) }
        let later = open.filter { !$0.isOverdue && ($0.dueDate.map { !cal.isDateInToday($0) } ?? false) }
        let all = [Group(name: "Overdue", tasks: open.filter(\.isOverdue)), Group(name: "Today", tasks: today), Group(name: "Upcoming", tasks: later),
                   Group(name: "No date", tasks: open.filter { $0.dueDate == nil }), Group(name: "Done today", tasks: tasks.filter(\.isDone))]
        return all.filter { !$0.tasks.isEmpty }
    }

    private func filter(_ c: TaskCategory?, _ label: String) -> some View {
        Button { withAnimation(.snappy) { category = c } } label: {
            Text(label).font(.caption.weight(.semibold)).padding(.horizontal, 10).frame(height: 26)
                .foregroundStyle(category == c ? Theme.onAccent : .secondary)
                .background(category == c ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary.opacity(0.05)), in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(category == c ? .isSelected : [])
    }
}

/// On iPhone, unscheduled tasks stay within reach of the timeline: hold one, then drop it on a slot.
struct InboxTray: View {
    /// Leaves out tasks already listed on the day above.
    var skipping: Date?
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    var body: some View {
        let open = Planner.sorted(tasks.filter { t in t.scheduledStart == nil && !t.isDone && !(skipping.map { t.belongs(to: $0) } ?? false) })
        if !open.isEmpty {
            SideScroll {
                HStack(spacing: 6) {
                    ForEach(open) { t in
                        HStack(spacing: 8) {
                            Text(t.title).lineLimit(1)
                            Text(DayMath.durationLabel(t.durationMinutes)).foregroundStyle(.secondary)
                        }
                        .font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(height: 32).frame(maxWidth: 220)
                        .background(.primary.opacity(0.07), in: Capsule())
                        .contentShape(Capsule())
                        .onTapGesture { planner.panel = .task(t) }
                        .modifier(Draggable(item: .task(t), title: t.title))
                        .accessibilityElement(children: .combine).accessibilityIdentifier("tray-\(t.title)")
                        .accessibilityAction(named: "Schedule in the next open slot") { planner.scheduleNext(t) }
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 6)
        }
    }
}
