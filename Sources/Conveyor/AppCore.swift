import AppKit
import ApplicationServices
import ConveyorCore

/// A window Conveyor has taken onto a strip.
struct ManagedWindow {
    let id: CGWindowID
    let element: AXUIElement
    var pid: pid_t
    var bundleID: String
    var appName: String
    /// The frame the window had before Conveyor touched it.
    var originalFrame: CGRect?
    /// The last frame Conveyor asked for, so our own moves are not mistaken for
    /// the user's.
    var lastAppliedFrame: CGRect?
}

/// The strip engine.
///
/// Everything runs on the main thread by design: the Accessibility observer,
/// the event tap and AppKit all deliver there, and window geometry is not worth
/// a second thread.
final class AppCore: NSObject {
    static let shared = AppCore()

    let settingsStore = SettingsStore()
    let widthMemory = WidthMemory()

    private(set) var windows: [CGWindowID: ManagedWindow] = [:]
    private(set) var strips: [CGDirectDisplayID: StripLayout] = [:]
    private(set) var assignments: [CGWindowID: CGDirectDisplayID] = [:]
    private(set) var displayAreas: [CGDirectDisplayID: CGRect] = [:]

    private var observers: [pid_t: AXObserver] = [:]
    private var appElements: [pid_t: AXUIElement] = [:]
    private var parked: Set<CGWindowID> = []
    private var applyingUntil: CFAbsoluteTime = 0
    private var focusWork: DispatchWorkItem?
    private var reconcileTimer: Timer?
    private var lastAdoptedCount = -1

    private(set) var isEnabled = false
    var onChange: (() -> Void)?
    var settings: ConveyorSettings { settingsStore.settings }

    // MARK: - Lifecycle

