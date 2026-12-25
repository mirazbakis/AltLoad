import Foundation
@preconcurrency import UserNotifications

/// One notification for when the next App ID frees up.
enum AppIDReminder {
    private static let id = "altload.appid"

    static func isSet() async -> Bool {
        await UNUserNotificationCenter.current().pendingNotificationRequests().contains { $0.identifier == id }
    }

    /// False when notifications are off for AltLoad.
    static func set(for date: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "An App ID is free again")
        content.body = String(localized: "You can install another app with your Apple ID.")
        content.sound = .default
        // A minute later, so Apple has let go of it by then.
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, date.timeIntervalSinceNow + 60), repeats: false)
        return (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))) != nil
    }
}
