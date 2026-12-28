import Charts
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Spending for a month: where it stands, where it went, and every expense.
struct MoneyView: View {
    @Environment(Planner.self) private var planner
    @Query(sort: \Expense.date, order: .reverse) private var stored: [Expense]
    @Query private var budgets: [Budget]
    @Query(sort: \Bill.day) private var bills: [Bill]
    @State private var month = Date()
    @State private var category: ExpenseCategory?
    @State private var search = ""

    var body: some View {
        let all = Ledger.unique(stored)
        let report = MonthReport(all.map(\.fact), budgets: Ledger.budgets(budgets), month: month)
        let listed = all.filter { e in
            Calendar.current.isDate(e.date, equalTo: month, toGranularity: .month) && (category == nil || e.category == category)
                && (search.isEmpty || e.note.localizedCaseInsensitiveContains(search) || e.category.label.localizedCaseInsensitiveContains(search))
        }
        VStack(spacing: 0) {
            bar(listed)
            #if os(macOS)
            HStack(alignment: .top, spacing: 0) {
                ScrollView { overview(report).padding(16) }.scrollIndicators(.never).frame(width: 400)
                Rectangle().fill(.hairline).frame(width: 1)
                ScrollView { list(listed).padding(16) }.scrollIndicators(.never).frame(maxWidth: .infinity)
            }
            #else
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { overview(report); list(listed) }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 84)
            }
            .overlay(alignment: .bottomTrailing) { PlusButton(id: "add-expense", label: "Add an expense") { planner.panel = .expense(nil) } }
            #endif
        }
        .background(.page)
    }

    // MARK: Top bar

    private func bar(_ listed: [Expense]) -> some View {
        HStack(spacing: 4) {
            Text(month.formatted(.dateTime.month(.wide).year())).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            icon("chevron.left", "Previous month") { step(-1) }
            icon("chevron.right", "Next month") { step(1) }.disabled(isThisMonth).opacity(isThisMonth ? 0.3 : 1)
            Menu {
                Button("Budgets", systemImage: "gauge.with.dots.needle.50percent") { planner.panel = .budgets }
                Button("Monthly bills", systemImage: "arrow.triangle.2.circlepath") { planner.panel = .bills }
                ShareLink("Export this list", item: ExpenseFile(csv: Money.csv(listed.map { ($0.date, $0.category.label, $0.note, $0.cents) }), month: Money.monthKey(month)),
                          preview: SharePreview("Dayflow expenses"))
                #if os(iOS)
                Divider()
                Button("Set up Back Tap", systemImage: "hand.tap") { planner.panel = .backTap }
                #endif
            } label: {
                Image(systemName: "ellipsis.circle").font(.body.weight(.medium)).foregroundStyle(.secondary).frame(width: 38, height: 40).contentShape(Rectangle())
            }
            #if os(macOS)
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 38)
            #endif
            .accessibilityLabel("Budgets, bills and export").accessibilityIdentifier("money-menu")
            #if os(macOS)
            Button { planner.panel = .expense(nil) } label: { Label("Expense", systemImage: "plus") }.buttonStyle(.solid)
            #endif
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 2)
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 1) }
    }
    private var isThisMonth: Bool { Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month) }
    private func step(_ n: Int) { withAnimation(.snappy) { month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month } }
    private func icon(_ name: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: name).font(.body.weight(.medium)).foregroundStyle(.secondary).frame(width: 38, height: 40).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    // MARK: Overview

    private func overview(_ r: MonthReport) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.format(r.total)).font(.system(size: 36, weight: .bold)).monospacedDigit().contentTransition(.numericText()).accessibilityIdentifier("month-total")
                    Text(r.budget > 0 ? "of \(Money.format(r.budget, whole: true))" : "spent").font(.subheadline).foregroundStyle(.secondary)
                }
                if r.budget > 0 { Meter(value: r.total, limit: r.budget, height: 8) }
                Text(comparison(r)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if r.projected != nil || r.perDayLeft != nil {
                HStack(alignment: .top) {
                    if let p = r.projected { stat(Money.format(p, whole: true), "on pace for the month") }
                    if let d = r.perDayLeft { stat(Money.format(d, whole: true), "a day left in budget") }
                    if !bills.isEmpty { stat(Money.format(bills.reduce(0) { $0 + $1.cents }, whole: true), "in monthly bills") }
                }
            }
            if r.total > 0 || (r.previousRunning.last ?? 0) > 0 { PaceChart(report: r, month: month) }
            if !r.shares.isEmpty { shares(r) }
        }
    }

    private func comparison(_ r: MonthReport) -> String {
        let last = Calendar.current.date(byAdding: .month, value: -1, to: month).map { $0.formatted(.dateTime.month(.wide)) } ?? "last month"
        guard r.previousToDate > 0 else { return r.total == 0 ? "Nothing logged yet." : "Nothing to compare with in \(last)." }
        let d = r.total - r.previousToDate, when = isThisMonth ? "\(last) at this point" : last
        return d == 0 ? "The same as \(when)." : "\(Money.format(abs(d))) \(d > 0 ? "more" : "less") than \(when)."
    }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Tapping a category filters the list to it.
    private func shares(_ r: MonthReport) -> some View {
        let most = max(r.shares.map { max($0.cents, $0.budget) }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("By category").font(.headline)
            ForEach(r.shares) { s in
                Button { withAnimation(.snappy) { category = category == s.category ? nil : s.category } } label: {
                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            Image(systemName: s.category.symbol).font(.caption).foregroundStyle(.secondary).frame(width: 18)
                            Text(s.category.label).fontWeight(.medium)
                            if s.budget > 0, s.cents > s.budget { Text("Over budget").font(.caption.weight(.bold)) }
                            Spacer(minLength: 4)
                            Text(Money.format(s.cents)).fontWeight(.semibold).monospacedDigit()
                            if s.budget > 0 { Text("of \(Money.format(s.budget, whole: true))").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                        }
                        .font(.subheadline)
                        Meter(value: s.cents, limit: s.budget > 0 ? s.budget : most, height: 6)
                    }
                    .padding(.vertical, 3).opacity(category == nil || category == s.category ? 1 : 0.35).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(category == s.category ? .isSelected : [])
            }
        }
    }

    // MARK: List

    private func list(_ shown: [Expense]) -> some View {
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search expenses", text: $search).textFieldStyle(.plain)
                if let c = category {
                    Button { withAnimation(.snappy) { category = nil } } label: {
                        HStack(spacing: 4) { Text(c.label); Image(systemName: "xmark").font(.caption2.weight(.bold)) }
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 8).frame(height: 24).background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Stop filtering by \(c.label)")
                }
            }
            .font(.subheadline).padding(.horizontal, 10).frame(height: 36)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if shown.isEmpty {
                Text(search.isEmpty && category == nil ? "No expenses this month." : "Nothing matches.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 12)
            }
            ForEach(days.keys.sorted(by: >), id: \.self) { d in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        Spacer()
                        Text(Money.format((days[d] ?? []).reduce(0) { $0 + $1.cents })).monospacedDigit()
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.vertical, 4)
                    ForEach(days[d] ?? []) { row($0) }
                }
            }
        }
    }

    private func row(_ e: Expense) -> some View {
        Button { planner.panel = .expense(e) } label: {
            HStack(spacing: 10) {
                Image(systemName: e.category.symbol).font(.caption).frame(width: 28, height: 28).background(.primary.opacity(0.07), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.note.isEmpty ? e.category.label : e.note).font(.subheadline.weight(.medium)).lineLimit(1)
                    if !e.note.isEmpty { Text(e.category.label).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 6)
                if !e.billKey.isEmpty { Image(systemName: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Monthly bill") }
                Text(Money.format(e.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { planner.deleteExpense(e) } }
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 1) }
    }
}

private struct Meter: View {
    var value: Int
    var limit: Int
    var height: CGFloat
    var body: some View {
        Capsule().fill(.primary.opacity(0.09)).frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * min(CGFloat(value) / CGFloat(max(limit, 1)), 1)) }
            }
            .accessibilityHidden(true)
    }
}

