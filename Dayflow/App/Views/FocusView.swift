import SwiftData
import SwiftUI

/// Pick a length, work, collect the points.
struct FocusView: View {
    var task: TodoItem?
    @Environment(Planner.self) private var planner
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 25

    var body: some View {
        VStack(spacing: 28) {
            if let s = planner.focus { running(s) }
            else if let r = planner.focusResult { finished(r) }
            else { setup }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.page)
        .overlay { RewardOverlay() }
        .animation(.snappy, value: planner.focus == nil)
        #if os(macOS)
        .frame(width: 420, height: 520)
        .onExitCommand { dismiss() }
        #else
        .presentationDragIndicator(.visible)
        #endif
        .onAppear { if let task, [15, 25, 50, 90].contains(task.durationMinutes) { minutes = task.durationMinutes } }
        .onDisappear { planner.focusResult = nil }
    }

    @ViewBuilder private var setup: some View {
        Spacer(minLength: 0)
        VStack(spacing: 6) {
            Text(task?.title ?? "Focus session").font(.title2.weight(.bold)).multilineTextAlignment(.center)
            Text("One thing, no switching. A point for every minute.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        HStack(spacing: 10) {
            ForEach([15, 25, 50, 90], id: \.self) { m in
                Button { Haptics.tap(); withAnimation(.snappy) { minutes = m } } label: {
                    VStack(spacing: 0) { Text("\(m)").font(.title2.weight(.bold)).monospacedDigit(); Text("min").font(.caption2).foregroundStyle(.secondary) }
                        .frame(maxWidth: .infinity).frame(height: 64)
                        .background(minutes == m ? AnyShapeStyle(Theme.accent.opacity(0.18)) : AnyShapeStyle(.primary.opacity(0.05)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay { if minutes == m { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(m) minutes").accessibilityAddTraits(minutes == m ? .isSelected : [])
            }
        }
        Spacer(minLength: 0)
        WideButton("Start") { planner.startFocus(task, minutes: minutes) }
        Button("Not now") { dismiss() }.buttonStyle(.plain).foregroundStyle(.secondary)
    }

    @ViewBuilder private func running(_ s: FocusSession) -> some View {
        Text(s.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
        Spacer(minLength: 0)
        TimelineView(.periodic(from: .now, by: 0.5)) { time in
            let left = s.remaining(at: time.date)
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: 14)
                Circle().trim(from: 0, to: s.elapsed(at: time.date) / s.length)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 4) {
                    Text(FocusBar.clock(left)).font(.system(size: 54, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text(s.pausedAt == nil ? "of \(s.minutes) minutes" : "Paused").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 260, maxHeight: 260)
        }
        Spacer(minLength: 0)
        if let t = planner.tasks.first(where: { $0.uuid == s.taskID }) { JotField(task: t) }
        WideButton(s.pausedAt == nil ? "Pause" : "Resume") { planner.toggleFocusPause() }
        HStack(spacing: 28) {
            Button("End session") { planner.endFocus() }
            Button("Hide timer") { dismiss() }
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
    }

    @ViewBuilder private func finished(_ r: Planner.FocusResult) -> some View {
        Spacer(minLength: 0)
        Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(Theme.accent).accessibilityHidden(true)
        VStack(spacing: 6) {
            Text("\(DayMath.durationLabel(r.minutes)) focused").font(.title.weight(.bold))
            Text("+\(r.points) points").font(.headline).foregroundStyle(Theme.accent)
        }
        Spacer(minLength: 0)
        if let t = planner.tasks.first(where: { $0.uuid == r.taskID }), !t.isDone {
            WideButton("Mark “\(t.title)” done") { planner.toggle(t); dismiss() }
            Button("Not finished yet") { dismiss() }.buttonStyle(.plain).foregroundStyle(.secondary)
        } else { WideButton("Done") { dismiss() } }
    }
}

/// The task's note, open while you work.
private struct JotField: View {
    @Bindable var task: TodoItem
    @Environment(Planner.self) private var planner
    @State private var before: String?
    @FocusState private var focused: Bool
    var body: some View {
        TextField("Jot a note", text: $task.notes, axis: .vertical).textFieldStyle(.plain).font(.subheadline).lineLimit(1...4)
            .padding(12).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .focused($focused)
            // The Mac puts the cursor in the first field it finds, selecting the note.
            .onAppear { before = task.notes; DispatchQueue.main.async { focused = false } }
            .onDisappear { if !task.isDeleted, task.modelContext != nil { planner.finishEditing(task, notesBefore: before) } }
    }
}

private struct WideButton: View {
    var title: String
    var action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).lineLimit(1).foregroundStyle(Theme.onAccent).padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 50)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Stays on screen while a session runs. Tap it to open the timer.
struct FocusBar: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        if let s = planner.focus {
            Button { planner.panel = .focus(nil) } label: {
                HStack(spacing: 10) {
                    Image(systemName: s.pausedAt == nil ? "timer" : "pause.fill").foregroundStyle(Theme.accent)
                    Text(s.title).lineLimit(1)
                    Spacer(minLength: 8)
                    TimelineView(.periodic(from: .now, by: 0.5)) { Text(Self.clock(s.remaining(at: $0.date))).monospacedDigit() }
                }
                .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 34)
                .background(Theme.accent.opacity(0.13)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Opens the focus timer")
        }
    }
    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
