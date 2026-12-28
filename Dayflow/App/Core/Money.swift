import Foundation

enum ExpenseCategory: String, CaseIterable, Identifiable, Sendable {
    case groceries, dining, transport, home, bills, shopping, health, fun, travel, business, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .groceries: "cart.fill"
        case .dining: "fork.knife"
        case .transport: "car.fill"
        case .home: "house.fill"
        case .bills: "doc.text.fill"
        case .shopping: "bag.fill"
        case .health: "heart.fill"
        case .fun: "ticket.fill"
        case .travel: "airplane"
        case .business: "briefcase.fill"
        case .other: "ellipsis.circle.fill"
        }
    }
}

struct ExpenseFact: Equatable {
    var cents: Int
    var category: ExpenseCategory
    var date: Date
}

enum Money {
    /// Reads "12.50", "$1,204" or "12,50" where a comma is the decimal mark. nil for anything that isn't an amount above zero.
    static func cents(_ text: String, decimal: String = Locale.current.decimalSeparator ?? ".") -> Int? {
        let kept = text.filter { $0.isNumber || String($0) == decimal }.replacingOccurrences(of: decimal, with: ".")
        guard let value = Decimal(string: kept, locale: Locale(identifier: "en_US_POSIX")), kept.filter({ $0 == "." }).count <= 1 else { return nil }
        return cents(value)
    }
    static func cents(_ value: Decimal) -> Int? {
        var scaled = value * 100, rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        let n = NSDecimalNumber(decimal: rounded)
        // Ten million keeps a slipped finger out of the totals.
        return n.doubleValue > 0 && n.doubleValue <= 1_000_000_000 ? n.intValue : nil
    }
    static func format(_ cents: Int, whole: Bool = false) -> String {
        let style = Decimal.FormatStyle.Currency(code: Locale.current.currency?.identifier ?? "USD")
        let value = Decimal(cents) / 100
        return whole ? value.formatted(style.precision(.fractionLength(0))) : value.formatted(style)
    }
    /// What the amount field shows for a saved expense.
    static func plain(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.number.grouping(.never).precision(.fractionLength(cents % 100 == 0 ? 0 : 2)))
    }
    static func monthKey(_ date: Date, _ cal: Calendar = .current) -> String { String(DayMath.key(date, cal).prefix(7)) }

    static func csv(_ rows: [(date: Date, category: String, note: String, cents: Int)], _ cal: Calendar = .current) -> String {
        func quoted(_ s: String) -> String {
            // A leading = + - @ would run as a formula in a spreadsheet.
            let safe = s.first.map { "=+-@".contains($0) } ?? false ? "'" + s : s
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return "Date,Category,Note,Amount\n" + rows.map {
            [DayMath.key($0.date, cal), $0.category, quoted($0.note), String(format: "%d.%02d", $0.cents / 100, $0.cents % 100)].joined(separator: ",")
        }.joined(separator: "\n") + "\n"
    }
}

/// One month of spending, compared with the month before.
struct MonthReport: Equatable {
    struct Share: Identifiable, Equatable { var category: ExpenseCategory; var cents: Int; var budget: Int; var id: String { category.rawValue } }
    private(set) var total = 0
    /// Last month's spending up to the same day.
    private(set) var previousToDate = 0
    private(set) var budget = 0
    /// The month's total if spending carries on at this pace. nil until there is a week to go on, or once the month is over.
    private(set) var projected: Int?
    /// What can still be spent each day, today included, to stay on budget.
    private(set) var perDayLeft: Int?
    private(set) var shares: [Share] = []
    /// Running totals by day of the month, this month up to today.
    private(set) var running: [Int] = []
    private(set) var previousRunning: [Int] = []

    init(_ expenses: [ExpenseFact], budgets: [ExpenseCategory: Int] = [:], month: Date, today: Date = Date(), calendar cal: Calendar = .current) {
        guard let span = cal.dateInterval(of: .month, for: month), let before = cal.date(byAdding: .month, value: -1, to: span.start) else { return }
        let days = cal.range(of: .day, in: .month, for: span.start)?.count ?? 30
        let isCurrent = cal.isDate(today, equalTo: span.start, toGranularity: .month)
        let lastDay = isCurrent ? cal.component(.day, from: today) : today < span.start ? 0 : days
        func byDay(_ start: Date, _ count: Int) -> [Int] {
            var out = [Int](repeating: 0, count: count)
            for e in expenses where cal.isDate(e.date, equalTo: start, toGranularity: .month) { out[cal.component(.day, from: e.date) - 1] += e.cents }
            var sum = 0
            return out.map { sum += $0; return sum }
        }
        let full = byDay(span.start, days)
        total = full.last ?? 0
        running = Array(full.prefix(max(lastDay, full.firstIndex(of: total).map { total > 0 ? $0 + 1 : 0 } ?? 0)))
        previousRunning = byDay(before, cal.range(of: .day, in: .month, for: before)?.count ?? 30)
        previousToDate = previousRunning[min(max(isCurrent ? lastDay : days, 1), previousRunning.count) - 1]
        budget = budgets.values.reduce(0, +)
        let mine = Dictionary(grouping: expenses.filter { cal.isDate($0.date, equalTo: span.start, toGranularity: .month) }, by: \.category).mapValues { $0.reduce(0) { $0 + $1.cents } }
        shares = ExpenseCategory.allCases.map { Share(category: $0, cents: mine[$0] ?? 0, budget: budgets[$0] ?? 0) }
            .filter { $0.cents > 0 || $0.budget > 0 }.sorted { $0.cents > $1.cents }
        if isCurrent {
            let soFar = full[lastDay - 1]
            if lastDay >= 7, lastDay < days { projected = total + soFar / lastDay * (days - lastDay) }
            if budget > 0 { perDayLeft = max(budget - total, 0) / (days - lastDay + 1) }
        }
    }
}
