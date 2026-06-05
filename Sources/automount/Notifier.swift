import Foundation
import UserNotifications

enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert]) { _, _ in }
    }

    /// Errors only — wired to MountCoordinator.onError.
    static func postError(_ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "AutoMount"
        content.body = message
        let req = UNNotificationRequest(identifier: UUID().uuidString,
                                        content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
