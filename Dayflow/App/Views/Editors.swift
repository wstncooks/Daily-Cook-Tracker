import SwiftData
import SwiftUI

struct TaskEditor: View {
    @Bindable var task: TodoItem
    @Environment(Planner.self) private var planner
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var newStep = ""
    @State private var notesBefore: String?
    @State private var confirmDelete = false
    @FocusState private var addingStep: Bool

    var body: some View {
        EditorFrame(title: "Task", saveLabel: "Done", save: { planner.finishEditing(task, notesBefore: notesBefore); dismiss() }, cancel: nil) {
            Section {
                TextField("Title", text: $task.title, axis: .vertical).font(.title3.weight(.semibold))
            }
            Section("Notes") { TextField("Add a note", text: $task.notes, axis: .vertical).lineLimit(2...12) }
            Section("Steps") {
                ForEach(task.steps) { step in StepRow(step: step) { context.delete(step) } }
                TextField("Add a step", text: $newStep).focused($addingStep).onSubmit(addStep)
            }
            Section {
                Picker("Priority", selection: $task.priority) { ForEach(Priority.allCases) { Text($0.label).tag($0) } }
                Picker("Category", selection: $task.category) {
                    Text("None").tag(TaskCategory?.none)
                    ForEach(TaskCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag(TaskCategory?.some($0)) }
                }
                Picker("Length", selection: $task.durationMinutes) {
                    ForEach(lengths, id: \.self) { Text(DayMath.durationLabel($0)).tag($0) }
                }
            }
            Section {
                Toggle("Due date", isOn: Binding(get: { task.dueDate != nil }, set: { task.dueDate = $0 ? Calendar.current.startOfDay(for: Date()) : nil; if !$0 { task.dueHasTime = false } }))
                if let due = task.dueDate {
                    DatePicker("Due", selection: Binding(get: { due }, set: { task.dueDate = task.dueHasTime ? $0 : Calendar.current.startOfDay(for: $0) }),
                               displayedComponents: task.dueHasTime ? [.date, .hourAndMinute] : .date)
                    Toggle("Due at a time", isOn: Binding(get: { task.dueHasTime }, set: { on in
                        task.dueHasTime = on
                        task.dueDate = on ? DayMath.date(minutes: 17 * 60, on: due) : Calendar.current.startOfDay(for: due)
                    }))
                }
            }
            Section { Button("Start a focus session") { planner.panel = .focus(task) }.foregroundStyle(Theme.accent) }
            Section {
                if let start = task.scheduledStart {
                    DatePicker("Scheduled", selection: Binding(get: { start }, set: { planner.schedule(task, at: $0) }))
                    Button("Remove from calendar") { planner.unschedule(task) }.foregroundStyle(Theme.accent)
                } else {
                    Button("Schedule in the next open slot") { planner.scheduleNext(task) }.foregroundStyle(Theme.accent)
                }
            } footer: { Text("A scheduled task is a real event on your calendar.") }
            Section {
                Button("Delete task", role: .destructive) { if task.scheduledStart == nil { remove() } else { confirmDelete = true } }
                    .confirmationDialog("This also deletes its calendar event.", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete task and event", role: .destructive, action: remove)
                    }
            }
        }
        .onAppear { if notesBefore == nil { notesBefore = task.notes } }
        .onDisappear { if !task.isDeleted, task.modelContext != nil { planner.finishEditing(task, notesBefore: notesBefore) } }
    }

    private var lengths: [Int] { Array(Set([15, 30, 45, 60, 90, 120, 180, 240, task.durationMinutes])).sorted() }
    private func addStep() {
        let t = newStep.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let step = Subtask(title: t, order: (task.steps.last?.order ?? -1) + 1)
        context.insert(step)
        step.parent = task
        newStep = ""
        addingStep = true
    }
    private func remove() { dismiss(); planner.delete(task) }
}

