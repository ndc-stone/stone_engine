/*
STCoreTextFontBackend.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if STONE_APPLE
import Foundation
import CoreText

/// The fonts of Apple's platforms, read through CoreText
enum STCoreTextFontBackend: STFontBackendProtocol {
    typealias Font = CTFont

    static let defaultScriptFontNames: [STScript: [String]] = [
        .latin: ["HelveticaNeue"],
        .japanese: ["HiraginoSans-W3"],
        .emoji: ["AppleColorEmoji", "ArialUnicodeMS", "MS-Gothic", "Menlo-Regular"],
    ]

    static let fontNamesNeedToFlip = [
        "AppleColorEmoji",
    ]

    static func makeFont(name: String, size: CGFloat, isClockwise: Bool) -> CTFont {
        // Turned over, so that the glyphs are measured top down as the page
        // is, and a quarter clockwise on top of that where asked
        var transform: CGAffineTransform = .identity
        transform = transform.scaledBy(x: 1, y: -1)
        if isClockwise {
            transform = transform.rotated(by: .pi * -0.5)
        }
        return CTFontCreateWithName(name as CFString, size, &transform)
    }

    static func hasFont(named name: String) -> Bool {
        // CoreText makes a face of any name, out of a face it has where it
        // has none of that name, and says which it made
        let font = CTFontCreateWithName(name as CFString, 1, nil)
        return CTFontCopyPostScriptName(font) as String == name
    }

    @inline(__always)
    @discardableResult
    static func glyphs(for units: [UInt16], in font: CTFont, into glyphs: inout [STGlyph]) -> Bool {
        CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
    }

    @inline(__always)
    static func advances(of glyphs: [STGlyph], in font: CTFont, into advances: inout [CGSize]) {
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
    }

    @inline(__always)
    static func boundingRects(of glyphs: [STGlyph], in font: CTFont, into rects: inout [CGRect]) {
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, &rects, glyphs.count)
    }

    static func ascent(of font: CTFont) -> CGFloat {
        CTFontGetAscent(font)
    }

    static func descent(of font: CTFont) -> CGFloat {
        CTFontGetDescent(font)
    }

    static func hasOutline(glyph: STGlyph, in font: CTFont) -> Bool {
        CTFontCreatePathForGlyph(font, glyph, nil) != nil
    }

    static func shapeCluster(_ text: String, in font: CTFont) -> (glyph: STGlyph, fontName: String?)? {
        // Shaped as a whole so that OpenType ligatures apply: a pair of
        // regional indicators such as 🇯🇵 comes out as one flag. Looking the
        // scalars up one by one would give each its own glyph
        let attributedString = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ])
        let line = CTLineCreateWithAttributedString(attributedString as CFAttributedString)

        // A composed character comes out as one glyph in the first run
        let glyphRuns = CTLineGetGlyphRuns(line)
        guard CFArrayGetCount(glyphRuns) > 0 else { return nil }
        let glyphRun = unsafeBitCast(CFArrayGetValueAtIndex(glyphRuns, 0), to: CTRun.self)
        guard CTRunGetGlyphCount(glyphRun) > 0 else { return nil }

        var glyph: CGGlyph = 0
        CTRunGetGlyphs(glyphRun, CFRange(location: 0, length: 1), &glyph)

        // The face CoreText set it in. Where the first scalar is no emoji of
        // its own (a keycap 1️⃣, ❤️), CoreText falls back to the emoji face,
        // and the glyph is that face's
        var fontName: String?
        let attributes = CTRunGetAttributes(glyphRun) as NSDictionary
        if let fontAttribute = attributes[kCTFontAttributeName as String] {
            let runFont = fontAttribute as! CTFont
            fontName = CTFontCopyPostScriptName(runFont) as String
        }

        return (glyph: glyph, fontName: fontName)
    }

    static func table(tag: UInt32, ofFontNamed name: String) -> Data? {
        let font = CTFontCreateWithName(name as CFString, 18.0, nil)
        guard let table = CTFontCopyTable(font, CTFontTableTag(tag), CTFontTableOptions(rawValue: 0)) else {
            return nil
        }
        return table as Data
    }
}
#endif
