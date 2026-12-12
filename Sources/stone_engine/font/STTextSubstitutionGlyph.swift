/*
 STTextSubstitutionGlyph.swift

 Author: Makoto Kinoshita (mkino@hmdt.jp)

 Copyright 2024 Nihon Design Center.
 This software is licensed under the MIT License. See LICENSE for details.
 */

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

// Extension for reading big-endian values from UInt8 pointers
extension UnsafePointer where Pointee == UInt8 {
    func readBigEndianUInt16(at offset: Int = 0) -> UInt16 {
        let bytes = self.advanced(by: offset)
        return (UInt16(bytes.pointee) << 8) | UInt16(bytes.advanced(by: 1).pointee)
    }

    func readBigEndianUInt32(at offset: Int = 0) -> UInt32 {
        let bytes = self.advanced(by: offset)
        return (UInt32(bytes.pointee) << 24) |
        (UInt32(bytes.advanced(by: 1).pointee) << 16) |
        (UInt32(bytes.advanced(by: 2).pointee) << 8) |
        UInt32(bytes.advanced(by: 3).pointee)
    }
}

// Helper function to create tag from characters
private func createTag(_ a: Character, _ b: Character, _ c: Character, _ d: Character) -> UInt32 {
    let aVal = UInt32(a.asciiValue ?? 0)
    let bVal = UInt32(b.asciiValue ?? 0)
    let cVal = UInt32(c.asciiValue ?? 0)
    let dVal = UInt32(d.asciiValue ?? 0)

    return (aVal << 24) | (bVal << 16) | (cVal << 8) | dVal
}

// Script tags
struct ScriptTag {
    static let cyrl = createTag("c", "y", "r", "l")
    static let grek = createTag("g", "r", "e", "k")
    static let hani = createTag("h", "a", "n", "i")
    static let kana = createTag("k", "a", "n", "a")
    static let latn = createTag("l", "a", "t", "n")
}

// Feature tags
struct FeatureTag {
    static let aalt = createTag("a", "a", "l", "t")
    static let jp78 = createTag("j", "p", "7", "8")
    static let jp83 = createTag("j", "p", "8", "3")
    static let jp90 = createTag("j", "p", "9", "0")
    static let jp04 = createTag("j", "p", "0", "4")
    static let nlck = createTag("n", "l", "c", "k")
    static let trad = createTag("t", "r", "a", "d")
    static let vert = createTag("v", "e", "r", "t")
    static let vkna = createTag("v", "k", "n", "a")
    static let vrt2 = createTag("v", "r", "t", "2")
}

// The vertical forms of the glyphs of each font, looked up in its GSUB table
// once and kept for the process.
//
// The tables and the GSUB table being read are shared by every context, so
// they are only touched under `lock`: contexts laid out on different threads
// at once would otherwise read a table while another thread is still making
// it, or read a GSUB table another thread has just let go of
class STTextSubstitutionGlyph {
    private static let lock = STLock()
    private static let vertBufferCount = 16
    private static var vertNumber = 0
    private static var vertFontNames: [String] = Array(repeating: "", count: vertBufferCount)
    private static var vertGlyphs: [UnsafeMutablePointer<STGlyph>?] = Array(repeating: nil, count: vertBufferCount)

    private static var prevFontName: String?
    private static var gsubTable: Data?

    // Forgets every table, as if no font had been looked up yet (for tests)
    static func removeAllTables() {
        lock.withLock { removeAllTablesLocked() }
    }

    private static func removeAllTablesLocked() {
        for i in 0 ..< vertNumber {
            vertGlyphs[i]?.deallocate()
            vertGlyphs[i] = nil
            vertFontNames[i] = ""
        }
        vertNumber = 0
        prevFontName = nil
        gsubTable = nil
    }

    static func printTag(_ value: Int) {
        print("\(Character(UnicodeScalar(value >> 24)!))\(Character(UnicodeScalar((value & 0x00FF0000) >> 16)!))\(Character(UnicodeScalar((value & 0x0000FF00) >> 8)!))\(Character(UnicodeScalar(value & 0x000000FF)!))")
    }

