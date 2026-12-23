import CoreGraphics
import Foundation

/// Which keyboard modifier turns an ordinary scroll into a strip scroll.
public enum ScrollModifier: String, Codable, CaseIterable, Sendable {
    case control
    case option
    case command
    case none

    public var title: String {
        switch self {
        case .control: return "Control"
        case .option: return "Option"
        case .command: return "Command"
        case .none: return "No modifier"
        }
    }

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .command: return "⌘"
        case .none: return ""
        }
    }

    /// The CGEvent flag this modifier sets. Empty for `.none`.
    public var eventFlags: CGEventFlags {
        switch self {
        case .control: return .maskControl
        case .option: return .maskAlternate
        case .command: return .maskCommand
        case .none: return []
        }
    }

    /// True when the event carries exactly the modifier we expect and no
    /// competing one that would make the gesture ambiguous.
    public func matches(_ flags: CGEventFlags) -> Bool {
        switch self {
        case .none:
            return !flags.contains(.maskControl) && !flags.contains(.maskAlternate) && !flags.contains(.maskCommand)
        case .control:
            return flags.contains(.maskControl)
        case .option:
            return flags.contains(.maskAlternate)
        case .command:
            return flags.contains(.maskCommand)
        }
    }
}

/// Everything the app remembers between launches.
public struct ConveyorSettings: Codable, Equatable, Sendable {
    /// Points of space between windows. 0 makes an unbroken strip.
    public var gap: CGFloat
    /// Modifier that turns a horizontal scroll into a strip scroll.
    public var scrollModifier: ScrollModifier
    /// Move keyboard focus to the window nearest the centre after scrolling.
    public var autoFocus: Bool
    /// Put windows back where they were when Conveyor quits or is disabled.
    public var restoreOnQuit: Bool
    /// Width given to a window the first time Conveyor sees it.
    public var defaultPreset: WidthPreset

    public init(
        gap: CGFloat = 0,
        scrollModifier: ScrollModifier = .control,
        autoFocus: Bool = true,
        restoreOnQuit: Bool = true,
        defaultPreset: WidthPreset = .half
    ) {
        self.gap = gap
        self.scrollModifier = scrollModifier
        self.autoFocus = autoFocus
        self.restoreOnQuit = restoreOnQuit
        self.defaultPreset = defaultPreset
    }

    private enum CodingKeys: String, CodingKey {
        case gap, scrollModifier, autoFocus, restoreOnQuit, defaultPreset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gap = try container.decodeIfPresent(CGFloat.self, forKey: .gap) ?? 0
        scrollModifier = try container.decodeIfPresent(ScrollModifier.self, forKey: .scrollModifier) ?? .control
        autoFocus = try container.decodeIfPresent(Bool.self, forKey: .autoFocus) ?? true
        restoreOnQuit = try container.decodeIfPresent(Bool.self, forKey: .restoreOnQuit) ?? true
        defaultPreset = try container.decodeIfPresent(WidthPreset.self, forKey: .defaultPreset) ?? .half
    }
}

/// Reads and writes `ConveyorSettings` as JSON in user defaults.
public final class SettingsStore {
    public static let defaultKey = "app.conveyor.settings"

    private let defaults: UserDefaults
    private let key: String
    public private(set) var settings: ConveyorSettings

    public init(defaults: UserDefaults = .standard, key: String = SettingsStore.defaultKey) {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(ConveyorSettings.self, from: data) {
            settings = decoded
        } else {
            settings = ConveyorSettings()
        }
    }

    public func update(_ mutate: (inout ConveyorSettings) -> Void) {
        var copy = settings
        mutate(&copy)
        settings = copy
        save()
    }

    public func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

/// Remembers the width last chosen for each app, as a fraction of the display
/// so the same choice survives moving between displays of different sizes.
public final class WidthMemory {
    private let defaults: UserDefaults
    private let key: String
    private var fractions: [String: Double]

    public init(defaults: UserDefaults = .standard, key: String = "app.conveyor.widths") {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: Double].self, from: data) {
            fractions = decoded
        } else {
            fractions = [:]
        }
    }

    public func fraction(for bundleID: String) -> Double? {
        fractions[bundleID]
    }

    public func setFraction(_ fraction: Double, for bundleID: String) {
        let clamped = min(max(fraction, 0.05), 1.0)
        guard fractions[bundleID] != clamped else { return }
        fractions[bundleID] = clamped
        if let data = try? JSONEncoder().encode(fractions) {
            defaults.set(data, forKey: key)
        }
    }
}
