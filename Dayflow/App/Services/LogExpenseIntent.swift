import AppIntents
import SwiftData

extension ExpenseCategory: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Expense category"
    static var caseDisplayRepresentations: [ExpenseCategory: DisplayRepresentation] = [
        .groceries: DisplayRepresentation(title: "Groceries", image: .init(systemName: "cart.fill")),
        .dining: DisplayRepresentation(title: "Dining", image: .init(systemName: "fork.knife")),
        .transport: DisplayRepresentation(title: "Transport", image: .init(systemName: "car.fill")),
        .home: DisplayRepresentation(title: "Home", image: .init(systemName: "house.fill")),
        .bills: DisplayRepresentation(title: "Bills", image: .init(systemName: "doc.text.fill")),
        .shopping: DisplayRepresentation(title: "Shopping", image: .init(systemName: "bag.fill")),
        .health: DisplayRepresentation(title: "Health", image: .init(systemName: "heart.fill")),
        .fun: DisplayRepresentation(title: "Fun", image: .init(systemName: "ticket.fill")),
        .travel: DisplayRepresentation(title: "Travel", image: .init(systemName: "airplane")),
        .business: DisplayRepresentation(title: "Business", image: .init(systemName: "briefcase.fill")),
        .other: DisplayRepresentation(title: "Other", image: .init(systemName: "ellipsis.circle.fill")),
    ]
}

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case locked
    var localizedStringResource: LocalizedStringResource { "Open Dayflow and subscribe to log expenses." }
}

/// The action behind Back Tap. Shortcuts asks for whatever is left blank, over whichever app is open.
struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Expense"
    static var description = IntentDescription("Asks for an amount and a category, then saves the expense in Dayflow.")
    static var openAppWhenRun = false

    @Parameter(title: "Amount", requestValueDialog: "How much?")
    var amount: Double
    @Parameter(title: "Category", requestValueDialog: "What was it for?")
    var category: ExpenseCategory
    @Parameter(title: "Note")
    var note: String?

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$amount) for \(\.$category)") { \.$note } }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await Subscription.isActive() else { throw IntentProblem.locked }
        guard amount.isFinite, let cents = Money.cents(Decimal(amount)) else { throw $amount.needsValueError("Enter an amount above zero.") }
        let context = Storage.shared.mainContext
        context.insert(Expense(cents: cents, category: category, note: note ?? ""))
        try context.save()
        let budget = Ledger.budgets((try? context.fetch(FetchDescriptor<Budget>())) ?? [])[category]
        guard let budget else { return .result(dialog: "\(Money.format(cents)) added to \(category.label).") }
        let facts = Ledger.expenses(context).map(\.fact)
        let left = budget - (MonthReport(facts, month: Date()).shares.first { $0.category == category }?.cents ?? 0)
        return .result(dialog: left >= 0 ? "\(Money.format(cents)) added to \(category.label). \(Money.format(left)) left this month."
                       : "\(Money.format(cents)) added to \(category.label). You're \(Money.format(-left)) over budget.")
    }
}

struct DayflowShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogExpenseIntent(), phrases: ["Log an expense in \(.applicationName)", "Add an expense in \(.applicationName)"],
                    shortTitle: "Log Expense", systemImageName: "creditcard")
    }
}
