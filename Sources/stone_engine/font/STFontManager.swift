/*
STFontManager.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
#if STONE_APPLE
import CoreText
#endif

open class STFontManager {
    public init() {
    }

    public static let fontNamesNeedToFlip = STFontBackend.fontNamesNeedToFlip
    
    // Font name. Each platform has faces of its own to start from
    private var scriptFontNames: [STScript: [String]] = STFontBackend.defaultScriptFontNames
    private var possibleFontNames = [String]()
    private var possibleScripts = [STScript]()

    // How many of the font IDs are the scripts' own faces. The faces styles
    // ask for come after them, so that the IDs of the scripts' faces stay as
    // they are however many of those are added, and a character no style
    // asks a face for is never set in one of them
    private var scriptFontCount = 0

    // The faces styles ask for (STStyle.fontName), each as the script it sets,
    // in the order they were first asked for, and their font IDs
    struct StyleFontKey: Hashable {
        let fontName: String
        let script: STScript
    }
    private var styleFonts = [StyleFontKey]()
    private var styleFontIds = [StyleFontKey: Int]()
    
    // Font scale. An emoji glyph fills its whole em box, where a Japanese glyph
    // only inks about 83% of it, so emoji set at the text size touch each other
    // while the text around them breathes. 0.85 gives emoji the same gap between
    // neighbours as the Japanese text they sit in.
    private var scriptFontScales: [STScript: CGFloat] = [
        .latin: 0.95,
        .japanese: 1.0,
        .emoji: 0.85,
    ]
    
    // MARK: - Optimized Font Cache with Struct Keys
    struct FontCacheKey: Hashable {
        let fontId: Int
        let sizeInt: Int  // size * 100 for precision
        let isClockwise: Bool
        
        init(fontId: Int, size: CGFloat, isClockwise: Bool) {
            self.fontId = fontId
            self.sizeInt = Int(size * 100)
            self.isClockwise = isClockwise
        }
        
        // Optimized hash function for better performance
        func hash(into hasher: inout Hasher) {
            hasher.combine(fontId)
            hasher.combine(sizeInt)
            hasher.combine(isClockwise)
        }
        
        // Optimized equality check
        static func == (lhs: FontCacheKey, rhs: FontCacheKey) -> Bool {
            return lhs.fontId == rhs.fontId && 
                   lhs.sizeInt == rhs.sizeInt && 
                   lhs.isClockwise == rhs.isClockwise
        }
    }
    
    // MARK: - Glyph metrics cache
    public struct GlyphMetrics {
        public let glyph: STGlyph
        public let advance: CGSize
        public let boundingRect: CGRect
    }
    // Keyed by Unicode scalar rather than Character: hashing a Character normalizes
    // the grapheme, which is far more expensive, and only single-scalar characters
    // are ever cached (composed ones are shaped by CoreText and never stored).
    struct GlyphMetricsKey: Hashable {
        let fontId: Int
        let sizeInt: Int  // size * 100 for precision
        let isVertical: Bool
        let scalar: UInt32

        init(fontId: Int, size: CGFloat, isVertical: Bool, scalar: UInt32) {
            self.fontId = fontId
            self.sizeInt = Int(size * 100)
            self.isVertical = isVertical
            self.scalar = scalar
        }
    }

    struct StyleCharKey: Hashable {
        let char: Character
        let fontName: String
    }

    // Whether a single glyph of a flipping font is drawn from a colour bitmap
    struct GlyphFlipKey: Hashable {
        let fontId: Int
        let glyph: STGlyph
    }

    // Caches (per-instance: fontId is an index into this instance's possibleFontNames)
    private var charToFontId = [Character: Int]()
    private var styleCharToFontId = [StyleCharKey: Int]()
    private var isFontAvailable = [String: Bool]()
    private var fontCache = [FontCacheKey: STPlatformFont]()
    private var glyphMetricsCache = [GlyphMetricsKey: GlyphMetrics]()
    private var glyphFlipCache = [GlyphFlipKey: Bool]()

    // Signature of the font configuration the caches were built for
    private var cacheConfigSignature: String = ""

    // Bumped every time refresh() sees a different font configuration.
    //
    // Glyphs and advances belong to the fonts they were resolved with, so a
    // parse is only valid for one configuration. Callers that cache a parse
    // compare this against the version they parsed at, and parse again when it
    // moved (see STLabel.performParseAndLayout).
    public private(set) var configurationVersion: Int = 0
}

extension STFontManager {
    //--------------------------------------------------------------//
    // MARK: - Font
    //--------------------------------------------------------------//
    
    // A variation selector 16 asks for colour emoji presentation whatever block
    // the character it follows belongs to
    private static let variationSelector16: UInt32 = 0xfe0f

    // The punctuation of the General Punctuation block (U+2000-206F): '…',
    // '‥', '―', '“' and so on. No script claims it, so it would be set in the
    // first font that has it, a Latin one. A Latin '…' is small and sits on
    // the baseline, and on its side in vertical text its dots run down the
    // left of the line; its advance is not always a full em either, so the
    // characters after it come off the manuscript grid. It is set in the
    // Japanese font instead, as stone 1.2 did for everything past Latin-1:
    // the Japanese '…' sits in the middle of the em, across and, on its side,
    // down. Vertical text turns it on its side rather than substituting a
    // vertical form (see STContext.isClockwise(run:)), as 1.2 did too.
    public static func isPunctuationSetInJapaneseFont(scalar: UInt32) -> Bool {
        return (0x2000 ... 0x206f).contains(scalar)
    }

    func fontId(char: Character) -> Int {
        // Check cache
        if let fontId = charToFontId[char] {
            return fontId
        }

        // Look the base scalar up on its own. The modifiers of a composed
        // character (variation selector, skin tone, ZWJ) are not covered by any
        // single font, and STParser shapes the composed glyph through CoreText
        // afterwards anyway.
        guard let baseScalar = char.unicodeScalars.first else { return 0 }

        // Get script
        var script = baseScalar.script
        if char.unicodeScalars.contains(where: { $0.value == Self.variationSelector16 }) {
            script = .emoji
        }

        // Set the General Punctuation in the Japanese font
        if script == nil, Self.isPunctuationSetInJapaneseFont(scalar: baseScalar.value) {
            script = .japanese
        }

        // Decide font ID and cache it
        let fontId = fontId(scalar: baseScalar, script: script)
        charToFontId[char] = fontId

        return fontId
    }

    private func fontId(scalar: Unicode.Scalar, script: STScript?) -> Int {
        // Decide font ID. The script's own fonts come first, then every other
        // font: a character can belong to a script and still be missing from
        // its fonts (an emoji sitting in the Dingbats or Miscellaneous
        // Technical block, say), and drawing it with the default font would
        // only produce .notdef, so any font that has the glyph is preferable.
        let chars = utf16Units(string: String(scalar))
        var glyphs = [STGlyph](repeating: 0, count: chars.count)
        for fontId in fontIdSearchOrder(script: script) {
            let font = STFontBackend.makeFont(name: possibleFontNames[fontId], size: 17, isClockwise: false)
            if STFontBackend.glyphs(for: chars, in: font, into: &glyphs), glyphs[0] > 0 {
                return fontId
            }
        }

        // Use default font ID
        return 0
    }

    private func fontIdSearchOrder(script: STScript?) -> [Int] {
        // List the script's own font IDs first, the remaining ones after. The
        // faces styles ask for are not among them: those are for the
        // characters the styles are laid over, and no others
        var fontIds = [Int]()
        fontIds.reserveCapacity(scriptFontCount)
        for fontId in 0 ..< scriptFontCount where possibleScripts[fontId] == script {
            fontIds.append(fontId)
        }
        for fontId in 0 ..< scriptFontCount where possibleScripts[fontId] != script {
            fontIds.append(fontId)
        }

        return fontIds
    }

    /// The font ID of a character set in a style, in the face the style asks
    /// for the script the character is set as (`STStyle.fontName(script:)`),
    /// as `fontId(char:fontName:)` gives it
    func fontId(char: Character, style: STStyle) -> Int {
        // The face without the style, and the script it sets
        let fontId = fontId(char: char)
        guard style.hasFontName else { return fontId }

        return self.fontId(char: char, fontName: style.fontName(script: possibleScripts[fontId]))
    }

    /// The font ID of a character set in a style that asks for a face of its
    /// own (`STStyle.fontName`).
    ///
    /// The face the style asks for, where the platform has it and it has a
    /// glyph for the character; otherwise the face the character is set in
    /// without the style. The face is set as the script the character would
    /// be set in without it, so it is as large, and turned in vertical text
    /// as, the characters of that script. An emoji keeps its own face, and so
    /// does a character of more than one scalar, which is shaped as a whole
    func fontId(char: Character, fontName: String?) -> Int {
        // The face without the style
        let fontId = fontId(char: char)
        guard let fontName else { return fontId }

        // Check cache
        let key = StyleCharKey(char: char, fontName: fontName)
        if let styleFontId = styleCharToFontId[key] {
            return styleFontId
        }

        // Decide font ID and cache it
        var styleFontId = fontId
        let script = possibleScripts[fontId]
        if script != .emoji,
           char.unicodeScalars.count == 1,
           let scalar = char.unicodeScalars.first,
           isAvailable(fontName: fontName) {
            let font = STFontBackend.makeFont(name: fontName, size: 17, isClockwise: false)
            let units = utf16Units(string: String(scalar))
            var glyphs = [STGlyph](repeating: 0, count: units.count)
            if STFontBackend.glyphs(for: units, in: font, into: &glyphs), glyphs[0] > 0 {
                styleFontId = self.styleFontId(fontName: fontName, script: script)
            }
        }
        styleCharToFontId[key] = styleFontId

        return styleFontId
    }

    /// The font ID of a face a style asks for, set as a script, added after
    /// the faces there are the first time it is asked for
    private func styleFontId(fontName: String, script: STScript) -> Int {
        let key = StyleFontKey(fontName: fontName, script: script)
        if let fontId = styleFontIds[key] {
            return fontId
        }

        let fontId = possibleFontNames.count
        possibleFontNames.append(fontName)
        possibleScripts.append(script)
        styleFonts.append(key)
        styleFontIds[key] = fontId

        return fontId
    }

    /// Whether the platform has a face of the name. A face it does not have
    /// is made all the same, out of some other face, and would be set in
    /// that one's glyphs
    private func isAvailable(fontName: String) -> Bool {
        if let isAvailable = isFontAvailable[fontName] {
            return isAvailable
        }
        let isAvailable = STFontBackend.hasFont(named: fontName)
        isFontAvailable[fontName] = isAvailable

        return isAvailable
    }

    func fontId(fontName: String) -> Int? {
        // Map a font name to its font ID (index into possibleFontNames)
        return possibleFontNames.firstIndex(of: fontName)
    }

    #if STONE_APPLE
    /// The CoreText face a font ID is set in at a size, turned over to be
    /// drawn top down, and on its side where `isClockwise`
    public func ctFont(fontId: Int, size: CGFloat, isClockwise: Bool = false) -> CTFont {
        #if STONE_OPENTYPE_FONTS
        // The text is measured from the font files, and drawn with CoreText
        let scaledSize = size * scriptFontScales[possibleScripts[fontId]]!
        return STCoreTextFontBackend.makeFont(name: possibleFontNames[fontId], size: scaledSize, isClockwise: isClockwise)
        #else
        return platformFont(fontId: fontId, size: size, isClockwise: isClockwise)
        #endif
    }
    #endif

    /// The face a font ID is set in at a size, as the platform holds it
    func platformFont(fontId: Int, size: CGFloat, isClockwise: Bool = false) -> STPlatformFont {
        // Decide font size
        let script = possibleScripts[fontId]
        let fontScale = scriptFontScales[script]!
        let size = size * fontScale
        
        // Get from cache
        let cacheKey = FontCacheKey(fontId: fontId, size: size, isClockwise: isClockwise)
        if let cachedFont = fontCache[cacheKey] {
            return cachedFont
        }
        
        // Create font and cache it with struct key
        let font = STFontBackend.makeFont(name: possibleFontNames[fontId], size: size, isClockwise: isClockwise)
        fontCache[cacheKey] = font
        
        return font
    }
    
    //--------------------------------------------------------------//
    // MARK: - Glyph metrics cache
    //--------------------------------------------------------------//

    func cachedGlyphMetrics(fontId: Int, size: CGFloat, isVertical: Bool, scalar: UInt32) -> GlyphMetrics? {
        return glyphMetricsCache[GlyphMetricsKey(fontId: fontId, size: size, isVertical: isVertical, scalar: scalar)]
    }

    func setGlyphMetrics(_ metrics: GlyphMetrics, fontId: Int, size: CGFloat, isVertical: Bool, scalar: UInt32) {
        glyphMetricsCache[GlyphMetricsKey(fontId: fontId, size: size, isVertical: isVertical, scalar: scalar)] = metrics
    }

    // The ascent a line's em box is measured from.
    //
    // Runs on a line share a baseline, but each one's frame is its own font's
    // ascent above it, and fonts do not agree. A run that has to be fitted to the
    // line rather than to its own font - a colour emoji, whose ascent reaches far
    // above the baseline - is placed against this instead, so it lands on the same
    // box as the text it sits in.
    func primaryAscent(size: CGFloat) -> CGFloat {
        guard let fontName = scriptFontNames[.japanese]?.first,
              let fontId = fontId(fontName: fontName) else {
            return ascent(fontId: 0, size: size)
        }
        return ascent(fontId: fontId, size: size)
    }
    
    func ascent(fontId: Int, size: CGFloat) -> CGFloat {
        // Get descent
        return STFontBackend.ascent(of: platformFont(fontId: fontId, size: size))
    }
    
    func descent(fontId: Int, size: CGFloat) -> CGFloat {
        // Get descent
        return STFontBackend.descent(of: platformFont(fontId: fontId, size: size))
    }

    /// How tall a line has to be for the faces a text is set in, against the
    /// size it is set at.
    ///
    /// What `STContext.lineHeightScale` has to be at the least. A line is
    /// given the height it is told and no more, and a face reaching from well
    /// above the em square to well below it is a face cut off at the foot of a
    /// line only an em tall — Chalkboard SE ascends 1.13 em and descends 0.28,
    /// which is 1.41 em of letter asked to stand in 1.00 em of line.
    ///
    /// One at or above this leaves every letter whole. Below it, the feet of
    /// the letters are cut off, and nothing says so: the text is laid out and
    /// measured by the line it was given, and only the drawing runs past it.
    ///
    /// Nothing here about readings. A reading is set in the room the line
    /// leaves above the letters, which is room this does not ask for — see
    /// `rubyFontScale`, and add what a reading needs on top of this.
    ///
    /// Asked of the face at the head of each chain, which is the one a text is
    /// set in. The ones behind it are reached only for a character the first
    /// has no glyph for, and a line sized for every face a chain might fall
    /// back to is a line sized for none of them
    public var minimumLineHeightScale: CGFloat {
        // The scripts a text is set in. Emoji are left out: they are given the
        // line's own em box and their ink centred in it — see STLayout — so
        // however far they reach, they do not ask the line to be taller
        return [STScript.latin, .japanese]
            .map { minimumLineHeightScale(script: $0) }
            .max() ?? 1
    }

    /// The same, asked of the one script
    public func minimumLineHeightScale(script: STScript) -> CGFloat {
        // Get the face at the head of the chain
        guard let fontName = fontNames(script: script).first,
            let fontId = fontId(fontName: fontName)
        else { return 1 }

        // Measured at a size of its own rather than at the one the text is
        // set at, which is not known here and does not change the answer: what
        // comes back is a ratio, and the metrics of a face scale with it.
        //
        // The scale the script is set at is already in it. `platformFont` applies
        // it, so a face set smaller than the text around it asks for less of
        // a line, which is what it should ask for
        let size = Self.metricsSize
        let ascent = ascent(fontId: fontId, size: size)
        let descent = descent(fontId: fontId, size: size)
        return max(1, (ascent + descent) / size)
    }

    /// The size the faces are measured at when a ratio is wanted. Large
    /// enough that rounding in the metrics does not reach the answer
    static let metricsSize: CGFloat = 1000
    
    //--------------------------------------------------------------//
    // MARK: - Font name
    //--------------------------------------------------------------//
    
    /// The faces the engine sets a kind of writing in where it is not told
    /// otherwise, which differ from one platform to the next
    public static func defaultFontNames(script: STScript) -> [String] {
        return STFontBackend.defaultScriptFontNames[script] ?? []
    }

    public func fontNames(script: STScript) -> [String] {
        // Get font names
        return scriptFontNames[script]!
    }
    
    public func setFontNames(_ fontNames: [String], script: STScript) {
        // Set font name
        scriptFontNames[script] = fontNames
        
        // Rebuild right away, so configurationVersion moves at the moment the
        // configuration changes. Callers that cache a parse watch that version
        // to know their glyphs went stale, and they must not have to call
        // refresh() themselves to find out.
        refresh()
    }
    
    func fontName(fontId: Int) -> String {
        // Get font name
        return possibleFontNames[fontId]
    }
    
    //--------------------------------------------------------------//
    // MARK: - Font scale
    //--------------------------------------------------------------//
    
    func fontScale(script: STScript) -> CGFloat {
        // Get font scale
        return scriptFontScales[script]!
    }
    
    func setFontScale(_ fontScale: CGFloat, script: STScript) {
        // Set font scale
        scriptFontScales[script] = fontScale
        
        // Rebuild right away (see setFontNames)
        refresh()
    }
    
    func fontScale(fontId: Int) -> CGFloat {
        // Get font scale with script
        return fontScale(script: script(fontId: fontId))
    }
    
    //--------------------------------------------------------------//
    // MARK: - Script
    //--------------------------------------------------------------//
    
    public func script(fontId: Int) -> STScript {
        // Get script
        return possibleScripts[fontId]
    }
    
    //--------------------------------------------------------------//
    // MARK: - Drawing properties
    //--------------------------------------------------------------//
    
    func needsToFlip(fontId: Int) -> Bool {
        // Get font name
        let fontName = fontName(fontId: fontId)

        // Check needs to flip
        return Self.fontNamesNeedToFlip.contains(fontName)
    }

    /// Whether the glyph is drawn from a colour bitmap of a face that comes
    /// out upside down where the text is drawn top down, and so is to be
    /// turned over on its own
    public func needsToFlip(fontId: Int, glyph: STGlyph) -> Bool {
        // Check the font
        guard needsToFlip(fontId: fontId) else { return false }

        // Check cache
        let key = GlyphFlipKey(fontId: fontId, glyph: glyph)
        if let needsToFlip = glyphFlipCache[key] {
            return needsToFlip
        }

        // An emoji font also carries ordinary outline glyphs, for the characters
        // that are text unless a variation selector asks otherwise: '♀' and '♂'
        // are drawn from outlines by AppleColorEmoji, not from its colour bitmaps.
        // Only the bitmaps go through the flipped draw path, so an outline sent the
        // same way comes out upside down. A colour bitmap glyph has no outline to
        // hand back, which is what tells the two apart.
        let font = platformFont(fontId: fontId, size: 17)
        let needsToFlip = !STFontBackend.hasOutline(glyph: glyph, in: font)
        glyphFlipCache[key] = needsToFlip

        return needsToFlip
    }
    
    //--------------------------------------------------------------//
    // MARK: - Ellipsis
    //--------------------------------------------------------------//
    
    static let horizontalEllipsis = "…" // HORIZONTAL ELLIPSIS, U+2026
    static let middleHorizontalEllipsis = "⋯" // MIDDLE HORIZONTAL ELLIPSIS, U+22ef
    static let verticalEllipsis = "⋮" // VERTICAL ELLIPSIS, U+22ee
    static let presentationVerticalEllipsis = "︙" // PRESENTATION FORM FOR VERTICAL HORIZONTAL ELLIPSIS, U+fe19
    
    /// How far the mark that says the text goes on sends the line along.
    ///
    /// Asked of the font the glyph it stands in place of was set in, at the
    /// size that glyph was set at: the mark is set among the words, not beside
    /// them, and a mark measured at some other size would be put where it does
    /// not fit
    func ellipsisAdvance(fontId: Int, size: CGFloat, direction: STDirection) -> CGFloat {
        // Get ellipsis glyph
        let glyph = ellipsisGlyph(fontId: fontId, direction: direction)
        guard glyph > 0 else { return 0 }
        
        // Get advance
        let font = platformFont(fontId: fontId, size: size)
        var advances: [CGSize] = [.zero]
        STFontBackend.advances(of: [glyph], in: font, into: &advances)
        
        return advances[0].width
    }

    func ellipsisGlyph(fontId: Int, direction: STDirection) -> STGlyph {
        // Get the face
        let font = platformFont(fontId: fontId, size: 17)

        // Get ellipsis glyph, the first of the marks the face has
        let candidates: [String]
        switch direction {
        case .lrTb:
            candidates = [Self.horizontalEllipsis, Self.middleHorizontalEllipsis]
        case .tbRl:
            candidates = [Self.verticalEllipsis, Self.presentationVerticalEllipsis]
        }
        for candidate in candidates {
            let units = utf16Units(string: candidate)
            var glyphs = [STGlyph](repeating: 0, count: units.count)
            if STFontBackend.glyphs(for: units, in: font, into: &glyphs), glyphs[0] > 0 { return glyphs[0] }
        }

        // For not found
        return 0
    }
    
    //--------------------------------------------------------------//
    // MARK: - Refresh
    //--------------------------------------------------------------//
    
    public func refresh() {
        // Refresh possible font names and scripts
        var possibleFontNames = [String]()
        var possibleScripts = [STScript]()
        for script in STScript.allCases {
            guard let fontNames = scriptFontNames[script] else { continue }
            for fontName in fontNames {
                possibleFontNames.append(fontName)
                possibleScripts.append(script)
            }
        }
        scriptFontCount = possibleFontNames.count

        // The faces styles asked for come after, in the order they were asked
        // for, so that their IDs stay as they were while the scripts' faces do
        styleFontIds = [:]
        for (index, key) in styleFonts.enumerated() {
            possibleFontNames.append(key.fontName)
            possibleScripts.append(key.script)
            styleFontIds[key] = scriptFontCount + index
        }
        self.possibleFontNames = possibleFontNames
        self.possibleScripts = possibleScripts

        // Build a signature of the current font configuration
        var signature = ""
        for script in STScript.allCases {
            let names = (scriptFontNames[script] ?? []).joined(separator: ",")
            let scale = scriptFontScales[script] ?? 1.0
            signature += "\(script):\(names):\(scale);"
        }

        // Clear caches only when the configuration actually changed.
        // fontId is an index into possibleFontNames, so caches stay valid
        // as long as the configuration is unchanged (e.g. across keystrokes).
        guard signature != cacheConfigSignature else { return }
        cacheConfigSignature = signature
        configurationVersion += 1
        charToFontId = [:]
        styleCharToFontId = [:]
        fontCache = [:]
        glyphMetricsCache = [:]
        glyphFlipCache = [:]
    }
}

private func utf16Units(string: String) -> [UInt16] {
    Array(string.utf16)
}
