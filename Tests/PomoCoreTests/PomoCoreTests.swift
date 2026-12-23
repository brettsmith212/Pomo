import Foundation
import Testing
@testable import PomoCore

@Suite("TimeFormatting")
struct TimeFormattingTests {
    @Test("Ceiling display seconds handles boundaries accurately")
    func displaySecondsCeiling() {
        #expect(TimeFormatting.displaySeconds(from: 1500.0) == 1500)
        #expect(TimeFormatting.displaySeconds(from: 1499.99) == 1500)
        #expect(TimeFormatting.displaySeconds(from: 1499.01) == 1500)
        #expect(TimeFormatting.displaySeconds(from: 1499.0) == 1499)
        #expect(TimeFormatting.displaySeconds(from: 0.99) == 1)
        #expect(TimeFormatting.displaySeconds(from: 0.001) == 1)
        #expect(TimeFormatting.displaySeconds(from: 0.0) == 0)
        #expect(TimeFormatting.displaySeconds(from: -5.0) == 0)
        #expect(TimeFormatting.displaySeconds(from: .nan) == 0)
        #expect(TimeFormatting.displaySeconds(from: .infinity) == 0)
    }

    @Test("Formats MM:SS cleanly including long durations and clamped negatives")
    func formatMMSS() {
        #expect(TimeFormatting.format(seconds: 0) == "00:00")
        #expect(TimeFormatting.format(seconds: 1) == "00:01")
        #expect(TimeFormatting.format(seconds: 59) == "00:59")
        #expect(TimeFormatting.format(seconds: 60) == "01:00")
        #expect(TimeFormatting.format(seconds: 299) == "04:59")
        #expect(TimeFormatting.format(seconds: 1500) == "25:00")
        #expect(TimeFormatting.format(seconds: 5400) == "90:00")
        #expect(TimeFormatting.format(seconds: -10) == "00:00")
    }

    @Test("Next tick delay self-corrects around second boundaries")
    func nextTickDelaySelfCorrection() {
        let overshoot: TimeInterval = 0.005

        // Fresh start at exact integer second -> 1.005s
        #expect(abs(TimeFormatting.nextTickDelay(remaining: 1500.0, overshoot: overshoot) - 1.005) < 0.0001)

        // Subsequent wake 5ms after boundary -> exactly 1.000s to next wake
        #expect(abs(TimeFormatting.nextTickDelay(remaining: 1498.995, overshoot: overshoot) - 1.000) < 0.0001)

        // OS delayed wake by 35ms -> shortens next delay to 0.970s to stay on phase
        #expect(abs(TimeFormatting.nextTickDelay(remaining: 1496.965, overshoot: overshoot) - 0.970) < 0.0001)

        // Last fractional second -> wakes 5ms past 0
        #expect(abs(TimeFormatting.nextTickDelay(remaining: 0.4, overshoot: overshoot) - 0.405) < 0.0001)

        // Expired -> 0
        #expect(TimeFormatting.nextTickDelay(remaining: 0.0, overshoot: overshoot) == 0)
        #expect(TimeFormatting.nextTickDelay(remaining: -1.0, overshoot: overshoot) == 0)
    }
}

@Suite("PomodoroEngine")
struct PomodoroEngineTests {
    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Starts with default 25-minute Focus idle state")
    func initialState() {
        let engine = PomodoroEngine()
        #expect(engine.phase == .focus)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)
        #expect(engine.formattedTime(at: epoch) == "25:00")
        #expect(engine.progress(at: epoch) == 0)
        #expect(engine.nextTickDelay(at: epoch) == nil)
    }

    @Test("Wall-clock countdown has zero drift over arbitrary intervals")
    func driftFreeCountdown() {
        var engine = PomodoroEngine()
        engine.start(at: epoch)

        #expect(engine.isRunning)
        #expect(engine.formattedTime(at: epoch) == "25:00")
        #expect(engine.formattedTime(at: epoch.addingTimeInterval(0.4)) == "25:00")
        #expect(engine.formattedTime(at: epoch.addingTimeInterval(1.0)) == "24:59")
        #expect(engine.formattedTime(at: epoch.addingTimeInterval(600.0)) == "15:00")
        #expect(engine.formattedTime(at: epoch.addingTimeInterval(1499.5)) == "00:01")
        #expect(abs(engine.progress(at: epoch.addingTimeInterval(750.0)) - 0.5) < 0.0001)
        #expect(engine.reconcile(at: epoch.addingTimeInterval(1499.9)) == nil)
    }

