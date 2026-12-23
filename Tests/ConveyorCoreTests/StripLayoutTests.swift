import CoreGraphics
import XCTest
@testable import ConveyorCore

final class StripLayoutTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 800)

    private func layout(widths: [CGFloat], offset: CGFloat = 0, gap: CGFloat = 0) -> StripLayout {
        let items = widths.enumerated().map { StripItem(id: CGWindowID($0.offset + 1), width: $0.element) }
        var strip = StripLayout(items: items, area: area, gap: gap)
        strip.setOffset(offset)
        return strip
    }

    func testContentWidthCountsGaps() {
        XCTAssertEqual(layout(widths: [500, 500]).contentWidth, 1000)
        XCTAssertEqual(layout(widths: [500, 500], gap: 10).contentWidth, 1010)
        XCTAssertEqual(layout(widths: [100]).contentWidth, StripLayout.minimumWidth)
    }

    func testMaxOffsetStopsAtLastWindow() {
        let strip = layout(widths: [600, 600])
        XCTAssertEqual(strip.maxOffset, 200)
        XCTAssertEqual(strip.clamped(999), 200)
        XCTAssertEqual(strip.clamped(-40), 0)
    }

    func testShortStripCannotScroll() {
        let strip = layout(widths: [400, 400])
        XCTAssertFalse(strip.isScrollable)
        XCTAssertEqual(strip.maxOffset, 0)
        XCTAssertEqual(strip.clamped(120), 0)
    }

    func testFramesSitSideBySide() {
        let strip = layout(widths: [500, 500])
        XCTAssertEqual(strip.frame(at: 0), CGRect(x: 0, y: 0, width: 500, height: 800))
        XCTAssertEqual(strip.frame(at: 1), CGRect(x: 500, y: 0, width: 500, height: 800))
    }

    func testOffsetMovesEveryWindow() {
        let strip = layout(widths: [600, 600], offset: 150)
        XCTAssertEqual(strip.frame(at: 0)?.origin.x, -150)
        XCTAssertEqual(strip.frame(at: 1)?.origin.x, 450)
    }

    func testGapAppliesBetweenWindowsOnly() {
        let strip = layout(widths: [400, 400], gap: 20)
        XCTAssertEqual(strip.frame(at: 1)?.origin.x, 420)
        XCTAssertEqual(strip.contentWidth, 820)
    }

    func testCenteredIndexFollowsTheDisplayCentre() {
        XCTAssertEqual(layout(widths: [1000]).centeredIndex(), 0)
        XCTAssertEqual(layout(widths: [600, 600]).centeredIndex(), 0)
        XCTAssertEqual(layout(widths: [600, 600], offset: 200).centeredIndex(), 1)
    }

    func testOffsetToCenterPlacesSlotInMiddle() {
        let strip = layout(widths: [400, 1000, 400])
        let offset = strip.offsetToCenter(index: 1)
        XCTAssertNotNil(offset)
        var moved = strip
        moved.setOffset(offset!)
        XCTAssertEqual(moved.frame(at: 1)?.midX, area.midX)
    }

    func testOffsetToCenterClampsAtEdges() {
        let strip = layout(widths: [1000, 400])
        XCTAssertEqual(strip.offsetToCenter(index: 0), 0)
        XCTAssertEqual(strip.offsetToCenter(index: 1), strip.maxOffset)
    }

    func testOffsetToRevealOnlyMovesWhenNeeded() {
        let strip = layout(widths: [600, 600])
        XCTAssertEqual(strip.offsetToReveal(index: 0), 0)
        XCTAssertEqual(strip.offsetToReveal(index: 1), 200)
    }

    func testInsertAfterIndexKeepsAnchor() {
        var strip = layout(widths: [400, 400])
        strip.insert(StripItem(id: 99, width: 300), after: 0)
        XCTAssertEqual(strip.items.map(\.id), [1, 99, 2])
    }

    func testInsertWithoutIndexAppends() {
        var strip = layout(widths: [400])
        strip.insert(StripItem(id: 42, width: 300), after: nil)
        XCTAssertEqual(strip.items.map(\.id), [1, 42])
    }

    func testRemoveReflowsTheStrip() {
        var strip = layout(widths: [400, 400, 400], offset: 200)
        strip.remove(id: 2)
        XCTAssertEqual(strip.items.map(\.id), [1, 3])
        // The strip is now narrower than the display, so it snaps back to zero.
        XCTAssertEqual(strip.offset, 0)
    }

    func testSetWidthNeverGoesBelowTheMinimum() {
        var strip = layout(widths: [400])
        strip.setWidth(10, at: 0)
        XCTAssertEqual(strip.items[0].width, StripLayout.minimumWidth)
    }

    func testWidthsClampOffsetWhenShrinking() {
        var strip = layout(widths: [2000, 2000], offset: 3000)
        XCTAssertEqual(strip.offset, 3000)
        strip.setWidth(300, at: 1)
        XCTAssertEqual(strip.offset, strip.maxOffset)
    }

    func testVisibleIndicesIgnoreOffscreenWindows() {
        let strip = layout(widths: [600, 600], offset: 550)
        XCTAssertEqual(strip.visibleIndices(), [0, 1])

        // Scrolled to the end of a three window strip: the first is gone.
        let far = layout(widths: [600, 600, 600], offset: 800)
        XCTAssertEqual(far.offset, 800)
        XCTAssertEqual(far.visibleIndices(), [1, 2])
    }

    func testFramesDictionaryMatchesIndices() {
        let strip = layout(widths: [500, 500])
        let frames = strip.frames()
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[2], strip.frame(at: 1))
    }
}

