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
                    navigationState: navigationState,
                    onOpenSettings: {
                        controller.refreshLaunchAtLoginStatus()
                        controller.refreshNotificationAuthorizationStatus()
                        navigationState.hoveredPhase = nil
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
    let navigationState: PopoverNavigationState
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
            }
            .padding(.vertical, 2)

            PhaseSelectorView(
                selectedPhase: controller.phase,
                accentColor: accentColor,
                navigationState: navigationState,
                onSelect: controller.selectPhase
            )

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

private struct PhaseSelectorView: View {
    let selectedPhase: PomodoroPhase
    let accentColor: Color
    let navigationState: PopoverNavigationState
    let onSelect: (PomodoroPhase) -> Void

    @Namespace private var selectionNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var highContrast: Bool {
        colorSchemeContrast == .increased
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PomodoroPhase.allCases, id: \.self) { phase in
                segmentButton(for: phase)
                    .matchedGeometryEffect(id: phase, in: selectionNamespace, isSource: true)
            }
        }
        .background {
            selectedPillBackground
                .matchedGeometryEffect(id: selectedPhase, in: selectionNamespace, isSource: false)
        }
        .padding(3)
        .background(
            Capsule()
                .fill(.quaternary.opacity(highContrast ? 1.0 : (colorScheme == .dark ? 0.9 : 0.85)))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    .primary.opacity(highContrast ? 0.35 : (colorScheme == .dark ? 0.1 : 0.08)),
                    lineWidth: highContrast ? 1 : 0.5
                )
        )
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0),
            value: selectedPhase
        )
        .onKeyPress(.leftArrow) {
            moveSelection(by: -1)
        }
        .onKeyPress(.rightArrow) {
            moveSelection(by: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timer mode")
    }

    private func segmentButton(for phase: PomodoroPhase) -> some View {
        let isSelected = phase == selectedPhase
        let isHovered = navigationState.hoveredPhase == phase && !isSelected

        return Button {
            onSelect(phase)
        } label: {
            Text(phase.shortTitle)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(segmentForeground(isSelected: isSelected, isHovered: isHovered))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .background {
                    if isHovered {
                        Capsule()
                            .fill(
                                .primary.opacity(
                                    highContrast
                                        ? (colorScheme == .dark ? 0.14 : 0.1)
                                        : (colorScheme == .dark ? 0.06 : 0.045)
                                )
                            )
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PhaseSegmentButtonStyle(isSelected: isSelected, colorScheme: colorScheme))
        .contentShape(.focusEffect, Capsule())
        .onKeyPress(.return) {
            onSelect(phase)
            return .handled
        }
        .onHover { hovering in
            if hovering {
                navigationState.hoveredPhase = phase
            } else if navigationState.hoveredPhase == phase {
                navigationState.hoveredPhase = nil
            }
        }
        .help(isSelected ? "\(phase.title) (Current)" : "Switch to \(phase.title)")
        .accessibilityLabel(phase.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func moveSelection(by delta: Int) -> KeyPress.Result {
        let phases = PomodoroPhase.allCases
        guard let currentIndex = phases.firstIndex(of: selectedPhase) else { return .ignored }
        let targetIndex = currentIndex + delta
        guard phases.indices.contains(targetIndex) else { return .handled }
        onSelect(phases[targetIndex])
        return .handled
    }

    @ViewBuilder
    private var selectedPillBackground: some View {
        let borderWidth: CGFloat = highContrast ? 1 : 0.75
        if colorScheme == .dark {
            Capsule()
                .fill(accentColor.opacity(highContrast ? 0.36 : 0.28))
                .overlay(
                    Capsule()
                        .strokeBorder(accentColor.opacity(highContrast ? 0.7 : 0.45), lineWidth: borderWidth)
                )
        } else {
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    Capsule()
                        .fill(accentColor.opacity(highContrast ? 0.2 : 0.14))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(accentColor.opacity(highContrast ? 0.6 : 0.35), lineWidth: borderWidth)
                )
                .shadow(color: .black.opacity(0.08), radius: 1.5, x: 0, y: 0.5)
        }
    }

    private func segmentForeground(isSelected: Bool, isHovered: Bool) -> AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(.primary)
        } else if isHovered {
            return AnyShapeStyle(.primary.opacity(0.8))
        } else {
            return AnyShapeStyle(.secondary)
        }
    }
}

private struct PhaseSegmentButtonStyle: ButtonStyle {
    let isSelected: Bool
    let colorScheme: ColorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed && !isSelected {
                    Capsule()
                        .fill(.primary.opacity(colorScheme == .dark ? 0.1 : 0.08))
                }
            }
            .opacity(configuration.isPressed && !isSelected ? 0.85 : 1)
    }
}

private struct SettingsPopoverView: View {
    let controller: PomodoroController
    let onBack: () -> Void
    let onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var highContrast: Bool {
        colorSchemeContrast == .increased
    }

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

                VStack(alignment: .leading, spacing: 6) {
                    toggleRow(
                        title: "Notifications",
                        isOn: Binding(
                            get: { controller.settings.notificationsEnabled },
                            set: { value in controller.updateSettings { $0.notificationsEnabled = value } }
                        )
                    )
                    .accessibilityHint(
                        controller.showsDeniedNotificationsGuidance
                            ? "Notifications are off in macOS Settings"
                            : ""
                    )

                    if controller.showsDeniedNotificationsGuidance {
                        notificationDeniedCallout
                    }
                }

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

    private var notificationDeniedCallout: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: "bell.slash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(highContrast ? Color.primary : Color.orange)
                .accessibilityHidden(true)

            Text("Off in macOS Settings")
                .font(.caption)
                .foregroundStyle(highContrast ? .primary : .secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Open Settings") {
                controller.openNotificationSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .help("Open macOS Notification Settings")
            .accessibilityLabel("Open macOS Notification Settings")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(.quaternary.opacity(highContrast ? 1.0 : (colorScheme == .dark ? 0.75 : 0.7)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(
                    .primary.opacity(highContrast ? 0.35 : (colorScheme == .dark ? 0.12 : 0.1)),
                    lineWidth: highContrast ? 1 : 0.5
                )
        )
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