    @Test("Pause and resume preserve exact remaining time")
    func pauseAndResume() {
        var engine = PomodoroEngine()
        engine.start(at: epoch)

        let pauseTime = epoch.addingTimeInterval(123.4)
        let completion = engine.pause(at: pauseTime)
        #expect(completion == nil)
        #expect(engine.isPaused)
        #expect(abs(engine.remainingTime(at: pauseTime) - 1376.6) < 0.0001)
        #expect(engine.nextTickDelay(at: pauseTime) == nil)

        // Time passing while paused does not reduce remaining time
        let muchLater = pauseTime.addingTimeInterval(3600)
        #expect(abs(engine.remainingTime(at: muchLater) - 1376.6) < 0.0001)
        #expect(engine.reconcile(at: muchLater) == nil)

        // Resume sets a new wall-clock endDate from resume time
        engine.resume(at: muchLater)
        #expect(engine.isRunning)
        #expect(abs(engine.remainingTime(at: muchLater) - 1376.6) < 0.0001)
        #expect(abs(engine.remainingTime(at: muchLater.addingTimeInterval(100)) - 1276.6) < 0.0001)
    }

    @Test("Pausing at or past endDate completes phase cleanly instead of pausing at 00:00")
    func pausePastEndDateCompletes() {
        var engine = PomodoroEngine()
        engine.start(at: epoch)

        let afterEnd = epoch.addingTimeInterval(1505)
        let event = engine.pause(at: afterEnd)

        #expect(event != nil)
        #expect(event?.completedPhase == .focus)
        #expect(event?.nextPhase == .shortBreak)
        #expect(engine.phase == .shortBreak)
        #expect(engine.isIdle)
    }

    @Test("Reset returns current phase to idle without losing cycle progress")
    func resetPreservesPhaseAndCycle() {
        var engine = PomodoroEngine(
            settings: .default,
            phase: .shortBreak,
            status: .idle,
            completedFocusSessionsInCycle: 2
        )
        engine.start(at: epoch)
        engine.reset()

        #expect(engine.isIdle)
        #expect(engine.phase == .shortBreak)
        #expect(engine.completedFocusSessionsInCycle == 2)
        #expect(engine.formattedTime(at: epoch.addingTimeInterval(100)) == "05:00")

        engine.resetCycle()
        #expect(engine.isIdle)
        #expect(engine.phase == .focus)
        #expect(engine.completedFocusSessionsInCycle == 0)
    }

    @Test("Phase ordering and short titles match compact 3-mode selector labels")
    func phaseShortTitles() {
        #expect(PomodoroPhase.allCases == [.focus, .shortBreak, .longBreak])
        #expect(PomodoroPhase.focus.shortTitle == "Focus")
        #expect(PomodoroPhase.shortBreak.shortTitle == "Short")
        #expect(PomodoroPhase.longBreak.shortTitle == "Long")
    }