    private static func substituteGlyphIdWithLookupSubtable(lookupType: Int, subTablePtr: UnsafePointer<UInt8>, glyph: STGlyph) -> STGlyph {
        // Set sub table pointer
        var tmp6 = subTablePtr

        // Switch by lookup type
        switch lookupType {
            // Lookup type 1: Single Substitution Subtable
            // Lookup type 3: Single Substitution Subtable
        case 1, 3:
            // Read subst format
            let substFormat = tmp6.readBigEndianUInt16()
            tmp6 = tmp6.advanced(by: 2)

            // Read coverage offset
            let coverageOffset = tmp6.readBigEndianUInt16()
            tmp6 = tmp6.advanced(by: 2)

            // Read coverage table
            let coverageTablePtr = subTablePtr.advanced(by: Int(coverageOffset))
            var tmp7 = coverageTablePtr

            // Read coverage format
            let coverageFormat = tmp7.readBigEndianUInt16()
            tmp7 = tmp7.advanced(by: 2)

            // Decide coverage index
            var coverageIndex: Int16 = -1

            // Switch by coverage format
            switch coverageFormat {
                // Coverage format 1: Individual glyph indices
            case 1:
                // Read glyph count
                let glyphCount = tmp7.readBigEndianUInt16()
                tmp7 = tmp7.advanced(by: 2)

                // Read glyph IDs
                for n in 0..<glyphCount {
                    // Read glyph ID
                    let glyphId = tmp7.readBigEndianUInt16()
                    tmp7 = tmp7.advanced(by: 2)

                    // Check glyph
                    if glyph == glyphId {
                        coverageIndex = Int16(n)
                        break
                    }
                }

                // Coverage format 2: Range of glyphs
            case 2:
                // Read range count
                let rangeCount = tmp7.readBigEndianUInt16()
                tmp7 = tmp7.advanced(by: 2)

                // Read RangeRecords
                for _ in 0..<rangeCount {
                    // Read RangeRecord
                    let startGlyphId = tmp7.readBigEndianUInt16()
                    tmp7 = tmp7.advanced(by: 2)
                    let endGlyphId = tmp7.readBigEndianUInt16()
                    tmp7 = tmp7.advanced(by: 2)
                    let startCoverageIndex = tmp7.readBigEndianUInt16()
                    tmp7 = tmp7.advanced(by: 2)

                    // Check glyph
                    if glyph >= startGlyphId && glyph <= endGlyphId {
                        // Calc coverage index
                        coverageIndex = Int16(startCoverageIndex) + Int16(glyph - startGlyphId)
                    }
                }

            default:
                break
            }

            // For lookup type 1
            if lookupType == 1 {
                // Switch by subst format
                switch substFormat {
                    // Subst format 1
                case 1:
                    // The glyph ID and a delta added to it, modulo 65536
                    let deltaGlyphId = tmp6.readBigEndianUInt16()

                    if coverageIndex == -1 { return 0 }
                    return STGlyph(UInt16(truncatingIfNeeded: Int(glyph) + Int(deltaGlyphId)))

                    // Subst format 2
                case 2:
                    // Read glyph count
                    let glyphCount = tmp6.readBigEndianUInt16()
                    tmp6 = tmp6.advanced(by: 2)

                    // Check with coverage index
                    if coverageIndex == -1 { return 0 }
                    if coverageIndex > Int16(glyphCount) {
                        print("Coverage index is larger than glyph count, coverageIndex \(coverageIndex), glyphCount \(glyphCount)")
                        return 0
                    }

                    // Read substitute glyph ID at coverage index
                    let substGlyph = tmp6.advanced(by: Int(coverageIndex) * 2).readBigEndianUInt16()

                    return STGlyph(substGlyph)

                default:
                    break
                }
            }

            // For lookup type 3
            else if lookupType == 3 {
                // Read alternate set count
                let alternateSetCount = tmp6.readBigEndianUInt16()
                tmp6 = tmp6.advanced(by: 2)

                // Check with coverage index
                if coverageIndex == -1 { return 0 }
                if coverageIndex > Int16(alternateSetCount) {
                    print("Coverage index is larger than alternate set count, coverageIndex \(coverageIndex), alternateSetCount \(alternateSetCount)")
                    return 0
                }

                // Read alternate set table offset
                let alternateSetTableOffset = tmp6.advanced(by: Int(coverageIndex) * 2).readBigEndianUInt16()

                // Read AlternateSet table
                let alternateSetTablePtr = subTablePtr.advanced(by: Int(alternateSetTableOffset))
                var tmp7 = alternateSetTablePtr

                // Skip glyph count
                tmp7 = tmp7.advanced(by: 2)

                // Read alternate glyph ID
                let alternateGlyph = tmp7.readBigEndianUInt16()

                // Add glyph ID
                return STGlyph(alternateGlyph)
            }

            // Lookup type 7: Extension Substitution
        case 7:
            // Skip subst format
            tmp6 = tmp6.advanced(by: 2)

            // Read extension lookup type
            let extensionLookupType = Int(tmp6.readBigEndianUInt16())
            tmp6 = tmp6.advanced(by: 2)

            // Read extension offset
            let extensionOffset = Int(tmp6.readBigEndianUInt32())

            // Read sub table
            return substituteGlyphIdWithLookupSubtable(
                lookupType: extensionLookupType,
                subTablePtr: subTablePtr.advanced(by: extensionOffset),
                glyph: glyph
            )

        default:
            break
        }

        return 0
    }

