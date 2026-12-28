import XCTest

final class CoreTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Boise")!; c.locale = Locale(identifier: "en_US"); return c }()
    // Monday, December 28, 2026, 10:00
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10))! }

    private func check(_ text: String, _ title: String, _ kind: QuickEntry.Kind, _ day: String?, _ start: Int? = nil, _ duration: Int? = nil, line: UInt = #line) {
        let e = QuickParser(now: now, calendar: cal).parse(text)
        XCTAssertEqual(e.title, title, line: line)
        XCTAssertEqual(e.kind, kind, line: line)
        XCTAssertEqual(e.day.map { DayMath.key($0, cal) }, day, line: line)
        XCTAssertEqual(e.startMinute, start, line: line)
        XCTAssertEqual(e.duration, duration, line: line)
    }

    func testEvents() {
        check("Dentist Tuesday 2pm for 1h", "Dentist", .event, "2026-12-29", 840, 60)
        check("Lunch with Sam 1/8 12-1:30pm", "Lunch with Sam", .event, "2027-01-08", 720, 90)
        check("Shift 11-2pm tomorrow", "Shift", .event, "2026-12-29", 660, 180)
        check("Party friday 9pm-1am", "Party", .event, "2027-01-01", 1260, 240)
        check("Call 14:30 for 45 min", "Call", .event, "2026-12-28", 870, 45)
        check("Standup 9:00-9:15 wed", "Standup", .event, "2026-12-30", 540, 15)
        check("Coffee 9am", "Coffee", .event, "2026-12-29", 540)
        check("Review monday 9am", "Review", .event, "2027-01-04", 540)
        check("Workshop Feb 3rd at 3 for 1h 30m", "Workshop", .event, "2027-02-03", 900, 90)
    }

    func testTasks() {
        check("Buy shipping labels tomorrow", "Buy shipping labels", .task, "2026-12-29")
        check("Send invoice by 5pm friday", "Send invoice", .task, "2027-01-01", 1020)
        check("remind me to call mom at 6pm", "Call mom", .task, "2026-12-28", 1080)
        check("Read a book", "Read a book", .task, nil)
        check("Buy 3 a day vitamins", "Buy 3 a day vitamins", .task, nil)
        check("Read 24/7 report", "Read 24/7 report", .task, nil)
    }

    func testWordsThatLookLikeDates() {
        check("Wedding gift", "Wedding gift", .task, nil)
        check("Money talk with friends", "Money talk with friends", .task, nil)
        check("Satisfy sunset march plan", "Satisfy sunset march plan", .task, nil)
    }

    func testTags() {
        let e = QuickParser(now: now, calendar: cal).parse("Ship orders today !high #Work")
        XCTAssertEqual(e.title, "Ship orders"); XCTAssertEqual(e.priority, 3); XCTAssertEqual(e.category, "work")
    }

    func testColumns() {
        let s = DayLayout.columns([540..<600, 570..<660, 600..<630, 700..<730])
        XCTAssertEqual(s, [.init(column: 0, columns: 2), .init(column: 1, columns: 2), .init(column: 0, columns: 2), .init(column: 0, columns: 1)])
    }

    func testGapsAndSlots() {
        let busy = [540..<600, 580..<660, 720..<780]
        XCTAssertEqual(DayLayout.gaps(busy: busy, within: 480..<840, atLeast: 30), [480..<540, 660..<720, 780..<840])
        XCTAssertEqual(DayLayout.firstSlot(busy: busy, within: 487..<840, duration: 60), 660)
        XCTAssertNil(DayLayout.firstSlot(busy: busy, within: 480..<840, duration: 90))
    }

    func testPlanFitsAroundEvents() {
        let plan = DayLayout.plan([60, 30, 120, 30], busy: [600..<660], within: 545..<780)
        XCTAssertEqual(plan, [660, 555, nil, 735])
        XCTAssertEqual(DayLayout.plan([30], busy: [], within: 770..<780), [nil])
        XCTAssertEqual(DayLayout.plan([15], busy: [600..<660], within: 585..<780), [660])
    }

    func testScoreboard() {
        let task = WinFact(day: "2026-12-28", kind: .task, points: 20, isHighPriority: true, hour: 8)
        var s = Scoreboard([task], today: now, calendar: cal)
        XCTAssertEqual(s.points, 20 + Scoring.questBonus); XCTAssertEqual(s.level, 1); XCTAssertEqual(s.streak, 1)
        XCTAssertEqual(s.badges.filter(\.isEarned).map(\.id), ["first", "early"])
        let focus = WinFact(day: "2026-12-28", kind: .focus, points: 50, minutes: 50)
        s = Scoreboard([task, task, task, focus, WinFact(day: "2026-12-27", kind: .task, points: 10)], today: now, calendar: cal)
        XCTAssertEqual(s.pointsToday, 110 + 3 * Scoring.questBonus); XCTAssertEqual(s.points, 180); XCTAssertEqual(s.level, 2)
        XCTAssertEqual(s.streak, 2); XCTAssertEqual(s.bestStreak, 2); XCTAssertEqual(s.tasksThisWeek, 4); XCTAssertEqual(s.week.map(\.tasks), [0, 0, 0, 0, 0, 1, 3])
        XCTAssertTrue(s.badges.first { $0.id == "perfect" }!.isEarned)
        XCTAssertEqual(Scoreboard([], today: now, calendar: cal).levelFraction, 0)
    }

    func testFocusClockSurvivesPauses() {
        var f = FocusSession(title: "Write", minutes: 25, started: now)
        f.togglePause(at: now.addingTimeInterval(600))
        XCTAssertEqual(f.elapsed(at: now.addingTimeInterval(5000)), 600)
        f.togglePause(at: now.addingTimeInterval(900))
        XCTAssertEqual(f.remaining(at: now.addingTimeInterval(1000)), 800)
        XCTAssertEqual(f.end, now.addingTimeInterval(1800))
        XCTAssertEqual(f.remaining(at: now.addingTimeInterval(9999)), 0)
    }

    func testReadingAmounts() {
        for (text, want) in [("12.50", 1250), ("$1,204", 120400), ("7", 700), ("0.1", 10), ("19.999", 2000)] { XCTAssertEqual(Money.cents(text, decimal: "."), want, text) }
        XCTAssertEqual(Money.cents("12,50", decimal: ","), 1250); XCTAssertEqual(Money.cents("1.204,5", decimal: ","), 120450)
        for bad in ["", "0", "abc", "1.2.3", "99999999999"] { XCTAssertNil(Money.cents(bad, decimal: "."), bad) }
        XCTAssertEqual(Money.csv([(now, "Dining", "=Sam \"Fork\"", 1205)], cal), "Date,Category,Note,Amount\n2026-12-28,Dining,\"'=Sam \"\"Fork\"\"\",12.05\n")
    }

    func testMonthReport() {
        func on(_ m: Int, _ d: Int, _ cents: Int, _ c: ExpenseCategory = .dining) -> ExpenseFact { ExpenseFact(cents: cents, category: c, date: cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))!) }
        let all = [on(11, 5, 1000), on(11, 29, 9000), on(12, 1, 2800), on(12, 28, 2800, .bills)]
        let r = MonthReport(all, budgets: [.dining: 5000, .fun: 5000], month: now, today: now, calendar: cal)
        XCTAssertEqual(r.total, 5600); XCTAssertEqual(r.previousToDate, 1000); XCTAssertEqual(r.running.count, 28); XCTAssertEqual(r.running.last, 5600)
        XCTAssertEqual(r.projected, 5600 + 200 * 3); XCTAssertEqual(r.perDayLeft, 4400 / 4)
        XCTAssertEqual(Set(r.shares.map(\.category)), [.dining, .bills, .fun])
        let past = MonthReport(all, month: cal.date(byAdding: .month, value: -1, to: now)!, today: now, calendar: cal)
        XCTAssertEqual(past.total, 10000); XCTAssertNil(past.projected); XCTAssertEqual(past.running.count, 30)
    }

    func testStreak() {
        XCTAssertEqual(DayMath.streak(activeDays: ["2026-12-27", "2026-12-26", "2026-12-24"], today: now, cal), 2)
        XCTAssertEqual(DayMath.streak(activeDays: ["2026-12-28", "2026-12-27"], today: now, cal), 2)
        XCTAssertEqual(DayMath.streak(activeDays: ["2026-12-26"], today: now, cal), 0)
    }

    func testDaylightSavingDay() {
        let day = cal.date(from: DateComponents(year: 2027, month: 3, day: 14))!
        XCTAssertEqual(DayMath.minutes(DayMath.date(minutes: 900, on: day, cal), on: day, cal), 900)
        XCTAssertEqual(DayMath.key(DayMath.date(minutes: 1500, on: day, cal), cal), "2027-03-15")
        XCTAssertEqual(DayMath.monthGrid(containing: day, cal).count % 7, 0)
    }

    func testWidgetSnapshotShowsOnlyToday() {
        let c = Calendar.current, noon = c.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        func item(_ id: String, _ start: Date) -> WidgetSnapshot.Item { .init(id: id, title: id, start: start, end: start.addingTimeInterval(1800), isTask: false) }
        let s = WidgetSnapshot(items: [item("later", noon.addingTimeInterval(3600)), item("past", noon.addingTimeInterval(-7200)), item("tomorrow", DayMath.adding(1, to: noon))])
        XCTAssertEqual(s.upcoming(after: noon).map(\.id), ["later"])
    }
}
