import AppKit
import ConveyorCore

/// Global input: one event tap for scroll and keys, plus a monitor for the
/// trackpad swipe gesture. Everything here is main-thread only.
final class InputMonitor {
    weak var core: AppCore?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var swipeMonitor: Any?

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard Accessibility.isTrusted else { return false }

        let mask = (1 << CGEventType.scrollWheel.rawValue) | (1 << CGEventType.keyDown.rawValue)
        Log.input("creating tap, trusted: \(Accessibility.isTrusted)")
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: conveyorEventTap,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Log.input("tapCreate returned nil")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tap = tap
        self.source = source
        Log.input("tap running")

        // Three-finger (or two-finger, depending on the trackpad setting) page
        // swipe. When macOS gives the gesture to Mission Control instead, the
        // keyboard shortcuts and modifier scroll still work.
        swipeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .swipe) { [weak self] event in
            self?.handleSwipe(event)
        }
        return true
    }

    func stop() {
        Log.input("tap stopping")
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
        if let swipeMonitor {
            NSEvent.removeMonitor(swipeMonitor)
            self.swipeMonitor = nil
        }
    }

    // MARK: - Events

    func process(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .scrollWheel:
            return handleScroll(event)
        case .keyDown:
            return handleKey(event)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        default:
            return false
        }
    }

    private func handleScroll(_ event: CGEvent) -> Bool {
        guard let core, core.isEnabled else { return false }
        let modifier = core.settings.scrollModifier
        guard modifier.matches(event.flags) else { return false }

        let horizontal = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        let vertical = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        guard abs(horizontal) > abs(vertical), abs(horizontal) >= 1 else { return false }
        let moved = core.scroll(by: CGFloat(horizontal))
        Log.input("scroll \(horizontal) moved: \(moved)")
        return moved
    }

    private func handleKey(_ event: CGEvent) -> Bool {
        guard let core, core.isEnabled else { return false }
        let flags = event.flags
        guard flags.contains(.maskControl), flags.contains(.maskAlternate), !flags.contains(.maskCommand) else { return false }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        switch keyCode {
        case 123: // ←
            Log.input("key previous")
            core.step(-1)
        case 124: // →
            Log.input("key next")
            core.step(1)
        case 126: // ↑
            core.adjustWidth(wider: true)
        case 125: // ↓
            core.adjustWidth(wider: false)
        case 3: // F
            core.setFocusedWidth(.full)
        case 29: // 0
            core.recenter()
        case 18: // 1
            core.setFocusedWidth(.quarter)
        case 19: // 2
            core.setFocusedWidth(.third)
        case 20: // 3
            core.setFocusedWidth(.half)
        case 21: // 4
            core.setFocusedWidth(.twoThirds)
        case 15: // R
            if flags.contains(.maskShift) {
                core.restorePositions()
            } else {
                core.reconcile()
            }
        default:
            return false
        }
        return true
    }

    private func handleSwipe(_ event: NSEvent) {
        guard let core, core.isEnabled, abs(event.deltaX) > 0.01 else { return }
        let direction: CGFloat = event.deltaX > 0 ? 1 : -1
        core.scroll(by: direction * 260)
    }
}

/// C entry point for the event tap. The tap is installed on the main run loop,
/// so the callback arrives on the main thread.
private func conveyorEventTap(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<InputMonitor>.fromOpaque(refcon).takeUnretainedValue()
    let consumed = monitor.process(type: type, event: event)
    return consumed ? nil : Unmanaged.passUnretained(event)
}
