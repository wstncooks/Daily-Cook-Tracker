import SwiftUI

/// One day drawn to scale: events, task blocks, open gaps and the current time.
/// Drop a task or drag a block onto it to set its time.
struct TimelineCanvas: View {
    var day: Date
    var hours: Range<Int>
    var tasks: [TodoItem]
    var compact = false
    @Environment(Planner.self) private var planner
    @State private var target: Int?

    var body: some View {
        let blocks = planner.blocks(on: day, tasks: tasks)
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                grid
                if !compact { gapButtons(blocks, width: geo.size.width) }
                blockViews(blocks, width: geo.size.width)
                proposals
                if let target { ghost(target) }
                if Calendar.current.isDateInToday(day) { nowLine }
            }
            .frame(width: geo.size.width, height: height, alignment: .topLeading)
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .onTapGesture { point in planner.panel = .quickAdd(date(at: snap(point.y, 30))) }
        .onDrop(of: [.plainText], delegate: SlotDrop(planner: planner, target: $target, snap: { snap($0, 15) }, date: date(at:)))
    }

    private var height: CGFloat { CGFloat(hours.count) * Theme.hour }
    private func y(_ minutes: Int) -> CGFloat { CGFloat(minutes - hours.lowerBound * 60) * Theme.hour / 60 }
    private func snap(_ y: CGFloat, _ step: Int) -> Int {
        let m = hours.lowerBound * 60 + Int(y / Theme.hour * 60)
        return min(max(m / step * step, hours.lowerBound * 60), hours.upperBound * 60 - step)
    }
    private func date(at minutes: Int) -> Date { DayMath.date(minutes: minutes, on: day) }

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(Array(hours), id: \.self) { _ in
                Rectangle().fill(.hairline).frame(height: 1).frame(height: Theme.hour, alignment: .top)
            }
        }
    }

    private func blockViews(_ blocks: [Planner.Block], width: CGFloat) -> some View {
        let slots = DayLayout.columns(blocks.map(\.minutes))
        return ForEach(Array(blocks.enumerated()), id: \.element.id) { i, block in
            let w = width / CGFloat(slots[i].columns)
            let h = max(CGFloat(block.minutes.count) * Theme.hour / 60 - 2, 18)
            BlockView(block: block, height: h, compact: compact)
                .frame(width: max(w - 4, 10), height: h)
                .offset(x: CGFloat(slots[i].column) * w + 2, y: y(block.minutes.lowerBound) + 1)
        }
    }

    private var suggested: [Planner.Proposed] { planner.proposal.filter { Calendar.current.isDate($0.start, inSameDayAs: day) } }
    private func span(_ p: Planner.Proposed) -> Range<Int> { let m = DayMath.minutes(p.start, on: day); return m..<m + p.minutes }

    private var proposals: some View {
        ForEach(suggested) { p in
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous), h = max(CGFloat(p.minutes) * Theme.hour / 60 - 2, 18)
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).font(compact ? .caption2.weight(.semibold) : .subheadline.weight(.semibold)).lineLimit(1)
                    if h > 38 { Text(p.start.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { planner.proposal.removeAll { $0.id == p.id } } } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.secondary).frame(width: 22, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Leave out \(p.title)")
            }
            .padding(.leading, 8).padding(.vertical, h < 30 ? 1 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: h < 30 ? .leading : .topLeading)
            .background(p.tint.opacity(0.1), in: shape).background(.page, in: shape)
            .overlay(shape.strokeBorder(p.tint, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .frame(height: h).padding(.horizontal, 2)
            .offset(y: y(span(p).lowerBound) + 1)
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
    }

    @ViewBuilder private func gapButtons(_ blocks: [Planner.Block], width: CGFloat) -> some View {
        if day >= Calendar.current.startOfDay(for: Date()) {
            let from = Calendar.current.isDateInToday(day) ? DayLayout.roundUp(DayMath.minutes(Date(), on: day)) : hours.lowerBound * 60
            let window = max(from, hours.lowerBound * 60)..<max(from, hours.upperBound * 60)
            ForEach(DayLayout.gaps(busy: blocks.map(\.minutes) + suggested.map { span($0) }, within: window, atLeast: 30), id: \.lowerBound) { gap in
                Button { planner.panel = .quickAdd(date(at: gap.lowerBound)) } label: {
                    Label("\(DayMath.durationLabel(gap.count)) open", systemImage: "plus")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 9).frame(height: 21)
                        .background(.primary.opacity(0.05), in: Capsule())
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: y(gap.lowerBound) + 3)
                .accessibilityHint("Adds something at \(date(at: gap.lowerBound).formatted(date: .omitted, time: .shortened))")
            }
        }
    }

    private func ghost(_ minutes: Int) -> some View {
        let length: Int = switch planner.drag {
        case .task(let t): t.durationMinutes
        case .event(let e): Int(e.end.timeIntervalSince(e.start) / 60)
        case nil: 30
        }
        return RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.accent.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .overlay(alignment: .topLeading) {
                Text(date(at: minutes).formatted(date: .omitted, time: .shortened)).font(.caption.weight(.bold)).foregroundStyle(Theme.accent).padding(6)
            }
            .frame(height: max(CGFloat(length) * Theme.hour / 60, 24))
            .offset(y: y(minutes))
            .allowsHitTesting(false)
    }

    private var nowLine: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let m = DayMath.minutes(context.date, on: day)
            if (hours.lowerBound * 60..<hours.upperBound * 60).contains(m) {
                HStack(spacing: 0) {
                    Circle().fill(Theme.accent).frame(width: 9, height: 9)
                    Rectangle().fill(Theme.accent).frame(height: 1.5)
                }
                .frame(height: 9)
                .offset(x: -4, y: y(m) - 4.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct HourLabels: View {
    var hours: Range<Int>
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(hours), id: \.self) { h in
                Text(DayMath.date(minutes: h * 60, on: Date()).formatted(.dateTime.hour()))
                    .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    .offset(y: -6)
                    .frame(height: Theme.hour, alignment: .top)
                    .id(h)
            }
        }
        .frame(width: 38, alignment: .trailing)
        .accessibilityHidden(true)
    }
}

