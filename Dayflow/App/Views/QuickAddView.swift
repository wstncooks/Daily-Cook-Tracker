import SwiftUI

struct QuickAddView: View {
    /// The open slot this was started from, if any.
    var slot: Date?
    @Environment(Planner.self) private var planner
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var note = ""
    @State private var override: QuickEntry.Kind?
    @FocusState private var focused: Bool

    private var entry: QuickEntry {
        var e = QuickParser().parse(text)
        if slot != nil, e.startMinute == nil, e.day == nil { e.kind = .event }
        if let override { e.kind = override }
        if let slot, e.day == nil, e.startMinute == nil, e.kind == .event {
            e.day = Calendar.current.startOfDay(for: slot)
            e.startMinute = DayMath.minutes(slot, on: slot)
        }
        return e
    }

    var body: some View {
        let e = entry
        VStack(alignment: .leading, spacing: 14) {
            TextField("Dentist Tuesday 2pm for 1h", text: $text)
                .textFieldStyle(.plain).font(.title2.weight(.semibold)).focused($focused).onSubmit(add).submitLabel(.done)
                .accessibilityLabel("What's coming up?").accessibilityIdentifier("quick-add-text")
            TextField("Add a note", text: $note, axis: .vertical).textFieldStyle(.plain).font(.subheadline).lineLimit(1...3).accessibilityIdentifier("quick-add-note")
            HStack(spacing: 8) {
                Segments(options: [QuickEntry.Kind.event, .task], selection: Binding(get: { e.kind }, set: { override = $0 })) { $0.rawValue.capitalized }.frame(width: 150)
                Spacer()
                Button("Add", action: add).buttonStyle(.solid).disabled(e.title.isEmpty).accessibilityIdentifier("quick-add-save")
            }
            SideScroll {
                HStack(spacing: 6) {
                    if let label = when(e) { Chip(text: label, symbol: "calendar", tint: Theme.accent) }
                    if e.startMinute != nil || e.duration != nil { Chip(text: DayMath.durationLabel(e.duration ?? (e.kind == .event ? 60 : 30)), symbol: "clock") }
                    if let p = Priority(rawValue: e.priority), p != .none { Chip(text: p.label, symbol: "flag.fill", tint: p.tint) }
                    if let c = e.category.flatMap({ TaskCategory(rawValue: $0) }) { Chip(text: c.label, symbol: c.symbol) }
                    if text.isEmpty { Text("Try “Buy shipping labels tomorrow !high #errands”").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .frame(height: 24)
        }
        .padding(20)
        .onAppear { focused = true }
        #if os(macOS)
        .frame(width: 520)
        .onExitCommand { dismiss() }
        #else
        .presentationDetents([.height(240)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
        #endif
    }

    private func when(_ e: QuickEntry) -> String? {
        if let d = e.day {
            let day = Calendar.current.isDateInToday(d) ? "Today" : Calendar.current.isDateInTomorrow(d) ? "Tomorrow" : d.formatted(.dateTime.weekday().month().day())
            return e.startMinute.map { "\(day), \(DayMath.date(minutes: $0, on: d).formatted(date: .omitted, time: .shortened))" } ?? (e.kind == .event ? "\(day), all day" : day)
        }
        if let slot, e.kind == .task { return slot.formatted(date: .omitted, time: .shortened) }
        return text.isEmpty ? nil : e.kind == .event ? "All day" : "No date"
    }

    private func add() {
        let e = entry
        guard !e.title.isEmpty else { return }
        let task = planner.add(e, on: slot ?? planner.day, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        if let task, let slot, e.day == nil { planner.schedule(task, at: slot) }
        dismiss()
    }
}
