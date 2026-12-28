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
            .defaultSize(width: 1180, height: 800)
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
            Button("Today") { planner.day = Calendar.current.startOfDay(for: Date()); planner.mode = .today }.keyboardShortcut("1")
            Button("Week") { planner.mode = .week }.keyboardShortcut("2")
            Button("Month") { planner.mode = .month }.keyboardShortcut("3")
            Divider()
            Button("Refresh Calendars") { planner.calendar.refresh() }.keyboardShortcut("r")
        }
    }
}
