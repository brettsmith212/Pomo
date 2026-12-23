import AppKit
import Foundation
import Observation
import PomoCore

struct StatusBarPresentation: Equatable {
    let phase: PomodoroPhase
    let isIdle: Bool
    let isPaused: Bool
    let formattedTime: String
}

@MainActor
@Observable
final class PomodoroController {
    private(set) var phase: PomodoroPhase
    private(set) var status: TimerStatus
    private(set) var formattedTime: String
    private(set) var progress: Double
    private(set) var completedFocusSessionsInCycle: Int
    private(set) var settings: PomodoroSettings
    private(set) var launchAtLoginEnabled: Bool
    private(set) var notificationAuthorizationState: NotificationAuthorizationState

    var isLaunchAtLoginAvailable: Bool {
        launchAtLoginService.isAvailable
    }

    var showsDeniedNotificationsGuidance: Bool {
        notificationAuthorizationState.showsDeniedGuidance(notificationsEnabled: settings.notificationsEnabled)
    }

    var isIdle: Bool {
        if case .idle = status { return true }
        return false
    }

    var isRunning: Bool {
        if case .running = status { return true }
        return false
    }

    var isPaused: Bool {
        if case .paused = status { return true }
        return false
    }

    var isAtFreshCycleStart: Bool {
        isIdle && phase == .focus && completedFocusSessionsInCycle == 0
    }

    var statusBarPresentation: StatusBarPresentation {
        StatusBarPresentation(
            phase: phase,
            isIdle: isIdle,
            isPaused: isPaused,
            formattedTime: formattedTime
        )
    }

    @ObservationIgnored var onPresentationChange: ((StatusBarPresentation) -> Void)?

    @ObservationIgnored private var engine: PomodoroEngine
    @ObservationIgnored private let settingsStore: any PomodoroSettingsStoring
    @ObservationIgnored private let soundPlayer: SoundPlayer
    @ObservationIgnored private let notificationService: NotificationService
    @ObservationIgnored private let launchAtLoginService: LaunchAtLoginService
    @ObservationIgnored private let nowProvider: () -> Date
    @ObservationIgnored private var lastNotifiedPresentation: StatusBarPresentation?

    @ObservationIgnored nonisolated(unsafe) private var tickTimer: DispatchSourceTimer?
    @ObservationIgnored nonisolated(unsafe) private var runningActivity: (any NSObjectProtocol)?
    @ObservationIgnored nonisolated(unsafe) private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored nonisolated(unsafe) private var clockChangeObserver: (any NSObjectProtocol)?
    @ObservationIgnored nonisolated(unsafe) private var didBecomeActiveObserver: (any NSObjectProtocol)?
    @ObservationIgnored nonisolated(unsafe) private var notificationStatusTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var notificationActionTask: Task<Void, Never>?
    @ObservationIgnored private var notificationStateGeneration: UInt64 = 0
    @ObservationIgnored private var lastAppliedNotificationStateGeneration: UInt64 = 0

    init(
        settingsStore: any PomodoroSettingsStoring = UserDefaultsSettingsStore(),
        soundPlayer: SoundPlayer = SoundPlayer(),
        notificationService: NotificationService = NotificationService(),
        launchAtLoginService: LaunchAtLoginService = LaunchAtLoginService(),
        nowProvider: @escaping () -> Date = Date.init
    ) {
        self.settingsStore = settingsStore
        self.soundPlayer = soundPlayer
        self.notificationService = notificationService
        self.launchAtLoginService = launchAtLoginService
        self.nowProvider = nowProvider

        let loadedSettings = settingsStore.load()
        let initialEngine = PomodoroEngine(settings: loadedSettings)
        let now = nowProvider()

        self.engine = initialEngine
        self.phase = initialEngine.phase
        self.status = initialEngine.status
        self.formattedTime = initialEngine.formattedTime(at: now)
        self.progress = initialEngine.progress(at: now)
        self.completedFocusSessionsInCycle = initialEngine.completedFocusSessionsInCycle
        self.settings = initialEngine.settings
        self.launchAtLoginEnabled = launchAtLoginService.isEnabled
        self.notificationAuthorizationState = notificationService.isAvailable ? .notDetermined : .unavailable

        installSystemObservers()
        refreshNotificationAuthorizationStatus()
    }

