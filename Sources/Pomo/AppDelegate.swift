import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PomodoroController?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let controller = PomodoroController()
        let statusBarController = StatusBarController(controller: controller)

        self.controller = controller
        self.statusBarController = statusBarController
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBarController?.teardown()
        statusBarController = nil
        controller?.shutdown()
        controller = nil
    }
}
