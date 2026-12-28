import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(Planner.self) private var planner
    @Environment(\.scenePhase) private var phase
    @Query private var preferences: [AppPreferences]
    @State private var lastActiveDay = Calendar.current.startOfDay(for: Date())
    #if os(iOS)
    @State private var tab = 0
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
                    case .settings: EditorFrame(title: "Settings", saveLabel: "Done", save: { planner.panel = nil }, cancel: nil) { SettingsForm() }
                    }
                }
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
            }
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
                planner.mode = .today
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
        TabView(selection: $tab) {
            VStack(spacing: 0) { PlanBar(); plan(tray: true) }
                .background(.page)
                .tabItem { Label("Plan", systemImage: "calendar.day.timeline.left") }.tag(0)
            InboxView()
                .background(.page)
                .overlay(alignment: .bottomTrailing) { AddButton() }
                .tabItem { Label("Inbox", systemImage: "tray.fill") }.tag(1)
        }
        #if DEBUG
        .onAppear { if Demo.screen == "inbox" { tab = 1 } }
        #endif
        #else
        HStack(spacing: 0) {
            VStack(spacing: 0) { PlanBar(); plan(tray: false) }
                .frame(minWidth: 520)
            Rectangle().fill(.hairline).frame(width: 1)
            InboxView().frame(width: 330)
        }
        .frame(minWidth: 860, minHeight: 560)
        #endif
    }

    private func plan(tray: Bool) -> some View {
        ZStack {
            switch planner.mode {
            case .today: TodayView(showsTray: tray).transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .week: WeekView().overlay(alignment: .bottomTrailing) { AddButton() }.transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .month: MonthView().overlay(alignment: .bottomTrailing) { AddButton() }.transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

private struct PlanBar: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        HStack(spacing: 10) {
            Picker("View", selection: Binding(get: { planner.mode }, set: { m in withAnimation(.snappy) { planner.mode = m } })) {
                ForEach(PlanMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 240, alignment: .leading)
            Spacer(minLength: 0)
            if planner.mode != .today {
                Text(planner.day.formatted(.dateTime.month(.abbreviated).year())).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            icon("chevron.left", "Earlier") { step(-1) }
            if !Calendar.current.isDateInToday(planner.day) {
                icon("smallcircle.filled.circle", "Go to today") { withAnimation(.snappy) { planner.day = Calendar.current.startOfDay(for: Date()) } }
            }
            icon("chevron.right", "Later") { step(1) }
            #if os(iOS)
            icon("gearshape", "Settings") { planner.panel = .settings }
            #endif
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }
    private func step(_ n: Int) {
        let unit: Calendar.Component = planner.mode == .month ? .month : .day
        withAnimation(.snappy) { planner.day = Calendar.current.date(byAdding: unit, value: planner.mode == .week ? n * 7 : n, to: planner.day) ?? planner.day }
    }
    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.body.weight(.medium)).frame(width: 30, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }
}

struct AddButton: View {
    @Environment(Planner.self) private var planner
    var body: some View {
        Button { Haptics.tap(); planner.panel = .quickAdd(nil) } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white).frame(width: 56, height: 56)
                .background(Color(hex: "D9482A"), in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        }
        .buttonStyle(.plain).padding(20).accessibilityLabel("Add").accessibilityIdentifier("quick-add").help("Add (⌘K)")
    }
}
