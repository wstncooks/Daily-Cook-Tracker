import SwiftData
import SwiftUI

/// The bar above the calendar: where you are, how much you see, and a suggested plan.
struct PlanBar: View {
    @Environment(Planner.self) private var planner
    #if os(macOS)
    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("showsTasks") private var showsTasks = true
    #else
    @State private var showsMonth = false
    #endif

    #if os(macOS)
    private enum Size { case full, menu, small }

    var body: some View {
        ViewThatFits(in: .horizontal) { bar(.full); bar(.menu); bar(.small) }
            .padding(.horizontal, 12).padding(.vertical, 6)
    }
    private func bar(_ size: Size) -> some View {
        HStack(spacing: 8) {
            icon("sidebar.left", showsSidebar ? "Hide calendars" : "Show calendars") { withAnimation(.snappy) { showsSidebar.toggle() } }
            icon("checklist", showsTasks ? "Hide tasks" : "Show tasks") { withAnimation(.snappy) { showsTasks.toggle() } }
            todayButton
            icon("chevron.left", "Earlier") { step(-1) }
            icon("chevron.right", "Later") { step(1) }
            Text(title).font(.title3.weight(.semibold)).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            Button { planner.panel = .quickAdd(nil) } label: { Image(systemName: "plus") }.buttonStyle(.solid).accessibilityLabel("Add").help("Add (⌘K)")
            if size == .small { icon("sparkles", "Plan my day") { planner.suggestPlan() } } else { planButton }
            if size == .full { modePicker.frame(width: 260) } else { modeMenu }
        }
    }
    private var modePicker: some View {
        Segments(options: PlanMode.allCases, selection: mode) { $0.rawValue }
    }
    private var planButton: some View {
        Button { planner.suggestPlan() } label: { Label("Plan my day", systemImage: "sparkles").font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize() }
            .buttonStyle(.plain).padding(.horizontal, 12).frame(height: 28)
            .foregroundStyle(Theme.accent).background(Theme.accent.opacity(0.13), in: Capsule())
            .help("Suggest times for your open tasks").accessibilityIdentifier("plan-day")
    }
    #else
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { withAnimation(.snappy) { showsMonth.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(title).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        if planner.mode != .month {
                            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary).rotationEffect(.degrees(showsMonth ? 180 : 0))
                        }
                    }
                    .frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(planner.mode == .month).accessibilityHint("Shows a month to jump to another day")
                Spacer(minLength: 4)
                icon("chevron.left", "Earlier") { step(-1) }
                icon("chevron.right", "Later") { step(1) }
                if !planner.visibleDays.contains(Calendar.current.startOfDay(for: Date())) { todayButton }
                icon("sparkles", "Plan my day") { planner.suggestPlan() }.accessibilityIdentifier("plan-day")
                modeMenu
            }
            .padding(.leading, 16).padding(.trailing, 6)
            if showsMonth, planner.mode != .month {
                MiniMonth { withAnimation(.snappy) { showsMonth = false } }
                    .padding(.horizontal, 20).padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if planner.mode == .day { WeekStrip() }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 1) }
        .clipped()
    }
    #endif

    private var mode: Binding<PlanMode> {
        Binding(get: { planner.mode }, set: { m in withAnimation(.snappy) { planner.mode = m } })
    }
    private var modeMenu: some View {
        Menu {
            Picker("View", selection: mode) { ForEach(PlanMode.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) } }.pickerStyle(.inline)
            #if os(iOS)
            Divider()
            LookButton()
            Button("Settings", systemImage: "gearshape") { planner.panel = .settings }
            #endif
        } label: {
            #if os(iOS)
            Image(systemName: planner.mode.symbol).font(.body.weight(.medium)).foregroundStyle(.secondary).frame(width: 40, height: 44).contentShape(Rectangle())
            #else
            Text(planner.mode.rawValue)
            #endif
        }
        #if os(macOS)
        .frame(width: 90)
        #endif
        .accessibilityLabel("View and settings").accessibilityIdentifier("view-menu")
    }
    private var todayButton: some View {
        Button { withAnimation(.snappy) { planner.day = Calendar.current.startOfDay(for: Date()) } } label: {
            Text("Today").font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.16))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Go to today")
    }
    private var title: String {
        let days = planner.visibleDays, a = days.first ?? planner.day, b = days.last ?? planner.day
        #if os(macOS)
        if planner.mode == .day { return a.formatted(.dateTime.weekday(.abbreviated).month().day()) }
        #endif
        guard planner.mode != .month, !Calendar.current.isDate(a, equalTo: b, toGranularity: .month) else {
            #if os(iOS)
            return planner.day.formatted(.dateTime.month(.abbreviated).year())
            #else
            return planner.day.formatted(.dateTime.month(.wide).year())
            #endif
        }
        return "\(a.formatted(.dateTime.month(.abbreviated))) – \(b.formatted(.dateTime.month(.abbreviated).year()))"
    }
    private func step(_ n: Int) { withAnimation(.snappy) { planner.step(n) } }
    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        #if os(iOS)
        let size = CGSize(width: 38, height: 40)
        #else
        let size = CGSize(width: 28, height: 28)
        #endif
        return Button(action: action) { Image(systemName: name).font(.body.weight(.medium)).frame(width: size.width, height: size.height).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }
}

#if os(iOS)
/// The week around the chosen day. Swipe it to change weeks.
struct WeekStrip: View {
    @Query private var tasks: [TodoItem]
    @Environment(Planner.self) private var planner
    var body: some View {
        HStack(spacing: 0) {
            ForEach(DayMath.week(containing: planner.day), id: \.self) { d in
                let selected = Calendar.current.isDate(d, inSameDayAs: planner.day), today = Calendar.current.isDateInToday(d)
                Button { Haptics.tap(); withAnimation(.snappy) { planner.day = d } } label: {
                    VStack(spacing: 2) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text(d.formatted(.dateTime.day())).font(.callout.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(selected ? Theme.onAccent : today ? Theme.accent : .primary)
                            .frame(width: 30, height: 30)
                            .background { if selected { Circle().fill(Theme.accent) } }
                        Dots(day: d, tasks: tasks)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.formatted(date: .complete, time: .omitted)).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 6)
        .pageSwipe { n in planner.day = DayMath.adding(7 * n, to: planner.day) }
    }
}
#endif

extension View {
    /// Sideways swipes on a header move forward or back.
    func pageSwipe(_ move: @escaping (Int) -> Void) -> some View {
        #if os(iOS)
        simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { g in
            guard abs(g.translation.width) > 50, abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
            withAnimation(.snappy) { move(g.translation.width < 0 ? 1 : -1) }
        })
        #else
        self
        #endif
    }
}

/// Shown while suggested times are on the calendar. Nothing is saved until they are accepted.
struct ProposalBar: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        let n = planner.proposal.count, minutes = planner.proposal.reduce(0) { $0 + $1.minutes }
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Suggested plan").font(.subheadline.weight(.semibold))
                Text("\(n) \(n == 1 ? "task" : "tasks"), \(DayMath.durationLabel(minutes))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Discard") { withAnimation(.snappy) { planner.proposal = [] } }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 8).frame(minHeight: 34).fixedSize()
            Button("Add to calendar") { planner.acceptPlan() }.fixedSize().buttonStyle(.solid).accessibilityIdentifier("accept-plan")
        }
        .lineLimit(1)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
    }
}
