import Foundation

public enum NotificationAuthorizationState: String, Equatable, Sendable {
    case unavailable
    case notDetermined
    case denied
    case authorized
    case provisional

    public enum ActivationAction: Equatable, Sendable {
        case none
        case requestAuthorization
        case openSystemSettings
    }

    /// Whether macOS will accept and deliver completion notifications.
    public var canDeliverNotifications: Bool {
        switch self {
        case .authorized, .provisional:
            return true
        case .unavailable, .notDetermined, .denied:
            return false
        }
    }

    /// Whether the Settings UI should display inline denied-permission guidance.
    public func showsDeniedGuidance(notificationsEnabled: Bool) -> Bool {
        notificationsEnabled && self == .denied
    }

    /// Action to perform when a timer starts while in-app notifications are enabled.
    public var timerStartAction: ActivationAction {
        switch self {
        case .notDetermined:
            return .requestAuthorization
        case .unavailable, .denied, .authorized, .provisional:
            return .none
        }
    }

    /// Action to perform when the user explicitly toggles Notifications ON in Settings.
    public var enableToggleAction: ActivationAction {
        switch self {
        case .notDetermined:
            return .requestAuthorization
        case .denied:
            return .openSystemSettings
        case .unavailable, .authorized, .provisional:
            return .none
        }
    }
}