    private static func substituteGlyph(fontName: String, scriptTag: UInt32, featureTag: UInt32, glyph: STGlyph) -> STGlyph {
        // For another font
        if prevFontName != fontName {
            // Set prev font name
            prevFontName = fontName

            // Release old GSUB table
            gsubTable = nil

            // Get GSUB table
            gsubTable = STFontBackend.table(tag: STFontTableTag("GSUB"), ofFontNamed: fontName)
            if gsubTable == nil {
                print("Failed to get GSUB table")
                return 0
            }
        }

        // Get root pointer
        guard let gsubTable = gsubTable else {
            return 0
        }
        return gsubTable.withUnsafeBytes { buffer -> STGlyph in
            guard let rootPtr = buffer.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            return substituteGlyph(gsubRoot: rootPtr, scriptTag: scriptTag, featureTag: featureTag, glyph: glyph)
        }
    }

    private static func substituteGlyph(gsubRoot rootPtr: UnsafePointer<UInt8>, scriptTag: UInt32, featureTag: UInt32, glyph: STGlyph) -> STGlyph {
        var tmp = rootPtr

        // Read GSUB header
        tmp = tmp.advanced(by: 4) // Skip version
        let scriptListOffset = tmp.readBigEndianUInt16()
        tmp = tmp.advanced(by: 2)
        let featureListOffset = tmp.readBigEndianUInt16()
        tmp = tmp.advanced(by: 2)
        let lookupListOffset = tmp.readBigEndianUInt16()

        // Read ScriptList table
        let scriptListTablePtr = rootPtr.advanced(by: Int(scriptListOffset))
        let scriptListCount = scriptListTablePtr.readBigEndianUInt16()

        // Read FeatureList table
        let featureListTablePtr = rootPtr.advanced(by: Int(featureListOffset))

        // Read LookupList table
        let lookupListTablePtr = rootPtr.advanced(by: Int(lookupListOffset))

        // Read ScriptRecords
        tmp = scriptListTablePtr.advanced(by: 2)
        for _ in 0..<scriptListCount {
            // Read ScriptRecord tag
            let scriptRecordTag = tmp.readBigEndianUInt32()
            tmp = tmp.advanced(by: 4)

            // Read ScriptRecord offset
            let scriptRecordOffset = tmp.readBigEndianUInt16()
            tmp = tmp.advanced(by: 2)

            // Check script tag
            if scriptTag != scriptRecordTag { continue }

            // Read Script table
            let scriptTablePtr = scriptListTablePtr.advanced(by: Int(scriptRecordOffset))
            var tmp2 = scriptTablePtr
            let defaultLangSysOffset = tmp2.readBigEndianUInt16()

            if defaultLangSysOffset != 0 {
                // Read LangSys table
                let langSysTablePtr = scriptTablePtr.advanced(by: Int(defaultLangSysOffset))
                var tmp2 = langSysTablePtr
                tmp2 = tmp2.advanced(by: 2) // Skip LookupOrder
                tmp2 = tmp2.advanced(by: 2) // Skip reqFeatureIndex
                let featureCount = tmp2.readBigEndianUInt16()
                tmp2 = tmp2.advanced(by: 2)

                // Read feature FeatureList tables
                for _ in 0..<featureCount {
                    // Read feature index
                    let featureIndex = tmp2.readBigEndianUInt16()
                    tmp2 = tmp2.advanced(by: 2)

                    // Read FeatureRecord
                    let featureRecordPtr = featureListTablePtr.advanced(by: 2 + Int(featureIndex) * 6)
                    var tmp3 = featureRecordPtr

                    // Read feature record tag
                    let featureRecordTag = tmp3.readBigEndianUInt32()
                    tmp3 = tmp3.advanced(by: 4)

                    // Read feature record offset
                    let featureRecordOffset = tmp3.readBigEndianUInt16()

                    // Check feature tag
                    if featureTag != featureRecordTag { continue }

                    // Read Feature table
                    let featureTablePtr = featureListTablePtr.advanced(by: Int(featureRecordOffset))
                    var tmp4 = featureTablePtr

                    // Skip feature params
                    tmp4 = tmp4.advanced(by: 2)

                    // Read lookup count
                    let lookupCount = tmp4.readBigEndianUInt16()
                    tmp4 = tmp4.advanced(by: 2)

                    // Read lookup list index
                    for _ in 0..<lookupCount {
                        // Read lookup list index
                        let lookupListIndex = tmp4.readBigEndianUInt16()
                        tmp4 = tmp4.advanced(by: 2)

                        // Read lookup offset
                        let lookupOffset = lookupListTablePtr.advanced(by: 2).advanced(by: Int(lookupListIndex) * 2).readBigEndianUInt16()

                        // Read Lookup table
                        let lookupTablePtr = lookupListTablePtr.advanced(by: Int(lookupOffset))
                        var tmp5 = lookupTablePtr

                        // Read lookup type
                        let lookupType = Int(tmp5.readBigEndianUInt16())
                        tmp5 = tmp5.advanced(by: 2)

                        // Skip lookup flag
                        tmp5 = tmp5.advanced(by: 2)

                        // Read sub table count
                        let subTableCount = tmp5.readBigEndianUInt16()
                        tmp5 = tmp5.advanced(by: 2)

                        // Read sub table offset
                        for _ in 0..<subTableCount {
                            // Read sub table offset
                            let subTableOffset = tmp5.readBigEndianUInt16()
                            tmp5 = tmp5.advanced(by: 2)

                            // Read sub table
                            let subTablePtr = lookupTablePtr.advanced(by: Int(subTableOffset))

                            // Read sub table
                            let substGlyph = substituteGlyphIdWithLookupSubtable(
                                lookupType: lookupType,
                                subTablePtr: subTablePtr,
                                glyph: glyph
                            )
                            if substGlyph > 0 { return substGlyph }
                        }
                    }

                    return 0
                }
            }
        }

        return 0
    }

