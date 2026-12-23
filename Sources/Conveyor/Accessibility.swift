import AppKit
import ApplicationServices

/// Private but long-stable symbol every window manager uses to turn an
/// Accessibility window element into a `CGWindowID`. It lives in HIServices and
/// needs no special entitlement, no kernel extension and no change to SIP.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Thin, defensive wrappers around the Accessibility API.
enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS to show the "grant Accessibility access" prompt once.
    @discardableResult
    static func promptForTrust() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    static func app(pid: pid_t) -> AXUIElement {
        AXUIElementCreateApplication(pid)
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    static func bool(_ element: AXUIElement, _ name: String) -> Bool {
        (attribute(element, name) as? NSNumber)?.boolValue ?? false
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var identifier: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &identifier) == .success, identifier != 0 else { return nil }
        return identifier
    }

    static func windows(of app: AXUIElement) -> [AXUIElement] {
        guard let value = attribute(app, kAXWindowsAttribute as String) else { return [] }
        return value as? [AXUIElement] ?? []
    }

    static func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        guard let value = attribute(app, kAXFocusedWindowAttribute as String) else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// True for a normal, resizable document window: no sheets, no dialogs, no
    /// palettes, nothing minimised and nothing in full screen.
    static func isStandardWindow(_ window: AXUIElement) -> Bool {
        guard let role = attribute(window, kAXRoleAttribute as String) as? String,
              role == kAXWindowRole else { return false }
        guard let subrole = attribute(window, kAXSubroleAttribute as String) as? String,
              subrole == kAXStandardWindowSubrole else { return false }
        if bool(window, kAXMinimizedAttribute as String) { return false }
        if bool(window, "AXFullScreen") { return false }
        return true
    }

    static func frame(of window: AXUIElement) -> CGRect? {
        guard let positionRef = attribute(window, kAXPositionAttribute as String),
              let sizeRef = attribute(window, kAXSizeAttribute as String),
              CFGetTypeID(positionRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        guard size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Moves and resizes a window. The position is written twice because some
    /// apps clamp a move against the old size and would otherwise leave the
    /// window a few points off the strip.
    @discardableResult
    static func setFrame(_ rect: CGRect, of window: AXUIElement) -> Bool {
        var origin = rect.origin
        var size = rect.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return false }

        _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        _ = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue) == .success
    }

    /// Brings a window to the front and gives its app keyboard focus.
    static func focus(_ window: AXUIElement, in app: AXUIElement) -> Bool {
        let focused = AXUIElementSetAttributeValue(app, kAXFocusedWindowAttribute as CFString, window) == .success
        let raised = AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
        return focused || raised
    }
}
