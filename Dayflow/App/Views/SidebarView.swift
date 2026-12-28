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
                .foregroundStyle(today ? .white : .primary)
                .frame(width: 26, height: 26)
                .background { if today { Circle().fill(Theme.solidAccent) } }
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
            VStack(alignment: .leading, spacing: 24) {
                MiniMonth()
                progress
                CalendarAccessCard()
                ForEach(accounts, id: \.self) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.isEmpty ? "Calendars" : account).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
                        ForEach(planner.calendar.calendars.filter { $0.account == account }) { row($0) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(.sidebar)
    }

    private var accounts: [String] {
        var out: [String] = []
        for c in planner.calendar.calendars where !out.contains(c.account) { out.append(c.account) }
        return out
    }

    private var progress: some View {
        let p = Planner.progress(tasks, on: Date()), s = planner.score
        return VStack(alignment: .leading, spacing: 16) {
            Button { planner.panel = .progress } label: {
                HStack(spacing: 12) {
                    LevelRing(size: 44)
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
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(hex: c.tint).opacity(hidden ? 0 : 1))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(hex: c.tint), lineWidth: 1.5))
                    .overlay { if !hidden { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) } }
                    .frame(width: 16, height: 16)
                Text(c.name).font(.subheadline).lineLimit(1).foregroundStyle(hidden ? .secondary : .primary)
                Spacer(minLength: 0)
            }
            .frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.name).accessibilityValue(hidden ? "Hidden" : "Shown")
    }
}
#endif
