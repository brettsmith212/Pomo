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
    private let delegate = NotificationCenterDelegate()
    private var hasRequestedAuthorization = false

    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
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

    func requestAuthorizationIfNeeded() {
        guard !hasRequestedAuthorization, let center = notificationCenter() else { return }
        hasRequestedAuthorization = true

        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert])
        }
    }

    func deliverCompletion(for event: CompletionEvent) {
        guard let center = notificationCenter() else { return }

        let title = event.completedPhase.completionTitle
        let body = event.completedPhase.completionBody(nextPhase: event.nextPhase)
        let identifier = "pomo.completion.\(UUID().uuidString)"

        Task {
            let settings = await center.notificationSettings()
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body

            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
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
