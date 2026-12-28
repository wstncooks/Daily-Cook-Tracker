import SwiftUI
import WidgetKit

@main
struct DayflowWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        #if os(iOS)
        LockWidget()
        #endif
    }
}

struct Entry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
    var upcoming: [WidgetSnapshot.Item] { snapshot.upcoming(after: date) }
    var progress: WidgetSnapshot.Progress { snapshot.progress(on: date) }
}

struct Provider: TimelineProvider {
    private var sample: WidgetSnapshot {
        let now = Date()
        func item(_ id: String, _ title: String, _ hours: Double, _ tint: String) -> WidgetSnapshot.Item {
            .init(id: id, title: title, start: now.addingTimeInterval(hours * 3600), end: now.addingTimeInterval(hours * 3600 + 1800), tint: tint, isTask: false)
        }
        return WidgetSnapshot(items: [item("a", "Design review", 0.5, "5B8DEF"), item("b", "Lunch with Sam", 2, "B58BF0"), item("c", "Ship orders", 3, "FF7A59")],
                              progress: [DayMath.key(now): .init(done: 3, total: 5)], streak: 4)
    }
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snapshot: sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snapshot: context.isPreview ? sample : WidgetSnapshot.load() ?? WidgetSnapshot()))
    }
    /// One entry each time "next up" changes, so the widget stays right without the app running.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date(), snap = WidgetSnapshot.load() ?? WidgetSnapshot()
        let midnight = DayMath.adding(1, to: Calendar.current.startOfDay(for: now))
        let limit = DayMath.adding(1, to: midnight)
        let changes = snap.items.flatMap { [$0.start, $0.end] }.filter { $0 > now && $0 < limit }
        let dates = [now] + Set(changes + [midnight]).sorted().prefix(40)
        completion(Timeline(entries: dates.map { Entry(date: $0, snapshot: snap) }, policy: .after(limit)))
    }
}

private let accent = Color(hex: "FF7A59")

private struct Ring: View {
    var progress: WidgetSnapshot.Progress
    var size: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: size * 0.13)
            Circle().trim(from: 0, to: progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total))
                .stroke(accent, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round)).rotationEffect(.degrees(-90))
                .widgetAccentable()
            Text("\(progress.done)/\(progress.total)").font(.system(size: size * 0.25, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .padding(size * 0.065).frame(width: size, height: size)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(progress.done) of \(progress.total) tasks done")
    }
}

private func time(_ item: WidgetSnapshot.Item, _ now: Date) -> String {
    item.start <= now ? "Now, until \(item.end.formatted(date: .omitted, time: .shortened))" : item.start.formatted(date: .omitted, time: .shortened)
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: Provider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(hex: "14161B") }
                .environment(\.colorScheme, .dark)
        }
        .configurationDisplayName("Today")
        .description("What's next, and how much of today is done.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct TodayWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) { Ring(progress: entry.progress, size: 54); Spacer(); streak }
                Spacer(minLength: 6)
                if let next = entry.upcoming.first { row(next, lines: 2) } else { clear }
            }
            .widgetURL(URL(string: "dayflow://today"))
        } else {
            HStack(spacing: 18) {
                VStack(spacing: 8) { Ring(progress: entry.progress, size: 78); streak }
                VStack(alignment: .leading, spacing: 9) {
                    if entry.upcoming.isEmpty { clear } else { ForEach(entry.upcoming.prefix(3)) { row($0, lines: 1) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .widgetURL(URL(string: "dayflow://today"))
        }
    }
    @ViewBuilder private var streak: some View {
        if entry.snapshot.streak > 0 {
            Label("\(entry.snapshot.streak)", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(accent).accessibilityLabel("\(entry.snapshot.streak)-day streak")
        }
    }
    private var clear: some View { Text("Nothing else today").font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
    private func row(_ item: WidgetSnapshot.Item, lines: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: item.tint)).frame(width: 3, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(lines)
                Text(time(item, entry.date)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

#if os(iOS)
struct LockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Lock", provider: Provider()) { entry in
            LockWidgetView(entry: entry).containerBackground(for: .widget) { Color.clear }.widgetURL(URL(string: "dayflow://today"))
        }
        .configurationDisplayName("Next up")
        .description("Your next event or today's progress.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct LockWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let next = entry.upcoming.first
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(entry.progress.done), in: 0...Double(max(entry.progress.total, 1))) { Image(systemName: "checkmark") } currentValueLabel: { Text("\(entry.progress.done)/\(entry.progress.total)") }
                .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryInline:
            if let next { Text("\(next.start.formatted(date: .omitted, time: .shortened)) \(next.title)") } else { Text("Nothing else today") }
        default:
            VStack(alignment: .leading) {
                Text(next.map { time($0, entry.date) } ?? "Next up").font(.caption).foregroundStyle(.secondary)
                Text(next?.title ?? "Nothing else today").font(.headline).lineLimit(1).widgetAccentable()
                Text("\(entry.progress.done) of \(entry.progress.total) tasks done").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
