import CoreGraphics
import Foundation

/// One window occupying a slot on a strip.
public struct StripItem: Equatable, Identifiable {
    public var id: CGWindowID
    public var width: CGFloat

    public init(id: CGWindowID, width: CGFloat) {
        self.id = id
        self.width = max(StripLayout.minimumWidth, width)
    }
}

/// Pure layout maths for a horizontal strip of full-height windows.
///
/// Coordinates are Quartz global display coordinates: the origin sits at the
/// top-left corner of the main display and y grows downwards. That is the same
/// space `CGDisplayBounds` and the Accessibility API use, so a frame computed
/// here can be handed to a window without a conversion step.
public struct StripLayout: Equatable {
    /// Windows are never narrower than this, whatever the app asked for.
    public static let minimumWidth: CGFloat = 200

    /// Ordered left to right. Index 0 is the leftmost window.
    public var items: [StripItem]

    /// How far the strip has been scrolled to the right, in points.
    public var offset: CGFloat

    /// The usable rectangle of the display, in Quartz global coordinates.
    public var area: CGRect

    /// Space between neighbouring windows, in points.
    public var gap: CGFloat

    public init(items: [StripItem] = [], offset: CGFloat = 0, area: CGRect = .zero, gap: CGFloat = 0) {
        self.items = items
        self.area = area
        self.gap = gap
        self.offset = 0
        self.offset = clamped(offset)
    }

    // MARK: - Metrics

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// Total width of every window plus the gaps between them.
    public var contentWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        let widths = items.reduce(0) { $0 + $1.width }
        return widths + gap * CGFloat(items.count - 1)
    }

    /// Largest offset that keeps the last window flush with the right edge.
    public var maxOffset: CGFloat { max(0, contentWidth - area.width) }

    /// True when the strip is wider than the display and can actually move.
    public var isScrollable: Bool { maxOffset > 0.5 }

    public func clamped(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), maxOffset)
    }

    public mutating func setOffset(_ value: CGFloat) {
        offset = clamped(value)
    }

    public mutating func scroll(by delta: CGFloat) {
        offset = clamped(offset + delta)
    }

    // MARK: - Frames

    /// Distance from the left end of the strip to the leading edge of a slot.
    public func leadingEdge(at index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        var x: CGFloat = 0
        for i in 0..<min(index, items.count) {
            x += items[i].width + gap
        }
        return x
    }

    /// Frame of the window at `index`, or nil when the index is out of range.
    public func frame(at index: Int) -> CGRect? {
        guard items.indices.contains(index) else { return nil }
        let x = area.minX + leadingEdge(at: index) - offset
        return CGRect(x: x, y: area.minY, width: items[index].width, height: area.height)
    }

    public func frame(for id: CGWindowID) -> CGRect? {
        guard let index = index(of: id) else { return nil }
        return frame(at: index)
    }

    /// Every window frame keyed by window id.
    public func frames() -> [CGWindowID: CGRect] {
        var result: [CGWindowID: CGRect] = [:]
        result.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            if let rect = frame(at: index) {
                result[item.id] = rect
            }
        }
        return result
    }

    public func index(of id: CGWindowID) -> Int? {
        items.firstIndex { $0.id == id }
    }

    public func width(of id: CGWindowID) -> CGFloat? {
        guard let index = index(of: id) else { return nil }
        return items[index].width
    }

    // MARK: - Visibility

    public func isVisible(at index: Int, tolerance: CGFloat = 8) -> Bool {
        guard let rect = frame(at: index) else { return false }
        return rect.maxX > area.minX + tolerance && rect.minX < area.maxX - tolerance
    }

    public func visibleIndices(tolerance: CGFloat = 8) -> [Int] {
        items.indices.filter { isVisible(at: $0, tolerance: tolerance) }
    }

    /// The index whose visible part covers the centre of the display best.
    public func centeredIndex(centre: CGFloat? = nil) -> Int? {
        guard !items.isEmpty else { return nil }
        let target = centre ?? area.midX
        var bestIndex = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for index in items.indices {
            guard let rect = frame(at: index) else { continue }
            let visible = rect.intersection(area)
            guard !visible.isNull, visible.width > 1 else { continue }
            let distance = abs(visible.midX - target)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return bestIndex
    }

    /// Offset that puts the centre of a slot in the centre of the display.
    public func offsetToCenter(index: Int) -> CGFloat? {
        guard items.indices.contains(index) else { return nil }
        let itemCentre = leadingEdge(at: index) + items[index].width / 2
        return clamped(itemCentre - area.width / 2)
    }

    /// Smallest movement that brings a slot fully into view.
    public func offsetToReveal(index: Int) -> CGFloat? {
        guard let rect = frame(at: index) else { return nil }
        if rect.minX < area.minX {
            return clamped(offset - (area.minX - rect.minX))
        }
        if rect.maxX > area.maxX {
            return clamped(offset + (rect.maxX - area.maxX))
        }
        return offset
    }

    // MARK: - Mutation

    /// Adds a window after `index`, or at the end when no index is given.
    public mutating func insert(_ item: StripItem, after index: Int?) {
        let position: Int
        if let index, items.indices.contains(index) {
            position = index + 1
        } else {
            position = items.count
        }
        items.insert(item, at: position)
        offset = clamped(offset)
    }

    public mutating func append(_ item: StripItem) {
        items.append(item)
        offset = clamped(offset)
    }

    @discardableResult
    public mutating func remove(id: CGWindowID) -> StripItem? {
        guard let index = index(of: id) else { return nil }
        let removed = items.remove(at: index)
        offset = clamped(offset)
        return removed
    }

    @discardableResult
    public mutating func setWidth(_ width: CGFloat, for id: CGWindowID) -> Bool {
        guard let index = index(of: id) else { return false }
        setWidth(width, at: index)
        return true
    }

    public mutating func setWidth(_ width: CGFloat, at index: Int) {
        guard items.indices.contains(index) else { return }
        items[index].width = max(StripLayout.minimumWidth, width)
        offset = clamped(offset)
    }

    /// Moves a slot to a new position without changing the windows around it.
    public mutating func move(id: CGWindowID, to position: Int) {
        guard let from = index(of: id), items.indices.contains(position) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(position, items.count))
    }
}
