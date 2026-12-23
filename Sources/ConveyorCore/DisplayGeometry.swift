import CoreGraphics
import Foundation

/// Conversions between the two coordinate spaces macOS uses for windows.
public enum DisplayGeometry {
    /// AppKit measures from the bottom-left corner of the main display and
    /// grows upwards. Quartz, and with it the Accessibility API, measures from
    /// the top-left and grows downwards. This flips one into the other.
    ///
    /// - Parameters:
    ///   - rect: A rectangle in AppKit screen coordinates.
    ///   - mainDisplayHeight: `NSScreen.screens.first?.frame.height`.
    public static func quartzRect(fromAppKit rect: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: mainDisplayHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Index of the rectangle that contains the most of `point`, preferring an
    /// exact hit. Returns nil for a point outside every rectangle.
    public static func index(containing point: CGPoint, in rects: [CGRect]) -> Int? {
        if let direct = rects.firstIndex(where: { $0.contains(point) }) {
            return direct
        }
        return rects.enumerated()
            .filter { $0.element.intersects(CGRect(x: point.x, y: point.y, width: 1, height: 1)) }
            .map { ($0.offset, $0.element.intersection(CGRect(x: point.x, y: point.y, width: 1, height: 1)).width) }
            .max { $0.1 < $1.1 }?
            .0
    }

    /// The rect with the largest overlap with `rect`.
    public static func bestMatch(for rect: CGRect, in rects: [CGRect]) -> Int? {
        rects.enumerated()
            .map { ($0.offset, $0.element.intersection(rect)) }
            .filter { !$0.1.isNull }
            .max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?
            .0
    }
}