    deinit {
        if let timer = tickTimer {
            timer.setEventHandler {}
            timer.cancel()
        }
        if let activity = runningActivity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let clockChangeObserver {
            NotificationCenter.default.removeObserver(clockChangeObserver)
        }
        if let didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(didBecomeActiveObserver)
        }
        notificationStatusTask?.cancel()
        notificationActionTask?.cancel()
    }

    func shutdown() {
        cancelTickTimer()
        endRunningActivityIfNeeded()
        notificationStatusTask?.cancel()
        notificationStatusTask = nil
        notificationActionTask?.cancel()
        notificationActionTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let clockChangeObserver {
            NotificationCenter.default.removeObserver(clockChangeObserver)
            self.clockChangeObserver = nil
        }
        if let didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(didBecomeActiveObserver)
            self.didBecomeActiveObserver = nil
        }
    }

    func toggleStartPause() {
        let now = nowProvider()
        let wasRunning = engine.isRunning

        if !wasRunning && engine.settings.notificationsEnabled {
            requestNotificationAuthorizationOnTimerStart()
        }

        let completion = engine.toggleStartPause(at: now)
        syncStateAndSchedule(at: now)
        if let completion {
            handleCompletion(completion)
        }
    }

    func reset() {
        let now = nowProvider()
        engine.reset()
        syncStateAndSchedule(at: now)
    }

    func resetCycle() {
        let now = nowProvider()
        engine.resetCycle()
        syncStateAndSchedule(at: now)
    }

    func selectPhase(_ newPhase: PomodoroPhase) {
        guard newPhase != engine.phase else { return }
        let now = nowProvider()
        engine.selectPhase(newPhase)
        syncStateAndSchedule(at: now)
    }

    func skipPhase() {
        let now = nowProvider()
        engine.skipPhase()
        syncStateAndSchedule(at: now)
    }

    func reconcileNow() {
        let now = nowProvider()
        let completion = engine.reconcile(at: now)
        syncStateAndSchedule(at: now)
        if let completion {
            handleCompletion(completion)
        }
    }

    func updateSettings(_ update: (inout PomodoroSettings) -> Void) {
        var updated = engine.settings
        let previouslyEnabledNotifications = updated.notificationsEnabled
        update(&updated)
        updated = updated.validated()

        guard updated != engine.settings else { return }

        engine.updateSettings(updated)
        settingsStore.save(updated)

        if !previouslyEnabledNotifications && updated.notificationsEnabled {
            handleNotificationsEnabledInSettings()
        } else if previouslyEnabledNotifications && !updated.notificationsEnabled {
            notificationActionTask?.cancel()
            notificationActionTask = nil
        }

        syncStateAndSchedule(at: nowProvider())
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginEnabled = launchAtLoginService.setEnabled(enabled)
    }

    func refreshLaunchAtLoginStatus() {
        let current = launchAtLoginService.isEnabled
        if launchAtLoginEnabled != current {
            launchAtLoginEnabled = current
        }
    }

    func refreshNotificationAuthorizationStatus() {
        guard notificationService.isAvailable else { return }
        notificationStatusTask?.cancel()
        let generation = nextNotificationStateGeneration()
        notificationStatusTask = Task { [weak self] in
            guard let self else { return }
            let state = await self.notificationService.authorizationState()
            guard !Task.isCancelled else { return }
            self.applyNotificationAuthorizationState(state, generation: generation)
        }
    }

    func openNotificationSettings() {
        notificationService.openSystemNotificationSettings()
    }

    // MARK: - Private

    private func installSystemObservers() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcileNow()
                self?.refreshNotificationAuthorizationStatus()
            }
        }

        clockChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcileNow()
            }
        }

        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNotificationAuthorizationStatus()
                self?.refreshLaunchAtLoginStatus()
            }
        }
    }

    private func nextNotificationStateGeneration() -> UInt64 {
        notificationStateGeneration &+= 1
        return notificationStateGeneration
    }

    private func applyNotificationAuthorizationState(
        _ state: NotificationAuthorizationState,
        generation: UInt64
    ) {
        guard generation >= lastAppliedNotificationStateGeneration else { return }
        lastAppliedNotificationStateGeneration = generation
        if notificationAuthorizationState != state {
            notificationAuthorizationState = state
        }
    }

    private func requestNotificationAuthorizationOnTimerStart() {
        guard notificationService.isAvailable else { return }
        notificationActionTask?.cancel()
        let generation = nextNotificationStateGeneration()
        notificationActionTask = Task { [weak self] in
            guard let self else { return }
            let current = await self.notificationService.authorizationState()
            guard !Task.isCancelled else { return }
            self.applyNotificationAuthorizationState(current, generation: generation)
            guard self.engine.settings.notificationsEnabled,
                  current.timerStartAction == .requestAuthorization
            else { return }

            let promptGeneration = self.nextNotificationStateGeneration()
            let updated = await self.notificationService.requestAuthorizationIfNeeded()
            guard !Task.isCancelled else { return }
            self.applyNotificationAuthorizationState(updated, generation: promptGeneration)
        }
    }

    private func handleNotificationsEnabledInSettings() {
        guard notificationService.isAvailable else { return }
        notificationActionTask?.cancel()
        let generation = nextNotificationStateGeneration()
        notificationActionTask = Task { [weak self] in
            guard let self else { return }
            let current = await self.notificationService.authorizationState()
            guard !Task.isCancelled else { return }
            self.applyNotificationAuthorizationState(current, generation: generation)
            guard self.engine.settings.notificationsEnabled else { return }

            switch current.enableToggleAction {
            case .requestAuthorization:
                let promptGeneration = self.nextNotificationStateGeneration()
                let updated = await self.notificationService.requestAuthorizationIfNeeded()
                guard !Task.isCancelled else { return }
                self.applyNotificationAuthorizationState(updated, generation: promptGeneration)
            case .openSystemSettings:
                self.notificationService.openSystemNotificationSettings()
            case .none:
                break
            }
        }
    }

    private func handleTick() {
        reconcileNow()
    }

    private func handleCompletion(_ event: CompletionEvent) {
        let isTimely = event.overdueInterval <= PomodoroEngine.autoStartGraceInterval
        if engine.settings.soundEnabled && isTimely {
            soundPlayer.playCompletionChime()
        }
        if engine.settings.notificationsEnabled && notificationService.isAvailable {
            let generation = nextNotificationStateGeneration()
            Task { [weak self] in
                guard let self else { return }
                let state = await self.notificationService.deliverCompletion(for: event)
                self.applyNotificationAuthorizationState(state, generation: generation)
            }
        }
    }

    private func syncStateAndSchedule(at now: Date) {
        if phase != engine.phase {
            phase = engine.phase
        }
        if status != engine.status {
            status = engine.status
        }
        let nextFormattedTime = engine.formattedTime(at: now)
        if formattedTime != nextFormattedTime {
            formattedTime = nextFormattedTime
        }
        let nextProgress = engine.progress(at: now)
        if abs(progress - nextProgress) > 0.0001 {
            progress = nextProgress
        }
        if completedFocusSessionsInCycle != engine.completedFocusSessionsInCycle {
            completedFocusSessionsInCycle = engine.completedFocusSessionsInCycle
        }
        if settings != engine.settings {
            settings = engine.settings
        }

        let presentation = statusBarPresentation
        if presentation != lastNotifiedPresentation {
            lastNotifiedPresentation = presentation
            onPresentationChange?(presentation)
        }

        if engine.isRunning {
            beginRunningActivityIfNeeded()
            scheduleNextTick(at: now)
        } else {
            cancelTickTimer()
            endRunningActivityIfNeeded()
        }
    }

    private func beginRunningActivityIfNeeded() {
        guard runningActivity == nil else { return }
        runningActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Active Pomodoro menu bar countdown"
        )
    }

    private func endRunningActivityIfNeeded() {
        if let activity = runningActivity {
            ProcessInfo.processInfo.endActivity(activity)
            runningActivity = nil
        }
    }

    private func scheduleNextTick(at now: Date) {
        cancelTickTimer()
        guard let delay = engine.nextTickDelay(at: now) else { return }

        let timer = DispatchSource.makeTimerSource(flags: [], queue: .main)
        let nanoseconds = max(1_000_000, Int(delay * 1_000_000_000))
        timer.schedule(deadline: .now() + .nanoseconds(nanoseconds), leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleTick()
            }
        }
        tickTimer = timer
        timer.resume()
    }

    private func cancelTickTimer() {
        if let timer = tickTimer {
            timer.setEventHandler {}
            timer.cancel()
            tickTimer = nil
        }
    }
}
