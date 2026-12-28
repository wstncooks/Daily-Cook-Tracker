import SwiftData
import SwiftUI

struct SettingsForm: View {
    @Environment(Planner.self) private var planner
    @Query private var all: [AppPreferences]
    private var p: AppPreferences? { all.max { $0.updatedAt < $1.updatedAt } }

    private func bind<T>(_ key: ReferenceWritableKeyPath<AppPreferences, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { p?[keyPath: key] ?? fallback }, set: { v in planner.updatePreferences { $0[keyPath: key] = v } })
    }

    var body: some View {
        Section("Appearance") {
            Picker("Theme", selection: bind(\.appearance, Appearance.dark.rawValue)) { ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) } }
                .pickerStyle(.segmented)
        }
        Section {
            if planner.calendar.access != .granted { CalendarAccessCard() }
            ForEach(planner.calendar.calendars) { c in
                Toggle(isOn: Binding(get: { !(p?.hiddenSet.contains(c.key) ?? false) }, set: { on in
                    planner.updatePreferences { if on { $0.hiddenSet.remove(c.key) } else { $0.hiddenSet.insert(c.key) } }
                })) {
                    HStack {
                        Circle().fill(Color(hex: c.tint)).frame(width: 10, height: 10)
                        VStack(alignment: .leading) { Text(c.name); Text(c.account).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            if planner.calendar.access == .granted {
                Picker("New events save to", selection: Binding(get: { planner.calendar.defaultCalendar?.key ?? "" }, set: { v in planner.updatePreferences { $0.defaultCalendar = v } })) {
                    ForEach(planner.calendar.calendars.filter(\.isWritable)) { Text($0.name).tag($0.key) }
                }
            }
        } header: { Text("Calendars") } footer: {
            #if os(iOS)
            Text("To add Google Calendar, open the Settings app, search for Calendar Accounts, add your Google account and turn on Calendars.")
            #else
            Text("To add Google Calendar, open System Settings, choose Internet Accounts, add your Google account and turn on Calendars.")
            #endif
        }
        Section("Reminders") {
            Toggle("Upcoming events", isOn: bind(\.remindEvents, true))
            Toggle("Tasks", isOn: bind(\.remindTasks, true))
            Picker("Remind me", selection: bind(\.leadMinutes, 10)) {
                Text("At the start").tag(0)
                ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\(DayMath.durationLabel($0)) before").tag($0) }
            }
            Button("Allow notifications") { Task { if await planner.reminders.requestAccess() { planner.publish() } else { openSystemSettings() } } }
        }
        Section {
            Picker("Day starts", selection: bind(\.dayStartHour, 8)) { ForEach(4..<13, id: \.self) { Text(hour($0)).tag($0) } }
            Picker("Day ends", selection: bind(\.dayEndHour, 21)) { ForEach(15..<25, id: \.self) { Text(hour($0)).tag($0) } }
        } header: { Text("Planning hours") } footer: { Text("Open slots are only suggested between these times.") }
    }
    private func hour(_ h: Int) -> String { DayMath.date(minutes: h * 60, on: Date()).formatted(.dateTime.hour()) }
}