    @Test("Select phase switches directly from idle, running, and paused states without auto-starting")
    func selectPhaseFromAllStates() {
        let customSettings = PomodoroSettings(
            focusMinutes: 30,
            shortBreakMinutes: 7,
            longBreakMinutes: 20,
            autoStartNextPhase: true
        )
        var engine = PomodoroEngine(settings: customSettings)

        // Idle Focus -> Long Break directly
        engine.selectPhase(.longBreak)
        #expect(engine.phase == .longBreak)
        #expect(engine.isIdle)
        #expect(engine.formattedTime(at: epoch) == "20:00")
        #expect(engine.progress(at: epoch) == 0)
        #expect(engine.nextTickDelay(at: epoch) == nil)
        #expect(engine.completedFocusSessionsInCycle == 0)

        // Running Long Break -> Short Break stops countdown and resets to Short Break duration
        engine.start(at: epoch)
        let partway = epoch.addingTimeInterval(180)
        #expect(engine.isRunning)
        engine.selectPhase(.shortBreak)
        #expect(engine.phase == .shortBreak)
        #expect(engine.isIdle)
        #expect(engine.formattedTime(at: partway) == "07:00")
        #expect(engine.progress(at: partway) == 0)
        #expect(engine.nextTickDelay(at: partway) == nil)

        // Paused Short Break -> Focus clears paused state and sets Focus duration
        engine.start(at: partway)
        _ = engine.pause(at: partway.addingTimeInterval(60))
        #expect(engine.isPaused)
        engine.selectPhase(.focus)
        #expect(engine.phase == .focus)
        #expect(engine.isIdle)
        #expect(engine.formattedTime(at: partway.addingTimeInterval(60)) == "30:00")
        #expect(engine.progress(at: partway.addingTimeInterval(60)) == 0)

        // Running Focus -> Short Break does not credit incomplete focus session
        engine.start(at: partway)
        engine.selectPhase(.shortBreak)
        #expect(engine.phase == .shortBreak)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)

        // Switching phase while running past endDate cancels overdue timer without firing completion
        var overdueEngine = PomodoroEngine()
        overdueEngine.start(at: epoch)
        let pastEnd = epoch.addingTimeInterval(25 * 60 + 10)
        overdueEngine.selectPhase(.longBreak)
        #expect(overdueEngine.phase == .longBreak)
        #expect(overdueEngine.isIdle)
        #expect(overdueEngine.completedFocusSessionsInCycle == 0)
        #expect(overdueEngine.reconcile(at: pastEnd) == nil)
    }

    @Test("Selecting the already-active phase is a no-op while idle, running, or paused")
    func selectSamePhaseIsNoOp() {
        // Idle no-op (including earned Long Break with full cycle count)
        var idleEngine = PomodoroEngine(
            settings: .default,
            phase: .longBreak,
            status: .idle,
            completedFocusSessionsInCycle: 4
        )
        let idleSnapshot = idleEngine
        idleEngine.selectPhase(.longBreak)
        #expect(idleEngine == idleSnapshot)

        // Running no-op preserves active countdown, endDate, and progress
        var runningEngine = PomodoroEngine()
        runningEngine.start(at: epoch)
        let checkTime = epoch.addingTimeInterval(300)
        let runningSnapshot = runningEngine
        runningEngine.selectPhase(.focus)
        #expect(runningEngine == runningSnapshot)
        #expect(runningEngine.isRunning)
        #expect(runningEngine.formattedTime(at: checkTime) == "20:00")
        #expect(abs(runningEngine.progress(at: checkTime) - 0.2) < 0.0001)

        // Paused no-op preserves paused remaining time and progress
        _ = runningEngine.pause(at: checkTime)
        let pausedSnapshot = runningEngine
        runningEngine.selectPhase(.focus)
        #expect(runningEngine == pausedSnapshot)
        #expect(runningEngine.isPaused)
        #expect(runningEngine.formattedTime(at: checkTime) == "20:00")
        #expect(abs(runningEngine.progress(at: checkTime) - 0.2) < 0.0001)
    }

