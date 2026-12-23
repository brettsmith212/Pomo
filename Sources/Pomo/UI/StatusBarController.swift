import AppKit
import PomoCore
import SwiftUI

@MainActor
@Observable
final class PopoverNavigationState {
    var showingSettings = false
    var hoveredPhase: PomodoroPhase?
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private static let menuBarFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    private static let iconCanvasSize = NSSize(width: 16, height: 16)

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let controller: PomodoroController
    private let navigationState = PopoverNavigationState()

    private let idleImage: NSImage?
    private let focusImage: NSImage?
    private let breakImage: NSImage?
    private let pausedImage: NSImage?

    nonisolated(unsafe) private var outsideClickMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?
    nonisolated(unsafe) private var resignActiveObserver: (any NSObjectProtocol)?

    init(controller: PomodoroController) {
        self.controller = controller
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()

        self.idleImage = Self.makeFixedSymbolImage(named: "timer", weight: .regular)
        self.focusImage = Self.makeFixedSymbolImage(named: "timer", weight: .medium)
        self.breakImage = Self.makeFixedSymbolImage(named: "cup.and.saucer", weight: .medium)
        self.pausedImage = Self.makeFixedSymbolImage(named: "pause.fill", weight: .medium)

        super.init()

        configureStatusItem()
        configurePopover()

        controller.onPresentationChange = { [weak self] presentation in
            self?.apply(presentation)
        }
        apply(controller.statusBarPresentation)
    }

    deinit {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func teardown() {
        removePopoverDismissMonitors()
        if popover.isShown {
            popover.close()
        }
        controller.onPresentationChange = nil
        statusItem.button?.target = nil
        statusItem.button?.action = nil
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Configuration

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    private func configurePopover() {
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self

        let rootView = PopoverRootView(
            controller: controller,
            navigationState: navigationState,
            onQuit: { NSApp.terminate(nil) }
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
    }

    // MARK: - Rendering

    private func apply(_ presentation: StatusBarPresentation) {
        guard let button = statusItem.button else { return }

        if presentation.isIdle {
            button.image = idleImage
            button.imagePosition = .imageOnly
            button.attributedTitle = NSAttributedString()
            button.appearsDisabled = false
            button.toolTip = "Pomo — \(presentation.phase.title)"
            button.setAccessibilityLabel("Pomo, \(presentation.phase.title), idle")
            return
        }

        let symbolImage: NSImage?
        if presentation.isPaused {
            symbolImage = pausedImage
        } else {
            symbolImage = presentation.phase.isBreak ? breakImage : focusImage
        }

        let title = NSAttributedString(
            string: " \(presentation.formattedTime)",
            attributes: [.font: Self.menuBarFont]
        )

        button.image = symbolImage
        button.imagePosition = .imageLeading
        button.attributedTitle = title
        button.appearsDisabled = presentation.isPaused

        let stateLabel = presentation.isPaused ? "Paused" : "Running"
        button.toolTip = "Pomo — \(presentation.phase.title) (\(stateLabel): \(presentation.formattedTime))"
        button.setAccessibilityLabel(
            "Pomo, \(presentation.phase.title), \(stateLabel), \(presentation.formattedTime) remaining"
        )
    }

    /// Centers each SF Symbol into a fixed-width template canvas so state icon transitions
    /// (Focus / Break / Paused) never shift neighboring menu bar items horizontally.
    private static func makeFixedSymbolImage(named name: String, weight: NSFont.Weight) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: weight)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "Pomo")?
            .withSymbolConfiguration(config)
        else {
            return nil
        }

        let canvas = iconCanvasSize
        let image = NSImage(size: canvas, flipped: false) { bounds in
            let symbolSize = symbol.size
            let scale = min(1, min(bounds.width / max(symbolSize.width, 1), bounds.height / max(symbolSize.height, 1)))
            let drawSize = NSSize(width: symbolSize.width * scale, height: symbolSize.height * scale)
            let drawRect = NSRect(
                x: (bounds.width - drawSize.width) / 2,
                y: (bounds.height - drawSize.height) / 2,
                width: drawSize.width,
                height: drawSize.height
            )
            symbol.draw(in: drawRect)
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Interactions

    @objc
    private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(relativeTo: sender)
            return
        }

        let isContextClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))

        if isContextClick {
            closePopover()
            showContextMenu(from: sender)
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover(relativeTo: button)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        controller.reconcileNow()
        controller.refreshNotificationAuthorizationStatus()
        navigationState.showingSettings = false
        navigationState.hoveredPhase = nil

        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installPopoverDismissMonitors()
    }

    private func closePopover() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        controller.reconcileNow()

        let menu = NSMenu()
        menu.autoenablesItems = false

        let toggleTitle: String
        if controller.isRunning {
            toggleTitle = "Pause"
        } else if controller.isPaused {
            toggleTitle = "Resume"
        } else {
            toggleTitle = "Start \(controller.phase.title)"
        }
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleStartPause), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let resetItem = NSMenuItem(title: "Reset", action: #selector(menuReset), keyEquivalent: "")
        resetItem.target = self
        resetItem.isEnabled = !controller.isIdle
        menu.addItem(resetItem)

        let skipItem = NSMenuItem(
            title: "Skip to \(controller.phase.nextSkipPhase.title)",
            action: #selector(menuSkipPhase),
            keyEquivalent: ""
        )
        skipItem.target = self
        menu.addItem(skipItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Pomo", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuToggleStartPause() {
        controller.toggleStartPause()
    }

    @objc private func menuReset() {
        controller.reset()
    }

    @objc private func menuSkipPhase() {
        controller.skipPhase()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - NSPopoverDelegate & Dismissal Handling

    func popoverDidClose(_ notification: Notification) {
        removePopoverDismissMonitors()
        navigationState.showingSettings = false
        navigationState.hoveredPhase = nil
    }

    private func installPopoverDismissMonitors() {
        removePopoverDismissMonitors()

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown else { return event }

            // Escape closes the popover
            if event.keyCode == 53 {
                self.closePopover()
                return nil
            }

            // Command-Q quits cleanly from either popover view
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "q" {
                NSApp.terminate(nil)
                return nil
            }

            return event
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closePopover()
            }
        }
    }

    private func removePopoverDismissMonitors() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
    }
}
