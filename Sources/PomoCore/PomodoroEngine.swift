import Foundation

public enum TimerStatus: Equatable, Sendable {
    case idle
    case running(endDate: Date, totalDuration: TimeInterval)
    case paused(remaining: TimeInterval, totalDuration: TimeInterval)
}

public struct CompletionEvent: Equatable, Sendable {
    public let completedPhase: PomodoroPhase
    public let nextPhase: PomodoroPhase
    public let completedFocusSessionsInCycle: Int
    public let autoStartedNextPhase: Bool
    public let overdueInterval: TimeInterval
    public let completedAt: Date

    public init(
        completedPhase: PomodoroPhase,
        nextPhase: PomodoroPhase,
        completedFocusSessionsInCycle: Int,
        autoStartedNextPhase: Bool,
        overdueInterval: TimeInterval,
        completedAt: Date
    ) {
        self.completedPhase = completedPhase
        self.nextPhase = nextPhase
        self.completedFocusSessionsInCycle = completedFocusSessionsInCycle
        self.autoStartedNextPhase = autoStartedNextPhase
        self.overdueInterval = overdueInterval
        self.completedAt = completedAt
    }
}

public struct PomodoroEngine: Equatable, Sendable {
    /// If the Mac wakes more than this many seconds past `endDate`, `autoStartNextPhase`
    /// settles into `.idle` rather than starting a stale session while away.
    public static let autoStartGraceInterval: TimeInterval = 60

    public private(set) var phase: PomodoroPhase
    public private(set) var status: TimerStatus
    public private(set) var completedFocusSessionsInCycle: Int
    public private(set) var settings: PomodoroSettings

    public init(
        settings: PomodoroSettings = .default,
        phase: PomodoroPhase = .focus,
        status: TimerStatus = .idle,
        completedFocusSessionsInCycle: Int = 0
    ) {
        let validSettings = settings.validated()
        self.settings = validSettings
        self.phase = phase
        self.status = status
        self.completedFocusSessionsInCycle = min(max(0, completedFocusSessionsInCycle), validSettings.sessionsPerCycle)
    }

    public var isIdle: Bool {
        if case .idle = status { return true }
        return false
    }

    public var isRunning: Bool {
        if case .running = status { return true }
        return false
    }

    public var isPaused: Bool {
        if case .paused = status { return true }
        return false
    }

    public func remainingTime(at now: Date) -> TimeInterval {
        switch status {
        case .idle:
            return settings.duration(for: phase)
        case .running(let endDate, let totalDuration):
            let clampedTotal = max(0, totalDuration)
            return min(clampedTotal, max(0, endDate.timeIntervalSince(now)))
        case .paused(let remaining, let totalDuration):
            let clampedTotal = max(0, totalDuration)
            return min(clampedTotal, max(0, remaining))
        }
    }

    public func displayedSeconds(at now: Date) -> Int {
        TimeFormatting.displaySeconds(from: remainingTime(at: now))
    }

    public func formattedTime(at now: Date) -> String {
        TimeFormatting.format(seconds: displayedSeconds(at: now))
    }

    public func progress(at now: Date) -> Double {
        let total: TimeInterval
        switch status {
        case .idle:
            return 0
        case .running(_, let totalDuration), .paused(_, let totalDuration):
            total = totalDuration
        }
        guard total > 0 else { return 0 }
        let remaining = remainingTime(at: now)
        return min(1, max(0, 1 - (remaining / total)))
    }

    public func nextTickDelay(at now: Date) -> TimeInterval? {
        guard case .running = status else { return nil }
        return TimeFormatting.nextTickDelay(remaining: remainingTime(at: now))
    }

    public mutating func start(at now: Date) {
        switch status {
        case .idle:
            let duration = settings.duration(for: phase)
            status = .running(
                endDate: now.addingTimeInterval(duration),
                totalDuration: duration
            )
        case .paused(let remaining, let totalDuration):
            let effectiveDuration = remaining > 0 ? remaining : settings.duration(for: phase)
            let effectiveTotal = totalDuration > 0 ? totalDuration : effectiveDuration
            status = .running(
                endDate: now.addingTimeInterval(effectiveDuration),
                totalDuration: max(effectiveTotal, effectiveDuration)
            )
        case .running:
            break
        }
    }

    @discardableResult
    public mutating func pause(at now: Date) -> CompletionEvent? {
        guard case .running(let endDate, let totalDuration) = status else { return nil }
        if now >= endDate {
            return reconcile(at: now)
        }
        let clampedTotal = max(0, totalDuration)
        let remaining = min(clampedTotal, max(0, endDate.timeIntervalSince(now)))
        status = .paused(remaining: remaining, totalDuration: clampedTotal)
        return nil
    }

    public mutating func resume(at now: Date) {
        guard case .paused(let remaining, let totalDuration) = status else { return }
        let effectiveDuration = remaining > 0 ? remaining : settings.duration(for: phase)
        let effectiveTotal = totalDuration > 0 ? totalDuration : effectiveDuration
        status = .running(
            endDate: now.addingTimeInterval(effectiveDuration),
            totalDuration: max(effectiveTotal, effectiveDuration)
        )
    }

    @discardableResult
    public mutating func toggleStartPause(at now: Date) -> CompletionEvent? {
        switch status {
        case .idle:
            start(at: now)
            return nil
        case .paused:
            resume(at: now)
            return nil
        case .running:
            return pause(at: now)
        }
    }

    public mutating func reset() {
        status = .idle
    }

    public mutating func resetCycle() {
        phase = .focus
        status = .idle
        completedFocusSessionsInCycle = 0
    }

    public mutating func selectPhase(_ targetPhase: PomodoroPhase) {
        guard targetPhase != phase else { return }
        if phase == .longBreak && completedFocusSessionsInCycle >= settings.sessionsPerCycle {
            completedFocusSessionsInCycle = 0
        }
        phase = targetPhase
        status = .idle
    }

    public mutating func skipPhase() {
        selectPhase(phase.nextSkipPhase)
    }

    @discardableResult
    public mutating func reconcile(at now: Date) -> CompletionEvent? {
        guard case .running(let endDate, _) = status else { return nil }
        guard now >= endDate else { return nil }

        let overdue = max(0, now.timeIntervalSince(endDate))
        let completedPhase = phase

        switch completedPhase {
        case .focus:
            completedFocusSessionsInCycle = min(completedFocusSessionsInCycle + 1, settings.sessionsPerCycle)
            if completedFocusSessionsInCycle >= settings.sessionsPerCycle {
                phase = .longBreak
            } else {
                phase = .shortBreak
            }
        case .shortBreak:
            phase = .focus
        case .longBreak:
            completedFocusSessionsInCycle = 0
            phase = .focus
        }

        let shouldAutoStart = settings.autoStartNextPhase && overdue <= Self.autoStartGraceInterval
        if shouldAutoStart {
            let nextDuration = settings.duration(for: phase)
            status = .running(
                endDate: now.addingTimeInterval(nextDuration),
                totalDuration: nextDuration
            )
        } else {
            status = .idle
        }

        return CompletionEvent(
            completedPhase: completedPhase,
            nextPhase: phase,
            completedFocusSessionsInCycle: completedFocusSessionsInCycle,
            autoStartedNextPhase: shouldAutoStart,
            overdueInterval: overdue,
            completedAt: now
        )
    }

    public mutating func updateSettings(_ newSettings: PomodoroSettings) {
        let validated = newSettings.validated()
        settings = validated
        completedFocusSessionsInCycle = min(completedFocusSessionsInCycle, validated.sessionsPerCycle)
    }
}