    @Test("Select phase preserves natural 4-session Pomodoro completion cadence")
    func selectPhasePreservesNaturalCycleCadence() {
        var engine = PomodoroEngine(
            settings: PomodoroSettings(
                focusMinutes: 25,
                shortBreakMinutes: 5,
                longBreakMinutes: 15,
                sessionsPerCycle: 4
            ),
            phase: .focus,
            status: .idle,
            completedFocusSessionsInCycle: 2
        )

        // Mid-cycle mode switches preserve cycle progress
        engine.selectPhase(.longBreak)
        #expect(engine.phase == .longBreak)
        #expect(engine.completedFocusSessionsInCycle == 2)

        engine.selectPhase(.shortBreak)
        #expect(engine.phase == .shortBreak)
        #expect(engine.completedFocusSessionsInCycle == 2)

        engine.selectPhase(.focus)
        #expect(engine.phase == .focus)
        #expect(engine.completedFocusSessionsInCycle == 2)

        // Natural 3rd Focus -> Short Break (3/4)
        var now = epoch
        engine.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let thirdFocus = engine.reconcile(at: now)
        #expect(thirdFocus?.completedPhase == .focus)
        #expect(thirdFocus?.nextPhase == .shortBreak)
        #expect(engine.completedFocusSessionsInCycle == 3)

        // Select Focus directly, complete 4th Focus -> Long Break (4/4)
        engine.selectPhase(.focus)
        #expect(engine.completedFocusSessionsInCycle == 3)
        engine.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let fourthFocus = engine.reconcile(at: now)
        #expect(fourthFocus?.completedPhase == .focus)
        #expect(fourthFocus?.nextPhase == .longBreak)
        #expect(engine.phase == .longBreak)
        #expect(engine.completedFocusSessionsInCycle == 4)

        // Leaving earned Long Break via selectPhase(.focus) resets cycle so next Focus is 1/4 -> Short Break
        engine.selectPhase(.focus)
        #expect(engine.phase == .focus)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)

        engine.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let freshFirstFocus = engine.reconcile(at: now)
        #expect(freshFirstFocus?.nextPhase == .shortBreak)
        #expect(engine.completedFocusSessionsInCycle == 1)

        // Leaving earned Long Break via selectPhase(.shortBreak) also resets cycle count (idle, running, paused)
        var idleLongBreak = PomodoroEngine(
            settings: .default,
            phase: .longBreak,
            status: .idle,
            completedFocusSessionsInCycle: 4
        )
        idleLongBreak.selectPhase(.shortBreak)
        #expect(idleLongBreak.phase == .shortBreak)
        #expect(idleLongBreak.isIdle)
        #expect(idleLongBreak.completedFocusSessionsInCycle == 0)

        var runningLongBreak = PomodoroEngine(
            settings: PomodoroSettings(autoStartNextPhase: true),
            phase: .longBreak,
            status: .idle,
            completedFocusSessionsInCycle: 4
        )
        runningLongBreak.start(at: epoch)
        runningLongBreak.selectPhase(.focus)
        #expect(runningLongBreak.phase == .focus)
        #expect(runningLongBreak.isIdle)
        #expect(runningLongBreak.completedFocusSessionsInCycle == 0)

        var pausedLongBreak = PomodoroEngine(
            settings: .default,
            phase: .longBreak,
            status: .idle,
            completedFocusSessionsInCycle: 4
        )
        pausedLongBreak.start(at: epoch)
        _ = pausedLongBreak.pause(at: epoch.addingTimeInterval(60))
        pausedLongBreak.selectPhase(.shortBreak)
        #expect(pausedLongBreak.phase == .shortBreak)
        #expect(pausedLongBreak.isIdle)
        #expect(pausedLongBreak.completedFocusSessionsInCycle == 0)
    }

    @Test("Skip phase cycles through Focus -> Short Break -> Long Break -> Focus without crediting incomplete focus sessions")
    func skipPhaseCyclesAllThreePhases() {
        #expect(PomodoroPhase.focus.nextSkipPhase == .shortBreak)
        #expect(PomodoroPhase.shortBreak.nextSkipPhase == .longBreak)
        #expect(PomodoroPhase.longBreak.nextSkipPhase == .focus)

        var engine = PomodoroEngine()
        engine.start(at: epoch)

        // Running Focus -> idle Short Break (0 completed)
        engine.skipPhase()
        #expect(engine.phase == .shortBreak)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)
        #expect(engine.formattedTime(at: epoch) == "05:00")

        // Paused Short Break -> idle Long Break (still 0 completed)
        engine.start(at: epoch)
        _ = engine.pause(at: epoch.addingTimeInterval(30))
        engine.skipPhase()
        #expect(engine.phase == .longBreak)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)
        #expect(engine.formattedTime(at: epoch) == "15:00")

        // Idle Long Break -> idle Focus (still 0 completed)
        engine.skipPhase()
        #expect(engine.phase == .focus)
        #expect(engine.isIdle)
        #expect(engine.completedFocusSessionsInCycle == 0)
        #expect(engine.formattedTime(at: epoch) == "25:00")

        // Manual skip always settles into idle even when autoStartNextPhase is enabled
        var autoStartEngine = PomodoroEngine(settings: PomodoroSettings(autoStartNextPhase: true))
        autoStartEngine.start(at: epoch)
        autoStartEngine.skipPhase()
        #expect(autoStartEngine.phase == .shortBreak)
        #expect(autoStartEngine.isIdle)
    }

