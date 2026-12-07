/*
STFontFitterTests.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import XCTest
@testable import stone_engine

/// The search for the largest size a text still fits at.
///
/// The text itself is left out of it: what is under test is which sizes are
/// tried and which one the text is left laid out at, so each case stands for
/// the text by the smallest scale that holds it
final class STFontFitterTests: XCTestCase {
    /// A text that fits the room it is given at `fitsUpTo` and at anything
    /// smaller, and not above it. Keeps the scales it was asked for, in order
    private final class Layouts {
        let fitsUpTo: CGFloat
        var scales = [CGFloat]()

        init(fitsUpTo: CGFloat) {
            self.fitsUpTo = fitsUpTo
        }

        func layOut(_ scale: CGFloat) -> Bool {
            scales.append(scale)
            return scale <= fitsUpTo
        }

        /// The scale the text was left laid out at
        var last: CGFloat { scales.last ?? 0 }
    }

    private func fit(minimumScaleFactor: CGFloat, fitsUpTo: CGFloat) -> Layouts {
        let layouts = Layouts(fitsUpTo: fitsUpTo)
        STFontFitter(minimumScaleFactor: minimumScaleFactor).fit(layouts.layOut)
        return layouts
    }

    /// Nothing is tried without a smallest size to set down to, so a text is
    /// either set at its own size or not set down at all
    func testSetsNothingDownWithoutASmallestSize() {
        let layouts = fit(minimumScaleFactor: 0, fitsUpTo: 0.5)
        XCTAssertEqual(layouts.scales, [])
    }

    /// A text that fits at the size it asks for is laid out once and left there
    func testLeavesATextThatFitsAtItsOwnSize() {
        let layouts = fit(minimumScaleFactor: 0.5, fitsUpTo: 1)
        XCTAssertEqual(layouts.scales, [1])
        XCTAssertEqual(layouts.last, 1)
    }

    /// A text too long to fit even at the smallest size it may be set down
    /// to is left at that size, showing as much of itself as it can
    func testLeavesATextThatNeverFitsAtTheSmallestSize() {
        let layouts = fit(minimumScaleFactor: 0.5, fitsUpTo: 0.4)
        XCTAssertEqual(layouts.scales, [1, 0.5])
        XCTAssertEqual(layouts.last, 0.5)
    }

    /// Between the two the scale is closed in on, and the text is left laid
    /// out at a scale that fits — never at one that does not
    func testLeavesTheTextAtAScaleThatFits() {
        for fitsUpTo in [CGFloat(0.55), 0.6, 0.72, 0.85, 0.95, 0.99] {
            let layouts = fit(minimumScaleFactor: 0.5, fitsUpTo: fitsUpTo)
            XCTAssertLessThanOrEqual(layouts.last, fitsUpTo, "left at \(layouts.last) for \(fitsUpTo)")
            XCTAssertGreaterThanOrEqual(layouts.last, 0.5)
        }
    }

    /// Near enough the largest that fits: within the twentieth the search
    /// stops telling two scales apart, and never below the smallest asked for
    func testComesNearTheLargestSizeThatFits() {
        for fitsUpTo in [CGFloat(0.55), 0.6, 0.72, 0.85, 0.95] {
            let layouts = fit(minimumScaleFactor: 0.5, fitsUpTo: fitsUpTo)
            XCTAssertLessThan(
                fitsUpTo - layouts.last, 0.1,
                "left at \(layouts.last) where \(fitsUpTo) would have done"
            )
        }
    }

    /// The search ends: a text laid out at every scale between is tried a
    /// handful of times, not for ever
    func testTriesAHandfulOfSizes() {
        for fitsUpTo in [CGFloat(0.55), 0.6, 0.72, 0.85, 0.95, 0.99] {
            let layouts = fit(minimumScaleFactor: 0.1, fitsUpTo: fitsUpTo)
            XCTAssertLessThan(layouts.scales.count, 20, "tried \(layouts.scales.count) sizes for \(fitsUpTo)")
        }
    }

    /**
     A text whose size falls exactly on one of the sizes tried: the gap above
     it closes without anything in it fitting, and the search stops there
     rather than halving that gap until it runs out of floats
     */
    func testStopsWhereTheGapHasClosed() {
        // 0.55 is the first size tried between a tenth and the whole
        let layouts = fit(minimumScaleFactor: 0.1, fitsUpTo: 0.55)
        XCTAssertLessThan(layouts.scales.count, 12, "tried \(layouts.scales.count) sizes")
        XCTAssertEqual(layouts.last, 0.55, accuracy: 0.01)
    }

    /// Every size tried is one the text may be set at
    func testTriesNothingOutsideTheSizesAllowed() {
        let layouts = fit(minimumScaleFactor: 0.5, fitsUpTo: 0.8)
        for scale in layouts.scales {
            XCTAssertGreaterThanOrEqual(scale, 0.5)
            XCTAssertLessThanOrEqual(scale, 1)
        }
    }
}
