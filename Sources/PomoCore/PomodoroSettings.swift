import Foundation

public struct PomodoroSettings: Codable, Equatable, Sendable {
    public static let defaultFocusMinutes = 25
    public static let defaultShortBreakMinutes = 5
    public static let defaultLongBreakMinutes = 15
    public static let defaultSessionsPerCycle = 4

    public static let focusMinutesRange = 1...120
    public static let shortBreakMinutesRange = 1...60
    public static let longBreakMinutesRange = 1...90
    public static let sessionsPerCycleRange = 2...8

    public static let `default` = PomodoroSettings()

    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    public var sessionsPerCycle: Int
    public var soundEnabled: Bool
    public var notificationsEnabled: Bool
    public var autoStartNextPhase: Bool

    public init(
        focusMinutes: Int = defaultFocusMinutes,
        shortBreakMinutes: Int = defaultShortBreakMinutes,
        longBreakMinutes: Int = defaultLongBreakMinutes,
        sessionsPerCycle: Int = defaultSessionsPerCycle,
        soundEnabled: Bool = true,
        notificationsEnabled: Bool = true,
        autoStartNextPhase: Bool = false
    ) {
        self.focusMinutes = Self.clamp(focusMinutes, to: Self.focusMinutesRange)
        self.shortBreakMinutes = Self.clamp(shortBreakMinutes, to: Self.shortBreakMinutesRange)
        self.longBreakMinutes = Self.clamp(longBreakMinutes, to: Self.longBreakMinutesRange)
        self.sessionsPerCycle = Self.clamp(sessionsPerCycle, to: Self.sessionsPerCycleRange)
        self.soundEnabled = soundEnabled
        self.notificationsEnabled = notificationsEnabled
        self.autoStartNextPhase = autoStartNextPhase
    }

    public func duration(for phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus:
            return TimeInterval(Self.clamp(focusMinutes, to: Self.focusMinutesRange) * 60)
        case .shortBreak:
            return TimeInterval(Self.clamp(shortBreakMinutes, to: Self.shortBreakMinutesRange) * 60)
        case .longBreak:
            return TimeInterval(Self.clamp(longBreakMinutes, to: Self.longBreakMinutesRange) * 60)
        }
    }

    public func validated() -> PomodoroSettings {
        PomodoroSettings(
            focusMinutes: focusMinutes,
            shortBreakMinutes: shortBreakMinutes,
            longBreakMinutes: longBreakMinutes,
            sessionsPerCycle: sessionsPerCycle,
            soundEnabled: soundEnabled,
            notificationsEnabled: notificationsEnabled,
            autoStartNextPhase: autoStartNextPhase
        )
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

public protocol PomodoroSettingsStoring: Sendable {
    func load() -> PomodoroSettings
    func save(_ settings: PomodoroSettings)
}

public struct UserDefaultsSettingsStore: PomodoroSettingsStoring, Sendable {
    public static let defaultStorageKey = "com.brettsmith.pomo.settings.v1"

    private let suiteName: String?
    private let key: String

    public init(suiteName: String? = nil, key: String = defaultStorageKey) {
        self.suiteName = suiteName
        self.key = key
    }

    private var userDefaults: UserDefaults {
        if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
            return suite
        }
        return .standard
    }

    public func load() -> PomodoroSettings {
        guard let data = userDefaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(PomodoroSettings.self, from: data)
        else {
            return .default
        }
        return decoded.validated()
    }

    public func save(_ settings: PomodoroSettings) {
        let validated = settings.validated()
        guard let data = try? JSONEncoder().encode(validated) else { return }
        userDefaults.set(data, forKey: key)
    }
}