    @Test("Mid-cycle manual skip preserves session progress while skipping an earned long break resets the cycle")
    func skipPhaseSessionCounterSemantics() {
        // Mid-cycle from Focus (2 of 4 completed): full 3-phase skip cycle preserves 2/4 progress
        var midCycle = PomodoroEngine(
            settings: .default,
            phase: .focus,
            status: .idle,
            completedFocusSessionsInCycle: 2
        )
        midCycle.skipPhase()
        #expect(midCycle.phase == .shortBreak)
        #expect(midCycle.completedFocusSessionsInCycle == 2)

        midCycle.skipPhase()
        #expect(midCycle.phase == .longBreak)
        #expect(midCycle.completedFocusSessionsInCycle == 2)

        midCycle.skipPhase()
        #expect(midCycle.phase == .focus)
        #expect(midCycle.completedFocusSessionsInCycle == 2)

        // Completing the next two Focus sessions naturally still follows 3 -> Short Break, 4 -> Long Break
        var now = epoch
        midCycle.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let thirdFocus = midCycle.reconcile(at: now)
        #expect(thirdFocus?.nextPhase == .shortBreak)
        #expect(midCycle.completedFocusSessionsInCycle == 3)

        // Skip short break -> long break -> focus (still 3/4)
        midCycle.skipPhase()
        midCycle.skipPhase()
        #expect(midCycle.phase == .focus)
        #expect(midCycle.completedFocusSessionsInCycle == 3)

        // 4th natural Focus reaches Long Break with 4/4
        midCycle.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let fourthFocus = midCycle.reconcile(at: now)
        #expect(fourthFocus?.nextPhase == .longBreak)
        #expect(midCycle.phase == .longBreak)
        #expect(midCycle.completedFocusSessionsInCycle == 4)

        // Skipping earned Long Break resets cycle count to 0 so the next Focus is 1/4 -> Short Break
        midCycle.skipPhase()
        #expect(midCycle.phase == .focus)
        #expect(midCycle.isIdle)
        #expect(midCycle.completedFocusSessionsInCycle == 0)

        midCycle.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let nextCycleFirstFocus = midCycle.reconcile(at: now)
        #expect(nextCycleFirstFocus?.nextPhase == .shortBreak)
        #expect(midCycle.completedFocusSessionsInCycle == 1)

        // Skipping to Long Break mid-cycle and completing it naturally resets the cycle to 0/4 Focus
        var earlyLongBreak = PomodoroEngine(
            settings: .default,
            phase: .shortBreak,
            status: .idle,
            completedFocusSessionsInCycle: 2
        )
        earlyLongBreak.skipPhase()
        #expect(earlyLongBreak.phase == .longBreak)
        #expect(earlyLongBreak.completedFocusSessionsInCycle == 2)

        earlyLongBreak.start(at: epoch)
        let completedEarlyLongBreak = earlyLongBreak.reconcile(at: epoch.addingTimeInterval(15 * 60))
        #expect(completedEarlyLongBreak?.completedPhase == .longBreak)
        #expect(completedEarlyLongBreak?.nextPhase == .focus)
        #expect(earlyLongBreak.phase == .focus)
        #expect(earlyLongBreak.completedFocusSessionsInCycle == 0)

        // Reducing sessionsPerCycle mid-cycle clamps count; skipping past Long Break resets cleanly to 0
        var reducedCycle = PomodoroEngine(
            settings: PomodoroSettings(sessionsPerCycle: 4),
            phase: .longBreak,
            status: .idle,
            completedFocusSessionsInCycle: 3
        )
        reducedCycle.updateSettings(PomodoroSettings(sessionsPerCycle: 2))
        #expect(reducedCycle.completedFocusSessionsInCycle == 2)
        reducedCycle.skipPhase()
        #expect(reducedCycle.phase == .focus)
        #expect(reducedCycle.completedFocusSessionsInCycle == 0)
    }

