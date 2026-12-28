import Foundation

struct QuickEntry: Equatable {
    enum Kind: String, CaseIterable { case event, task }
    var title = ""
    var kind = Kind.task
    var day: Date?
    /// Minutes after midnight on `day`.
    var startMinute: Int?
    var duration: Int?
    var priority = 0
    var category: String?
}

/// Turns "Dentist Tuesday 2pm for 1h" into a title, date, time and length. Runs entirely on the device.
struct QuickParser {
    var now = Date()
    var calendar = Calendar.current

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let end = #"(?=[\s,.;!?])"#

    func parse(_ text: String) -> QuickEntry {
        var s = " " + text.replacingOccurrences(of: "\n", with: " ") + " "
        var e = QuickEntry(), wantsTask = false, endMinute: Int?
        let today = calendar.startOfDay(for: now)

        /// Removes the first match when `use` accepts it.
        @discardableResult
        func take(_ pattern: String, _ use: ([String?]) -> Bool) -> Bool {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let whole = Range(m.range, in: s) else { return false }
            let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
            guard use(groups) else { return false }
            s.replaceSubrange(whole, with: " ")
            return true
        }
        func minutes(_ h: String?, _ m: String?, _ ap: String?) -> Int? {
            guard var hour = h.flatMap({ Int($0) }) else { return nil }
            let min = m.flatMap { Int($0) } ?? 0
            guard hour < 24, min < 60 else { return nil }
            if let ap = ap?.trimmingCharacters(in: .whitespaces).lowercased(), !ap.isEmpty {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (ap.hasPrefix("p") ? 12 : 0)
            }
            return hour * 60 + min
        }

        // Tags
        take(#"\s!(high|urgent|h|!!?|1)"# + Self.end) { _ in e.priority = 3; return true }
        if e.priority == 0 { take(#"\s!(medium|med|m|2)"# + Self.end) { _ in e.priority = 2; return true } }
        if e.priority == 0 { take(#"\s!(low|l|3)"# + Self.end) { _ in e.priority = 1; return true } }
        take(#"\s#([\p{L}\d-]+)"#) { g in e.category = g[1]?.lowercased(); return true }
        take(#"^\s+(?:remind me to|todo:?|task:?)\s"#) { _ in wantsTask = true; return true }

        // Length
        take(#"\sfor (?:(\d+(?:\.\d+)?) ?(?:h|hrs?|hours?))(?: ?(?:and )?(\d+) ?(?:m|mins?|minutes?))?"# + Self.end) { g in
            e.duration = Int((Double(g[1] ?? "") ?? 0) * 60) + (Int(g[2] ?? "") ?? 0); return e.duration! > 0
        }
        if e.duration == nil {
            take(#"\sfor (\d+) ?(?:m|mins?|minutes?)"# + Self.end) { g in e.duration = Int(g[1] ?? ""); return (e.duration ?? 0) > 0 }
        }
        if e.duration == nil { take(#"\sfor (half an hour|an hour)"# + Self.end) { g in e.duration = g[1]!.lowercased().hasPrefix("half") ? 30 : 60; return true } }

        // Time. "by 5pm" means a deadline, so that stays a task.
        if take(#"\s(?:by|due|before)(?: at)? (\d{1,2})(?::(\d{2}))? ?(am|pm)"# + Self.end, { g in
            e.startMinute = minutes(g[1], g[2], g[3]); return e.startMinute != nil }) { wantsTask = true }
        if e.startMinute == nil {
            _ = take(#"\s(?:from |at )?(\d{1,2})(?::(\d{2}))? ?(am|pm|a|p)? ?(?:-|–|to|until) ?(\d{1,2})(?::(\d{2}))? ?(am|pm|a|p)"# + Self.end) { g in
                guard let stop = minutes(g[4], g[5], g[6]), var start = minutes(g[1], g[2], g[3] ?? g[6]) else { return false }
                if g[3] == nil, start >= stop { start -= 720 }
                if start < 0 { start += 1440 }
                e.startMinute = start; endMinute = stop <= start ? stop + 1440 : stop
                return true
            } || take(#"\s(?:from |at )?(\d{1,2}):(\d{2}) ?(?:-|–|to|until) ?(\d{1,2}):(\d{2})"# + Self.end) { g in
                guard let start = minutes(g[1], g[2], nil), let stop = minutes(g[3], g[4], nil) else { return false }
                e.startMinute = start; endMinute = stop <= start ? stop + 1440 : stop
                return true
            } || take(#"\s(?:at )?(\d{1,2})(?::(\d{2}))?( ?am| ?pm|a|p)"# + Self.end) { g in
                e.startMinute = minutes(g[1], g[2], g[3]); return e.startMinute != nil
            } || take(#"\s(?:at )?(\d{1,2}):(\d{2})"# + Self.end) { g in
                e.startMinute = minutes(g[1], g[2], nil); return e.startMinute != nil
            } || take(#"\sat (\d{1,2})"# + Self.end) { g in
                guard let h = Int(g[1] ?? ""), (1...23).contains(h) else { return false }
                e.startMinute = (h < 8 ? h + 12 : h) * 60; return true
            } || take(#"\s(?:at )?(noon|midnight)"# + Self.end) { g in
                e.startMinute = g[1]!.lowercased() == "noon" ? 720 : 0; return true
            }
        }

        // Day
        let lead = #"\s(on |by |due |before )?"#
        func note(_ word: String?) { if let w = word?.lowercased(), !w.hasPrefix("on") { wantsTask = true } }
        func monthDay(_ month: Int, _ day: Int, _ year: Int?) -> Bool {
            func make(_ y: Int) -> Date? {
                let c = DateComponents(year: y, month: month, day: day)
                guard c.isValidDate(in: calendar) else { return nil }
                return calendar.date(from: c)
            }
            let y = calendar.component(.year, from: today)
            if let year { e.day = make(year) } else {
                e.day = make(y)
                if let d = e.day, d < today { e.day = make(y + 1) }
            }
            return e.day != nil
        }
        _ = take(lead + #"(today|tonight|tomorrow|tmrw)"# + Self.end) { g in
            note(g[1]); e.day = g[2]!.lowercased().hasPrefix("tod") || g[2]!.lowercased() == "tonight" ? today : DayMath.adding(1, to: today, calendar); return true
        } || take(#"\sin (\d{1,3}) (days?|weeks?)"# + Self.end) { g in
            e.day = DayMath.adding((Int(g[1] ?? "") ?? 0) * (g[2]!.lowercased().hasPrefix("w") ? 7 : 1), to: today, calendar); return true
        } || take(lead + #"(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?"# + Self.end) { g in
            guard monthDay(Int(g[2]!)!, Int(g[3]!)!, g[4].flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }) else { return false }
            note(g[1]); return true
        } || take(lead + #"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.? (\d{1,2})(?:st|nd|rd|th)?(?:,? (\d{4}))?"# + Self.end) { g in
            guard let m = Self.months.firstIndex(of: String(g[2]!.lowercased().prefix(3))), monthDay(m + 1, Int(g[3]!)!, g[4].flatMap { Int($0) }) else { return false }
            note(g[1]); return true
        } || take(lead + #"(next |this )?(sun(?:day)?|mon(?:day)?|tue(?:s|sday)?|wed(?:s|nesday)?|thu(?:r|rs|rsday)?|fri(?:day)?|sat(?:urday)?)"# + Self.end) { g in
            guard let want = Self.weekdays.firstIndex(of: String(g[3]!.lowercased().prefix(3))) else { return false }
            var d = today
            if g[2]?.lowercased().hasPrefix("next") == true { d = DayMath.week(containing: DayMath.adding(7, to: today, calendar), calendar)[0] }
            while calendar.component(.weekday, from: d) != want + 1 { d = DayMath.adding(1, to: d, calendar) }
            // "Tuesday 2pm" said on Tuesday at 3pm means next week.
            if g[2] == nil, d == today, let m = e.startMinute, m <= DayMath.minutes(now, on: today, calendar) { d = DayMath.adding(7, to: d, calendar) }
            note(g[1]); e.day = d; return true
        }

        if let start = e.startMinute {
            if let endMinute { e.duration = endMinute - start }
            if e.day == nil { // a bare time that has passed means tomorrow
                e.day = start <= DayMath.minutes(now, on: today, calendar) ? DayMath.adding(1, to: today, calendar) : today
            }
        }
        e.kind = e.startMinute != nil && !wantsTask ? .event : .task
        e.title = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;"))
        if let first = e.title.first, wantsTask { e.title = first.uppercased() + e.title.dropFirst() }
        return e
    }
}
