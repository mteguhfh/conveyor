import CoreGraphics
import Foundation

/// The width steps a window cycles through, measured against the display.
public enum WidthPreset: Int, Codable, CaseIterable, Sendable {
    case quarter
    case third
    case half
    case twoThirds
    case full

    /// The fraction of the display width this preset represents.
    public var fraction: CGFloat {
        switch self {
        case .quarter: return 0.25
        case .third: return 1.0 / 3.0
        case .half: return 0.5
        case .twoThirds: return 2.0 / 3.0
        case .full: return 1.0
        }
    }

    public func width(in area: CGRect) -> CGFloat {
        max(StripLayout.minimumWidth, area.width * fraction)
    }

    public var title: String {
        switch self {
        case .quarter: return "Quarter"
        case .third: return "Third"
        case .half: return "Half"
        case .twoThirds: return "Two thirds"
        case .full: return "Full width"
        }
    }

    /// The preset this width is closest to, when it is within `tolerance` points.
    public static func matching(width: CGFloat, in area: CGRect, tolerance: CGFloat = 6) -> WidthPreset? {
        allCases
            .map { ($0, abs($0.width(in: area) - width)) }
            .filter { $0.1 <= tolerance }
            .min { $0.1 < $1.1 }?
            .0
    }

    public var wider: WidthPreset {
        WidthPreset(rawValue: min(rawValue + 1, WidthPreset.full.rawValue)) ?? .full
    }

    public var narrower: WidthPreset {
        WidthPreset(rawValue: max(rawValue - 1, WidthPreset.quarter.rawValue)) ?? .quarter
    }
}
