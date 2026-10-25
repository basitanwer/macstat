import Foundation
import MacPulseCore
import Observation
import UserNotifications

/// Delivers alerts as notifications. Permission is asked for only when the user turns on the first alert.
@MainActor
@Observable
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    enum Permission {
        case unknown
        case notAsked
        case allowed
        case denied
    }

    private(set) var permission = Permission.unknown

    /// Touched only when alerts are in use, so the notification machinery isn't loaded at launch.
    private var center: UNUserNotificationCenter {
        let center = UNUserNotificationCenter.current()
        if center.delegate == nil {
            center.delegate = self
        }
        return center
    }

    /// Shows the banner even while a MacPulse window is in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func refreshPermission() {
        Task {
            let settings = await center.notificationSettings()
            permission = Self.permission(settings.authorizationStatus)
        }
    }

    func requestPermissionIfNeeded() {
        Task {
            let center = center
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            permission = Self.permission(await center.notificationSettings().authorizationStatus)
        }
    }

    func deliver(_ alert: AlertNotification) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        // One identifier per kind, so a repeat replaces the earlier notification instead of stacking.
        let request = UNNotificationRequest(identifier: "alert.\(alert.kind.rawValue)", content: content, trigger: nil)
        center.add(request)
    }

    private static func permission(_ status: UNAuthorizationStatus) -> Permission {
        switch status {
        case .notDetermined: .notAsked
        case .denied: .denied
        case .authorized, .provisional, .ephemeral: .allowed
        @unknown default: .unknown
        }
    }
}
