import SwiftData
import SwiftUI

struct WeekView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]

    var body: some View {
        let days = DayMath.week(containing: planner.day)
        #if os(macOS)
        DayColumns(days: days)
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

    private func open(_ d: Date) { withAnimation(.snappy) { planner.day = d; planner.mode = .day } }
}

/// Several days side by side around the clock, opened at the working day.
struct DayColumns: View {
    var days: [Date]
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    @Query private var preferences: [AppPreferences]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: 52, height: 1)
                ForEach(days, id: \.self) { d in
                    VStack(spacing: 6) {
                        Button { withAnimation(.snappy) { planner.day = d; planner.mode = .day } } label: { DayNumber(day: d) }.buttonStyle(.plain)
                        ForEach(planner.calendar.events(on: d).filter(\.isAllDay).prefix(3)) { e in
                            Button { planner.panel = .event(EventDraft(e)) } label: { EventLine(title: e.title, tint: Color(hex: e.tint)) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .pageSwipe { planner.step($0) }
            Rectangle().fill(.hairline).frame(height: 1)
            if planner.calendar.access != .granted { CalendarAccessCard().padding(16) }
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        HourLabels(hours: 0..<24).padding(.trailing, 8)
                        ForEach(days, id: \.self) { d in
                            TimelineCanvas(day: d, hours: 0..<24, tasks: tasks, compact: true)
                                .background { if Calendar.current.isDateInToday(d) { Rectangle().fill(Theme.accent.opacity(0.035)) } }
                                .overlay(alignment: .leading) { Rectangle().fill(.hairline).frame(width: 1) }
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.top, 10).padding(.bottom, 90)
                }
                .scrollIndicators(.hidden)
                .onAppear { scroll(proxy) }
                .onChange(of: planner.proposal.first?.id) { _, id in if id != nil { scroll(proxy) } }
            }
        }
        .padding(.trailing, 6)
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        let start = preferences.max { $0.updatedAt < $1.updatedAt }?.dayStartHour ?? 8
        let now = Calendar.current.component(.hour, from: Date())
        let hour: Int
        if let first = planner.proposal.map(\.start).min() { hour = Calendar.current.component(.hour, from: first) - 1 }
        else if days.contains(where: Calendar.current.isDateInToday) { hour = max(start, now) - 1 }
        else { hour = start - 1 }
        DispatchQueue.main.async { proxy.scrollTo(min(max(hour, 0), 23), anchor: .top) }
    }
}

/// One event on one line, for all-day rows and month cells.
private struct EventLine: View {
    var title: String
    var tint: Color
    var done = false
    var body: some View {
        Text(title).font(.caption2.weight(.semibold)).lineLimit(1).strikethrough(done)
            .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
            .background(tint.opacity(0.3), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .opacity(done ? 0.55 : 1).contentShape(Rectangle())
    }
}

#if os(macOS)
/// A full-window month with the events written in each day.
struct MonthView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]

    var body: some View {
        let grid = DayMath.monthGrid(containing: planner.day), rows = grid.count / 7
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(grid[i].formatted(.dateTime.weekday(.abbreviated))).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            GeometryReader { geo in
                let h = geo.size.height / CGFloat(rows)
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { c in cell(grid[r * 7 + c], lines: max(0, Int((h - 36) / 21))).frame(maxWidth: .infinity).frame(height: h, alignment: .top) }
                        }
                    }
                }
            }
        }
    }

    private struct Line: Identifiable { var id: String; var title: String; var tint: Color; var done: Bool; var panel: Panel }

    private func cell(_ d: Date, lines: Int) -> some View {
        let cal = Calendar.current, today = cal.isDateInToday(d)
        let allDay = planner.calendar.events(on: d).filter(\.isAllDay).map { Line(id: $0.id, title: $0.title, tint: Color(hex: $0.tint), done: false, panel: .event(EventDraft($0))) }
        let timed = planner.blocks(on: d, tasks: tasks).map { (b: Planner.Block) -> Line in
            switch b.kind {
            case .event(let e): return Line(id: b.id, title: b.title, tint: b.tint, done: false, panel: .event(EventDraft(e)))
            case .task(let t): return Line(id: b.id, title: b.title, tint: b.tint, done: t.isDone, panel: .task(t))
            }
        }
        let all = allDay + timed, shown = all.count > lines ? max(lines - 1, 0) : all.count
        return VStack(alignment: .leading, spacing: 3) {
            Button { withAnimation(.snappy) { planner.day = d; planner.mode = .day } } label: {
                Text("\(cal.component(.day, from: d))").font(.subheadline.weight(today ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(today ? .white : .primary).frame(width: 26, height: 26)
                    .background { if today { Circle().fill(Theme.solidAccent) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(d.formatted(date: .complete, time: .omitted))
            ForEach(all.prefix(shown)) { l in
                Button { planner.panel = l.panel } label: { EventLine(title: l.title, tint: l.tint, done: l.done) }.buttonStyle(.plain)
            }
            if all.count > shown { Text("\(all.count - shown) more").font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.leading, 6) }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(cal.isDate(d, equalTo: planner.day, toGranularity: .month) ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture { planner.panel = .quickAdd(DayMath.date(minutes: 9 * 60, on: d)) }
        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
        .overlay(alignment: .leading) { Rectangle().fill(.hairline).frame(width: 1) }
    }
}
#else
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
                        withAnimation(.snappy) { planner.mode = .day }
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
                    .background { if selected { Circle().fill(Theme.solidAccent) } }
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

#endif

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
            Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold)).foregroundStyle(today ? Theme.accent : .secondary)
            Text(day.formatted(.dateTime.day())).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(today ? .white : .primary)
                .frame(width: 32, height: 32).background { if today { Circle().fill(Theme.solidAccent) } }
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
