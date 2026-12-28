import SwiftData
import SwiftUI

struct TaskRow: View {
    @Bindable var task: TodoItem
    @Environment(Planner.self) private var planner
    @State private var confirmDelete = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CheckButton(isDone: task.isDone, tint: task.category?.tint ?? Theme.accent) { planner.toggle(task) }
            VStack(alignment: .leading, spacing: 6) {
                Text(task.title).font(.body.weight(.medium)).strikethrough(task.isDone).foregroundStyle(task.isDone ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !task.isDone { details }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { planner.panel = .task(task) }
            if !task.isDone {
                Button { planner.panel = .focus(task) } label: {
                    Image(systemName: "play.circle").font(.body).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Start a focus session").help("Start a focus session")
            }
            if !task.isDone, task.scheduledStart == nil {
                Button { planner.scheduleNext(task) } label: {
                    Image(systemName: "calendar.badge.plus").font(.body).foregroundStyle(.secondary).frame(width: 36, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Schedule in the next open slot").help("Schedule in the next open slot")
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .modifier(Draggable(item: task.isDone ? nil : .task(task), title: task.title))
        .contextMenu {
            Button("Edit", systemImage: "pencil") { planner.panel = .task(task) }
            if task.scheduledStart == nil { Button("Schedule next open slot", systemImage: "calendar.badge.plus") { planner.scheduleNext(task) } }
            Button("Delete", systemImage: "trash", role: .destructive) { if task.scheduledStart == nil { planner.delete(task) } else { confirmDelete = true } }
        }
        .confirmationDialog("This also deletes its calendar event.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete task and event", role: .destructive) { planner.delete(task) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 1) }
    }

    private var details: some View {
        FlowLayout {
            if task.priority != .none { Chip(text: task.priority.label, symbol: "flag.fill", tint: task.priority.tint) }
            if let due = task.dueDate { Chip(text: dueLabel(due), symbol: "calendar", tint: task.isOverdue ? Priority.high.tint : .secondary) }
            if let c = task.category { Chip(text: c.label, tint: c.tint) }
            if !task.steps.isEmpty { Chip(text: "\(task.steps.filter(\.isDone).count)/\(task.steps.count)", symbol: "checklist") }
        }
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
            VStack(alignment: .leading, spacing: 14) {
                #if os(iOS)
                Text("Tasks").font(.largeTitle.weight(.bold))
                #else
                Text("Tasks").font(.title3.weight(.semibold))
                #endif
                addField
                if used.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            filter(nil, "All", .primary)
                            ForEach(used) { filter($0, $0.label, $0.tint) }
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
                            Text(g.name).foregroundStyle(g.name == "Overdue" ? Priority.high.tint : .secondary)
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
        .scrollIndicators(.hidden)
        #endif
    }

    #if os(iOS)
    private let sidePadding: CGFloat = 20
    #else
    private let sidePadding: CGFloat = 16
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
    private let fieldHeight: CGFloat = 44
    #else
    private let fieldHeight: CGFloat = 34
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

    private func filter(_ c: TaskCategory?, _ label: String, _ tint: Color) -> some View {
        Button { withAnimation(.snappy) { category = c } } label: {
            Text(label).font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(category == c ? tint : .secondary)
                .background(category == c ? AnyShapeStyle(tint.opacity(0.15)) : AnyShapeStyle(.primary.opacity(0.05)), in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(category == c ? .isSelected : [])
    }
}

/// On iPhone, unscheduled tasks stay within reach of the timeline: hold one, then drop it on a slot.
struct InboxTray: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    var body: some View {
        let open = Planner.sorted(tasks.filter { $0.scheduledStart == nil && !$0.isDone })
        if !open.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(open) { t in
                        HStack(spacing: 8) {
                            Circle().fill(t.category?.tint ?? Theme.accent).frame(width: 8, height: 8)
                            Text(t.title).lineLimit(1)
                            Text(DayMath.durationLabel(t.durationMinutes)).foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 40).frame(maxWidth: 240)
                        .glassCard(20)
                        .contentShape(Capsule())
                        .onTapGesture { planner.panel = .task(t) }
                        .modifier(Draggable(item: .task(t), title: t.title))
                        .accessibilityElement(children: .combine).accessibilityIdentifier("tray-\(t.title)")
                        .accessibilityAction(named: "Schedule in the next open slot") { planner.scheduleNext(t) }
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 12)
        }
    }
}
