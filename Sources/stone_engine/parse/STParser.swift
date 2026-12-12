/*
STParser.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

public class STParser {
    // Told to whoever listens, on Apple's platforms, where views wait on them
    #if canImport(Darwin)
    static let willParse = Notification.Name("STParserWillParse")
    static let didParse = Notification.Name("STParserDidParse")
    #endif

    // Context
    let context: STContext

    // Run
    var runs = [STRun]()
    var tokens = [STToken]()

    // The readings found in the text, if any. Built as the runs are, so that
    // the ranges it holds are ranges of the runs handed to the context
    var rubies = [STRuby]()

    // Per-character working buffers, indexed in parallel with `chars`. Keeping the
    // whole document in flat arrays lets the font calls be batched per font
    // across the document, instead of once per token.
    private var chars = [Character]()
    private var charFontIds = [Int]()
    private var charGlyphs = [STGlyph]()
    private var charAdvances = [CGSize]()
    private var charBoundingRects = [CGRect]()
    private var charScalars = [UInt32]()

    // How large each character is set, against the size the text as a whole is
    // set at. One for ordinary text; a reading set over a word is half of it.
    // Measurements belong to the size they were taken at, so this is what the
    // metrics pass groups and keys by, beside the font
    private var charFontScales = [CGFloat]()
    private var tokenRanges = [Range<Int>]()

    // Sentinel stored in charScalars for characters made of more than one scalar.
    // Those need shaping and are never served from the metrics cache.
    private static let multiScalar = UInt32.max

    //--------------------------------------------------------------//
    // MARK: - Initialize
    //--------------------------------------------------------------//

    public init(context: STContext) {
        self.context = context
    }

    //--------------------------------------------------------------//
    // MARK: - Glyph metrics
    //--------------------------------------------------------------//

    private func composedGlyphMetrics(char: Character, baseFontId: Int, fontScale: CGFloat) -> (glyph: STGlyph, advance: CGSize, boundingRect: CGRect, fontId: Int) {
        let size = context.adjustFontSize * fontScale
        let baseFont = context.fontManager.platformFont(fontId: baseFontId, size: size)

        // Shape the whole grapheme cluster so OpenType ligatures apply (e.g. a
        // regional-indicator pair such as 🇯🇵 collapses into a single flag glyph).
        // Looking the scalars up one by one would only cmap each independently.
        guard let shaped = STFontBackend.shapeCluster(String(char), in: baseFont) else {
            return (glyph: 0, advance: .zero, boundingRect: .zero, fontId: baseFontId)
        }
        let glyph = shaped.glyph

        // Resolve the font the platform actually used. When the first scalar is not
        // itself an emoji (keycap 1️⃣ / #️⃣, ❤️ …), the platform substitutes the emoji font, so the
        // glyph index belongs to that substituted font rather than baseFontId. Map it back to a
        // fontId so STLabel later draws the glyph with the matching font instead of baseFontId
        // (otherwise the emoji glyph index is drawn against the wrong font and renders garbage).
        var resolvedFontId = baseFontId
        if let runFontName = shaped.fontName,
           let mappedFontId = context.fontManager.fontId(fontName: runFontName) {
            resolvedFontId = mappedFontId
        }

        // Measure advance and bounding rect with the resolved font at its draw-time scale so the
        // stored metrics match the font the glyph will actually be drawn with.
        let resolvedFont = context.fontManager.platformFont(fontId: resolvedFontId, size: size)
        var advances: [CGSize] = [.zero]
        var boundingRects: [CGRect] = [.zero]
        STFontBackend.advances(of: [glyph], in: resolvedFont, into: &advances)
        STFontBackend.boundingRects(of: [glyph], in: resolvedFont, into: &boundingRects)

        return (glyph: glyph, advance: advances[0], boundingRect: boundingRects[0], fontId: resolvedFontId)
    }

    // Resolves glyph, advance and bounding rect for every character. Cached
    // characters are served directly; the rest are grouped by font and measured
    // with one set of font calls per font, for the whole document.
    /// What a batch of characters is measured as: one font at one size.
    ///
    /// The size is in the key because a measurement belongs to the size it was
    /// taken at. Scaled text is rare and takes few sizes when it appears at
    /// all — a reading over a word is the one extra — so a document without
    /// any is still measured in one batch per font, as it was
    private struct MetricsBatchKey: Hashable {
        let fontId: Int
        let fontScaleInt: Int

        init(fontId: Int, fontScale: CGFloat) {
            self.fontId = fontId
            self.fontScaleInt = Int(fontScale * 1000)
        }
    }

    private func resolveGlyphMetrics() {
        let isVertical = context.direction == .tbRl
        let adjustFontSize = context.adjustFontSize
        let fontManager = context.fontManager

        // Collect the characters the cache cannot serve, grouped by font and
        // the size it is to be measured at
        var uncachedByFont = [MetricsBatchKey: [Int]]()
        for index in 0 ..< chars.count {
            let scalar = charScalars[index]
            let fontScale = charFontScales[index]

            // Multi-scalar characters need shaping and are not cached
            guard scalar != Self.multiScalar else {
                let metrics = composedGlyphMetrics(
                    char: chars[index], baseFontId: charFontIds[index], fontScale: fontScale
                )
                charGlyphs[index] = metrics.glyph
                charAdvances[index] = metrics.advance
                charBoundingRects[index] = metrics.boundingRect
                charFontIds[index] = metrics.fontId
                continue
            }

            let fontId = charFontIds[index]
            if let metrics = fontManager.cachedGlyphMetrics(
                fontId: fontId, size: adjustFontSize * fontScale, isVertical: isVertical, scalar: scalar
            ) {
                charGlyphs[index] = metrics.glyph
                charAdvances[index] = metrics.advance
                charBoundingRects[index] = metrics.boundingRect
            }
            else {
                uncachedByFont[
                    MetricsBatchKey(fontId: fontId, fontScale: fontScale), default: []
                ].append(index)
            }
        }

        // Measure the remaining characters, one batch per font and size
        for (batchKey, indices) in uncachedByFont {
            let fontId = batchKey.fontId
            let size = adjustFontSize * charFontScales[indices[0]]
            let font = fontManager.platformFont(fontId: fontId, size: size)
            let count = indices.count

            // Resolve glyphs. Characters outside the BMP have to be looked up on
            // their own: when a surrogate pair is followed by another character in
            // the same buffer, CoreText fails and leaves the entries after it at 0,
            // which then draw as .notdef.
            var glyphs = [STGlyph](repeating: 0, count: count)
            var bmpUnits = [UInt16]()
            var bmpSlots = [Int]()
            bmpUnits.reserveCapacity(count)
            bmpSlots.reserveCapacity(count)

            for k in 0 ..< count {
                let value = charScalars[indices[k]]
                if value > 0xFFFF {
                    // Look the surrogate pair up by itself
                    let v = value - 0x10000
                    let pair: [UInt16] = [
                        UInt16(0xD800 + (v >> 10)),
                        UInt16(0xDC00 + (v & 0x3FF)),
                    ]
                    var pairGlyphs = [STGlyph](repeating: 0, count: 2)
                    STFontBackend.glyphs(for: pair, in: font, into: &pairGlyphs)
                    glyphs[k] = pairGlyphs[0]
                }
                else {
                    bmpUnits.append(UInt16(value))
                    bmpSlots.append(k)
                }
            }

            // BMP characters are one unit each, so they map to the glyph array one
            // to one and can still be resolved with a single call per font
            if !bmpUnits.isEmpty {
                var bmpGlyphs = [STGlyph](repeating: 0, count: bmpUnits.count)
                STFontBackend.glyphs(for: bmpUnits, in: font, into: &bmpGlyphs)
                for j in 0 ..< bmpSlots.count {
                    glyphs[bmpSlots[j]] = bmpGlyphs[j]
                }
            }

            // Measure before substituting vertical forms, so the metrics stay the
            // ones the horizontal glyph reported, as they were before
            var advances = [CGSize](repeating: .zero, count: count)
            var boundingRects = [CGRect](repeating: .zero, count: count)
            STFontBackend.advances(of: glyphs, in: font, into: &advances)
            STFontBackend.boundingRects(of: glyphs, in: font, into: &boundingRects)

            // Substitute vertical forms for Japanese characters
            if isVertical {
                let fontName = fontManager.fontName(fontId: fontId)
                let japanese = (0 ..< count).filter { k in
                    guard let scalar = Unicode.Scalar(charScalars[indices[k]]) else { return false }
                    return scalar.script == .japanese
                }
                STTextSubstitutionGlyph.substituteVerticalGlyphs(fontName: fontName, glyphs: &glyphs, at: japanese)
            }

            // Store back and cache
            for k in 0 ..< count {
                let index = indices[k]
                charGlyphs[index] = glyphs[k]
                charAdvances[index] = advances[k]
                charBoundingRects[index] = boundingRects[k]
                fontManager.setGlyphMetrics(
                    .init(glyph: glyphs[k], advance: advances[k], boundingRect: boundingRects[k]),
                    fontId: fontId, size: size, isVertical: isVertical, scalar: charScalars[index]
                )
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Tokenize
    //--------------------------------------------------------------//

    // Alphanumeric characters group into one token; everything else becomes a
    // token of its own.
    private func tokenizeStone() {
        var alnumStart = -1
        for index in 0 ..< chars.count {
            let char = chars[index]
            if char.isWhitespace || char.isNewline || !STIsAlnum(char: char) {
                // Flush the pending alphanumeric token
                if alnumStart >= 0 {
                    tokenRanges.append(alnumStart ..< index)
                    alnumStart = -1
                }

                // This character is a token on its own
                tokenRanges.append(index ..< index + 1)
            }
            else if alnumStart < 0 {
                alnumStart = index
            }
        }

        // Flush the last token
        if alnumStart >= 0 {
            tokenRanges.append(alnumStart ..< chars.count)
        }
    }

    // Walks the enumerated substrings and the character array in step, so the
    // substring boundaries become character index ranges without building strings.
    private func tokenizeByEnumeration(text: String) {
        var cursor = text.startIndex
        var charIndex = 0

        func emit(upTo target: String.Index) {
            let start = charIndex
            while cursor < target {
                cursor = text.index(after: cursor)
                charIndex += 1
            }
            if charIndex > start { tokenRanges.append(start ..< charIndex) }
        }

        // Words are found by Apple's Foundation, and on Android by the ICU of
        // the system. Elsewhere, or where they are not asked for, every
        // character is a token of its own
        #if STONE_APPLE
        let options: String.EnumerationOptions = context.isDividedByWords ? .byWords : .byComposedCharacterSequences
        text.enumerateSubstrings(in: text.startIndex ..< text.endIndex, options: options) { _, substringRange, _, _ in
            // Anything skipped before this substring is a token of its own
            emit(upTo: substringRange.lowerBound)
            emit(upTo: substringRange.upperBound)
        }
        #else
        if context.isDividedByWords, let words = STWordRanges(in: text) {
            for word in words {
                // Anything skipped before this word is a token of its own
                emit(upTo: word.lowerBound)
                emit(upTo: word.upperBound)
            }
        }
        else {
            tokenRanges.reserveCapacity(chars.count)
            for index in 0 ..< chars.count {
                tokenRanges.append(index ..< index + 1)
            }
            return
        }
        #endif

        // Trailing remainder
        emit(upTo: text.endIndex)
    }

    //--------------------------------------------------------------//
    // MARK: - Ruby
    //--------------------------------------------------------------//

    /// Makes one token of every word that is read, and one of every reading.
    ///
    /// A token is where a line may be broken. The tokenizer knows nothing of
    /// readings and would break a word in the middle of one, which would leave
    /// the reading set beside the half of the word it belongs over.
    ///
    /// Done by rebuilding rather than by joining: a token may begin inside a
    /// word and end outside it — words are tokenized by word where the mode
    /// asks for it — so the edges are taken from both and the inside of a
    /// word or a reading is left without any
    private func mergeRubyTokens(_ rubyRanges: [STRubyCharRanges]) {
        // Most texts carry no reading
        guard !rubyRanges.isEmpty else { return }

        let charCount = chars.count
        guard charCount > 0 else { return }

        // Every place a token may begin
        var isBoundary = [Bool](repeating: false, count: charCount + 1)
        isBoundary[0] = true
        isBoundary[charCount] = true
        for range in tokenRanges {
            isBoundary[range.lowerBound] = true
            isBoundary[range.upperBound] = true
        }

        // The edges of a word and of its reading are places a token begins;
        // anywhere inside either of them is not
        var isInside = [Bool](repeating: false, count: charCount + 1)
        for ruby in rubyRanges {
            for range in [ruby.baseRange, ruby.readingRange] {
                guard !range.isEmpty else { continue }
                isBoundary[range.lowerBound] = true
                isBoundary[range.upperBound] = true
                for index in (range.lowerBound + 1) ..< range.upperBound {
                    isInside[index] = true
                }
            }
        }
        for index in 0 ... charCount where isInside[index] {
            isBoundary[index] = false
        }

        // Rebuild the tokens from the places that are left
        tokenRanges.removeAll(keepingCapacity: true)
        var start = 0
        for index in 1 ... charCount where isBoundary[index] {
            tokenRanges.append(start ..< index)
            start = index
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Parse
    //--------------------------------------------------------------//

    /// Parses a plain text, with its readings written in the context's
    /// `rubyNotation` where it has one
    public func parse(text: String?) {
        // Take the readings out of the text, where any are written in it.
        // What is set is what is left; where each reading goes is kept beside
        // it, counted in the characters of that
        let scan = STRubyScanner.scan(
            text: text ?? "",
            notation: context.rubyNotation,
            readingFontScale: context.rubyFontScale
        )

        // Parse it
        parse(flat: STFlatText(scan: scan))
    }

    /// Parses a document.
    ///
    /// The paragraphs are set one to a line, as the lines of a plain text are.
    /// The context's `rubyNotation` is not read: a document says where its
    /// readings are
    public func parse(document: STDocument) {
        parse(flat: STDocumentFlattener.flatten(
            document, readingFontScale: context.rubyFontScale, linkStyle: context.linkStyle
        ))
    }

    func parse(flat: STFlatText) {
        // Notify it
        #if canImport(Darwin)
        NotificationCenter.default.post(name: Self.willParse, object: self)
        #endif

        // Materialize the characters once. Every later pass indexes this array
        // instead of walking the string again.
        let text = flat.text
        chars.removeAll(keepingCapacity: true)
        chars.append(contentsOf: text)
        let charCount = chars.count

        // Check the tables are counted in these characters. Where two of the
        // characters they were counted in have read back as one, nothing they
        // say can be put on the right runs, and the text is set plain
        var flat = flat
        if flat.hasTables, let tableCount = flat.charCount, tableCount != charCount {
            flat = STFlatText(text: text, charCount: nil)
        }

        // Prepare the parallel buffers
        charFontIds = .init(repeating: 0, count: charCount)
        charGlyphs = .init(repeating: 0, count: charCount)
        charAdvances = .init(repeating: .zero, count: charCount)
        charBoundingRects = .init(repeating: .zero, count: charCount)
        charScalars = .init(repeating: 0, count: charCount)
        charFontScales = flat.fontScales.count == charCount
            ? flat.fontScales
            : .init(repeating: 1, count: charCount)
        let charStyleIds = flat.styleIds.count == charCount ? flat.styleIds : []

        tokenRanges.removeAll(keepingCapacity: true)
        runs.removeAll(keepingCapacity: true)
        tokens.removeAll(keepingCapacity: true)
        rubies.removeAll(keepingCapacity: true)
        runs.reserveCapacity(charCount)

        // Resolve the font of every character. A newline inherits the font of the
        // character before it, matching the order runs used to be appended in.
        var prevFontId = 0
        for index in 0 ..< charCount {
            let char = chars[index]

            // Record the scalar used as the glyph cache key
            var scalars = char.unicodeScalars.makeIterator()
            if let first = scalars.next(), scalars.next() == nil {
                charScalars[index] = first.value
            }
            else {
                charScalars[index] = Self.multiScalar
            }

            // Decide the font, in the face the character's style asks for
            // where it asks for one
            if char.isNewline {
                charFontIds[index] = prevFontId
            }
            else {
                let fontName = charStyleIds.isEmpty ? nil : flat.styles[charStyleIds[index]].fontName
                charFontIds[index] = context.fontManager.fontId(char: char, fontName: fontName)
                prevFontId = charFontIds[index]
            }
        }

        // Resolve glyphs and metrics
        resolveGlyphMetrics()

        // An attachment has no glyph, and is as large as it was asked to be,
        // made smaller with the text where the text has been
        var isAttachmentChar = [Bool]()
        if !flat.attachments.isEmpty {
            isAttachmentChar = [Bool](repeating: false, count: charCount)
            let scale = context.fontSize > 0 ? context.adjustFontSize / context.fontSize : 1
            for (index, attachment) in flat.attachments where index < charCount {
                isAttachmentChar[index] = true
                charGlyphs[index] = 0
                charAdvances[index] = CGSize(width: attachment.size.width * scale, height: attachment.size.height * scale)
                charBoundingRects[index] = .zero
            }
        }

        // Tokenize
        if context.punctuationMode == .stone {
            tokenizeStone()
        }
        else {
            tokenizeByEnumeration(text: text)
        }

        // Hold each reading, and the word it is read from, together
        mergeRubyTokens(flat.rubies)

        // Say where the readings are. A character becomes one run and they are
        // built in order, so a run is numbered as its character was
        rubies = flat.rubies.map {
            STRuby(rbcRunIdRange: $0.baseRange, rtcRunIdRange: $0.readingRange)
        }

        // Say which characters are a reading's. A character becomes one run,
        // so this stands for the runs as well
        var isRubyTextChar = [Bool](repeating: false, count: charCount)
        for ruby in rubies {
            for index in ruby.rtcRunIdRange where index < charCount {
                isRubyTextChar[index] = true
            }
        }

        // Say which attachments are blocks of their own
        var isBlockAttachmentChar = [Bool]()
        for block in flat.blocks where block.isAttachment && block.contentStart < charCount {
            if isBlockAttachmentChar.isEmpty {
                isBlockAttachmentChar = [Bool](repeating: false, count: charCount)
            }
            isBlockAttachmentChar[block.contentStart] = true
        }

        // Build runs, tokens and the characters in run order
        var runChars = [Character]()
        runChars.reserveCapacity(charCount)
        for (tokenId, range) in tokenRanges.enumerated() {
            let runId = runs.count
            var tokenRunIndex = 0
            for index in range {
                let char = chars[index]
                runChars.append(char)

                // Resolve every classification the layout needs, once
                var flags = STRunFlags()
                let isNewline = char.isNewline
                if isNewline { flags.insert(.newline) }
                if char.isNumber { flags.insert(.number) }
                if let scalar = char.unicodeScalars.first {
                    if STKinsoku.notEndingCharSet.contains(scalar) { flags.insert(.notEnding) }
                    if STKinsoku.notStartingCharSet.contains(scalar) { flags.insert(.notStarting) }
                    if STKinsoku.hangingCharSet.contains(scalar) { flags.insert(.hanging) }
                }
                if isRubyTextChar[index] { flags.insert(.rubyText) }
                if !isAttachmentChar.isEmpty && isAttachmentChar[index] { flags.insert(.attachment) }
                if !isBlockAttachmentChar.isEmpty && isBlockAttachmentChar[index] { flags.insert(.blockAttachment) }

                runs.append(STRun(
                    tokenId: tokenId,
                    tokenRunIndex: tokenRunIndex,
                    fontId: charFontIds[index],
                    fontScale: charFontScales[index],
                    styleId: charStyleIds.isEmpty ? 0 : charStyleIds[index],
                    scalar: char.unicodeScalars.first?.value ?? 0,
                    flags: flags,
                    punctuation: STPunctuation.valueOf(charatcter: char),
                    glyph: charGlyphs[index],
                    advance: isNewline ? .zero : charAdvances[index],
                    boundingRect: charBoundingRects[index],
                    position: .zero,
                    frame: .zero,
                    visibility: .visible,
                    line: 0
                ))
                tokenRunIndex += 1
            }
            tokens.append(STToken(runIdRange: runId ..< runs.count))
        }

        // Set runs. The characters are kept in run order so callers that need the
        // text can still get it without STRun carrying a Character.
        context.runs = runs
        context.runChars = runChars
        context.tokens = tokens
        context.rubies = rubies
        context.styles = flat.styles
        context.links = flat.links.map { STLinkRange(runIdRange: $0.charRange, link: $0.link) }
        context.attachments = flat.attachments.map { STAttachmentRun(runId: $0.charIndex, attachment: $0.attachment) }
        context.blocks = flat.blocks
        context.containers = flat.containers
        context.floats = flat.floats.filter { $0.charIndex < charCount }
        context.tables = flat.tables
        context.blockBoxes = []
        context.tableBoxes = []
        context.lineCount = 0
        context.lineBoxes = []

        // Drop our own references, so the context owns the arrays uniquely and the
        // layout can mutate the runs in place without triggering a copy
        runs = []
        tokens = []
        rubies = []

        // Release the working buffers
        chars.removeAll(keepingCapacity: false)
        charFontIds.removeAll(keepingCapacity: false)
        charGlyphs.removeAll(keepingCapacity: false)
        charAdvances.removeAll(keepingCapacity: false)
        charBoundingRects.removeAll(keepingCapacity: false)
        charScalars.removeAll(keepingCapacity: false)
        charFontScales.removeAll(keepingCapacity: false)
        tokenRanges.removeAll(keepingCapacity: false)

        // Notify it
        #if canImport(Darwin)
        NotificationCenter.default.post(name: Self.didParse, object: self)
        #endif
    }
}

public func STIsAlnum(char: Character) -> Bool {
    // Check char
    /*
    guard char.unicodeScalars.count == 1, let unicodeScalar = char.unicodeScalars.first else { return false }
    return CharacterSet.alphanumerics.contains(unicodeScalar)
    */
    if char.utf16.count == 1, let uc = char.utf16.first, uc < 0x052f { return true }
    else { return false }
}
