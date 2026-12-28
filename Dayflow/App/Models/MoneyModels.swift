import Foundation
import SwiftData

@Model
final class Expense {
    var uuid: UUID = UUID()
    var cents: Int = 0
    var categoryRaw: String = ExpenseCategory.other.rawValue
    var note: String = ""
    var date: Date = Date()
    /// Set on expenses added by a monthly bill, so two devices adding the same one count once.
    var billKey: String = ""

    init(cents: Int, category: ExpenseCategory, note: String = "", date: Date = Date(), billKey: String = "") {
        self.cents = cents; categoryRaw = category.rawValue; self.note = note; self.date = date; self.billKey = billKey
    }
    var category: ExpenseCategory { get { ExpenseCategory(rawValue: categoryRaw) ?? .other } set { categoryRaw = newValue.rawValue } }
    var fact: ExpenseFact { ExpenseFact(cents: cents, category: category, date: date) }
}

/// A monthly limit for one category.
@Model
final class Budget {
    var categoryRaw: String = ""
    var cents: Int = 0
    var updatedAt: Date = Date()
    init(category: ExpenseCategory, cents: Int) { categoryRaw = category.rawValue; self.cents = cents }
}

/// Something paid every month. It adds its own expense on the day it is due.
@Model
final class Bill {
    var uuid: UUID = UUID()
    var name: String = ""
    var cents: Int = 0
    var categoryRaw: String = ExpenseCategory.bills.rawValue
    var day: Int = 1
    /// The last month it was added for, as 2026-12.
    var lastMonth: String = ""
    init(name: String, cents: Int, category: ExpenseCategory, day: Int, lastMonth: String) {
        self.name = name; self.cents = cents; categoryRaw = category.rawValue; self.day = day; self.lastMonth = lastMonth
    }
    var category: ExpenseCategory { ExpenseCategory(rawValue: categoryRaw) ?? .other }

    func due(in month: Date, _ cal: Calendar = .current) -> Date? {
        guard let start = cal.dateInterval(of: .month, for: month)?.start, let days = cal.range(of: .day, in: .month, for: start)?.count else { return nil }
        // A bill on the 31st falls on the last day of shorter months.
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: DayMath.adding(min(day, days) - 1, to: start, cal))
    }
}

/// Every change to spending goes through here, from the app and from Shortcuts.
@MainActor
enum Ledger {
    static func expenses(_ context: ModelContext) -> [Expense] { unique((try? context.fetch(FetchDescriptor<Expense>())) ?? []) }

    static func unique(_ all: [Expense]) -> [Expense] {
        var seen = Set<String>()
        return all.filter { $0.billKey.isEmpty || seen.insert($0.billKey).inserted }
    }

    static func budgets(_ all: [Budget]) -> [ExpenseCategory: Int] {
        var out: [ExpenseCategory: Int] = [:]
        for b in all.sorted(by: { $0.updatedAt < $1.updatedAt }) { if let c = ExpenseCategory(rawValue: b.categoryRaw) { out[c] = b.cents } }
        return out.filter { $0.value > 0 }
    }

    static func setBudget(_ cents: Int, for c: ExpenseCategory, in context: ModelContext) {
        let raw = c.rawValue
        let found = (try? context.fetch(FetchDescriptor<Budget>(predicate: #Predicate { $0.categoryRaw == raw }))) ?? []
        if let first = found.first { first.cents = cents; first.updatedAt = Date(); found.dropFirst().forEach(context.delete) }
        else if cents > 0 { context.insert(Budget(category: c, cents: cents)) }
        try? context.save()
    }

    /// Adds every monthly bill that has come due since it was last added.
    static func postBills(in context: ModelContext, now: Date = Date()) {
        let bills = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        guard !bills.isEmpty else { return }
        let known = Set(expenses(context).map(\.billKey)), cal = Calendar.current
        for b in bills {
            // A year back at most, for a device that has been away.
            for ago in (0..<12).reversed() {
                guard let month = cal.date(byAdding: .month, value: -ago, to: cal.dateInterval(of: .month, for: now)?.start ?? now), let due = b.due(in: month) else { continue }
                let key = Money.monthKey(month)
                guard key > b.lastMonth, due <= now else { continue }
                b.lastMonth = key
                let billKey = b.uuid.uuidString + key
                if !known.contains(billKey) { context.insert(Expense(cents: b.cents, category: b.category, note: b.name, date: due, billKey: billKey)) }
            }
        }
        if context.hasChanges { try? context.save() }
    }
}
