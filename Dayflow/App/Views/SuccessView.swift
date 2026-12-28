import SwiftUI

/// Level, today's quests, the week and badges.
struct SuccessView: View {
    @Environment(Planner.self) private var planner

    var body: some View {
        let s = planner.score
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                #if os(iOS)
                Text("Progress").font(.title2.weight(.bold))
                #endif
                level(s)
                VStack(alignment: .leading, spacing: 10) {
                    heading("Today’s quests", "\(s.pointsToday) points today")
                    QuestList()
                }
                week(s)
                Button { planner.panel = .focus(nil) } label: {
                    Label("Start a focus session", systemImage: "timer").font(.headline).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 44).background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 14) {
                    heading("Badges", "\(s.badges.filter(\.isEarned).count) of \(s.badges.count)")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 14) {
                        ForEach(s.badges) { BadgeView(badge: $0) }
                    }
                }
                Text("Tasks earn 10 points, plus up to 10 for priority and 5 if they were on your calendar. Focus earns 1 a minute, and each quest adds \(Scoring.questBonus).")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 40)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
    }

    private func level(_ s: Scoreboard) -> some View {
        HStack(spacing: 20) {
            LevelRing(size: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.title).font(.title2.weight(.bold))
                Text("\(s.nextLevelAt - s.points) points to level \(s.level + 1)").font(.subheadline).foregroundStyle(.secondary)
                Text("\(s.points) in total").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func week(_ s: Scoreboard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Last 7 days", s.streak > 0 ? "\(s.streak)-day streak" : "Start a streak today")
            HStack(spacing: 0) {
                ForEach(s.week, id: \.day) { d in
                    VStack(spacing: 6) {
                        Text(d.day.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        ZStack {
                            Circle().fill(d.isActive ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary.opacity(0.06)))
                            Text("\(d.tasks)").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(d.isActive ? Theme.onAccent : .secondary)
                        }
                        .frame(width: 36, height: 36)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(d.day.formatted(.dateTime.weekday(.wide))), \(d.tasks) tasks finished")
                }
            }
            HStack(alignment: .top) {
                stat("\(s.tasksThisWeek)", s.tasksLastWeek > 0 ? "tasks, \(s.tasksLastWeek) the week before" : "tasks this week")
                stat(DayMath.durationLabel(s.focusThisWeek), "of focus")
                stat("\(s.bestStreak)", s.bestStreak == 1 ? "day, best streak" : "days, best streak")
            }
        }
    }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func heading(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            Text(detail).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

struct LevelRing: View {
    var size: CGFloat
    @Environment(Planner.self) private var planner
    var body: some View {
        let s = planner.score
        ZStack {
            Circle().stroke(.primary.opacity(0.09), lineWidth: size * 0.1)
            Circle().trim(from: 0, to: s.levelFraction).stroke(Theme.accent, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(s.level)").font(.system(size: size * 0.4, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: s.points)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(s.level), \(s.title)")
    }
}

struct QuestList: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        let s = planner.score
        VStack(spacing: 9) {
            ForEach(Quest.allCases) { q in
                let done = s.isDone(q), value = min(s.questsToday[q] ?? 0, q.target)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: done ? "checkmark.circle.fill" : q.symbol).foregroundStyle(done ? Theme.accent : .secondary).frame(width: 20)
                        Text(q.title).lineLimit(1).foregroundStyle(done ? .secondary : .primary)
                        Spacer(minLength: 4)
                        Text(done ? "+\(Scoring.questBonus)" : "\(value)/\(q.target)").monospacedDigit().foregroundStyle(done ? Theme.accent : .secondary)
                    }
                    .font(.subheadline.weight(.medium))
                    Capsule().fill(.primary.opacity(0.08)).frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * CGFloat(value) / CGFloat(q.target)) }
                        }
                        .animation(.spring, value: value)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(q.title), \(done ? "done" : "\(value) of \(q.target)")")
            }
        }
    }
}

private struct BadgeView: View {
    var badge: Badge
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: badge.symbol).font(.title2).foregroundStyle(badge.isEarned ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.tertiary))
                .frame(width: 48, height: 48)
                .background(badge.isEarned ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary.opacity(0.06)), in: Circle())
            Text(badge.title).font(.caption.weight(.semibold)).foregroundStyle(badge.isEarned ? .primary : .secondary)
            Text(badge.isEarned || badge.target == 1 ? badge.detail : "\(badge.detail) (\(badge.value) of \(badge.target))")
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityValue(badge.isEarned ? "Earned" : "Not earned yet")
    }
}

/// "+25 points" after a win, and a card for a new level or badge.
struct RewardOverlay: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        ZStack {
            if let c = planner.celebration {
                VStack(spacing: 10) {
                    Image(systemName: c.symbol).font(.system(size: 40)).foregroundStyle(Theme.onAccent).frame(width: 84, height: 84).background(Theme.accent, in: Circle())
                    Text(c.title).font(.title2.weight(.bold))
                    Text(c.detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(28).frame(maxWidth: 280).glassCard(26).shadow(color: .black.opacity(0.3), radius: 30, y: 12)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
                .onTapGesture { withAnimation { planner.celebration = nil } }
                .accessibilityElement(children: .combine)
                .task(id: c.id) {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { withAnimation { planner.celebration = nil } }
                }
            } else if let g = planner.gain {
                VStack(spacing: 2) {
                    Text("+\(g.points) points").font(.headline).foregroundStyle(Theme.onAccent)
                    if let quest = g.quest { Text("Quest done: \(quest)").font(.caption.weight(.medium)).foregroundStyle(Theme.onAccent.opacity(0.85)) }
                }
                .padding(.horizontal, 18).padding(.vertical, 10).background(Theme.accent, in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 12, y: 5)
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
                .task(id: g.id) {
                    try? await Task.sleep(for: .seconds(1.8))
                    if !Task.isCancelled { withAnimation { planner.gain = nil } }
                }
            }
        }
    }
}