final class WidthPresetTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1200, height: 800)

    func testPresetWidthsAreFractionsOfTheDisplay() {
        XCTAssertEqual(WidthPreset.half.width(in: area), 600)
        XCTAssertEqual(WidthPreset.third.width(in: area), 400)
        XCTAssertEqual(WidthPreset.twoThirds.width(in: area), 800)
        XCTAssertEqual(WidthPreset.full.width(in: area), 1200)
    }

    func testMatchingFindsThePresetInUse() {
        XCTAssertEqual(WidthPreset.matching(width: 601, in: area), .half)
        XCTAssertNil(WidthPreset.matching(width: 950, in: area))
    }

    func testCyclingStopsAtTheEnds() {
        XCTAssertEqual(WidthPreset.quarter.narrower, .quarter)
        XCTAssertEqual(WidthPreset.full.wider, .full)
        XCTAssertEqual(WidthPreset.half.wider, .twoThirds)
    }
}

final class DisplayGeometryTests: XCTestCase {
    func testAppKitToQuartzFlipsTheYAxis() {
        let appKit = CGRect(x: 100, y: 200, width: 400, height: 300)
        let quartz = DisplayGeometry.quartzRect(fromAppKit: appKit, mainDisplayHeight: 900)
        XCTAssertEqual(quartz.origin.x, 100)
        XCTAssertEqual(quartz.maxY, 900 - 200)
        XCTAssertEqual(quartz.width, 400)
        XCTAssertEqual(quartz.height, 300)
    }

    func testIndexContainingPoint() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800),
                       CGRect(x: 1000, y: 0, width: 800, height: 600)]
        XCTAssertEqual(DisplayGeometry.index(containing: CGPoint(x: 10, y: 10), in: screens), 0)
        XCTAssertEqual(DisplayGeometry.index(containing: CGPoint(x: 1500, y: 300), in: screens), 1)
        XCTAssertNil(DisplayGeometry.index(containing: CGPoint(x: 5000, y: 5000), in: screens))
    }

    func testBestMatchPicksLargestOverlap() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800),
                       CGRect(x: 1000, y: 0, width: 800, height: 600)]
        let window = CGRect(x: 900, y: 100, width: 400, height: 300)
        XCTAssertEqual(DisplayGeometry.bestMatch(for: window, in: screens), 1)
    }
}

final class SettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "conveyor.tests"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testDefaultsLoadWhenNothingIsStored() {
        let store = SettingsStore(defaults: defaults, key: "k")
        XCTAssertEqual(store.settings, ConveyorSettings())
        XCTAssertEqual(store.settings.defaultPreset, .half)
    }

    func testSettingsSurviveARoundTrip() {
        let store = SettingsStore(defaults: defaults, key: "k")
        store.update { $0.gap = 12; $0.autoFocus = false; $0.defaultPreset = .twoThirds }
        let reloaded = SettingsStore(defaults: defaults, key: "k")
        XCTAssertEqual(reloaded.settings.gap, 12)
        XCTAssertEqual(reloaded.settings.autoFocus, false)
        XCTAssertEqual(reloaded.settings.defaultPreset, .twoThirds)
    }

    func testUnknownKeysDecodeToDefaults() {
        let json = Data(#"{"gap": 8}"#.utf8)
        defaults.set(json, forKey: "partial")
        let store = SettingsStore(defaults: defaults, key: "partial")
        XCTAssertEqual(store.settings.gap, 8)
        XCTAssertEqual(store.settings.scrollModifier, .control)
        XCTAssertTrue(store.settings.restoreOnQuit)
    }

    func testWidthMemoryClampsAndPersists() {
        let memory = WidthMemory(defaults: defaults, key: "w")
        memory.setFraction(0.75, for: "com.example.app")
        XCTAssertEqual(memory.fraction(for: "com.example.app"), 0.75)
        memory.setFraction(9.0, for: "com.example.app")
        XCTAssertEqual(memory.fraction(for: "com.example.app"), 1.0)
        let reloaded = WidthMemory(defaults: defaults, key: "w")
        XCTAssertEqual(reloaded.fraction(for: "com.example.app"), 1.0)
    }

    func testScrollModifierMatching() {
        XCTAssertTrue(ScrollModifier.control.matches([.maskControl]))
        XCTAssertFalse(ScrollModifier.control.matches([.maskAlternate]))
        XCTAssertTrue(ScrollModifier.none.matches([]))
        XCTAssertFalse(ScrollModifier.none.matches([.maskCommand]))
    }
}