/// This month's running total against last month's. Drag or hover to read any day.
private struct PaceChart: View {
    var report: MonthReport
    var month: Date
    @State private var picked: Int?

    var body: some View {
        let last = Calendar.current.date(byAdding: .month, value: -1, to: month) ?? month
        let now = month.formatted(.dateTime.month(.abbreviated)), before = last.formatted(.dateTime.month(.abbreviated))
        let day = picked.map { min(max($0, 1), max(report.running.count, report.previousRunning.count)) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Running total").font(.headline)
                Spacer(minLength: 4)
                key(now, day.flatMap { value(report.running, $0) }, dashed: false)
                key(before, day.flatMap { value(report.previousRunning, $0) }, dashed: true)
            }
            Chart {
                ForEach(Array(report.previousRunning.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("Day", i + 1), y: .value("Total", Double(v) / 100), series: .value("Month", "before"))
                        .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                }
                ForEach(Array(report.running.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("Day", i + 1), y: .value("Total", Double(v) / 100), series: .value("Month", "now"))
                        .foregroundStyle(Theme.accent).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
                if let day {
                    RuleMark(x: .value("Day", day)).foregroundStyle(Color.secondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                }
                if let end = day ?? (report.running.isEmpty ? nil : report.running.count), let v = value(report.running, end) {
                    PointMark(x: .value("Day", end), y: .value("Total", Double(v) / 100)).foregroundStyle(Theme.accent).symbolSize(64)
                }
            }
            .chartXScale(domain: 1...31)
            .chartXAxis { AxisMarks(values: [1, 8, 15, 22, 29]) { AxisValueLabel() } }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine().foregroundStyle(.primary.opacity(0.08))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(Money.format(Int(d * 100), whole: true)) } }
                }
            }
            .chartXSelection(value: $picked)
            .frame(height: 130)
            .accessibilityLabel("Running total, \(now) against \(before)")
        }
    }
    private func value(_ all: [Int], _ day: Int) -> Int? { all.indices.contains(day - 1) ? all[day - 1] : nil }
    private func key(_ name: String, _ cents: Int?, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Line().stroke(dashed ? Color.secondary : Theme.accent, style: StrokeStyle(lineWidth: 2, dash: dashed ? [4, 3] : [])).frame(width: 16, height: 2)
            Text(cents.map { "\(name) \(Money.format($0, whole: true))" } ?? name).monospacedDigit()
        }
        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.minX, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

