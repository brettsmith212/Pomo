import PomoCore
import SwiftUI

struct PopoverRootView: View {
    let controller: PomodoroController
    let navigationState: PopoverNavigationState
    let onQuit: () -> Void

    var body: some View {
        Group {
            if navigationState.showingSettings {
                SettingsPopoverView(
                    controller: controller,
                    onBack: { navigationState.showingSettings = false },
                    onQuit: onQuit
                )
            } else {
                TimerPopoverView(
                    controller: controller,
                    onOpenSettings: {
                        controller.refreshLaunchAtLoginStatus()
                        navigationState.showingSettings = true
                    }
                )
            }
        }
        .frame(width: 264)
        .padding(16)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TimerPopoverView: View {
    let controller: PomodoroController
    let onOpenSettings: () -> Void

    private var accentColor: Color {
        controller.phase.isBreak ? .teal : .red
    }

    private var primaryButtonTitle: String {
        if controller.isRunning {
            return "Pause"
        } else if controller.isPaused {
            return "Resume"
        } else {
            return "Start"
        }
    }

    private var primaryButtonSymbol: String {
        controller.isRunning ? "pause.fill" : "play.fill"
    }

    var body: some View {
        VStack(spacing: 14) {
            header

            VStack(spacing: 10) {
                Text(controller.formattedTime)
                    .font(.system(size: 50, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(controller.isPaused ? .secondary : .primary)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(controller.formattedTime) remaining")

                progressBar

                sessionDots
            }
            .padding(.vertical, 4)

            controls
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: controller.phase.isBreak ? "cup.and.saucer" : "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accentColor)

            Text(controller.phase.title)
                .font(.headline)
                .foregroundStyle(.primary)

            if controller.isPaused {
                Text("Paused")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

            Spacer()

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)

                Capsule()
                    .fill(accentColor.opacity(controller.isPaused ? 0.45 : 0.85))
                    .frame(width: max(0, proxy.size.width * controller.progress))
            }
        }
        .frame(height: 3)
        .padding(.horizontal, 12)
        .accessibilityHidden(true)
    }

    private var sessionDots: some View {
        let total = controller.settings.sessionsPerCycle
        let completed = controller.completedFocusSessionsInCycle

        return HStack(spacing: 7) {
            ForEach(0..<total, id: \.self) { index in
                if index < completed {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                } else if index == completed && controller.phase == .focus {
                    Circle()
                        .strokeBorder(accentColor, lineWidth: 1.5)
                        .frame(width: 7, height: 7)
                } else {
                    Circle()
                        .fill(.secondary.opacity(0.28))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Completed \(completed) of \(total) focus sessions in cycle"
        )
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button(action: controller.reset) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.bordered)
            .disabled(controller.isIdle)
            .help("Reset")
            .accessibilityLabel("Reset timer")

            Button(action: controller.toggleStartPause) {
                Label(primaryButtonTitle, systemImage: primaryButtonSymbol)
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accentColor)
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])

            Button(action: controller.skipPhase) {
                Image(systemName: "forward.end")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.bordered)
            .help("Skip to \(controller.phase.nextSkipPhase.title)")
            .accessibilityLabel("Skip to \(controller.phase.nextSkipPhase.title)")
        }
    }
}

private struct SettingsPopoverView: View {
    let controller: PomodoroController
    let onBack: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Settings")
                            .font(.headline)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
            }

            VStack(spacing: 8) {
                durationRow(
                    title: "Focus",
                    minutes: Binding(
                        get: { controller.settings.focusMinutes },
                        set: { value in controller.updateSettings { $0.focusMinutes = value } }
                    ),
                    range: PomodoroSettings.focusMinutesRange
                )

                durationRow(
                    title: "Short Break",
                    minutes: Binding(
                        get: { controller.settings.shortBreakMinutes },
                        set: { value in controller.updateSettings { $0.shortBreakMinutes = value } }
                    ),
                    range: PomodoroSettings.shortBreakMinutesRange
                )

                durationRow(
                    title: "Long Break",
                    minutes: Binding(
                        get: { controller.settings.longBreakMinutes },
                        set: { value in controller.updateSettings { $0.longBreakMinutes = value } }
                    ),
                    range: PomodoroSettings.longBreakMinutesRange
                )
            }

            Divider()

            VStack(spacing: 8) {
                toggleRow(
                    title: "Completion Chime",
                    isOn: Binding(
                        get: { controller.settings.soundEnabled },
                        set: { value in controller.updateSettings { $0.soundEnabled = value } }
                    )
                )

                toggleRow(
                    title: "Notifications",
                    isOn: Binding(
                        get: { controller.settings.notificationsEnabled },
                        set: { value in controller.updateSettings { $0.notificationsEnabled = value } }
                    )
                )

                toggleRow(
                    title: "Auto-Start Next",
                    isOn: Binding(
                        get: { controller.settings.autoStartNextPhase },
                        set: { value in controller.updateSettings { $0.autoStartNextPhase = value } }
                    )
                )

                toggleRow(
                    title: "Launch at Login",
                    isOn: Binding(
                        get: { controller.launchAtLoginEnabled },
                        set: { value in controller.setLaunchAtLogin(value) }
                    )
                )
                .disabled(!controller.isLaunchAtLoginAvailable)
                .help(
                    controller.isLaunchAtLoginAvailable
                        ? "Start Pomo automatically when you log in"
                        : "Available when running from the installed Pomo.app bundle"
                )
            }

            Divider()

            HStack {
                Button("Reset Cycle") {
                    controller.resetCycle()
                    onBack()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .disabled(controller.isAtFreshCycleStart)

                Spacer()

                Button("Quit Pomo", action: onQuit)
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
    }

    private func durationRow(
        title: String,
        minutes: Binding<Int>,
        range: ClosedRange<Int>
    ) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Text("\(minutes.wrappedValue) min")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 46, alignment: .trailing)
            Stepper(title, value: minutes, in: range)
                .labelsHidden()
                .controlSize(.small)
        }
    }

    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}
