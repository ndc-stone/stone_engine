/*
STOpenTypeFontBackend.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Where the faces a text is set in are found on the platform
protocol STFontLocator: AnyObject {
    /// The file holding the face of the PostScript name given, nil where the
    /// platform has no such face
    func path(forFontNamed name: String) -> String?

    /// The face the platform would set a text in that the face given has
    /// nothing for — an emoji in a Japanese face, say. Nil where it has none
    /// to offer
    func fallbackFontName(for text: String, near name: String) -> String?
}

/// The fonts of a platform read from the font files themselves, in Swift.
///
/// For a platform whose own font machinery is out of the engine's reach, or
/// too far away to be asked a question for every character: on Android the
/// fonts are known to Java, and a call there and back for every character is
/// more than setting the character takes. Here the files are mapped once and
/// read directly, and the platform is asked only where a face is
/// (`STFontLocator`).
///
/// What it does not read, it makes up: where a glyph keeps its outline in CFF
/// or draws from a bitmap, the box its ink is taken to fill is the line's, the
/// width of its advance — the engine looks at that box only to centre a
/// colour emoji, which is a bitmap the face gives no outline for
enum STOpenTypeFontBackend: STFontBackendProtocol {
    /// A face at a size
    final class Font {
        let face: STFontFace?
        let size: CGFloat
        let isClockwise: Bool

        /// From font units to points
        let scale: CGFloat

        init(face: STFontFace?, size: CGFloat, isClockwise: Bool) {
            self.face = face
            self.size = size
            self.isClockwise = isClockwise
            self.scale = face.map { size / $0.unitsPerEm } ?? 0
        }
    }

    /// Where the faces are found. Set by the platform before the first text
    /// is set; on Apple's platforms CoreText says
    #if STONE_APPLE
    static var locator: STFontLocator? = STCoreTextFontLocator()
    #elseif os(Android)
    static var locator: STFontLocator? = STAndroidFontLocator()
    #elseif os(WASI)
    static var locator: STFontLocator? = STMemoryFontLocator()
    #else
    static var locator: STFontLocator?
    #endif

    /// The faces of Android unless told otherwise, and those of Apple's
    /// platforms there, so that a text is set in the same faces whichever
    /// reads them
    #if STONE_APPLE
    static var defaultScriptFontNames = STCoreTextFontBackend.defaultScriptFontNames
    static var fontNamesNeedToFlip = STCoreTextFontBackend.fontNamesNeedToFlip
    #else
    static var defaultScriptFontNames: [STScript: [String]] = systemScriptFontNames([
        .latin: ["Roboto-Regular"],
        .japanese: ["NotoSansCJKJP-Regular"],
        // Android 15 and later keep the flags in a face of their own
        .emoji: ["NotoColorEmoji", "NotoColorEmojiFlags"],
    ])
    static var fontNamesNeedToFlip = [
        "NotoColorEmoji",
        "NotoColorEmojiFlags",
        // Samsung's, which its devices set an emoji in before Noto's
        "SamsungColorEmoji",
    ]

    /// The faces of AOSP, each the system does not have replaced by the one
    /// it sets the script's sample in: a maker's device may set Japanese in
    /// a face of its own, as Samsung's do in SECCJKjp-Regular
    static func systemScriptFontNames(_ names: [STScript: [String]]) -> [STScript: [String]] {
        guard let locator else { return names }
        var resolved = names
        for (script, sample) in [(STScript.latin, "A"), (.japanese, "あ")] {
            guard let name = names[script]?.first, locator.path(forFontNamed: name) == nil,
                  let system = locator.fallbackFontName(for: sample, near: name)
            else { continue }
            resolved[script] = [system]
        }
        return resolved
    }
    #endif

    static func hasFont(named name: String) -> Bool {
        registry.face(named: name) != nil
    }

    static func makeFont(name: String, size: CGFloat, isClockwise: Bool) -> Font {
        Font(face: registry.face(named: name), size: size, isClockwise: isClockwise)
    }

    @discardableResult
    static func glyphs(for units: [UInt16], in font: Font, into glyphs: inout [STGlyph]) -> Bool {
        guard let face = font.face else {
            for index in glyphs.indices { glyphs[index] = 0 }
            return false
        }

        var found = true
        var index = 0
        while index < units.count {
            let unit = units[index]

            // A surrogate pair is one character, given to its first unit
            if (0xD800 ... 0xDBFF).contains(unit), index + 1 < units.count,
               (0xDC00 ... 0xDFFF).contains(units[index + 1]) {
                let scalar = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(units[index + 1]) - 0xDC00)
                glyphs[index] = face.glyph(for: scalar)
                glyphs[index + 1] = 0
                if glyphs[index] == 0 { found = false }
                index += 2
                continue
            }

            glyphs[index] = face.glyph(for: UInt32(unit))
            if glyphs[index] == 0 { found = false }
            index += 1
        }
        return found
    }

    static func advances(of glyphs: [STGlyph], in font: Font, into advances: inout [CGSize]) {
        guard let face = font.face else { return }
        for index in glyphs.indices {
            advances[index] = CGSize(width: face.advance(of: glyphs[index]) * font.scale, height: 0)
        }
    }

    static func boundingRects(of glyphs: [STGlyph], in font: Font, into rects: inout [CGRect]) {
        guard let face = font.face else { return }
        let scale = font.scale
        for index in glyphs.indices {
            let glyph = glyphs[index]
            if let bounds = face.outlineBounds(of: glyph) {
                // Top down, as the page is
                rects[index] = CGRect(
                    x: bounds.xMin * scale,
                    y: -bounds.yMax * scale,
                    width: (bounds.xMax - bounds.xMin) * scale,
                    height: (bounds.yMax - bounds.yMin) * scale
                )
            }
            else if glyph == 0 || face.advance(of: glyph) == 0 {
                rects[index] = .zero
            }
            else {
                // No outline to measure: the line's box, the advance wide
                rects[index] = CGRect(
                    x: 0,
                    y: -face.ascender * scale,
                    width: face.advance(of: glyph) * scale,
                    height: (face.ascender + face.descender) * scale
                )
            }
        }
    }

    static func ascent(of font: Font) -> CGFloat {
        (font.face?.ascender ?? 0) * font.scale
    }

    static func descent(of font: Font) -> CGFloat {
        (font.face?.descender ?? 0) * font.scale
    }

    static func hasOutline(glyph: STGlyph, in font: Font) -> Bool {
        font.face?.hasOutline(glyph) ?? false
    }

    static func shapeCluster(_ text: String, in font: Font) -> (glyph: STGlyph, fontName: String?)? {
        let scalars = text.unicodeScalars.map(\.value)
        guard !scalars.isEmpty else { return nil }

        // An emoji sequence is set in the emoji face, wherever it begins:
        // a ❤ asked to be an emoji, a keycap, a flag, a family
        var face = font.face
        let asksForEmoji = scalars.contains(where: Self.marksEmojiSequence)
        let isEmojiFace = face.map { fontNamesNeedToFlip.contains($0.postScriptName) } ?? false
        if face == nil || (asksForEmoji && !isEmojiFace) || face?.glyph(for: scalars[0]) == 0 {
            if let fallback = fallbackFace(for: text, near: face?.postScriptName ?? "") {
                face = fallback
            }
        }
        guard let face = face else { return nil }

        // Joined as a whole where the face joins them, without the variation
        // selectors where it does not, and the first character's own glyph
        // otherwise
        let glyphs = scalars.map { face.glyph(for: $0) }
        if let ligature = face.ligature(of: glyphs) {
            return (ligature, face.postScriptName)
        }
        let selected = scalars.filter { !Self.isVariationSelector($0) }.map { face.glyph(for: $0) }
        if selected.count != glyphs.count, let ligature = face.ligature(of: selected) {
            return (ligature, face.postScriptName)
        }

        // An emoji sequence the face has each character of but does not join
        // may be joined in another: Android keeps the flags apart from the
        // rest of the emoji, whose face has the letters a flag is spelled in
        if scalars.count > 1, asksForEmoji,
           let other = fallbackFace(for: text, near: face.postScriptName), other !== face,
           let ligature = other.ligature(of: scalars.map { other.glyph(for: $0) }) {
            return (ligature, other.postScriptName)
        }
        return (glyphs[0], face.postScriptName)
    }

    static func table(tag: UInt32, ofFontNamed name: String) -> Data? {
        registry.face(named: name)?.table(tag: tag)
    }

    //--------------------------------------------------------------//
    // MARK: - Faces
    //--------------------------------------------------------------//

    private static let registry = STFontRegistry()

    /// The face a text the face named has nothing for is set in: the one the
    /// platform offers, or the first emoji face that has its first character
    private static func fallbackFace(for text: String, near name: String) -> STFontFace? {
        if let fallbackName = locator?.fallbackFontName(for: text, near: name),
           let face = registry.face(named: fallbackName) {
            return face
        }
        guard let first = text.unicodeScalars.first?.value else { return nil }
        for emojiName in defaultScriptFontNames[.emoji] ?? [] {
            if let face = registry.face(named: emojiName), face.glyph(for: first) != 0 {
                return face
            }
        }
        return nil
    }

    private static func marksEmojiSequence(_ scalar: UInt32) -> Bool {
        scalar == 0xFE0F // emoji presentation
            || scalar == 0x200D // zero width joiner
            || scalar == 0x20E3 // keycap
            || (0x1F1E6 ... 0x1F1FF).contains(scalar) // regional indicator
            || (0x1F3FB ... 0x1F3FF).contains(scalar) // skin tone
    }

    private static func isVariationSelector(_ scalar: UInt32) -> Bool {
        (0xFE00 ... 0xFE0F).contains(scalar)
    }
}

/// The faces opened so far, by PostScript name, and the files they are in
final class STFontRegistry {
    private var faces = [String: STFontFace]()
    private var missing = Set<String>()
    private var files = [String: [STFontFace]]()

    func face(named name: String) -> STFontFace? {
        if let face = faces[name] { return face }
        guard !missing.contains(name),
              let path = STOpenTypeFontBackend.locator?.path(forFontNamed: name)
        else {
            missing.insert(name)
            return nil
        }

        // Every face of the file is read once, and each kept by its name
        let fileFaces = files[path] ?? Self.faces(at: path)
        files[path] = fileFaces
        for face in fileFaces where faces[face.postScriptName] == nil {
            faces[face.postScriptName] = face
        }

        guard let face = faces[name] else {
            missing.insert(name)
            return nil
        }
        return face
    }

    private static func faces(at path: String) -> [STFontFace] {
        guard let file = STFontFile(path: path) else { return [] }
        return file.faceOffsets.compactMap { STFontFace(file: file, offset: $0) }
    }
}
