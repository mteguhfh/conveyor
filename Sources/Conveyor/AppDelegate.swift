import AppKit

/// Boots the app: no dock icon, one status item, and a menu bar that owns the
/// whole lifetime.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let core = AppCore.shared
    private let input = InputMonitor()
    private var menuBar: MenuBarController?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBar = MenuBarController(core: core)
        core.onChange = { [weak self] in self?.menuBar?.refresh() }
        input.core = core
        core.start()

        tryStartInput()
        startPermissionWatch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        input.stop()
        core.shutdown()
    }

    /// The event tap needs Accessibility trust, which the user may grant while
    /// the app is running. Poll gently until it works.
    private func startPermissionWatch() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard Accessibility.isTrusted else { return }
            if !self.core.isEnabled { self.core.setEnabled(true) }
            if !self.input.isRunning {
                _ = self.input.start()
                self.menuBar?.refresh()
            }
            if self.input.isRunning, self.core.isEnabled {
                timer.invalidate()
                self.permissionTimer = nil
            }
        }
        RunLoop.main.add(permissionTimer!, forMode: .common)
    }

    private func tryStartInput() {
        if !input.start() {
            Accessibility.promptForTrust()
        }
    }
}