    @Test("Full 4-session Pomodoro cadence transitions Focus -> Short Break -> Long Break -> Focus")
    func fullPomodoroCadence() {
        var engine = PomodoroEngine(settings: PomodoroSettings(
            focusMinutes: 25,
            shortBreakMinutes: 5,
            longBreakMinutes: 15,
            sessionsPerCycle: 4,
            autoStartNextPhase: false
        ))
        var now = epoch

        for session in 1...3 {
            #expect(engine.phase == .focus)
            engine.start(at: now)
            now = now.addingTimeInterval(25 * 60)

            let focusEvent = engine.reconcile(at: now)
            #expect(focusEvent?.completedPhase == .focus)
            #expect(focusEvent?.nextPhase == .shortBreak)
            #expect(focusEvent?.completedFocusSessionsInCycle == session)
            #expect(engine.phase == .shortBreak)
            #expect(engine.isIdle)

            engine.start(at: now)
            now = now.addingTimeInterval(5 * 60)

            let breakEvent = engine.reconcile(at: now)
            #expect(breakEvent?.completedPhase == .shortBreak)
            #expect(breakEvent?.nextPhase == .focus)
            #expect(engine.phase == .focus)
            #expect(engine.isIdle)
        }

        // 4th focus session leads to Long Break
        engine.start(at: now)
        now = now.addingTimeInterval(25 * 60)
        let fourthFocus = engine.reconcile(at: now)
        #expect(fourthFocus?.completedPhase == .focus)
        #expect(fourthFocus?.nextPhase == .longBreak)
        #expect(fourthFocus?.completedFocusSessionsInCycle == 4)
        #expect(engine.phase == .longBreak)
        #expect(engine.formattedTime(at: now) == "15:00")

        // Completing Long Break resets cycle back to 0 and Focus
        engine.start(at: now)
        now = now.addingTimeInterval(15 * 60)
        let longBreakEvent = engine.reconcile(at: now)
        #expect(longBreakEvent?.completedPhase == .longBreak)
        #expect(longBreakEvent?.nextPhase == .focus)
        #expect(longBreakEvent?.completedFocusSessionsInCycle == 0)
        #expect(engine.phase == .focus)
        #expect(engine.completedFocusSessionsInCycle == 0)
    }

    @Test("Sleep/wake far past endDate triggers single completion and guards against duplicates")
    func sleepWakePastEndDateSingleCompletion() {
        var engine = PomodoroEngine(settings: PomodoroSettings(autoStartNextPhase: false))
        engine.start(at: epoch)

        // Mac sleeps and wakes 2 hours after start (95 minutes overdue)
        let wakeTime = epoch.addingTimeInterval(2 * 3600)
        let first = engine.reconcile(at: wakeTime)
        let second = engine.reconcile(at: wakeTime)
        let third = engine.reconcile(at: wakeTime.addingTimeInterval(5))

        #expect(first != nil)
        #expect(first?.completedPhase == .focus)
        #expect(first?.nextPhase == .shortBreak)
        #expect(first?.autoStartedNextPhase == false)
        #expect(abs((first?.overdueInterval ?? 0) - (95 * 60)) < 0.001)
        #expect(second == nil)
        #expect(third == nil)
        #expect(engine.phase == .shortBreak)
        #expect(engine.isIdle)
    }