private struct SlotDrop: DropDelegate {
    var planner: Planner
    @Binding var target: Int?
    var snap: (CGFloat) -> Int
    var date: (Int) -> Date

    func validateDrop(info: DropInfo) -> Bool { planner.drag != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        let m = snap(info.location.y)
        if m != target { target = m; Haptics.tap() }
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { target = nil }
    func performDrop(info: DropInfo) -> Bool {
        guard let item = planner.drag else { return false }
        planner.drag = nil
        target = nil
        planner.move(item, to: date(snap(info.location.y)))
        return true
    }
}

private struct BlockView: View {
    var block: Planner.Block
    var height: CGFloat
    var compact: Bool
    @Environment(Planner.self) private var planner

    private var task: TodoItem? { if case .task(let t) = block.kind { t } else { nil } }
    private var event: EventItem? { if case .event(let e) = block.kind { e } else { nil } }
    private var canDrag: Bool { event?.isEditable ?? true }

    var body: some View {
        let done = task?.isDone ?? false
        HStack(alignment: .top, spacing: compact ? 5 : 8) {
            if let task { CheckButton(isDone: done, tint: block.tint, size: min(compact ? 14 : 22, height - 6)) { planner.toggle(task) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(block.title).font(compact ? .caption2.weight(.semibold) : .subheadline.weight(.semibold))
                    .strikethrough(done).lineLimit(height > 50 ? 2 : 1)
                if height > 34 {
                    Text(detail).font(compact ? .caption2 : .caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if height > 58, !note.isEmpty {
                    Text(note).font(compact ? .caption2 : .caption).foregroundStyle(.secondary).lineLimit(max(1, Int((height - 42) / 15)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, compact ? 6 : 10).padding(.trailing, 3).padding(.vertical, height < 30 ? 0 : 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: height < 30 ? .leading : .topLeading)
        .background(block.tint.opacity(task == nil ? 0.2 : 0.06))
        .background(.page)
        .overlay(alignment: .leading) { Rectangle().fill(block.tint).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay { if task != nil { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(block.tint.opacity(0.45)) } }
        .opacity(done || block.end < Date() ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .modifier(Draggable(item: canDrag ? (task.map { .task($0) } ?? event.map { .event($0) }) : nil, title: block.title))
        .contextMenu {
            if let task {
                Button("Edit", systemImage: "pencil") { open() }
                Button(task.notes.isEmpty ? "Add a note" : "Edit note", systemImage: "note.text") { planner.panel = .note(task) }
                if !task.isDone { Button("Start a focus session", systemImage: "timer") { planner.panel = .focus(task) } }
                Button("Remove from calendar", systemImage: "calendar.badge.minus") { planner.unschedule(task) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var note: String { task?.notes ?? event?.notes ?? "" }
    private var detail: String {
        let f = Date.FormatStyle(date: .omitted, time: .shortened)
        if compact { return block.start.formatted(f) }
        let time = "\(block.start.formatted(f)) – \(block.end.formatted(f))"
        guard let place = event?.location, !place.isEmpty else { return time }
        return time + "  ·  " + place
    }
    private func open() {
        if let task { planner.panel = .task(task) }
        if let event { planner.panel = .event(EventDraft(event)) }
    }
}

struct Draggable: ViewModifier {
    var item: DragItem?
    var title: String
    @Environment(Planner.self) private var planner
    func body(content: Content) -> some View {
        if let item {
            content.onDrag { planner.drag = item; return NSItemProvider(object: title as NSString) }
        } else { content }
    }
}

extension EventDraft {
    init(_ e: EventItem) {
        self.init(existing: e, title: e.title, start: e.start, end: e.end, isAllDay: e.isAllDay, calendarID: e.calendarID, location: e.location, notes: e.notes)
    }
}