struct ExpenseFile: Transferable {
    var csv: String
    var month: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.csv.utf8) }.suggestedFileName { "Dayflow \($0.month).csv" }
    }
}

// MARK: Panels

/// Amount first, then one tap on a category.
struct ExpenseEditor: View {
    var expense: Expense?
    @Environment(Planner.self) private var planner
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var category = ExpenseCategory.groceries
    @State private var note = ""
    @State private var date = Date()
    @State private var monthly = false
    @FocusState private var focused: Bool

    var body: some View {
        let cents = Money.cents(amount)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Locale.current.currencySymbol ?? "$").font(.title.weight(.semibold)).foregroundStyle(.secondary)
                TextField("0", text: $amount).textFieldStyle(.plain).font(.system(size: 40, weight: .bold)).monospacedDigit().focused($focused).onSubmit(save)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel("Amount").accessibilityIdentifier("expense-amount")
                Button("Save", action: save).buttonStyle(.solid).disabled(cents == nil).accessibilityIdentifier("expense-save")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                ForEach(ExpenseCategory.allCases) { c in
                    let on = c == category
                    Button { Haptics.tap(); category = c } label: {
                        HStack(spacing: 6) { Image(systemName: c.symbol).font(.caption).frame(width: 16); Text(c.label).lineLimit(1).minimumScaleFactor(0.8) }
                            .font(.subheadline.weight(.medium)).foregroundStyle(on ? Theme.onAccent : .primary)
                            .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36)
                            .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary.opacity(0.06)), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            TextField("Add a note", text: $note).textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).accessibilityIdentifier("expense-note")
            HStack {
                DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden()
                Spacer()
                if let expense {
                    Button("Delete", role: .destructive) { dismiss(); planner.deleteExpense(expense) }.buttonStyle(.plain).foregroundStyle(.secondary)
                } else {
                    Toggle("Every month", isOn: $monthly).toggleStyle(.switch).tint(Theme.control).font(.subheadline).fixedSize()
                }
            }
        }
        .padding(18)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.page)
        .onAppear {
            if let e = expense { amount = Money.plain(e.cents); category = e.category; note = e.note; date = e.date }
            else {
                if let last = UserDefaults.standard.string(forKey: "lastExpenseCategory").flatMap(ExpenseCategory.init) { category = last }
                focused = true
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 360)
        .onExitCommand { dismiss() }
        #else
        .presentationDetents([.height(400), .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private func save() {
        guard let cents = Money.cents(amount) else { return }
        UserDefaults.standard.set(category.rawValue, forKey: "lastExpenseCategory")
        planner.saveExpense(expense, cents: cents, category: category, note: note.trimmingCharacters(in: .whitespacesAndNewlines), date: date, monthly: monthly)
        dismiss()
    }
}

struct BudgetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @State private var text: [ExpenseCategory: String] = [:]
    var body: some View {
        EditorFrame(title: "Budgets", saveLabel: "Save", save: save, cancel: { dismiss() }) {
            Section {
                ForEach(ExpenseCategory.allCases) { c in
                    HStack {
                        Label(c.label, systemImage: c.symbol)
                        Spacer()
                        TextField("No limit", text: Binding(get: { text[c] ?? "" }, set: { text[c] = $0 })).labelsHidden().multilineTextAlignment(.trailing).frame(width: 110).monospacedDigit()
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .accessibilityLabel("\(c.label) budget")
                    }
                }
            } footer: { Text("Each limit starts over on the 1st of the month.") }
        }
        .onAppear { text = Ledger.budgets(budgets).mapValues(Money.plain) }
    }
    private func save() {
        for c in ExpenseCategory.allCases { Ledger.setBudget(Money.cents(text[c] ?? "") ?? 0, for: c, in: context) }
        dismiss()
    }
}

struct BillsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Bill.day) private var bills: [Bill]
    var body: some View {
        EditorFrame(title: "Monthly bills", saveLabel: "Done", save: { dismiss() }, cancel: nil) {
            Section {
                if bills.isEmpty { Text("No monthly bills yet.").foregroundStyle(.secondary) }
                ForEach(bills) { b in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(b.name.isEmpty ? b.category.label : b.name)
                            Text("Day \(b.day) of each month").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.format(b.cents)).monospacedDigit()
                        Button { context.delete(b); try? context.save() } label: { Image(systemName: "trash").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).accessibilityLabel("Stop \(b.name.isEmpty ? b.category.label : b.name)")
                    }
                }
            } footer: { Text("To add one, log an expense and turn on Every month. Stopping a bill keeps what it already added.") }
        }
    }
}

#if os(iOS)
struct BackTapGuide: View {
    @Environment(\.dismiss) private var dismiss
    private let steps = ["Open the Shortcuts app and tap + to make a new shortcut.",
                         "Search for Dayflow and pick Log Expense. Leave Amount and Category blank, so it asks each time.",
                         "Name it Log Expense and tap Done.",
                         "Open Settings, then Accessibility, Touch, Back Tap, Double Tap.",
                         "Scroll down to Shortcuts and choose Log Expense."]
    var body: some View {
        EditorFrame(title: "Back Tap", saveLabel: "Done", save: { dismiss() }, cancel: nil) {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(i + 1)").font(.headline).monospacedDigit().foregroundStyle(.secondary); Text(s) }
                }
                Button("Open Shortcuts") { if let u = URL(string: "shortcuts://create-shortcut") { UIApplication.shared.open(u) } }.foregroundStyle(Theme.accent)
            } header: { Text("Log an expense by double-tapping the back of your iPhone") } footer: { Text("Works while your iPhone is unlocked, over any app.") }
        }
    }
}
#endif
