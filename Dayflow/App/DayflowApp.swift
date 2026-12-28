import SwiftData
import SwiftUI

@main
struct DayflowApp: App {
    @State private var planner: Planner

    init() {
        #if DEBUG
        if Demo.isOn { _planner = State(initialValue: Demo.planner()); return }
        SchemaSetup.runIfAsked()
        #endif
        _planner = State(initialValue: Planner(container: Storage.makeContainer(inMemory: false), calendar: CalendarStore()))
    }

    var body: some Scene {
        #if os(macOS)
        Window("Dayflow", id: "main") { root }
            .defaultSize(width: 1380, height: 860)
            .windowStyle(.hiddenTitleBar)
            .commands { commands }
        Settings {
            Form { SettingsForm() }.formStyle(.grouped).frame(width: 480, height: 600)
                .environment(planner).modelContainer(planner.container)
        }
        #else
        WindowGroup { root }
        #endif
    }

    private var root: some View { RootView().environment(planner).modelContainer(planner.container) }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Quick Add") { planner.panel = .quickAdd(nil) }.keyboardShortcut("k")
        }
        CommandMenu("Plan") {
            Button("Go to Today") { planner.day = Calendar.current.startOfDay(for: Date()) }.keyboardShortcut("t")
            Button("Earlier") { planner.step(-1) }.keyboardShortcut("[")
            Button("Later") { planner.step(1) }.keyboardShortcut("]")
            Button("Focus Session") { planner.panel = .focus(nil) }.keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Progress") { planner.panel = .progress }.keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Plan My Day") { planner.suggestPlan() }.keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Day") { planner.mode = .day }.keyboardShortcut("1")
            Button("3 Days") { planner.mode = .threeDay }.keyboardShortcut("2")
            Button("Week") { planner.mode = .week }.keyboardShortcut("3")
            Button("Month") { planner.mode = .month }.keyboardShortcut("4")
            Divider()
            Button("Refresh Calendars") { planner.calendar.refresh() }.keyboardShortcut("r")
        }
    }
}
