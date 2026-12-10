/*
STGlyphOutlineTests.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(CoreText)
import CoreText
import XCTest
@testable import stone_engine

/// The outlines read from the font files in Swift, held against those
/// CoreText draws the same glyphs with: the box each fills has to be the
/// same, to the unit
final class STGlyphOutlineTests: XCTestCase {
    private static let locator = STCoreTextFontLocator()

    private static let text = "吾輩は猫である。「どこで」生れたか（とんと）見当がつかぬ！？ー〜…ァヴ𠮷ABCxyz0123,.;:@&éÅçñ"

    /// A face read from its file, and CoreText's at its em, where outlines
    /// are in font units
    private func faces(_ name: String) throws -> (STFontFace, CTFont) {
        let path = try XCTUnwrap(Self.locator.path(forFontNamed: name), "no file for \(name)")
        let file = try XCTUnwrap(STFontFile(path: path))
        let face = try XCTUnwrap(file.faceOffsets.lazy.compactMap { STFontFace(file: file, offset: $0) }.first { $0.postScriptName == name })
        return (face, CTFontCreateWithName(name as CFString, face.unitsPerEm, nil))
    }

    private func path(_ outline: STGlyphOutline) -> CGPath {
        let path = CGMutablePath()
        for element in outline.elements {
            switch element {
            case .move(let point): path.move(to: point)
            case .line(let point): path.addLine(to: point)
            case .quad(let control, let point): path.addQuadCurve(to: point, control: control)
            case .cubic(let first, let second, let point): path.addCurve(to: point, control1: first, control2: second)
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    private func assertSameOutlines(fontName: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let (face, ctFont) = try faces(fontName)
        var compared = 0
        for scalar in Self.text.unicodeScalars {
            let glyph = face.glyph(for: scalar.value)
            guard glyph != 0 else { continue }
            let outline = try XCTUnwrap(face.outline(of: glyph), "\(fontName): no outline for \(scalar)", file: file, line: line)
            let expected = try XCTUnwrap(CTFontCreatePathForGlyph(ctFont, CGGlyph(glyph), nil)).boundingBoxOfPath
            let found = path(outline).boundingBoxOfPath
            for (a, b, what) in [(found.minX, expected.minX, "minX"), (found.minY, expected.minY, "minY"),
                                 (found.maxX, expected.maxX, "maxX"), (found.maxY, expected.maxY, "maxY")] {
                XCTAssertEqual(a, b, accuracy: 1, "\(fontName): \(what) of \(scalar)", file: file, line: line)
            }
            compared += 1
        }
        XCTAssertGreaterThan(compared, 20, fontName, file: file, line: line)
    }

    /// CFF, CID-keyed: a CJK face, as Noto Sans CJK is
    func testCFFOutlines() throws {
        try assertSameOutlines(fontName: "HiraginoSans-W3")
    }

    /// glyf, the accented letters composites of others
    func testGlyfOutlines() throws {
        try assertSameOutlines(fontName: "ArialMT")
    }

    func testSVGPathData() {
        var outline = STGlyphOutline()
        outline.elements = [.move(CGPoint(x: 0, y: 0)), .line(CGPoint(x: 10.5, y: 0)),
                            .quad(CGPoint(x: 20, y: 5), CGPoint(x: 10, y: 10.25)), .close]
        XCTAssertEqual(outline.svgPathData, "M0 0 L10.5 0 Q20 5 10 10.25 Z")
    }
}
#endif
