/*
STRectOverlapTests.swift

矩形の重なりの判定が、どのプラットフォームでも CoreGraphics と同じになることのテスト。

Apple 以外の Foundation の CGRect.intersects は、辺が接しているだけの矩形も
重なっているとみなす。組版はこれで「枠の外にある文字を描かない」を決めるので、
そのまま使うと Android だけ、枠のすぐ外の文字が見えることになる。
*/

import XCTest
@testable import stone_engine

final class STRectOverlapTests: XCTestCase {
    private let room = CGRect(x: 0, y: 0, width: 48, height: 400)

    func testRectsThatMeetAtAnEdgeDoNotOverlap() {
        XCTAssertFalse(room.overlaps(CGRect(x: 48, y: 0, width: 16, height: 16)))
        XCTAssertFalse(room.overlaps(CGRect(x: -16, y: 0, width: 16, height: 16)))
        XCTAssertFalse(room.overlaps(CGRect(x: 0, y: 400, width: 16, height: 16)))
    }

    func testEmptyRectOnAnEdgeDoesNotOverlap() {
        XCTAssertFalse(room.overlaps(CGRect(x: 48, y: 0, width: 0, height: 16)))
    }

    func testEmptyRectInsideOverlaps() {
        XCTAssertTrue(room.overlaps(CGRect(x: 20, y: 0, width: 0, height: 16)))
        XCTAssertTrue(room.overlaps(CGRect(x: 20, y: 5, width: 0, height: 0)))
    }

    func testOverlappingRects() {
        XCTAssertTrue(room.overlaps(CGRect(x: 40, y: 0, width: 16, height: 16)))
        XCTAssertTrue(room.overlaps(CGRect(x: -100, y: -100, width: 1000, height: 1000)))
        XCTAssertFalse(room.overlaps(.null))
    }

    #if os(iOS) || os(macOS)
    /// CoreGraphics の判定と食い違わない
    func testAgreesWithCoreGraphics() {
        let others = [
            CGRect(x: 48, y: 0, width: 16, height: 16),
            CGRect(x: 48, y: 0, width: 0, height: 16),
            CGRect(x: 20, y: 0, width: 0, height: 16),
            CGRect(x: 20, y: 5, width: 0, height: 0),
            CGRect(x: 40, y: 0, width: 16, height: 16),
            CGRect(x: 47.9, y: 399.9, width: 1, height: 1),
            CGRect(x: 0, y: -16, width: 48, height: 16),
        ]
        for other in others {
            XCTAssertEqual(room.overlaps(other), room.intersects(other), "\(other)")
        }
    }
    #endif
}
