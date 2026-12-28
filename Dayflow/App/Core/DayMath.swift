import Foundation

/// Date helpers shared by the app, the widgets and the tests.
enum DayMath {
    static func key(_ date: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func adding(_ days: Int, to date: Date, _ cal: Calendar = .current) -> Date {
        cal.date(byAdding: .day, value: days, to: date) ?? date
    }

    /// Minutes after midnight on `day`, limited to 0...1440 for anything outside it.
    static func minutes(_ date: Date, on day: Date, _ cal: Calendar = .current) -> Int {
        let start = cal.startOfDay(for: day)
        if date <= start { return 0 }
        if date >= adding(1, to: start, cal) { return 1440 }
        let c = cal.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func date(minutes: Int, on day: Date, _ cal: Calendar = .current) -> Date {
        let start = cal.startOfDay(for: day)
        if minutes >= 1440 { return date(minutes: minutes - 1440, on: adding(1, to: start, cal), cal) }
        return cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: start) ?? start
    }

    static func week(containing date: Date, _ cal: Calendar = .current) -> [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
        return (0..<7).map { adding($0, to: start, cal) }
    }

    /// Whole weeks covering the month.
    static func monthGrid(containing date: Date, _ cal: Calendar = .current) -> [Date] {
        guard let month = cal.dateInterval(of: .month, for: date) else { return [] }
        var day = week(containing: month.start, cal)[0]
        var days: [Date] = []
        while day < month.end { days += (0..<7).map { adding($0, to: day, cal) }; day = adding(7, to: day, cal) }
        return days
    }

    /// Consecutive active days ending today. Today only counts once something is done, but never breaks the streak.
    static func streak(activeDays: Set<String>, today: Date, _ cal: Calendar = .current) -> Int {
        var day = today
        if !activeDays.contains(key(day, cal)) { day = adding(-1, to: day, cal) }
        var count = 0
        while activeDays.contains(key(day, cal)) { count += 1; day = adding(-1, to: day, cal) }
        return count
    }

    static func durationLabel(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

/// Lays out one day. All values are minutes after midnight.
enum DayLayout {
    struct Slot: Equatable { var column: Int; var columns: Int }

    /// Side-by-side columns for overlapping blocks, in the order given.
    static func columns(_ blocks: [Range<Int>]) -> [Slot] {
        var slots = [Slot](repeating: Slot(column: 0, columns: 1), count: blocks.count)
        let order = blocks.indices.sorted {
            (blocks[$0].lowerBound, -blocks[$0].upperBound, $0) < (blocks[$1].lowerBound, -blocks[$1].upperBound, $1)
        }
        var group: [Int] = [], groupEnd = -1
        func close() {
            let n = (group.map { slots[$0].column }.max() ?? 0) + 1
            for i in group { slots[i].columns = n }
            group = []
        }
        for i in order {
            if blocks[i].lowerBound >= groupEnd { close(); groupEnd = -1 }
            let used = Set(group.filter { blocks[$0].upperBound > blocks[i].lowerBound }.map { slots[$0].column })
            var c = 0
            while used.contains(c) { c += 1 }
            slots[i].column = c
            group.append(i)
            groupEnd = max(groupEnd, blocks[i].upperBound)
        }
        close()
        return slots
    }

    static func gaps(busy: [Range<Int>], within window: Range<Int>, atLeast minimum: Int) -> [Range<Int>] {
        var cursor = window.lowerBound, out: [Range<Int>] = []
        for b in busy.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let end = min(b.lowerBound, window.upperBound)
            if end - cursor >= minimum { out.append(cursor..<end) }
            cursor = max(cursor, b.upperBound)
        }
        if window.upperBound - cursor >= minimum { out.append(cursor..<window.upperBound) }
        return out
    }

    static func roundUp(_ minutes: Int, to step: Int = 15) -> Int { (minutes + step - 1) / step * step }

    /// First start time that fits `duration`, on a quarter hour.
    static func firstSlot(busy: [Range<Int>], within window: Range<Int>, duration: Int) -> Int? {
        for g in gaps(busy: busy, within: window, atLeast: duration) {
            let s = roundUp(g.lowerBound)
            if s + duration <= g.upperBound { return s }
        }
        return nil
    }

    /// A start for each length in turn, leaving a short break after each one. nil when it doesn't fit.
    /// Short tasks get at least 20 minutes of room, so they never crowd the next event.
    static func plan(_ durations: [Int], busy: [Range<Int>], within window: Range<Int>, pause: Int = 15) -> [Int?] {
        var taken = busy
        return durations.map { length in
            guard let start = firstSlot(busy: taken, within: window, duration: max(length, 20)) else { return nil }
            taken.append(start..<start + length + pause)
            return start
        }
    }
}
