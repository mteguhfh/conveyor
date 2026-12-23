import AppKit

/// Boots the app: no dock icon, one status item, and a menu bar that owns the
/// whole lifetime.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let core = AppCore.shared
    private let input = InputMonitor()
    private var menuBar: MenuBarController?
    private var permissionTimer: Timer?
    private var onboardingShown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBar = MenuBarController(core: core)
        core.onChange = { [weak self] in self?.menuBar?.refresh() }
        input.core = core
        core.start()

        Log.engine("launched, pid \(ProcessInfo.processInfo.processIdentifier), trusted: \(Accessibility.isTrusted)")

        if Accessibility.isTrusted {
            if !input.start() {
                Log.input("event tap could not be created at launch")
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.showOnboarding()
            }
        }

        startPermissionWatch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        input.stop()
        core.shutdown()
        Log.engine("terminated")
    }

    /// One plain dialog, once. It explains the permission and puts the app into
    /// the Accessibility list at the moment the user opens the pane, because
    /// that is the only way macOS adds it there.
    private func showOnboarding() {
        guard !onboardingShown, !Accessibility.isTrusted else { return }
        onboardingShown = true

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Conveyor needs Accessibility access"
        alert.informativeText = """
        macOS only lets an app move other apps' windows with this permission.

        Click Open System Settings, then switch Conveyor on under \
        Privacy & Security → Accessibility. Conveyor keeps running from the \
        menu bar while it waits, and starts working the moment the switch flips.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")

        if alert.runModal() == .alertFirstButtonReturn {
            requestAccess()
        }
    }

    /// Calling the prompt API is what registers Conveyor in the Accessibility
    /// list; opening the pane alone would show an empty list.
    func requestAccess() {
        Accessibility.promptForTrust()
        Accessibility.openAccessibilitySettings()
    }

    /// Poll gently for the permission and keep the event tap alive.
    private func startPermissionWatch() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard Accessibility.isTrusted else { return }

            if !self.core.isEnabled { self.core.setEnabled(true) }
            // The tap can also disappear when macOS disables it, so this is a
            // watchdog, not only a first-run step.
            if !self.input.isRunning {
                let started = self.input.start()
                Log.input("tap \(started ? "started" : "still unavailable")")
                self.menuBar?.refresh()
            }
        }
        RunLoop.main.add(permissionTimer!, forMode: .common)
    }
}
