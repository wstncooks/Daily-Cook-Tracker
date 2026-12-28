import SwiftData
import SwiftUI

/// A small month for jumping between days. The arrows look around without moving the plan.
struct MiniMonth: View {
    var onPick: () -> Void = {}
    @Environment(Planner.self) private var planner
    @State private var month: Date?

    var body: some View {
        let shown = month ?? planner.day, grid = DayMath.monthGrid(containing: shown)
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                Text(shown.formatted(.dateTime.month(.wide).year())).font(.subheadline.weight(.semibold))
                Spacer()
                arrow("chevron.left", "Previous month", -1, from: shown)
                arrow("chevron.right", "Next month", 1, from: shown)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(0..<7, id: \.self) { i in
                    Text(grid[i].formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.medium)).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                ForEach(grid, id: \.self) { cell($0, in: shown) }
            }
        }
        .onChange(of: planner.day) { month = nil }
    }

    private func cell(_ d: Date, in shown: Date) -> some View {
        let cal = Calendar.current, today = cal.isDateInToday(d), selected = planner.visibleDays.contains(d)
        return Button {
            Haptics.tap()
            withAnimation(.snappy) { planner.day = d }
            onPick()
        } label: {
            Text("\(cal.component(.day, from: d))").font(.caption.weight(today ? .bold : .medium)).monospacedDigit()
                .foregroundStyle(today ? Theme.onAccent : .primary)
                .frame(width: 24, height: 24)
                .background { if today { Circle().fill(Theme.accent) } }
                .frame(maxWidth: .infinity)
                .background { if selected { Rectangle().fill(.primary.opacity(0.07)) } }
                .opacity(cal.isDate(d, equalTo: shown, toGranularity: .month) ? 1 : 0.35)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(date: .complete, time: .omitted))
    }
    private func arrow(_ symbol: String, _ label: String, _ step: Int, from shown: Date) -> some View {
        Button { withAnimation(.snappy) { month = Calendar.current.date(byAdding: .month, value: step, to: shown) } } label: {
            Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

#if os(macOS)
/// Mac: the month, today's progress and every calendar, one click away from showing or hiding.
struct SidebarView: View {
    @Environment(Planner.self) private var planner
    @Query private var tasks: [TodoItem]
    @Query private var preferences: [AppPreferences]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 2) {
                    link(.calendar, "Calendar", "calendar")
                    link(.money, "Money", "creditcard")
                    link(.progress, "Progress", "trophy")
                }
                MiniMonth { planner.section = .calendar }
                progress
                // The other views show this above the calendar.
                if planner.mode == .month { CalendarAccessCard() }
                ForEach(accounts, id: \.self) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.isEmpty ? "Calendars" : account).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
                        ForEach(planner.calendar.calendars.filter { $0.account == account }) { row($0) }
                    }
                }
            }
            .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 12)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 4) {
                LookButton()
                Spacer()
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.vertical, 9).background(.sidebar)
        }
        .background(.sidebar)
    }

    private func link(_ s: AppSection, _ title: String, _ symbol: String) -> some View {
        let on = planner.section == s || (s == .calendar && planner.section == .tasks)
        return Button { planner.section = s } label: {
            HStack(spacing: 8) { Image(systemName: symbol).frame(width: 18); Text(title); Spacer(minLength: 0) }
                .font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(on ? .primary : .secondary)
                .padding(.horizontal, 8).frame(height: 28)
                .background(.primary.opacity(on ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var accounts: [String] {
        var out: [String] = []
        for c in planner.calendar.calendars where !out.contains(c.account) { out.append(c.account) }
        return out
    }

    private var progress: some View {
        let p = Planner.progress(tasks, on: Date()), s = planner.score
        return VStack(alignment: .leading, spacing: 12) {
            Button { planner.section = .progress } label: {
                HStack(spacing: 12) {
                    LevelRing(size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.total > 0 && p.done == p.total ? "Day complete" : s.title).font(.subheadline.weight(.semibold))
                        HStack(spacing: 8) {
                            Text("\(p.done)/\(p.total) today")
                            if s.streak > 0 { Label("\(s.streak)", systemImage: "flame.fill").foregroundStyle(Theme.accent).accessibilityLabel("\(s.streak)-day streak") }
                        }
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Level, week and badges")
            QuestList()
        }
    }

    private func row(_ c: CalendarInfo) -> some View {
        let hidden = preferences.max { $0.updatedAt < $1.updatedAt }?.hiddenSet.contains(c.key) ?? false
        return Button {
            planner.updatePreferences { if hidden { $0.hiddenSet.remove(c.key) } else { $0.hiddenSet.insert(c.key) } }
        } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.shade(c.tint).opacity(hidden ? 0 : 1))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.shade(c.tint), lineWidth: 1.5))
                    .overlay { if !hidden { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.onAccent) } }
                    .frame(width: 16, height: 16)
                Text(c.name).font(.subheadline).lineLimit(1).foregroundStyle(hidden ? .secondary : .primary)
                Spacer(minLength: 0)
            }
            .frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.name).accessibilityValue(hidden ? "Hidden" : "Shown")
    }
}
#endif
