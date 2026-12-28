import UserNotifications

struct ReminderRequest {
    var id: String
    var title: String
    var body: String
    var date: Date
}

/// Local notifications only: nothing goes through a server.
@MainActor
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    private var pending: Task<Void, Never>?

    func activate() { UNUserNotificationCenter.current().delegate = self }

    func requestAccess() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every scheduled reminder. iOS keeps 64 at most, so the soonest win.
    func replace(with requests: [ReminderRequest]) {
        let soonest = requests.filter { $0.date > Date() }.sorted { $0.date < $1.date }.prefix(60)
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0 != Self.focusID }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard !Task.isCancelled else { return }
            for r in soonest { try? await center.add(Self.notification(r)) }
        }
    }

    static let focusID = "focus-end"
    /// The end of the running focus session, kept apart from the other reminders.
    func setFocus(_ r: ReminderRequest?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.focusID])
        guard let r, r.date > Date() else { return }
        Task { try? await center.add(Self.notification(r)) }
    }

    private static func notification(_ r: ReminderRequest) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = r.title
        content.body = r.body
        content.sound = .default
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: r.date)
        return UNNotificationRequest(identifier: r.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
}
