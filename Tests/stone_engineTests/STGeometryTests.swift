/*
STGeometryTests.swift

幾何の型が、どのプラットフォームでも同じ答えを返すことを検証する。

Apple では CoreGraphics の CGRect を、Apple 以外ではエンジン自身の
CGRect（STGeometry.swift）を使う。同じ期待値を両方に当てて、自前の型が
CoreGraphics と食い違わないことを確かめる。
*/

import XCTest
@testable import stone_engine

final class STGeometryTests: XCTestCase {
    func testEdgesOfNegativeSize() {
        let rect = CGRect(x: 10, y: 20, width: -4, height: -6)
        XCTAssertEqual(rect.minX, 6)
        XCTAssertEqual(rect.maxX, 10)
        XCTAssertEqual(rect.minY, 14)
        XCTAssertEqual(rect.maxY, 20)
        XCTAssertEqual(rect.width, 4)
        XCTAssertEqual(rect.height, 6)
        XCTAssertEqual(rect.midX, 8)
        XCTAssertEqual(rect.standardized, CGRect(x: 6, y: 14, width: 4, height: 6))
    }

    func testNull() {
        XCTAssertTrue(CGRect.null.isNull)
        XCTAssertTrue(CGRect.null.isEmpty)
        XCTAssertFalse(CGRect.zero.isNull)
        XCTAssertTrue(CGRect.zero.isEmpty)
        XCTAssertEqual(CGRect.null.width, 0)

        let rect = CGRect(x: 1, y: 2, width: 3, height: 4)
        XCTAssertEqual(CGRect.null.union(rect), rect)
        XCTAssertEqual(rect.union(.null), rect)
        XCTAssertTrue(rect.intersection(.null).isNull)
        XCTAssertFalse(rect.intersects(.null))
        XCTAssertFalse(CGRect.null.contains(CGPoint(x: 0, y: 0)))
    }

    func testUnionAndIntersection() {
        let a = CGRect(x: 0, y: 0, width: 10, height: 10)
        let b = CGRect(x: 5, y: -5, width: 10, height: 10)
        XCTAssertEqual(a.union(b), CGRect(x: 0, y: -5, width: 15, height: 15))
        XCTAssertEqual(a.intersection(b), CGRect(x: 5, y: 0, width: 5, height: 5))
        XCTAssertTrue(a.intersects(b))

        // Far apart
        let far = CGRect(x: 20, y: 20, width: 1, height: 1)
        XCTAssertTrue(a.intersection(far).isNull)
        XCTAssertFalse(a.intersects(far))
    }

    func testContains() {
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertTrue(rect.contains(CGPoint(x: 0, y: 0)), "左上の辺は内")
        XCTAssertFalse(rect.contains(CGPoint(x: 10, y: 5)), "右の辺は外")
        XCTAssertFalse(rect.contains(CGPoint(x: 5, y: 10)), "下の辺は外")
        XCTAssertTrue(rect.contains(CGRect(x: 0, y: 0, width: 10, height: 10)))
        XCTAssertTrue(rect.contains(CGRect(x: 2, y: 2, width: 3, height: 3)))
        XCTAssertFalse(rect.contains(CGRect(x: 8, y: 8, width: 3, height: 3)))
    }

    func testInsetAndOffset() {
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(rect.insetBy(dx: 2, dy: 3), CGRect(x: 2, y: 3, width: 6, height: 4))
        XCTAssertEqual(rect.insetBy(dx: -1, dy: -1), CGRect(x: -1, y: -1, width: 12, height: 12))
        XCTAssertTrue(rect.insetBy(dx: 6, dy: 0).isNull, "幅が負になれば null")
        XCTAssertEqual(rect.offsetBy(dx: 3, dy: -2), CGRect(x: 3, y: -2, width: 10, height: 10))
        XCTAssertEqual(CGRect(x: 0.5, y: 1.2, width: 2, height: 2).integral, CGRect(x: 0, y: 1, width: 3, height: 3))
    }
}
