import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(Planner.self) private var planner
    @Environment(\.scenePhase) private var phase
    @Query private var preferences: [AppPreferences]
    @State private var lastActiveDay = Calendar.current.startOfDay(for: Date())
    #if os(iOS)
    @State private var tab = 0
    #else
    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("showsTasks") private var showsTasks = true
    #endif

    var body: some View {
        @Bindable var planner = planner
        layout
            .background(.page)
            .tint(Theme.accent)
            .preferredColorScheme(scheme)
            .sheet(item: $planner.panel) { panel in
                Group {
                    switch panel {
                    case .quickAdd(let slot): QuickAddView(slot: slot)
                    case .task(let t): TaskEditor(task: t)
                    case .event(let d): EventEditor(draft: d)
                    case .focus(let t): FocusView(task: t)
                    case .progress:
                        #if os(macOS)
                        VStack(spacing: 0) {
                            HStack { Text("Progress").font(.title3.weight(.semibold)); Spacer(); Button("Done") { planner.panel = nil }.keyboardShortcut(.cancelAction) }
                                .padding(.horizontal, 20).padding(.vertical, 14)
                            SuccessView()
                        }
                        .frame(width: 520, height: 680).background(.page)
                        #else
                        SuccessView()
                        #endif
                    case .settings: EditorFrame(title: "Settings", saveLabel: "Done", save: { planner.panel = nil }, cancel: nil) { SettingsForm() }
                    }
                }
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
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
                planner.day = Calendar.current.startOfDay(for: Date())
                planner.mode = .day
                if url.host() == "add" { planner.panel = .quickAdd(nil) }
            }
    }

    private var scheme: ColorScheme? {
        switch Appearance(rawValue: preferences.max { $0.updatedAt < $1.updatedAt }?.appearance ?? "") ?? .dark {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    @ViewBuilder private var layout: some View {
        #if os(iOS)
        VStack(spacing: 0) {
        FocusBar()
        TabView(selection: $tab) {
            VStack(spacing: 0) {
                PlanBar()
                plan
                if planner.mode == .day || planner.mode == .threeDay, planner.proposal.isEmpty { InboxTray() }
            }
            .background(.page)
            .tabItem { Label("Calendar", systemImage: "calendar") }.tag(0)
            InboxView()
                .background(.page)
                .overlay(alignment: .bottomTrailing) { AddButton() }
                .tabItem { Label("Tasks", systemImage: "checklist") }.tag(1)
            SuccessView()
                .background(.page)
                .tabItem { Label("Progress", systemImage: "trophy") }.tag(2)
        }
        #if DEBUG
        .onAppear { tab = ["inbox": 1, "progress": 2][Demo.screen ?? ""] ?? 0 }
        #endif
        }
        #else
        HStack(spacing: 0) {
            if showsSidebar {
                SidebarView().frame(width: 220).transition(.move(edge: .leading))
                divider
            }
            if showsTasks {
                InboxView().frame(width: 280).transition(.move(edge: .leading))
                divider
            }
            VStack(spacing: 0) { FocusBar(); PlanBar(); plan }.frame(minWidth: 510, maxWidth: .infinity)
        }
        .frame(minWidth: (showsSidebar ? 221 : 0) + (showsTasks ? 281 : 0) + 510, minHeight: 560)
        #endif
    }

    #if os(macOS)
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
            .overlay(alignment: .bottomTrailing) { AddButton() }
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
    var body: some View {
        Button { Haptics.tap(); planner.panel = .quickAdd(nil) } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white).frame(width: 56, height: 56)
                .background(Theme.solidAccent, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        }
        .buttonStyle(.plain).padding(20).accessibilityLabel("Add").accessibilityIdentifier("quick-add").help("Add (⌘K)")
    }
}