    @Test("Auto-start next phase starts timely completions and stays idle after long sleep")
    func autoStartTimelyVsLongSleep() {
        var timely = PomodoroEngine(settings: PomodoroSettings(autoStartNextPhase: true))
        timely.start(at: epoch)

        let justPastEnd = epoch.addingTimeInterval(25 * 60 + 0.01)
        let timelyEvent = timely.reconcile(at: justPastEnd)
        #expect(timelyEvent?.autoStartedNextPhase == true)
        #expect(timely.phase == .shortBreak)
        #expect(timely.isRunning)
        #expect(timely.formattedTime(at: justPastEnd) == "05:00")
        // Duplicate reconcile immediately after auto-start must not re-fire
        #expect(timely.reconcile(at: justPastEnd) == nil)

        var slept = PomodoroEngine(settings: PomodoroSettings(autoStartNextPhase: true))
        slept.start(at: epoch)

        // Wake 10 minutes past endDate (> 60s grace window)
        let lateWake = epoch.addingTimeInterval(25 * 60 + 600)
        let lateEvent = slept.reconcile(at: lateWake)
        #expect(lateEvent?.completedPhase == .focus)
        #expect(lateEvent?.nextPhase == .shortBreak)
        #expect(lateEvent?.autoStartedNextPhase == false)
        #expect(slept.phase == .shortBreak)
        #expect(slept.isIdle)
        #expect(slept.reconcile(at: lateWake) == nil)
    }

    @Test("Updating settings reflects immediately when idle and preserves active countdown and progress when running")
    func updateSettingsBehavior() {
        var engine = PomodoroEngine()
        engine.updateSettings(PomodoroSettings(focusMinutes: 30, shortBreakMinutes: 7, longBreakMinutes: 20))
        #expect(engine.formattedTime(at: epoch) == "30:00")

        // Start 30m timer, advance 15m (50% progress), then lower focus setting to 10m
        engine.start(at: epoch)
        let midpoint = epoch.addingTimeInterval(15 * 60)
        engine.updateSettings(PomodoroSettings(focusMinutes: 10))
        #expect(engine.formattedTime(at: midpoint) == "15:00")
        #expect(abs(engine.progress(at: midpoint) - 0.5) < 0.0001)

        // Reset picks up the new 10m duration
        engine.reset()
        #expect(engine.formattedTime(at: midpoint) == "10:00")
        #expect(engine.progress(at: midpoint) == 0)
    }

    @Test("Backwards clock jump clamps remaining time to active session duration")
    func backwardsClockJumpClamped() {
        var engine = PomodoroEngine()
        engine.start(at: epoch)

        let earlierClock = epoch.addingTimeInterval(-3600)
        #expect(engine.remainingTime(at: earlierClock) == 1500)
        #expect(engine.formattedTime(at: earlierClock) == "25:00")
        #expect(engine.progress(at: earlierClock) == 0)

        // Pausing during a backwards clock jump must not bake inflated duration into paused state
        let event = engine.pause(at: earlierClock)
        #expect(event == nil)
        #expect(engine.remainingTime(at: earlierClock) == 1500)
        #expect(engine.formattedTime(at: earlierClock) == "25:00")
    }

    @Test("Reducing sessionsPerCycle mid-cycle preserves completedFocusSessionsInCycle invariant")
    func reducedSessionsPerCycleClampsOnCompletion() {
        var engine = PomodoroEngine(
            settings: PomodoroSettings(sessionsPerCycle: 4),
            phase: .focus,
            status: .idle,
            completedFocusSessionsInCycle: 3
        )
        engine.updateSettings(PomodoroSettings(sessionsPerCycle: 2))
        #expect(engine.completedFocusSessionsInCycle == 2)

        engine.start(at: epoch)
        let event = engine.reconcile(at: epoch.addingTimeInterval(25 * 60))
        #expect(event?.nextPhase == .longBreak)
        #expect(engine.completedFocusSessionsInCycle == 2)
        #expect(engine.completedFocusSessionsInCycle <= engine.settings.sessionsPerCycle)
    }
}

