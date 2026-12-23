import AppKit
import os
import PomoCore
import ServiceManagement
import UserNotifications

@MainActor
final class SoundPlayer {
    private static let defaultSoundName = NSSound.Name("Glass")

    func playCompletionChime() {
        if let sound = NSSound(named: Self.defaultSoundName) {
            sound.stop()
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}

private final class NotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}

@MainActor
final class NotificationService {
    private static let logger = Logger(subsystem: "com.brettsmith.pomo", category: "Notifications")
    private static let baseSystemNotificationSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
    )

    private let delegate = NotificationCenterDelegate()
    private var authorizationRequestTask: Task<NotificationAuthorizationState, Never>?

    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    var isAvailable: Bool {
        Self.isBundledApp
    }

    init() {
        if Self.isBundledApp {
            UNUserNotificationCenter.current().delegate = delegate
        }
    }

    private func notificationCenter() -> UNUserNotificationCenter? {
        guard Self.isBundledApp else { return nil }
        return UNUserNotificationCenter.current()
    }

    private static func mapAuthorizationStatus(_ status: UNAuthorizationStatus) -> NotificationAuthorizationState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .provisional:
            return .provisional
        @unknown default:
            return .unavailable
        }
    }

    private static func systemNotificationSettingsURL() -> URL? {
        if let bundleID = Bundle.main.bundleIdentifier,
           let encodedID = bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let appSpecificURL = URL(
               string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(encodedID)"
           )
        {
            return appSpecificURL
        }
        return baseSystemNotificationSettingsURL
    }

    func authorizationState() async -> NotificationAuthorizationState {
        guard let center = notificationCenter() else { return .unavailable }
        let settings = await center.notificationSettings()
        return Self.mapAuthorizationStatus(settings.authorizationStatus)
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> NotificationAuthorizationState {
        guard let center = notificationCenter() else { return .unavailable }

        if let existingTask = authorizationRequestTask {
            return await existingTask.value
        }

        let task = Task<NotificationAuthorizationState, Never> {
            let currentState = Self.mapAuthorizationStatus(await center.notificationSettings().authorizationStatus)
            guard currentState == .notDetermined else {
                return currentState
            }

            do {
                let granted = try await center.requestAuthorization(options: [.alert])
                Self.logger.info("Notification authorization prompt completed: granted=\(granted, privacy: .public)")
            } catch {
                Self.logger.error("Failed to request notification authorization: \(error.localizedDescription, privacy: .public)")
            }

            let updatedState = Self.mapAuthorizationStatus(await center.notificationSettings().authorizationStatus)
            Self.logger.info("Notification authorization status after prompt: \(updatedState.rawValue, privacy: .public)")
            return updatedState
        }

        authorizationRequestTask = task
        defer { authorizationRequestTask = nil }
        return await task.value
    }

    func openSystemNotificationSettings() {
        if let url = Self.systemNotificationSettingsURL(), NSWorkspace.shared.open(url) {
            return
        }
        if let fallbackURL = Self.baseSystemNotificationSettingsURL, NSWorkspace.shared.open(fallbackURL) {
            return
        }
        Self.logger.error("Failed to open macOS Notification Settings")
    }

    @discardableResult
    func deliverCompletion(for event: CompletionEvent) async -> NotificationAuthorizationState {
        guard let center = notificationCenter() else {
            Self.logger.debug("Skipping completion notification: not running from an app bundle")
            return .unavailable
        }

        let settings = await center.notificationSettings()
        let state = Self.mapAuthorizationStatus(settings.authorizationStatus)
        guard state.canDeliverNotifications else {
            if state == .denied {
                Self.logger.notice("Skipping completion notification: macOS notification permission is denied")
            } else {
                Self.logger.info("Skipping completion notification: authorization status is \(state.rawValue, privacy: .public)")
            }
            return state
        }

        let content = UNMutableNotificationContent()
        content.title = event.completedPhase.completionTitle
        content.body = event.completedPhase.completionBody(nextPhase: event.nextPhase)
        let usesTimeSensitive = settings.timeSensitiveSetting == .enabled
        content.interruptionLevel = usesTimeSensitive ? .timeSensitive : .active

        let identifier = "pomo.completion.\(UUID().uuidString)"
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )

        do {
            try await center.add(request)
            Self.logger.info(
                "Scheduled completion notification \(identifier, privacy: .public) for phase \(event.completedPhase.rawValue, privacy: .public) (timeSensitive=\(usesTimeSensitive, privacy: .public))"
            )
        } catch {
            Self.logger.error(
                "Failed to schedule completion notification \(identifier, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
        }

        return state
    }
}

@MainActor
final class LaunchAtLoginService {
    private static let logger = Logger(subsystem: "com.brettsmith.pomo", category: "LaunchAtLogin")

    var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard isAvailable else { return false }
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                if service.status != .notRegistered {
                    try service.unregister()
                }
            }
        } catch {
            Self.logger.error("Failed to update Launch at Login (\(enabled)): \(error.localizedDescription, privacy: .public)")
        }
        return isEnabled
    }
}
