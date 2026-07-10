import Foundation
@preconcurrency import UserNotifications

protocol PlatformNotificationDelivering: Sendable {
    func requestAuthorization()
    func deliver(title: String, subtitle: String?, body: String, threadIdentifier: String)
}

struct NoOpPlatformNotificationService: PlatformNotificationDelivering {
    func requestAuthorization() {}
    func deliver(title: String, subtitle: String?, body: String, threadIdentifier: String) {}
}

struct PlatformNotificationService: PlatformNotificationDelivering, @unchecked Sendable {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in
            // The app treats notification permission as best-effort. Denials should not
            // affect IRC state, transcript rendering, or unread counts.
        }
    }

    func deliver(title: String, subtitle: String?, body: String, threadIdentifier: String) {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }

            let content = UNMutableNotificationContent()
            content.title = title
            if let subtitle, !subtitle.isEmpty {
                content.subtitle = subtitle
            }
            content.body = body
            content.sound = .default
            content.threadIdentifier = threadIdentifier

            let request = UNNotificationRequest(
                identifier: "\(threadIdentifier).\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