@Suite("PomodoroSettings & Persistence")
struct PomodoroSettingsTests {
    @Test("Clamps out-of-range settings safely")
    func clampsInvalidValues() {
        let clampedLow = PomodoroSettings(
            focusMinutes: 0,
            shortBreakMinutes: -5,
            longBreakMinutes: 0,
            sessionsPerCycle: 1
        )
        #expect(clampedLow.focusMinutes == 1)
        #expect(clampedLow.shortBreakMinutes == 1)
        #expect(clampedLow.longBreakMinutes == 1)
        #expect(clampedLow.sessionsPerCycle == 2)

        let clampedHigh = PomodoroSettings(
            focusMinutes: 999,
            shortBreakMinutes: 999,
            longBreakMinutes: 999,
            sessionsPerCycle: 99
        )
        #expect(clampedHigh.focusMinutes == 120)
        #expect(clampedHigh.shortBreakMinutes == 60)
        #expect(clampedHigh.longBreakMinutes == 90)
        #expect(clampedHigh.sessionsPerCycle == 8)
    }

    @Test("Persists and loads settings cleanly in UserDefaults")
    func userDefaultsRoundTrip() {
        let suiteName = "com.brettsmith.pomo.tests.\(UUID().uuidString)"
        let store = UserDefaultsSettingsStore(suiteName: suiteName)
        defer {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        // Empty store falls back to default
        #expect(store.load() == .default)

        let custom = PomodoroSettings(
            focusMinutes: 50,
            shortBreakMinutes: 10,
            longBreakMinutes: 25,
            sessionsPerCycle: 4,
            soundEnabled: false,
            notificationsEnabled: false,
            autoStartNextPhase: true
        )
        store.save(custom)
        #expect(store.load() == custom)

        // Corrupt payload falls back safely to default
        UserDefaults(suiteName: suiteName)?.set(Data("not-json".utf8), forKey: UserDefaultsSettingsStore.defaultStorageKey)
        #expect(store.load() == .default)
    }
}

@Suite("NotificationAuthorizationState")
struct NotificationAuthorizationStateTests {
    @Test("Only authorized and provisional states can deliver notifications")
    func deliveryEligibility() {
        #expect(NotificationAuthorizationState.authorized.canDeliverNotifications)
        #expect(NotificationAuthorizationState.provisional.canDeliverNotifications)
        #expect(!NotificationAuthorizationState.notDetermined.canDeliverNotifications)
        #expect(!NotificationAuthorizationState.denied.canDeliverNotifications)
        #expect(!NotificationAuthorizationState.unavailable.canDeliverNotifications)
    }

    @Test("Denied guidance only shows when in-app notifications are enabled and macOS status is denied")
    func deniedGuidanceVisibility() {
        #expect(NotificationAuthorizationState.denied.showsDeniedGuidance(notificationsEnabled: true))
        #expect(!NotificationAuthorizationState.denied.showsDeniedGuidance(notificationsEnabled: false))

        for state: NotificationAuthorizationState in [.unavailable, .notDetermined, .authorized, .provisional] {
            #expect(!state.showsDeniedGuidance(notificationsEnabled: true))
            #expect(!state.showsDeniedGuidance(notificationsEnabled: false))
        }
    }

    @Test("Timer start prompts only when notDetermined and never opens System Settings unexpectedly")
    func timerStartAction() {
        #expect(NotificationAuthorizationState.notDetermined.timerStartAction == .requestAuthorization)
        #expect(NotificationAuthorizationState.denied.timerStartAction == .none)
        #expect(NotificationAuthorizationState.authorized.timerStartAction == .none)
        #expect(NotificationAuthorizationState.provisional.timerStartAction == .none)
        #expect(NotificationAuthorizationState.unavailable.timerStartAction == .none)
    }

    @Test("Enabling Notifications toggle prompts when notDetermined and opens System Settings when denied")
    func enableToggleAction() {
        #expect(NotificationAuthorizationState.notDetermined.enableToggleAction == .requestAuthorization)
        #expect(NotificationAuthorizationState.denied.enableToggleAction == .openSystemSettings)
        #expect(NotificationAuthorizationState.authorized.enableToggleAction == .none)
        #expect(NotificationAuthorizationState.provisional.enableToggleAction == .none)
        #expect(NotificationAuthorizationState.unavailable.enableToggleAction == .none)
    }
}