    private static func setVerticalGlyphWithStrings(font: STPlatformFont, glyphTable: UnsafeMutablePointer<STGlyph>, normalStr: String, vertStr: String) {
        // The glyph for the first unit of a string
        func glyph(of string: String) -> STGlyph {
            var unit: UInt16 = 0
            if let firstScalar = string.unicodeScalars.first {
                unit = UInt16(truncatingIfNeeded: firstScalar.value)
            }
            var glyphs: [STGlyph] = [0]
            STFontBackend.glyphs(for: [unit], in: font, into: &glyphs)
            return glyphs[0]
        }

        // Get normal glyph
        let normalGlyph = glyph(of: normalStr)
        if normalGlyph == 0 {
            print("Can't find glyph for \(normalStr)")
        }

        // Get vertical glyph
        let vertGlyph = glyph(of: vertStr)
        if vertGlyph == 0 {
            print("Can't find glyph for \(vertStr)")
        }

        // Set glyph
        if normalGlyph != 0 && vertGlyph != 0 {
            glyphTable[Int(normalGlyph)] = vertGlyph
        }
    }

    public static func verticalSubstitutionGlyphWithGlyph(fontName: String, glyph: STGlyph) -> STGlyph {
        lock.withLock { verticalSubstitutionGlyphLocked(fontName: fontName, glyph: glyph) }
    }