/// Just the note, ready to type.
struct NoteEditor: View {
    @Bindable var task: TodoItem
    @Environment(Planner.self) private var planner
    @Environment(\.dismiss) private var dismiss
    @State private var before: String?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(task.title).font(.headline).lineLimit(1)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.solid).accessibilityIdentifier("note-done")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
            TextEditor(text: $task.notes).font(.body).scrollContentBackground(.hidden).focused($focused).padding(.horizontal, -5)
                .overlay(alignment: .topLeading) { if task.notes.isEmpty { Text("Write a note").foregroundStyle(.tertiary).padding(.top, 8).allowsHitTesting(false).accessibilityHidden(true) } }
                .accessibilityLabel("Note").accessibilityIdentifier("note-text")
        }
        .padding(18)
        .background(.page)
        .onAppear { before = task.notes; focused = true }
        .onDisappear { if !task.isDeleted, task.modelContext != nil { planner.finishEditing(task, notesBefore: before) } }
        #if os(macOS)
        .frame(width: 460, height: 320)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }
}

private struct StepRow: View {
    @Bindable var step: Subtask
    var remove: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            CheckButton(isDone: step.isDone, size: 20) { step.isDone.toggle(); Haptics.tap() }
            TextField("Step", text: $step.title).strikethrough(step.isDone).labelsHidden()
            Button(action: remove) { Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Remove step")
        }
    }
}

struct EventEditor: View {
    @State var draft: EventDraft
    @Environment(Planner.self) private var planner
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var askSpan: Span?
    private enum Span { case save, delete }

    private var editable: Bool { draft.existing?.isEditable ?? true }

    var body: some View {
        EditorFrame(title: draft.existing == nil ? "New event" : "Event", saveLabel: editable ? "Save" : "Done",
                    save: { if !editable { dismiss() } else if repeats { askSpan = .save } else { save(false) } },
                    cancel: editable ? { dismiss() } : nil) {
            Section {
                TextField("Title", text: $draft.title).font(.title3.weight(.semibold))
                TextField("Location", text: $draft.location)
            }
            .disabled(!editable)
            Section {
                Toggle("All day", isOn: $draft.isAllDay)
                DatePicker("Starts", selection: Binding(get: { draft.start }, set: { new in
                    let length = draft.end.timeIntervalSince(draft.start); draft.start = new; draft.end = new.addingTimeInterval(length)
                }), displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute])
                DatePicker("Ends", selection: $draft.end, in: draft.start..., displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute])
                Picker("Calendar", selection: Binding(get: { draft.calendarID ?? planner.calendar.defaultCalendar?.id ?? "" }, set: { draft.calendarID = $0 })) {
                    ForEach(planner.calendar.calendars.filter { $0.isWritable || $0.id == draft.calendarID }) { Text($0.name).tag($0.id) }
                }
            }
            .disabled(!editable)
            Section { TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...8).disabled(!editable) }
            if let error { Section { Text(error).foregroundStyle(Priority.high.tint) } }
            if !editable { Section { Text("This calendar is read-only.").foregroundStyle(.secondary) } }
            if editable, draft.existing != nil {
                Section { Button("Delete event", role: .destructive) { askSpan = .delete } }
            }
        }
        .confirmationDialog(askSpan == .delete ? "Delete this event?" : "This event repeats.", isPresented: Binding(get: { askSpan != nil }, set: { if !$0 { askSpan = nil } }), titleVisibility: .visible, presenting: askSpan) { span in
            if span == .delete {
                Button(repeats ? "Delete this event only" : "Delete event", role: .destructive) { delete(false) }
                if repeats { Button("Delete all future events", role: .destructive) { delete(true) } }
            } else {
                Button("Save for this event only") { save(false) }
                Button("Save for future events") { save(true) }
            }
        }
    }

    private var repeats: Bool { draft.existing?.isRecurring ?? false }
    private func save(_ future: Bool) {
        draft.title = draft.title.trimmingCharacters(in: .whitespaces)
        guard !draft.title.isEmpty else { error = "Give the event a title."; return }
        do { try planner.calendar.save(draft, allFuture: future); Haptics.success(); dismiss() } catch { self.error = error.localizedDescription }
    }
    private func delete(_ future: Bool) {
        guard let e = draft.existing else { return }
        do { try planner.calendar.delete(e, allFuture: future); Haptics.warning(); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// The shared sheet around both editors and Settings.
struct EditorFrame<Content: View>: View {
    var title: String
    var saveLabel: String
    var save: () -> Void
    var cancel: (() -> Void)?
    @ViewBuilder var content: Content
    var body: some View {
        NavigationStack {
            Form { content }
                .formStyle(.grouped)
                .tint(Theme.control)
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(saveLabel, action: save) }
                    if let cancel { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) } }
                }
        }
        #if os(macOS)
        .frame(width: 480, height: 600)
        #endif
    }
}
