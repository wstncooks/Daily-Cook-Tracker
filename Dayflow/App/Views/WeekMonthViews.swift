import SwiftData
import SwiftUI

struct WeekView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    @Query private var preferences: [AppPreferences]

    var body: some View {
        let days = DayMath.week(containing: planner.day)
        #if os(macOS)
        columns(days)
        #else
        agenda(days)
        #endif
    }

    private func agenda(_ days: [Date]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(days, id: \.self) { d in
                    VStack(alignment: .leading, spacing: 8) {
                        DayHeading(day: d, progress: Planner.progress(tasks, on: d)) { open(d) }
                        AgendaList(day: d, tasks: tasks)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 96)
        }
    }

    private func columns(_ days: [Date]) -> some View {
        let p = preferences.max { $0.updatedAt < $1.updatedAt }
        let hours = planner.visibleHours(days, tasks: tasks, start: p?.dayStartHour ?? 8, end: p?.dayEndHour ?? 21)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Color.clear.frame(width: 44, height: 1)
                ForEach(days, id: \.self) { d in
                    VStack(spacing: 4) {
                        Button { open(d) } label: { DayNumber(day: d) }.buttonStyle(.plain)
                        Dots(day: d, tasks: tasks)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 10)
            ScrollView {
                HStack(alignment: .top, spacing: 6) {
                    HourLabels(hours: hours)
                    ForEach(days, id: \.self) { d in
                        TimelineCanvas(day: d, hours: hours, tasks: tasks, compact: true).frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 10).padding(.bottom, 60)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
    }

    private func open(_ d: Date) { withAnimation(.snappy) { planner.day = d; planner.mode = .today } }
}

struct MonthView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]

    var body: some View {
        let grid = DayMath.monthGrid(containing: planner.day)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    // Keyed by column: sharing the dates' identity would hide the first week.
                    ForEach(0..<7, id: \.self) { i in
                        Text(grid[i].formatted(.dateTime.weekday(.narrow))).font(.caption.weight(.medium)).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    ForEach(grid, id: \.self) { cell($0) }
                }
                .padding(14).glassCard()
                VStack(alignment: .leading, spacing: 8) {
                    DayHeading(day: planner.day, progress: Planner.progress(tasks, on: planner.day)) {
                        withAnimation(.snappy) { planner.mode = .today }
                    }
                    AgendaList(day: planner.day, tasks: tasks)
                }
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 96)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
    }

    private func cell(_ d: Date) -> some View {
        let cal = Calendar.current, selected = cal.isDate(d, inSameDayAs: planner.day), today = cal.isDateInToday(d)
        return Button { Haptics.tap(); withAnimation(.snappy) { planner.day = d } } label: {
            VStack(spacing: 4) {
                Text("\(cal.component(.day, from: d))").font(.body.weight(today ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(selected ? .white : today ? Theme.accent : .primary)
                    .frame(width: 34, height: 34)
                    .background { if selected { Circle().fill(Color(hex: "D9482A")) } }
                Dots(day: d, tasks: tasks)
            }
            .frame(maxWidth: .infinity)
            .opacity(cal.isDate(d, equalTo: planner.day, toGranularity: .month) ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(date: .complete, time: .omitted))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Dots: View {
    var day: Date
    var tasks: [TodoItem]
    @Environment(Planner.self) private var planner
    var body: some View {
        let events = planner.calendar.events(on: day).filter { $0.taskID == nil }.map { Color(hex: $0.tint) }
        let todo = tasks.filter { !$0.isDone && $0.belongs(to: day) }.map { $0.category?.tint ?? Theme.accent }
        HStack(spacing: 3) {
            ForEach(Array((events + todo).prefix(4).enumerated()), id: \.offset) { Circle().fill($0.element).frame(width: 5, height: 5) }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

private struct DayNumber: View {
    var day: Date
    var body: some View {
        let today = Calendar.current.isDateInToday(day)
        VStack(spacing: 2) {
            Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(day.formatted(.dateTime.day())).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(today ? Theme.accent : .primary)
        }
        .contentShape(Rectangle())
    }
}

private struct DayHeading: View {
    var day: Date
    var progress: (done: Int, total: Int)
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack {
                Text(day.formatted(.dateTime.weekday(.wide).month().day())).font(.headline)
                    .foregroundStyle(Calendar.current.isDateInToday(day) ? Theme.accent : .primary)
                Spacer()
                if progress.total > 0 { ProgressRing(done: progress.done, total: progress.total, size: 34) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A day as a plain list, in time order.
private struct AgendaList: View {
    var day: Date
    var tasks: [TodoItem]
    @Environment(Planner.self) private var planner
    var body: some View {
        let blocks = planner.blocks(on: day, tasks: tasks)
        let loose = Planner.sorted(tasks.filter { $0.scheduledStart == nil && $0.belongs(to: day) })
        let allDay = planner.calendar.events(on: day).contains(where: \.isAllDay)
        VStack(alignment: .leading, spacing: 6) {
            AllDayRow(day: day)
            ForEach(blocks) { row($0) }
            ForEach(loose) { TaskRow(task: $0) }
            if blocks.isEmpty, loose.isEmpty, !allDay {
                Button("Nothing planned. Add something") { planner.panel = .quickAdd(DayMath.date(minutes: 9 * 60, on: day)) }
                    .buttonStyle(.plain).font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 4)
            }
        }
    }
    private func row(_ b: Planner.Block) -> some View {
        HStack(spacing: 12) {
            Text(b.start.formatted(date: .omitted, time: .shortened)).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            if case .task(let t) = b.kind { CheckButton(isDone: t.isDone, tint: b.tint, size: 20) { planner.toggle(t) } }
            else { Circle().fill(b.tint).frame(width: 8, height: 8).frame(width: 20) }
            Text(b.title).font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 36)
        .contentShape(Rectangle())
        .onTapGesture {
            switch b.kind {
            case .task(let t): planner.panel = .task(t)
            case .event(let e): planner.panel = .event(EventDraft(e))
            }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
