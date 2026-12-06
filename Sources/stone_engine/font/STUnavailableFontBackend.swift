/*
STUnavailableFontBackend.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if !STONE_APPLE
import Foundation

/// The fonts of a platform the engine has not yet been taught to read.
///
/// Only there so that the rest of the engine builds: it stops at the first
/// question. A platform the engine is to run on is given a backend of its own
/// in its place (see STFontBackend)
enum STUnavailableFontBackend: STFontBackendProtocol {
    final class Font {}

    static let defaultScriptFontNames: [STScript: [String]] = [
        .latin: [],
        .japanese: [],
        .emoji: [],
    ]

    static let fontNamesNeedToFlip = [String]()

    static func makeFont(name: String, size: CGFloat, isClockwise: Bool) -> Font {
        unavailable()
    }

    @discardableResult
    static func glyphs(for units: [UInt16], in font: Font, into glyphs: inout [STGlyph]) -> Bool {
        unavailable()
    }

    static func advances(of glyphs: [STGlyph], in font: Font, into advances: inout [CGSize]) {
        unavailable()
    }

    static func boundingRects(of glyphs: [STGlyph], in font: Font, into rects: inout [CGRect]) {
        unavailable()
    }

    static func ascent(of font: Font) -> CGFloat {
        unavailable()
    }

    static func descent(of font: Font) -> CGFloat {
        unavailable()
    }

    static func hasOutline(glyph: STGlyph, in font: Font) -> Bool {
        unavailable()
    }

    static func shapeCluster(_ text: String, in font: Font) -> (glyph: STGlyph, fontName: String?)? {
        unavailable()
    }

    static func table(tag: UInt32, ofFontNamed name: String) -> Data? {
        unavailable()
    }

    private static func unavailable() -> Never {
        fatalError("stone_engine has no font backend for this platform yet")
    }
}
#endif