    func start() {
        refreshDisplays()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(applicationsChanged(_:)), name: name, object: nil)
        }

        setEnabled(true)
    }

    func shutdown() {
        reconcileTimer?.invalidate()
        reconcileTimer = nil
        focusWork?.cancel()
        if settings.restoreOnQuit { restorePositions() }
        detachAllObservers()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            if !Accessibility.isTrusted {
                Log.engine("enabled without accessibility; waiting for the permission")
            }
            refreshDisplays()
            reconcile()
            startReconcileTimer()
        } else {
            reconcileTimer?.invalidate()
            reconcileTimer = nil
            focusWork?.cancel()
            if settings.restoreOnQuit { restorePositions() }
            windows.removeAll()
            strips.removeAll()
            assignments.removeAll()
            parked.removeAll()
        }
        notify()
    }

    private func startReconcileTimer() {
        reconcileTimer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.reconcile()
        }
        reconcileTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func screenParametersChanged(_ notification: Notification) {
        refreshDisplays()
        reassignDisplays()
        applyAll()
        notify()
    }

    @objc private func applicationsChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular else { return }
        if notification.name == NSWorkspace.didTerminateApplicationNotification {
            detach(pid: app.processIdentifier)
        }
        // Let the app finish creating its first window before we look.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.reconcile()
        }
    }

    // MARK: - Displays

    func refreshDisplays() {
        let screens = NSScreen.screens
        guard let mainHeight = screens.first?.frame.height else { return }
        var areas: [CGDirectDisplayID: CGRect] = [:]
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let identifier = CGDirectDisplayID(number.uint32Value)
            areas[identifier] = DisplayGeometry.quartzRect(
                fromAppKit: screen.visibleFrame,
                mainDisplayHeight: mainHeight
            )
        }
        displayAreas = areas
    }

    var displayIDs: [CGDirectDisplayID] {
        displayAreas.keys.sorted()
    }

    func display(for rect: CGRect) -> CGDirectDisplayID? {
        let pairs = displayAreas.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
        guard let index = DisplayGeometry.bestMatch(for: rect, in: pairs.map(\.1)) else { return nil }
        return pairs[index].0
    }

    func displayUnderMouse() -> CGDirectDisplayID? {
        guard let mainHeight = NSScreen.screens.first?.frame.height else { return nil }
        let appKitPoint = CGRect(origin: NSEvent.mouseLocation, size: .zero)
        let point = DisplayGeometry.quartzRect(fromAppKit: appKitPoint, mainDisplayHeight: mainHeight).origin
        let pairs = displayAreas.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
        guard let index = DisplayGeometry.index(containing: point, in: pairs.map(\.1)) else { return nil }
        return pairs[index].0
    }

    /// The display the user is working on: the one holding the focused window,
    /// falling back to the one under the pointer.
    func activeDisplay() -> CGDirectDisplayID {
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let element = appElements[front],
           let focused = Accessibility.focusedWindow(of: element),
           let frame = Accessibility.frame(of: focused),
           let identifier = display(for: frame) {
            return identifier
        }
        return displayUnderMouse() ?? CGMainDisplayID()
    }

    private func reassignDisplays() {
        for (id, window) in windows {
            guard let frame = Accessibility.frame(of: window.element), let identifier = display(for: frame) else { continue }
            if assignments[id] != identifier {
                strips[assignments[id] ?? 0]?.remove(id: id)
                assignments[id] = identifier
                var strip = strips[identifier] ?? StripLayout(area: displayAreas[identifier] ?? .zero)
                strip.append(StripItem(id: id, width: window.lastAppliedFrame?.width ?? strip.area.width / 2))
                strips[identifier] = strip
            }
        }
    }

    // MARK: - Scanning

    func reconcile() {
        guard isEnabled else { return }
        refreshDisplays()

        let onScreen = onScreenWindowIDs()
        var alive = Set<CGWindowID>()
        var adopted = 0

        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            let pid = app.processIdentifier
            guard pid != ProcessInfo.processInfo.processIdentifier else { continue }

            let element = appElements[pid] ?? Accessibility.app(pid: pid)
            appElements[pid] = element
            if observers[pid] == nil { attach(pid: pid) }

            for windowElement in Accessibility.windows(of: element) {
                guard let id = Accessibility.windowID(of: windowElement) else { continue }
                alive.insert(id)
                guard windows[id] == nil else { continue }
                // Only adopt what is on the current Space; windows on another
                // Space join the strip when the user goes back to it.
                guard onScreen.contains(id) else { continue }
                guard Accessibility.isStandardWindow(windowElement) else { continue }
                adopt(windowElement, id: id, pid: pid, bundleID: app.bundleIdentifier ?? "", appName: app.localizedName ?? "App")
                adopted += 1
            }
        }

        for id in Array(windows.keys) where !alive.contains(id) {
            forget(id)
        }

        reinsertParkedWindows(alive: alive, onScreen: onScreen)

        applyAll()
        if adopted != lastAdoptedCount {
            lastAdoptedCount = adopted
            Log.engine("\(windows.count) windows on the strip")
        }
        notify()
    }

    /// A window minimised into the Dock leaves the strip but stays tracked, so it
    /// can come back with the width it had.
    private func reinsertParkedWindows(alive: Set<CGWindowID>, onScreen: Set<CGWindowID>) {
        for id in Array(parked) {
            guard alive.contains(id), onScreen.contains(id), let window = windows[id],
                  let frame = Accessibility.frame(of: window.element),
                  Accessibility.isStandardWindow(window.element) else { continue }

            let identifier = display(for: frame) ?? CGMainDisplayID()
            guard displayAreas[identifier] != nil else { continue }
            var strip = strips[identifier] ?? StripLayout(area: displayAreas[identifier] ?? .zero)
            guard strip.index(of: id) == nil else {
                parked.remove(id)
                continue
            }
            strip.append(StripItem(id: id, width: frame.width))
            strips[identifier] = strip
            assignments[id] = identifier
            parked.remove(id)
        }
    }

    private func onScreenWindowIDs() -> Set<CGWindowID> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var ids = Set<CGWindowID>()
        ids.reserveCapacity(list.count)
        for entry in list {
            if let number = entry[kCGWindowNumber as String] as? NSNumber {
                ids.insert(CGWindowID(number.uint32Value))
            }
        }
        return ids
    }

    private func adopt(_ element: AXUIElement, id: CGWindowID, pid: pid_t, bundleID: String, appName: String) {
        guard let frame = Accessibility.frame(of: element) else { return }
        guard frame.width >= 160, frame.height >= 120 else { return }

        let identifier = display(for: frame) ?? CGMainDisplayID()
        guard let area = displayAreas[identifier], area.width > 0 else { return }

        let width: CGFloat
        if let remembered = widthMemory.fraction(for: bundleID) {
            width = area.width * CGFloat(remembered)
        } else if frame.width >= 320, frame.width <= area.width + 1 {
            width = frame.width
            widthMemory.setFraction(Double(frame.width / area.width), for: bundleID)
        } else {
            width = settings.defaultPreset.width(in: area)
            widthMemory.setFraction(Double(settings.defaultPreset.fraction), for: bundleID)
        }

        var strip = strips[identifier] ?? StripLayout(area: area)
        strip.area = area
        strip.gap = settings.gap
        let anchor = focusedIndex(in: strip, pid: pid)
        strip.insert(StripItem(id: id, width: width), after: anchor)
        strips[identifier] = strip
        assignments[id] = identifier
        windows[id] = ManagedWindow(
            id: id,
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            originalFrame: frame,
            lastAppliedFrame: nil
        )
        apply(identifier)
    }

    private func forget(_ id: CGWindowID) {
        if let identifier = assignments[id] {
            strips[identifier]?.remove(id: id)
            if let strip = strips[identifier], strip.isEmpty {
                strips.removeValue(forKey: identifier)
            }
        }
        assignments.removeValue(forKey: id)
        windows.removeValue(forKey: id)
        parked.remove(id)
    }

    // MARK: - Layout

    func applyAll() {
        for identifier in strips.keys {
            apply(identifier)
        }
    }

    func apply(_ identifier: CGDirectDisplayID) {
        guard let area = displayAreas[identifier], var strip = strips[identifier] else { return }
        strip.area = area
        strip.gap = settings.gap
        strips[identifier] = strip

        applyingUntil = CFAbsoluteTimeGetCurrent() + 0.6
        for (id, target) in strip.frames() {
            guard var window = windows[id] else { continue }
            if let last = window.lastAppliedFrame, nearlyEqual(last, target) { continue }
            guard Accessibility.isStandardWindow(window.element) else { continue }
            if Accessibility.setFrame(target, of: window.element) {
                window.lastAppliedFrame = target
                windows[id] = window
            }
        }
    }

    private func nearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.origin.x - b.origin.x) < 0.5
            && abs(a.origin.y - b.origin.y) < 0.5
            && abs(a.width - b.width) < 0.5
            && abs(a.height - b.height) < 0.5
    }

    func restorePositions() {
        applyingUntil = CFAbsoluteTimeGetCurrent() + 0.4
        for window in windows.values {
            guard let original = window.originalFrame else { continue }
            _ = Accessibility.setFrame(original, of: window.element)
        }
    }

    // MARK: - Scrolling

    @discardableResult
    func scroll(by delta: CGFloat, displayID: CGDirectDisplayID? = nil) -> Bool {
        guard isEnabled else { return false }
        let identifier = displayID ?? displayUnderMouse() ?? activeDisplay()
        guard var strip = strips[identifier], strip.isScrollable else { return false }

        let before = strip.offset
        strip.scroll(by: delta)
        guard abs(strip.offset - before) > 0.01 else { return false }

        strips[identifier] = strip
        apply(identifier)
        scheduleFocus(identifier)
        return true
    }

    func step(_ direction: Int) {
        let identifier = activeDisplay()
        guard var strip = strips[identifier] else {
            Log.engine("step \(direction): no strip on display \(identifier)")
            return
        }
        guard let current = focusedIndex(in: strip) ?? strip.centeredIndex() else {
            Log.engine("step \(direction): no current window")
            return
        }
        // Wrap: from the last window, next goes back to the first. A keyboard
        // shortcut that dead-ends reads as broken.
        let count = strip.count
        let target = count > 1 ? ((current + direction) % count + count) % count : current
        guard let offset = strip.offsetToCenter(index: target) else { return }
        Log.engine("step \(direction) from \(current) to \(target), offset \(Int(strip.offset)) -> \(Int(offset))")
        strip.setOffset(offset)
        strips[identifier] = strip
        apply(identifier)
        focusWindow(at: target, displayID: identifier)
    }

    func recenter() {
        let identifier = activeDisplay()
        guard var strip = strips[identifier] else { return }
        guard let index = focusedIndex(in: strip) ?? strip.centeredIndex() else { return }
        guard let offset = strip.offsetToCenter(index: index) else { return }
        strip.setOffset(offset)
        strips[identifier] = strip
        apply(identifier)
    }

    func scheduleFocus(_ identifier: CGDirectDisplayID) {
        focusWork?.cancel()
        guard settings.autoFocus else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isEnabled, let strip = self.strips[identifier] else { return }
            guard let index = strip.centeredIndex() else { return }
            self.focusWindow(at: index, displayID: identifier)
        }
        focusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
    }

    func focusWindow(at index: Int, displayID identifier: CGDirectDisplayID) {
        guard let strip = strips[identifier], strip.items.indices.contains(index) else { return }
        let id = strip.items[index].id
        guard let window = windows[id], let appElement = appElements[window.pid] else { return }
        _ = Accessibility.focus(window.element, in: appElement)
        if let app = NSRunningApplication(processIdentifier: window.pid), !app.isActive {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    // MARK: - Width

    func adjustWidth(wider: Bool) {
        let identifier = activeDisplay()
        guard let strip = strips[identifier] else { return }
        let index = focusedIndex(in: strip) ?? strip.centeredIndex()
        guard let index, strip.items.indices.contains(index) else { return }
        let id = strip.items[index].id
        guard let width = strip.width(of: id) else { return }
        let current = WidthPreset.matching(width: width, in: strip.area) ?? nearestPreset(to: width, in: strip.area)
        setWidth(wider ? current.wider : current.narrower, for: id, displayID: identifier)
    }

    func setFocusedWidth(_ preset: WidthPreset) {
        let identifier = activeDisplay()
        guard let strip = strips[identifier] else { return }
        let index = focusedIndex(in: strip) ?? strip.centeredIndex()
        guard let index, strip.items.indices.contains(index) else { return }
        setWidth(preset, for: strip.items[index].id, displayID: identifier)
    }

    func setWidth(_ preset: WidthPreset, for id: CGWindowID, displayID identifier: CGDirectDisplayID) {
        guard var strip = strips[identifier] else { return }
        strip.setWidth(preset.width(in: strip.area), for: id)
        if let offset = strip.offsetToReveal(index: strip.index(of: id) ?? 0) {
            strip.setOffset(offset)
        }
        strips[identifier] = strip
        if let window = windows[id] {
            widthMemory.setFraction(Double(preset.fraction), for: window.bundleID)
        }
        apply(identifier)
        notify()
    }

    private func nearestPreset(to width: CGFloat, in area: CGRect) -> WidthPreset {
        WidthPreset.allCases.min { abs($0.width(in: area) - width) < abs($1.width(in: area) - width) } ?? .half
    }

    // MARK: - Focusing helpers

    private func focusedIndex(in strip: StripLayout, pid: pid_t? = nil) -> Int? {
        let identifier = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let identifier, let element = appElements[identifier],
              let focused = Accessibility.focusedWindow(of: element),
              let windowID = Accessibility.windowID(of: focused) else { return nil }
        return strip.index(of: windowID)
    }

    // MARK: - Accessibility notifications

    private func attach(pid: pid_t) {
        var observer: AXObserver?
        guard AXObserverCreate(pid, conveyorAXObserverCallback, &observer) == .success, let observer else { return }
        let element = appElements[pid] ?? Accessibility.app(pid: pid)
        appElements[pid] = element

        let names: [String] = [
            kAXWindowCreatedNotification,
            kAXFocusedWindowChangedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
            kAXUIElementDestroyedNotification,
            kAXWindowResizedNotification,
            kAXWindowMovedNotification,
        ]
        for name in names {
            _ = AXObserverAddNotification(observer, element, name as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    private func detach(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        appElements.removeValue(forKey: pid)
        for id in Array(windows.keys) where windows[id]?.pid == pid {
            forget(id)
        }
    }

    private func detachAllObservers() {
        for (_, observer) in observers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observers.removeAll()
        appElements.removeAll()
    }

    func handleAXNotification(pid: pid_t, name: String, element: AXUIElement) {
        guard isEnabled else { return }

        let applying = CFAbsoluteTimeGetCurrent() < applyingUntil
        let moved = name == (kAXWindowMovedNotification as String)
        let resized = name == (kAXWindowResizedNotification as String)
        if applying, moved || resized { return }

        if name == (kAXWindowCreatedNotification as String) {
            // Give the app a beat to place its new window, then absorb it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.reconcile()
            }
        } else if name == (kAXWindowMiniaturizedNotification as String) {
            if let id = Accessibility.windowID(of: element) { park(id) }
        } else if name == (kAXWindowDeminiaturizedNotification as String) {
            reconcile()
        } else if name == (kAXUIElementDestroyedNotification as String) {
            if let id = Accessibility.windowID(of: element), windows[id] != nil {
                forget(id)
                notify()
            } else {
                reconcile()
            }
        } else if resized {
            acceptUserResize(of: element)
        }
    }

    private func park(_ id: CGWindowID) {
        guard let identifier = assignments[id] else { return }
        strips[identifier]?.remove(id: id)
        parked.insert(id)
        apply(identifier)
        notify()
    }

    /// The user resized a window by hand: take the new width and snap the height
    /// back onto the strip.
    private func acceptUserResize(of element: AXUIElement) {
        guard let id = Accessibility.windowID(of: element),
              let window = windows[id],
              let identifier = assignments[id],
              var strip = strips[identifier],
              let actual = Accessibility.frame(of: element),
              let index = strip.index(of: id) else { return }

        if let applied = window.lastAppliedFrame, abs(applied.width - actual.width) < 2 { return }
        strip.setWidth(actual.width, at: index)
        strips[identifier] = strip
        widthMemory.setFraction(Double(actual.width / strip.area.width), for: window.bundleID)
        apply(identifier)
        notify()
    }

    // MARK: - Reporting

    func notify() {
        onChange?()
    }

    var managedWindowCount: Int { windows.count }
}

/// C callback for every Accessibility notification. Always main thread: the run
/// loop source was added to the main run loop.
private func conveyorAXObserverCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    var pid: pid_t = 0
    guard AXUIElementGetPid(element, &pid) == .success else { return }
    AppCore.shared.handleAXNotification(pid: pid, name: notification as String, element: element)
}
