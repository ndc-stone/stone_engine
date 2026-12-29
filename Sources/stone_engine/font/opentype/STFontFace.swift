/*
STFontFace.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// One face of a font file, read from its tables.
///
/// Reads what the engine asks of a font and no more: which glyph a character
/// is, how far it sends the line on, where its outline reaches, the face's
/// ascent and descent, and its ligatures, for the characters made of more than
/// one scalar. The rest of a font — hinting, kerning, the shaping a script
/// needs — the engine does not use: it sets each character in its own place
final class STFontFace {
    let file: STFontFile

    /// Where the face begins in its file, which a collection holds more than
    /// one face in
    let offset: Int

    /// Which face of its file it is, as the platform counts them
    var collectionIndex: Int { file.faceOffsets.firstIndex(of: offset) ?? 0 }

    let postScriptName: String
    let unitsPerEm: CGFloat

    /// Above and below the baseline, in font units, the descent positive.
    ///
    /// The engine sets a Japanese character in its em box, taken to run from
    /// the descent below the baseline to the ascent above it. hhea says so for
    /// the faces of Apple's platforms, Hiragino's 0.88 and 0.12 em, but not
    /// for every face: Noto Sans CJK, Android's, gives 1.16 and 0.288 em there,
    /// the space between lines put in, and keeps its em box, 0.88 and 0.12,
    /// in the typographic ascender and descender of OS/2. These are taken in
    /// a face made to be set vertically (one with vhea) where they span an em
    /// exactly, as an em box does — Menlo's span an em too, and Menlo is no
    /// face to set Japanese in
    let ascender: CGFloat
    let descender: CGFloat

    var bytes: STFontBytes { file.bytes }
    let tables: [UInt32: Range<Int>]

    // cmap
    private let cmapOffset: Int
    private let cmapFormat: UInt16

    // hmtx
    private let numberOfHMetrics: Int
    private let hmtxOffset: Int

    // glyf
    private let locaOffset: Int?
    private let glyfOffset: Int?
    private let isLongLoca: Bool
    private let glyphCount: Int

    /// Where the outlines are kept, if anywhere: a face of colour bitmaps
    /// (sbix, CBDT) may have none
    private let hasCFF: Bool

    /// Glyphs already looked up, by scalar. The cmap is searched once for
    /// each character a text uses
    private var glyphCache = [UInt32: STGlyph]()

    /// What the outlines of CFF are read from, read when first asked for
    lazy var cffTables: STCFFTables? = (tables[Tag.cff] ?? tables[Tag.cff2]).flatMap { STCFFTables(bytes: bytes, table: $0) }

    // Ligatures, read when first asked for
    private var ligatureLookups: [Int]?

    /// The face at the offset given in the file, or nil where it is no font
    /// the engine can read
    init?(file: STFontFile, offset: Int) {
        let bytes = file.bytes
        self.file = file
        self.offset = offset

        // The table directory
        let tableCount = Int(bytes.u16(at: offset + 4))
        guard tableCount > 0, tableCount < 512 else { return nil }
        var tables = [UInt32: Range<Int>]()
        for index in 0 ..< tableCount {
            let record = offset + 12 + index * 16
            let start = Int(bytes.u32(at: record + 8))
            let length = Int(bytes.u32(at: record + 12))
            guard start + length <= bytes.count else { continue }
            tables[bytes.tag(at: record)] = start ..< start + length
        }
        self.tables = tables

        // The em, and how loca is written
        guard let head = tables[Tag.head] else { return nil }
        unitsPerEm = CGFloat(max(bytes.u16(at: head.lowerBound + 18), 1))
        isLongLoca = bytes.i16(at: head.lowerBound + 50) != 0

        // Ascent and descent: the em box of OS/2 where it gives one, and hhea
        // otherwise
        guard let hhea = tables[Tag.hhea] else { return nil }
        let typoAscender = tables[Tag.os2].map { CGFloat(bytes.i16(at: $0.lowerBound + 68)) } ?? 0
        let typoDescender = tables[Tag.os2].map { -CGFloat(bytes.i16(at: $0.lowerBound + 70)) } ?? 0
        if tables[Tag.vhea] != nil, typoAscender > 0, typoDescender >= 0,
           typoAscender + typoDescender == unitsPerEm {
            ascender = typoAscender
            descender = typoDescender
        }
        else {
            ascender = CGFloat(bytes.i16(at: hhea.lowerBound + 4))
            descender = -CGFloat(bytes.i16(at: hhea.lowerBound + 6))
        }
        numberOfHMetrics = Int(bytes.u16(at: hhea.lowerBound + 34))
        hmtxOffset = tables[Tag.hmtx]?.lowerBound ?? 0

        glyphCount = tables[Tag.maxp].map { Int(bytes.u16(at: $0.lowerBound + 4)) } ?? 0
        locaOffset = tables[Tag.loca]?.lowerBound
        glyfOffset = tables[Tag.glyf]?.lowerBound
        hasCFF = tables[Tag.cff] != nil || tables[Tag.cff2] != nil

        // The best cmap subtable: the full Unicode one where there is one,
        // the BMP one otherwise
        guard let cmap = tables[Tag.cmap],
              let subtable = Self.bestCmapSubtable(bytes: bytes, cmap: cmap.lowerBound)
        else { return nil }
        cmapOffset = subtable
        cmapFormat = bytes.u16(at: subtable)

        postScriptName = Self.postScriptName(bytes: bytes, name: tables[Tag.name]) ?? ""
    }

    /// The table of the tag given, as it is in the file
    func table(tag: UInt32) -> Data? {
        tables[tag].map { bytes.data(in: $0) }
    }

    //--------------------------------------------------------------//
    // MARK: - Glyphs
    //--------------------------------------------------------------//

    /// The glyph of a scalar, 0 where the face has none
    func glyph(for scalar: UInt32) -> STGlyph {
        if let glyph = glyphCache[scalar] { return glyph }
        let glyph: STGlyph
        switch cmapFormat {
        case 4: glyph = glyphFormat4(scalar)
        case 12: glyph = glyphFormat12(scalar)
        default: glyph = 0
        }
        glyphCache[scalar] = glyph
        return glyph
    }

    private func glyphFormat4(_ scalar: UInt32) -> STGlyph {
        guard scalar <= 0xFFFF else { return 0 }
        let c = UInt16(scalar)
        let segCount = Int(bytes.u16(at: cmapOffset + 6)) / 2
        let endCodes = cmapOffset + 14
        let startCodes = endCodes + segCount * 2 + 2
        let idDeltas = startCodes + segCount * 2
        let idRangeOffsets = idDeltas + segCount * 2

        // The first segment ending at or after the character
        var low = 0
        var high = segCount
        while low < high {
            let middle = (low + high) / 2
            if bytes.u16(at: endCodes + middle * 2) < c { low = middle + 1 } else { high = middle }
        }
        guard low < segCount else { return 0 }
        let start = bytes.u16(at: startCodes + low * 2)
        guard start <= c else { return 0 }

        let delta = bytes.u16(at: idDeltas + low * 2)
        let rangeOffsetAt = idRangeOffsets + low * 2
        let rangeOffset = Int(bytes.u16(at: rangeOffsetAt))
        if rangeOffset == 0 {
            return c &+ delta
        }
        let glyph = bytes.u16(at: rangeOffsetAt + rangeOffset + Int(c - start) * 2)
        return glyph == 0 ? 0 : glyph &+ delta
    }

    private func glyphFormat12(_ scalar: UInt32) -> STGlyph {
        let groupCount = Int(bytes.u32(at: cmapOffset + 12))
        let groups = cmapOffset + 16
        var low = 0
        var high = groupCount
        while low < high {
            let middle = (low + high) / 2
            let group = groups + middle * 12
            if bytes.u32(at: group + 4) < scalar { low = middle + 1 } else { high = middle }
        }
        guard low < groupCount else { return 0 }
        let group = groups + low * 12
        let start = bytes.u32(at: group)
        guard start <= scalar else { return 0 }
        return STGlyph(truncatingIfNeeded: bytes.u32(at: group + 8) + (scalar - start))
    }

    private static func bestCmapSubtable(bytes: STFontBytes, cmap: Int) -> Int? {
        let count = Int(bytes.u16(at: cmap + 2))
        var best: (rank: Int, offset: Int)?
        for index in 0 ..< count {
            let record = cmap + 4 + index * 8
            let platform = bytes.u16(at: record)
            let encoding = bytes.u16(at: record + 2)
            let offset = cmap + Int(bytes.u32(at: record + 4))
            let format = bytes.u16(at: offset)
            let rank: Int
            switch (platform, encoding, format) {
            case (3, 10, 12), (0, 4, 12), (0, 6, 12): rank = 3
            case (3, 1, 4), (0, 3, 4), (0, _, 4): rank = 2
            default: rank = 0
            }
            guard rank > 0 else { continue }
            if best == nil || rank > best!.rank { best = (rank, offset) }
        }
        return best?.offset
    }

    //--------------------------------------------------------------//
    // MARK: - Metrics
    //--------------------------------------------------------------//

    /// How far a glyph sends the line on, set across, in font units
    func advance(of glyph: STGlyph) -> CGFloat {
        guard numberOfHMetrics > 0 else { return 0 }
        let index = min(Int(glyph), numberOfHMetrics - 1)
        return CGFloat(bytes.u16(at: hmtxOffset + index * 4))
    }

    /// Where a glyph's outline reaches, in font units, y up: nil where it has
    /// no outline the face keeps in glyf
    func outlineBounds(of glyph: STGlyph) -> (xMin: CGFloat, yMin: CGFloat, xMax: CGFloat, yMax: CGFloat)? {
        guard let entry = glyfEntry(glyph), entry.count >= 10 else { return nil }
        return (
            CGFloat(bytes.i16(at: entry.lowerBound + 2)),
            CGFloat(bytes.i16(at: entry.lowerBound + 4)),
            CGFloat(bytes.i16(at: entry.lowerBound + 6)),
            CGFloat(bytes.i16(at: entry.lowerBound + 8))
        )
    }

    /// Whether a glyph is drawn from a plain outline rather than in colour.
    ///
    /// A glyph drawn in colour — from a bitmap (sbix) or from coloured layers
    /// (COLR) — is not, whatever outline the face keeps beside it: Apple Color
    /// Emoji keeps one for every emoji, and draws the bitmap. Otherwise a face
    /// with CFF outlines is taken to draw every glyph from them, a face with
    /// glyf the glyphs with contours there, and a face of nothing but colour
    /// bitmaps (CBDT) none
    func hasOutline(_ glyph: STGlyph) -> Bool {
        if hasColorBitmap(glyph) || hasColorLayers(glyph) { return false }
        if hasCFF { return true }
        guard let entry = glyfEntry(glyph), entry.count >= 10 else { return false }
        return bytes.i16(at: entry.lowerBound) != 0
    }

    /// Whether the face has a bitmap for the glyph in its first strike (sbix)
    private func hasColorBitmap(_ glyph: STGlyph) -> Bool {
        guard let sbix = tables[Tag.sbix], Int(glyph) < glyphCount,
              bytes.u32(at: sbix.lowerBound + 4) > 0
        else { return false }
        let strike = sbix.lowerBound + Int(bytes.u32(at: sbix.lowerBound + 8))
        let offsets = strike + 4 + Int(glyph) * 4
        return bytes.u32(at: offsets + 4) > bytes.u32(at: offsets)
    }

    /// Whether the face draws the glyph from coloured layers (COLR, either
    /// version)
    private func hasColorLayers(_ glyph: STGlyph) -> Bool {
        guard let colr = tables[Tag.colr] else { return false }
        let table = colr.lowerBound

        // Version 0: records of six bytes, sorted by glyph
        let count = Int(bytes.u16(at: table + 2))
        let records = table + Int(bytes.u32(at: table + 4))
        if binarySearch(count: count, at: { bytes.u16(at: records + $0 * 6) }, for: glyph) {
            return true
        }

        // Version 1: a list of records of six bytes after its count, sorted
        // by glyph
        guard bytes.u16(at: table) >= 1 else { return false }
        let listOffset = Int(bytes.u32(at: table + 14))
        guard listOffset > 0 else { return false }
        let list = table + listOffset
        let listCount = Int(bytes.u32(at: list))
        return binarySearch(count: listCount, at: { bytes.u16(at: list + 4 + $0 * 6) }, for: glyph)
    }

    private func binarySearch(count: Int, at value: (Int) -> UInt16, for glyph: STGlyph) -> Bool {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            let found = value(middle)
            if found == glyph { return true }
            if found < glyph { low = middle + 1 } else { high = middle }
        }
        return false
    }

    func glyfEntry(_ glyph: STGlyph) -> Range<Int>? {
        guard let loca = locaOffset, let glyf = glyfOffset, Int(glyph) < glyphCount else { return nil }
        let index = Int(glyph)
        let start: Int
        let end: Int
        if isLongLoca {
            start = Int(bytes.u32(at: loca + index * 4))
            end = Int(bytes.u32(at: loca + index * 4 + 4))
        }
        else {
            start = Int(bytes.u16(at: loca + index * 2)) * 2
            end = Int(bytes.u16(at: loca + index * 2 + 2)) * 2
        }
        guard end >= start else { return nil }
        return glyf + start ..< glyf + end
    }

    //--------------------------------------------------------------//
    // MARK: - Ligatures
    //--------------------------------------------------------------//

    /// The glyph the glyphs given join into, as the face's ligatures say —
    /// the two regional indicators of a flag, the people of a family joined by
    /// ZWJ. Nil where they join into nothing
    func ligature(of glyphs: [STGlyph]) -> STGlyph? {
        guard glyphs.count > 1, let gsub = tables[Tag.gsub] else { return nil }
        let lookups = ligatureLookups ?? Self.ligatureLookups(bytes: bytes, gsub: gsub.lowerBound)
        ligatureLookups = lookups
        let lookupList = gsub.lowerBound + Int(bytes.u16(at: gsub.lowerBound + 8))

        for lookupIndex in lookups {
            let lookup = lookupList + Int(bytes.u16(at: lookupList + 2 + lookupIndex * 2))
            let lookupType = bytes.u16(at: lookup)
            let subtableCount = Int(bytes.u16(at: lookup + 4))
            for subtableIndex in 0 ..< subtableCount {
                var subtable = lookup + Int(bytes.u16(at: lookup + 6 + subtableIndex * 2))

                // An extension holds its subtable further on
                var subtableType = lookupType
                if lookupType == 7 {
                    subtableType = bytes.u16(at: subtable + 2)
                    subtable += Int(bytes.u32(at: subtable + 4))
                }
                guard subtableType == 4 else { continue }
                if let glyph = ligature(of: glyphs, subtable: subtable) { return glyph }
            }
        }
        return nil
    }

    /// A ligature substitution subtable's answer for the whole of the glyphs
    private func ligature(of glyphs: [STGlyph], subtable: Int) -> STGlyph? {
        guard let coverageIndex = coverageIndex(of: glyphs[0], coverage: subtable + Int(bytes.u16(at: subtable + 2))),
              coverageIndex < Int(bytes.u16(at: subtable + 4))
        else { return nil }
        let set = subtable + Int(bytes.u16(at: subtable + 6 + coverageIndex * 2))
        let ligatureCount = Int(bytes.u16(at: set))
        for ligatureIndex in 0 ..< ligatureCount {
            let ligature = set + Int(bytes.u16(at: set + 2 + ligatureIndex * 2))
            let componentCount = Int(bytes.u16(at: ligature + 2))
            guard componentCount == glyphs.count else { continue }
            var matches = true
            for component in 1 ..< componentCount where bytes.u16(at: ligature + 4 + (component - 1) * 2) != glyphs[component] {
                matches = false
                break
            }
            if matches { return bytes.u16(at: ligature) }
        }
        return nil
    }

    private func coverageIndex(of glyph: STGlyph, coverage: Int) -> Int? {
        switch bytes.u16(at: coverage) {
        case 1:
            let count = Int(bytes.u16(at: coverage + 2))
            var low = 0
            var high = count
            while low < high {
                let middle = (low + high) / 2
                let value = bytes.u16(at: coverage + 4 + middle * 2)
                if value == glyph { return middle }
                if value < glyph { low = middle + 1 } else { high = middle }
            }
            return nil
        case 2:
            let count = Int(bytes.u16(at: coverage + 2))
            for index in 0 ..< count {
                let record = coverage + 4 + index * 6
                let start = bytes.u16(at: record)
                let end = bytes.u16(at: record + 2)
                if start <= glyph, glyph <= end {
                    return Int(bytes.u16(at: record + 4)) + Int(glyph - start)
                }
            }
            return nil
        default:
            return nil
        }
    }

    /// The lookups of the features that join characters — ccmp, liga, rlig —
    /// of every script, in the order the face lists them
    private static func ligatureLookups(bytes: STFontBytes, gsub: Int) -> [Int] {
        let featureList = gsub + Int(bytes.u16(at: gsub + 6))
        let featureCount = Int(bytes.u16(at: featureList))
        var lookups = Set<Int>()
        for index in 0 ..< featureCount {
            let record = featureList + 2 + index * 6
            let tag = bytes.tag(at: record)
            guard tag == Tag.ccmp || tag == Tag.liga || tag == Tag.rlig else { continue }
            let feature = featureList + Int(bytes.u16(at: record + 4))
            let lookupCount = Int(bytes.u16(at: feature + 2))
            for lookup in 0 ..< lookupCount {
                lookups.insert(Int(bytes.u16(at: feature + 4 + lookup * 2)))
            }
        }
        return lookups.sorted()
    }

    //--------------------------------------------------------------//
    // MARK: - Name
    //--------------------------------------------------------------//

    private static func postScriptName(bytes: STFontBytes, name: Range<Int>?) -> String? {
        guard let name = name else { return nil }
        let table = name.lowerBound
        let count = Int(bytes.u16(at: table + 2))
        let strings = table + Int(bytes.u16(at: table + 4))
        var macName: String?
        for index in 0 ..< count {
            let record = table + 6 + index * 12
            guard bytes.u16(at: record + 6) == 6 else { continue }
            let platform = bytes.u16(at: record)
            let length = Int(bytes.u16(at: record + 8))
            let offset = strings + Int(bytes.u16(at: record + 10))
            if platform == 3 || platform == 0 {
                var units = [UInt16]()
                for unit in 0 ..< length / 2 { units.append(bytes.u16(at: offset + unit * 2)) }
                return String(decoding: units, as: UTF16.self)
            }
            if platform == 1, macName == nil {
                let data = bytes.data(in: offset ..< offset + length)
                macName = String(decoding: data, as: UTF8.self)
            }
        }
        return macName
    }

    enum Tag {
        static let head = STFontTableTag("head")
        static let hhea = STFontTableTag("hhea")
        static let os2 = STFontTableTag("OS/2")
        static let vhea = STFontTableTag("vhea")
        static let hmtx = STFontTableTag("hmtx")
        static let maxp = STFontTableTag("maxp")
        static let cmap = STFontTableTag("cmap")
        static let loca = STFontTableTag("loca")
        static let glyf = STFontTableTag("glyf")
        static let cff = STFontTableTag("CFF ")
        static let cff2 = STFontTableTag("CFF2")
        static let name = STFontTableTag("name")
        static let sbix = STFontTableTag("sbix")
        static let colr = STFontTableTag("COLR")
        static let gsub = STFontTableTag("GSUB")
        static let ccmp = STFontTableTag("ccmp")
        static let liga = STFontTableTag("liga")
        static let rlig = STFontTableTag("rlig")
    }
}
