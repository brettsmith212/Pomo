# Pomo

A minimal, native macOS menu bar Pomodoro timer built in pure Swift with zero third-party dependencies.

## Features

- **Live, jitter-free menu bar countdown:** Native `NSStatusItem` using monospaced tabular digits (`NSFont.monospacedDigitSystemFont`) updated smoothly every second with negligible energy usage.
- **Calm visual states:** Minimal icon when idle; phase icon + `MM:SS` when running; subtle pause icon + dimmed display when paused. Menu-bar-only (`LSUIElement = true`, no Dock icon).
- **Drift-free wall-clock timing:** Tracks target `endDate` rather than accumulating timer ticks, cleanly reconciling sleep/wake (`NSWorkspace.didWakeNotification`) and system clock changes without duplicate completions.
- **Focused Pomodoro cadence:** 25 min Focus, 5 min Short Break, 15 min Long Break after 4 focus sessions — with customizable durations persisted in `UserDefaults`.
- **Native macOS polish:** Compact SwiftUI popover with Space to Start/Pause, right-click quick menu, optional macOS chime (`Glass`), optional local notifications, auto-start next phase, and Launch at Login (`SMAppService.mainApp`).

## Commands

```sh
# Run unit tests
make test

# Build and ad-hoc sign build/Pomo.app
make build

# Install Pomo.app into /Applications/
make install

# Clean build artifacts
make clean
```

## Architecture

- `Sources/PomoCore` — Pure Foundation state machine (`PomodoroEngine`), wall-clock time formatting & self-correcting tick scheduling (`TimeFormatting`), phases (`PomodoroPhase`), and `UserDefaults` settings persistence (`PomodoroSettings`).
- `Sources/Pomo` — `@MainActor` AppKit/SwiftUI shell (`PomodoroController`, `StatusBarController`, `PopoverView`, `FeedbackServices`, `AppDelegate`).
- `Tests/PomoCoreTests` — Deterministic unit tests covering countdown math, pause/resume, reset, skip, 4-session cycle cadence, sleep/wake past `endDate`, and settings persistence.
- `Packaging/` — `Info.plist` and pure-Swift `AppIcon.icns` generator.