    // Replaces the glyphs at `indices` with their vertical forms, where the
    // font has one.
    //
    // Nearly every glyph has been looked up before, so the table is first
    // read under the read lock, which threads share; only the glyphs not in
    // it yet are looked up in the GSUB table, under the write lock
    static func substituteVerticalGlyphs(fontName: String, glyphs: inout [STGlyph], at indices: [Int]) {
        guard !indices.isEmpty else { return }

        // Read what is known
        var unknown = [Int]()
        lock.withReadLock {
            guard let glyphTable = glyphTable(fontName: fontName) else {
                unknown = indices
                return
            }
            for k in indices {
                let vertGlyph = glyphTable[Int(glyphs[k])]
                if vertGlyph == 65535 { unknown.append(k) }
                else if vertGlyph != 0 { glyphs[k] = vertGlyph }
            }
        }
        guard !unknown.isEmpty else { return }

        // Look up the rest
        lock.withLock {
            for k in unknown {
                let vertGlyph = verticalSubstitutionGlyphLocked(fontName: fontName, glyph: glyphs[k])
                if vertGlyph != 0 { glyphs[k] = vertGlyph }
            }
        }
    }

    // The table of a font, if it has been made
    private static func glyphTable(fontName: String) -> UnsafeMutablePointer<STGlyph>? {
        for i in 0 ..< vertNumber where vertFontNames[i] == fontName {
            return vertGlyphs[i]
        }
        return nil
    }

    private static func verticalSubstitutionGlyphLocked(fontName: String, glyph: STGlyph) -> STGlyph {
        // Find buffer index. Not finding the font has to answer past the end
        // of what is registered: left at zero, a font with no table of its own
        // is handed the first font's, and a glyph ID stands for a different
        // glyph in another font — the text set in it comes out blank.
        var i = vertNumber
        for idx in 0..<vertNumber {
            if fontName == vertFontNames[idx] {
                i = idx
                break
            }
        }

        // For not found
        if i == vertNumber {
            // Check count
            if i >= vertBufferCount {
                print("Exceed vert buffer count")
                return 0
            } else {
                // Set font name
                vertFontNames[i] = fontName

                // Allocate glyph table
                let glyphTable = UnsafeMutablePointer<STGlyph>.allocate(capacity: 65536)
                for j in 0..<65536 {
                    glyphTable[j] = 65535
                }
                vertGlyphs[i] = glyphTable

                // Increment vert number
                vertNumber += 1

                // Add special vertical glyphs, which has no vert values
                let font = STFontBackend.makeFont(name: fontName, size: 18.0, isClockwise: false)
                // Set vert glyphs
                setVerticalGlyphWithStrings(font: font, glyphTable: glyphTable, normalStr: "＜", vertStr: "︿")
                setVerticalGlyphWithStrings(font: font, glyphTable: glyphTable, normalStr: "＞", vertStr: "﹀")
                setVerticalGlyphWithStrings(font: font, glyphTable: glyphTable, normalStr: "－", vertStr: "｜")
            }
        }

        // Get glyph table
        guard let glyphTable = vertGlyphs[i] else { return 0 }

        // Check table
        if glyphTable[Int(glyph)] == 65535 {
            // Get substitution glyph ID
            var substGlyph = substituteGlyph(fontName: fontName, scriptTag: ScriptTag.kana, featureTag: FeatureTag.vrt2, glyph: glyph)
            if substGlyph == 0 {
                substGlyph = substituteGlyph(fontName: fontName, scriptTag: ScriptTag.kana, featureTag: FeatureTag.vert, glyph: glyph)
            }
            if substGlyph == 0 {
                substGlyph = substituteGlyph(fontName: fontName, scriptTag: ScriptTag.kana, featureTag: FeatureTag.vkna, glyph: glyph)
            }

            // Set substitution glyph ID
            glyphTable[Int(glyph)] = substGlyph
        }

        // Get substitution glyph
        return glyphTable[Int(glyph)]
    }
}

// Public API matching the original Objective-C function
public func STTextVerticalSubstitutionGlyphWithGlyph(fontName: String, glyph: STGlyph) -> STGlyph {
    return STTextSubstitutionGlyph.verticalSubstitutionGlyphWithGlyph(fontName: fontName, glyph: glyph)
}
