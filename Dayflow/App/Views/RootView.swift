import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(Planner.self) private var planner
    @Environment(\.scenePhase) private var phase
    @State private var lastActiveDay = Calendar.current.startOfDay(for: Date())
    #if os(macOS)
    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("showsTasks") private var showsTasks = true
    #endif

    var body: some View {
        @Bindable var planner = planner
        layout($planner.section)
            .background(.page)
            .tint(Theme.accent)
            .modifier(AppLook())
            .sheet(item: $planner.panel) { panel in
                Group {
                    switch panel {
                    case .quickAdd(let slot): QuickAddView(slot: slot)
                    case .task(let t): TaskEditor(task: t)
                    case .event(let d): EventEditor(draft: d)
                    case .note(let t): NoteEditor(task: t)
                    case .focus(let t): FocusView(task: t)
                    case .expense(let e): ExpenseEditor(expense: e)
                    case .budgets: BudgetEditor()
                    case .bills: BillsView()
                    case .backTap:
                        #if os(iOS)
                        BackTapGuide()
                        #else
                        EmptyView()
                        #endif
                    case .settings: EditorFrame(title: "Settings", saveLabel: "Done", save: { planner.panel = nil }, cancel: nil) { SettingsForm() }
                    }
                }
                .tint(Theme.accent)
                .modifier(AppLook())
            }
            .overlay { Confetti(trigger: planner.celebrations, count: 90, speed: 420, gravity: 420, life: 2.2) }
            .overlay { RewardOverlay() }
            .overlay(alignment: .top) { toast }
            .onChange(of: phase) { _, new in
                guard new == .active else { return }
                // Coming back on a new day moves on from yesterday.
                let today = Calendar.current.startOfDay(for: Date())
                if planner.day == lastActiveDay { planner.day = today }
                lastActiveDay = today
                planner.calendar.refresh()
            }
            .onOpenURL { url in
                if url.host() == "expense" { planner.section = .money; planner.panel = .expense(nil); return }
                planner.section = .calendar
                planner.day = Calendar.current.startOfDay(for: Date())
                planner.mode = .day
                if url.host() == "add" { planner.panel = .quickAdd(nil) }
            }
    }

    @ViewBuilder private func layout(_ section: Binding<AppSection>) -> some View {
        #if os(iOS)
        VStack(spacing: 0) {
        FocusBar()
        TabView(selection: section) {
            VStack(spacing: 0) {
                PlanBar()
                plan
                if planner.mode == .day || planner.mode == .threeDay, planner.proposal.isEmpty { InboxTray(skipping: planner.mode == .day ? planner.day : nil) }
            }
            .background(.page)
            .tabItem { Label("Calendar", systemImage: "calendar") }.tag(AppSection.calendar)
            InboxView()
                .background(.page)
                .overlay(alignment: .bottomTrailing) { AddButton() }
                .tabItem { Label("Tasks", systemImage: "checklist") }.tag(AppSection.tasks)
            MoneyView()
                .tabItem { Label("Money", systemImage: "creditcard") }.tag(AppSection.money)
            SuccessView()
                .background(.page)
                .tabItem { Label("Progress", systemImage: "trophy") }.tag(AppSection.progress)
        }
        }
        #else
        HStack(spacing: 0) {
            if showsSidebar {
                SidebarView().frame(width: 210).transition(.move(edge: .leading))
                divider
            }
            if showsTasks, isCalendar {
                InboxView().frame(width: 270).ignoresSafeArea(.container, edges: showsSidebar ? .top : []).transition(.move(edge: .leading))
                divider
            }
            VStack(spacing: 0) {
                FocusBar()
                switch planner.section {
                case .calendar, .tasks: PlanBar(); plan
                case .money: MoneyView()
                case .progress: SuccessView()
                }
            }
            .frame(minWidth: 510, maxWidth: .infinity)
                // With the sidebar holding the window buttons, the rest can use the title bar row.
                .ignoresSafeArea(.container, edges: showsSidebar ? .top : [])
        }
        .frame(minWidth: (showsSidebar ? 211 : 0) + (showsTasks && isCalendar ? 271 : 0) + (planner.section == .money ? 700 : 510), minHeight: 560)
        #endif
    }

    #if os(macOS)
    private var isCalendar: Bool { planner.section == .calendar || planner.section == .tasks }
    private var divider: some View { Rectangle().fill(.hairline).frame(width: 1).ignoresSafeArea() }
    #endif

    private var plan: some View {
        VStack(spacing: 0) {
            ZStack {
                switch planner.mode {
                case .day: TodayView()
                case .threeDay: DayColumns(days: planner.visibleDays)
                case .week: WeekView()
                case .month: MonthView()
                }
            }
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #if os(iOS)
            .overlay(alignment: .bottomTrailing) { AddButton() }
            #endif
            if !planner.proposal.isEmpty { ProposalBar().transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
    }

    @ViewBuilder private var toast: some View {
        if let message = planner.message {
            Text(message).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                .padding(.horizontal, 18).padding(.vertical, 12).glassCard(22).shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                .padding(.horizontal, 24).padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { withAnimation { planner.message = nil } }
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(3.5))
                    if !Task.isCancelled { withAnimation { planner.message = nil } }
                }
        }
    }
}

struct AddButton: View {
    @Environment(Planner.self) private var planner
    var body: some View { PlusButton(id: "quick-add", label: "Add") { planner.panel = .quickAdd(nil) } }
}

struct PlusButton: View {
    var id: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(Theme.onAccent).frame(width: 50, height: 50)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        }
        .buttonStyle(.plain).padding(14).accessibilityLabel(label).accessibilityIdentifier(id)
    }
}
