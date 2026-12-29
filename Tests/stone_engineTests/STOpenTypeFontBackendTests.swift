/*
STOpenTypeFontBackendTests.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(CoreText)
import CoreText
import XCTest
@testable import stone_engine

/// The fonts read from their files in Swift, held against CoreText reading the
/// same faces. What one answers the other has to, for the text to be set the
/// same on every platform
final class STOpenTypeFontBackendTests: XCTestCase {
    typealias OpenType = STOpenTypeFontBackend
    typealias CoreText = STCoreTextFontBackend

    private static let locator = STCoreTextFontLocator()

    override func setUp() {
        super.setUp()
        OpenType.locator = Self.locator
        OpenType.defaultScriptFontNames = CoreText.defaultScriptFontNames
        OpenType.fontNamesNeedToFlip = CoreText.fontNamesNeedToFlip
    }

    /// Japanese and Latin, punctuation and symbols, characters set in each
    /// face and characters missing from it
    private static let text = "吾輩は猫である。名前はまだ無い、「どこで」生れたか（とんと）見当がつかぬ！？ー〜…‥・ァヴヶ㍿𠮷ABCxyz0123,.;:!?@#&*()-=+_/\\\"'§©®™€¥"

    private func units(_ text: String) -> [UInt16] {
        Array(text.utf16)
    }

    private func assertSameGlyphsAndMetrics(fontName: String, size: CGFloat, comparesBounds: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertNotNil(Self.locator.path(forFontNamed: fontName), "no file for \(fontName)", file: file, line: line)
        let otFont = OpenType.makeFont(name: fontName, size: size, isClockwise: false)
        let ctFont = CoreText.makeFont(name: fontName, size: size, isClockwise: false)
        try XCTSkipIf(otFont.face == nil, "\(fontName) could not be read")

        // Glyphs, a unit at a time as the parser asks for them
        let units = units(Self.text)
        var otGlyphs = [STGlyph](repeating: 0, count: units.count)
        var ctGlyphs = [STGlyph](repeating: 0, count: units.count)
        let otFound = OpenType.glyphs(for: units, in: otFont, into: &otGlyphs)
        let ctFound = CoreText.glyphs(for: units, in: ctFont, into: &ctGlyphs)
        XCTAssertEqual(otFound, ctFound, "\(fontName): found", file: file, line: line)
        XCTAssertEqual(otGlyphs, ctGlyphs, "\(fontName): glyphs", file: file, line: line)

        // Advances and the ink of each glyph
        let glyphs = ctGlyphs.filter { $0 != 0 }
        var otAdvances = [CGSize](repeating: .zero, count: glyphs.count)
        var ctAdvances = [CGSize](repeating: .zero, count: glyphs.count)
        OpenType.advances(of: glyphs, in: otFont, into: &otAdvances)
        CoreText.advances(of: glyphs, in: ctFont, into: &ctAdvances)
        for index in glyphs.indices {
            XCTAssertEqual(otAdvances[index].width, ctAdvances[index].width, accuracy: 0.001,
                           "\(fontName): advance of glyph \(glyphs[index])", file: file, line: line)
        }

        if comparesBounds {
            var otRects = [CGRect](repeating: .zero, count: glyphs.count)
            var ctRects = [CGRect](repeating: .zero, count: glyphs.count)
            OpenType.boundingRects(of: glyphs, in: otFont, into: &otRects)
            CoreText.boundingRects(of: glyphs, in: ctFont, into: &ctRects)
            for index in glyphs.indices {
                let ot = otRects[index]
                let ct = ctRects[index]
                let message = "\(fontName): bounds of glyph \(glyphs[index]): \(ot) against \(ct)"
                XCTAssertEqual(ot.minX, ct.minX, accuracy: 0.01, message, file: file, line: line)
                XCTAssertEqual(ot.minY, ct.minY, accuracy: 0.01, message, file: file, line: line)
                XCTAssertEqual(ot.width, ct.width, accuracy: 0.01, message, file: file, line: line)
                XCTAssertEqual(ot.height, ct.height, accuracy: 0.01, message, file: file, line: line)
            }
        }

        // The face's own measures
        XCTAssertEqual(OpenType.ascent(of: otFont), CoreText.ascent(of: ctFont), accuracy: 0.001,
                       "\(fontName): ascent", file: file, line: line)
        XCTAssertEqual(OpenType.descent(of: otFont), CoreText.descent(of: ctFont), accuracy: 0.001,
                       "\(fontName): descent", file: file, line: line)
    }

    func testJapaneseFace() throws {
        try assertSameGlyphsAndMetrics(fontName: "HiraginoSans-W3", size: 17, comparesBounds: false)
    }

    func testLatinFace() throws {
        try assertSameGlyphsAndMetrics(fontName: "HelveticaNeue", size: 17 * 0.95, comparesBounds: true)
    }

    func testFallbackFaces() throws {
        // iOS has no Arial Unicode, and passes over it
        #if os(macOS)
        try assertSameGlyphsAndMetrics(fontName: "ArialUnicodeMS", size: 17, comparesBounds: true)
        #endif
        try assertSameGlyphsAndMetrics(fontName: "Menlo-Regular", size: 17, comparesBounds: true)
    }

    /// The table the vertical forms are read from comes out byte for byte
    func testGSUBTable() throws {
        let tag = STFontTableTag("GSUB")
        let ot = try XCTUnwrap(OpenType.table(tag: tag, ofFontNamed: "HiraginoSans-W3"))
        let ct = try XCTUnwrap(CoreText.table(tag: tag, ofFontNamed: "HiraginoSans-W3"))
        XCTAssertEqual(ot, ct)
    }

    /// Outlines and bitmaps are told apart in the emoji face
    func testOutlinesOfEmojiFace() {
        let otFont = OpenType.makeFont(name: "AppleColorEmoji", size: 17, isClockwise: false)
        let ctFont = CoreText.makeFont(name: "AppleColorEmoji", size: 17, isClockwise: false)
        for text in ["😀", "🐈", "♀", "♂", "#"] {
            var otGlyphs = [STGlyph](repeating: 0, count: text.utf16.count)
            var ctGlyphs = otGlyphs
            OpenType.glyphs(for: Array(text.utf16), in: otFont, into: &otGlyphs)
            CoreText.glyphs(for: Array(text.utf16), in: ctFont, into: &ctGlyphs)
            XCTAssertEqual(otGlyphs[0], ctGlyphs[0], text)
            XCTAssertEqual(
                OpenType.hasOutline(glyph: otGlyphs[0], in: otFont),
                CoreText.hasOutline(glyph: ctGlyphs[0], in: ctFont),
                "outline of \(text)"
            )
        }
    }

    /// Characters of more than one scalar set in a Japanese face go to the
    /// emoji face, as CoreText sends them.
    ///
    /// Only the face is held against CoreText: Apple Color Emoji joins its
    /// sequences with AAT (morx), which is Apple's alone, where the faces of
    /// other platforms join them with GSUB — tried in `testLigatures`
    func testClustersGoToEmojiFace() {
        let otFont = OpenType.makeFont(name: "HiraginoSans-W3", size: 17, isClockwise: false)
        let ctFont = CoreText.makeFont(name: "HiraginoSans-W3", size: 17, isClockwise: false)
        for text in ["🇯🇵", "👨‍👩‍👧", "1️⃣", "❤️", "👍🏽", "🏳️‍🌈"] {
            let ot = OpenType.shapeCluster(text, in: otFont)
            let ct = CoreText.shapeCluster(text, in: ctFont)
            XCTAssertEqual(ot?.fontName, ct?.fontName, "face of \(text)")
        }
    }

    /// Glyphs are joined as the GSUB of the face says, as CoreText joins them
    func testLigatures() throws {
        let name = "AvenirNext-Regular"
        try XCTSkipIf(Self.locator.path(forFontNamed: name) == nil, "no \(name)")
        let otFont = OpenType.makeFont(name: name, size: 17, isClockwise: false)
        let ctFont = CoreText.makeFont(name: name, size: 17, isClockwise: false)
        for text in ["fi", "fl", "ffi", "ffl"] {
            let ot = OpenType.shapeCluster(text, in: otFont)
            let ct = CoreText.shapeCluster(text, in: ctFont)
            XCTAssertNotNil(ot, text)
            XCTAssertEqual(ot?.glyph, ct?.glyph, "glyph of \(text)")
            XCTAssertEqual(ot?.fontName, ct?.fontName, "face of \(text)")
        }
    }
}
#endif
