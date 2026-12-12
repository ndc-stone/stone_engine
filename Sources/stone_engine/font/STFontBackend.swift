/*
STFontBackend.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// What the engine asks of the fonts of the platform it runs on.
///
/// Everything else about a character — which face it is set in, where it
/// goes, how it turns in vertical text — the engine works out itself. What it
/// cannot work out is what is inside a font: which glyph stands for a
/// character, how far it sends the line on, where its ink is, and the tables
/// the font carries. This is that, and only that.
///
/// `STFontBackend` is the one for the platform being built for, chosen when
/// the engine is built rather than while it runs, so that each call goes
/// straight to it: the parser asks this for every character it has not seen.
/// The protocol is there to say what one has to answer, and to have the
/// compiler hold each to it
protocol STFontBackendProtocol {
    /// A face at a size, as the platform holds it
    associatedtype Font

    /// The faces each script is set in unless told otherwise, the first
    /// before the rest
    static var defaultScriptFontNames: [STScript: [String]] { get }

    /// The faces drawn from colour bitmaps, which come out upside down where
    /// the text is drawn top down and have to be turned over
    static var fontNamesNeedToFlip: [String] { get }

    /// Whether the platform has a face of the name given, by its PostScript
    /// name. One it does not have may still be made, out of another face
    static func hasFont(named name: String) -> Bool

    /// The face of the name given at the size given.
    ///
    /// Its glyphs are measured top down: the top of a glyph's ink is above
    /// its baseline, and below nought. Turned a quarter clockwise where
    /// `isClockwise`, for a glyph laid on its side in vertical text
    static func makeFont(name: String, size: CGFloat, isClockwise: Bool) -> Font

    /// The glyphs for the UTF-16 units given, one for each unit, written into
    /// `glyphs`, which is as long as `units`. A unit the face has no glyph for
    /// is given 0. A surrogate pair is looked up on its own, as two units of
    /// which the first is given the glyph. False where any unit had none
    @discardableResult
    static func glyphs(for units: [UInt16], in font: Font, into glyphs: inout [STGlyph]) -> Bool

    /// How far each glyph sends the line on, set across
    static func advances(of glyphs: [STGlyph], in font: Font, into advances: inout [CGSize])

    /// Where each glyph's ink is against its origin, top down
    static func boundingRects(of glyphs: [STGlyph], in font: Font, into rects: inout [CGRect])

    /// How far the face reaches above its baseline
    static func ascent(of font: Font) -> CGFloat

    /// How far the face reaches below its baseline, as a positive length
    static func descent(of font: Font) -> CGFloat

    /// Whether the glyph is drawn from an outline rather than from a bitmap
    static func hasOutline(glyph: STGlyph, in font: Font) -> Bool

    /// The glyph a character of more than one scalar is set as, shaped as a
    /// whole — a flag, a family, a keycap — and the face it was found in,
    /// which is not always the face asked: the platform falls back to the
    /// face that has it. Nil where it is set as nothing
    static func shapeCluster(_ text: String, in font: Font) -> (glyph: STGlyph, fontName: String?)?

    /// The table of the tag given — `GSUB`, say — of the face of the name
    /// given, as it is in the font file. Nil where the face has none
    static func table(tag: UInt32, ofFontNamed name: String) -> Data?
}

/// The fonts of the platform being built for: CoreText on Apple's platforms,
/// and the font files read in Swift everywhere else. `STONE_OPENTYPE_FONTS`
/// reads the files on Apple's platforms too, to hold the two against each
/// other (see Package.swift)
#if STONE_APPLE && !STONE_OPENTYPE_FONTS
typealias STFontBackend = STCoreTextFontBackend
#else
typealias STFontBackend = STOpenTypeFontBackend
#endif

/// A face at a size, as the platform holds it
typealias STPlatformFont = STFontBackend.Font

/// The tag of a font table, from its four letters
func STFontTableTag(_ name: StaticString) -> UInt32 {
    precondition(name.utf8CodeUnitCount == 4)
    return name.withUTF8Buffer { bytes in
        bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }
}
