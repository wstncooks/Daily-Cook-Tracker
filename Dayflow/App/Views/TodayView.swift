import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    @Query private var preferences: [AppPreferences]

    var body: some View {
        let day = planner.day, isToday = Calendar.current.isDateInToday(day)
        let mine = tasks.filter { $0.belongs(to: day) }
        let done = mine.filter(\.isDone).count
        #if os(iOS)
        let loose = Planner.sorted(mine.filter { $0.scheduledStart == nil || !Calendar.current.isDate($0.scheduledStart!, inSameDayAs: day) })
        #endif
        VStack(spacing: 0) {
            header(done: done, total: mine.count, isToday: isToday)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        CalendarAccessCard()
                        if isToday, done > 0, done == mine.count {
                            DayCompleteBanner(done: done, streak: planner.score.streak, points: planner.score.pointsToday, focusMinutes: mine.filter { $0.scheduledStart != nil }.reduce(0) { $0 + $1.durationMinutes })
                                .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }
                        AllDayRow(day: day)
                        #if os(iOS)
                        // On the Mac these are already beside the calendar.
                        if !loose.isEmpty {
                            VStack(spacing: 0) { ForEach(loose) { TaskRow(task: $0) } }
                        }
                        #endif
                        HStack(alignment: .top, spacing: 10) {
                            HourLabels(hours: hours)
                            TimelineCanvas(day: day, hours: hours, tasks: tasks)
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 96)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { planner.calendar.refresh() }
                .onAppear { scroll(proxy) }
                .onChange(of: planner.day) { scroll(proxy) }
            }
        }
    }

    private var hours: Range<Int> {
        let p = preferences.max { $0.updatedAt < $1.updatedAt }
        return planner.visibleHours([planner.day], tasks: tasks, start: p?.dayStartHour ?? 8, end: p?.dayEndHour ?? 21)
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard Calendar.current.isDateInToday(planner.day) else { return }
        let h = Calendar.current.component(.hour, from: Date())
        // Early in the day the top is already right, and shows what is due.
        if h >= hours.lowerBound + 4, hours.contains(h) { DispatchQueue.main.async { proxy.scrollTo(h - 1, anchor: .top) } }
    }

    private func header(done: Int, total: Int, isToday: Bool) -> some View {
        let streak = planner.score.streak
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isToday ? "Today" : planner.day.formatted(.dateTime.weekday(.wide))).font(.largeTitle.weight(.bold))
                HStack(spacing: 10) {
                    Text(planner.day.formatted(isToday ? .dateTime.weekday(.wide).month().day() : .dateTime.month().day().year())).foregroundStyle(.secondary)
                    Text("Level \(planner.score.level)").foregroundStyle(.secondary)
                    if streak > 0 {
                        Label("\(streak)", systemImage: "flame.fill").foregroundStyle(Theme.accent).monospacedDigit()
                            .contentTransition(.numericText()).accessibilityLabel("\(streak)-day streak")
                    }
                }
                .font(.subheadline.weight(.medium))
            }
            Spacer()
            ProgressRing(done: done, total: total)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 760)
    }
}

extension Planner {
    /// The working day, stretched to fit anything earlier or later.
    func visibleHours(_ days: [Date], tasks: [TodoItem], start: Int, end: Int) -> Range<Int> {
        let all = days.flatMap { blocks(on: $0, tasks: tasks).map(\.minutes) }
        var low = min(start, (all.map(\.lowerBound).min() ?? 1440) / 60)
        var high = max(end, ((all.map(\.upperBound).max() ?? 0) + 59) / 60)
        if days.contains(where: Calendar.current.isDateInToday) {
            let now = Calendar.current.component(.hour, from: Date())
            low = min(low, now); high = max(high, now + 1)
        }
        return low..<min(max(high, low + 1), 24)
    }
}

struct AllDayRow: View {
    var day: Date
    @Environment(Planner.self) private var planner
    var body: some View {
        let events = planner.calendar.events(on: day).filter(\.isAllDay)
        if !events.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack { ForEach(events) { e in
                    Button { planner.panel = .event(EventDraft(e)) } label: { Chip(text: e.title, symbol: "sun.max.fill", tint: Color(hex: e.tint)) }.buttonStyle(.plain)
                } }
            }
        }
    }
}

struct CalendarAccessCard: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        if planner.calendar.access != .granted {
            let denied = planner.calendar.access == .denied
            VStack(alignment: .leading, spacing: 12) {
                Text("See your calendar here").font(.headline)
                Text(denied ? "Calendar access is off. Turn on Full Access for Dayflow in Settings."
                     : "Dayflow uses the calendars on this device, including Google Calendar if your account is added in Settings.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(denied ? "Open Settings" : "Connect calendar") {
                    if denied { openSystemSettings() } else {
                        Task { await planner.calendar.requestAccess(); _ = await planner.reminders.requestAccess(); planner.publish() }
                    }
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20).glassCard()
        }
    }
}

@MainActor func openSystemSettings() {
    #if os(iOS)
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    #else
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    #endif
}
