import AppKit
import ConveyorCore

/// The status item and its menu. Nothing else in the app is visible.
final class MenuBarController: NSObject, NSMenuDelegate {
    private let core: AppCore
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var trustItem: NSMenuItem?
    private var settingsController: SettingsWindowController?
    private var aboutPanelShown = false

    init(core: AppCore) {
        self.core = core
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        menu.delegate = self
        statusItem.menu = menu
        applyIcon()
    }

    func refresh() {
        applyIcon()
        statusItem.button?.toolTip = core.isEnabled
            ? "Conveyor — \(core.managedWindowCount) window\(core.managedWindowCount == 1 ? "" : "s") on the strip"
            : "Conveyor — paused"
    }

    private func applyIcon() {
        let name = core.isEnabled ? "rectangle.split.3x1.fill" : "rectangle.split.3x1"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Conveyor")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.appearsDisabled = !core.isEnabled
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let title = NSMenuItem(title: core.isEnabled ? "Conveyor is on" : "Conveyor is paused", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)

        if !Accessibility.isTrusted {
            let grant = NSMenuItem(title: "Grant Accessibility access…", action: #selector(grantAccess), keyEquivalent: "")
            grant.target = self
            grant.image = NSImage(systemSymbolName: "exclamationmark.shield", accessibilityDescription: nil)
            menu.addItem(grant)
        }

        menu.addItem(.separator())

        let toggle = NSMenuItem(
            title: core.isEnabled ? "Pause Conveyor" : "Start Conveyor",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggle.target = self
        menu.addItem(toggle)

        menu.addItem(.separator())

        addAction("Next window", "⌃⌥→", #selector(nextWindow))
        addAction("Previous window", "⌃⌥←", #selector(previousWindow))
        addAction("Wider", "⌃⌥↑", #selector(wider))
        addAction("Narrower", "⌃⌥↓", #selector(narrower))
        addAction("Full width", "⌃⌥F", #selector(fullWidth))
        addAction("Centre this window", "⌃⌥0", #selector(recenter))

        menu.addItem(.separator())

        addAction("Restore original positions", "⇧⌃⌥R", #selector(restore))
        addAction("Scan windows again", "⌃⌥R", #selector(rescan))

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let about = NSMenuItem(title: "About Conveyor", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Conveyor", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func addAction(_ title: String, _ shortcut: String, _ selector: Selector) {
        let item = NSMenuItem(title: "\(title)    \(shortcut)", action: selector, keyEquivalent: "")
        item.target = self
        item.isEnabled = core.isEnabled
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func grantAccess() {
        Accessibility.promptForTrust()
        Accessibility.openAccessibilitySettings()
    }

    @objc private func toggleEnabled() {
        core.setEnabled(!core.isEnabled)
        refresh()
    }

    @objc private func nextWindow() { core.step(1) }
    @objc private func previousWindow() { core.step(-1) }
    @objc private func wider() { core.adjustWidth(wider: true) }
    @objc private func narrower() { core.adjustWidth(wider: false) }
    @objc private func fullWidth() { core.setFocusedWidth(.full) }
    @objc private func recenter() { core.recenter() }
    @objc private func restore() { core.restorePositions() }
    @objc private func rescan() { core.reconcile() }

    @objc private func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController(core: core)
        }
        settingsController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: "A scrolling window manager for macOS.\nFree and open source under the MIT licence.",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            .applicationName: "Conveyor",
            .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0",
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
