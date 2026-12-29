/*
STGlyphOutline.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// The outline of a glyph, in font units, y up, as the face keeps it: in
/// quadratic curves from glyf, in cubic ones from CFF.
///
/// For a platform that draws no glyph by its number — a browser's canvas
/// draws text, not glyphs — and is handed the outline to fill instead
public struct STGlyphOutline: Equatable {
    public enum Element: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case quad(CGPoint, CGPoint)
        case cubic(CGPoint, CGPoint, CGPoint)
        case close
    }

    public var elements = [Element]()

    /// As SVG path data, which a canvas's Path2D reads
    public var svgPathData: String {
        var data = ""
        func add(_ command: String, _ points: CGPoint...) {
            data += command
            for point in points {
                data += Self.number(point.x) + " " + Self.number(point.y) + " "
            }
        }
        for element in elements {
            switch element {
            case .move(let point): add("M", point)
            case .line(let point): add("L", point)
            case .quad(let control, let point): add("Q", control, point)
            case .cubic(let first, let second, let point): add("C", first, second, point)
            case .close: data += "Z"
            }
        }
        return data
    }

    /// A number as short as it is written: whole where it is whole, to a
    /// hundredth of a unit otherwise
    private static func number(_ value: CGFloat) -> String {
        let hundredths = (value * 100).rounded()
        if hundredths.truncatingRemainder(dividingBy: 100) == 0 { return String(Int(hundredths / 100)) }
        return String(Double(hundredths) / 100)
    }
}

extension STFontFace {
    /// The outline of a glyph, nil where the face keeps none the engine reads
    /// (a bitmap). A variable face's (CFF2, glyf with gvar) is its default
    /// instance's
    func outline(of glyph: STGlyph) -> STGlyphOutline? {
        if tables[Tag.cff] != nil || tables[Tag.cff2] != nil {
            return cffOutline(of: glyph)
        }
        if glyfEntry(glyph) != nil {
            var outline = STGlyphOutline()
            appendGlyfOutline(of: glyph, transform: .identity, depth: 0, to: &outline)
            return outline
        }
        return nil
    }

    //--------------------------------------------------------------//
    // MARK: - glyf
    //--------------------------------------------------------------//

    /// A 2×2 matrix and an offset, which a composite glyph places its
    /// components by
    struct OutlineTransform {
        var xx: CGFloat = 1
        var yx: CGFloat = 0
        var xy: CGFloat = 0
        var yy: CGFloat = 1
        var dx: CGFloat = 0
        var dy: CGFloat = 0

        static let identity = OutlineTransform()

        func apply(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: xx * x + xy * y + dx, y: yx * x + yy * y + dy)
        }

        /// This after the transform given
        func concatenating(_ inner: OutlineTransform) -> OutlineTransform {
            OutlineTransform(
                xx: xx * inner.xx + xy * inner.yx, yx: yx * inner.xx + yy * inner.yx,
                xy: xx * inner.xy + xy * inner.yy, yy: yx * inner.xy + yy * inner.yy,
                dx: xx * inner.dx + xy * inner.dy + dx, dy: yx * inner.dx + yy * inner.dy + dy
            )
        }
    }

    private func appendGlyfOutline(of glyph: STGlyph, transform: OutlineTransform, depth: Int, to outline: inout STGlyphOutline) {
        guard depth < 8, let entry = glyfEntry(glyph), entry.count >= 10 else { return }
        let contourCount = Int(bytes.i16(at: entry.lowerBound))
        if contourCount >= 0 {
            appendSimpleGlyph(at: entry, contourCount: contourCount, transform: transform, to: &outline)
        }
        else {
            appendCompositeGlyph(at: entry, transform: transform, depth: depth, to: &outline)
        }
    }

    private func appendSimpleGlyph(at entry: Range<Int>, contourCount: Int, transform: OutlineTransform, to outline: inout STGlyphOutline) {
        guard contourCount > 0 else { return }
        var offset = entry.lowerBound + 10
        var ends = [Int]()
        for _ in 0 ..< contourCount {
            ends.append(Int(bytes.u16(at: offset)))
            offset += 2
        }
        let pointCount = (ends.last ?? -1) + 1
        let instructionLength = Int(bytes.u16(at: offset))
        offset += 2 + instructionLength

        // Flags, a repeated one written once with its count
        var flags = [UInt8]()
        flags.reserveCapacity(pointCount)
        while flags.count < pointCount, offset < entry.upperBound {
            let flag = bytes.u8(at: offset)
            offset += 1
            flags.append(flag)
            if flag & 0x08 != 0 {
                let repeats = Int(bytes.u8(at: offset))
                offset += 1
                for _ in 0 ..< repeats { flags.append(flag) }
            }
        }
        guard flags.count >= pointCount else { return }

        // The coordinates, each from the last
        func coordinates(short: UInt8, same: UInt8) -> [CGFloat] {
            var values = [CGFloat]()
            values.reserveCapacity(pointCount)
            var value = 0
            for index in 0 ..< pointCount {
                let flag = flags[index]
                if flag & short != 0 {
                    let delta = Int(bytes.u8(at: offset))
                    offset += 1
                    value += flag & same != 0 ? delta : -delta
                }
                else if flag & same == 0 {
                    value += Int(bytes.i16(at: offset))
                    offset += 2
                }
                values.append(CGFloat(value))
            }
            return values
        }
        let xs = coordinates(short: 0x02, same: 0x10)
        let ys = coordinates(short: 0x04, same: 0x20)

        var start = 0
        for end in ends {
            guard end >= start, end < pointCount else { break }
            let indices = Array(start ... end)
            start = end + 1
            appendContour(indices.map { (transform.apply(xs[$0], ys[$0]), flags[$0] & 0x01 != 0) }, to: &outline)
        }
    }

    /// A contour of points on and off the curve, two off it in a row having
    /// one on it implied between them
    private func appendContour(_ points: [(point: CGPoint, isOn: Bool)], to outline: inout STGlyphOutline) {
        guard !points.isEmpty else { return }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

        // Starting on the curve: at the first point on it, or between the
        // first two where none is
        let first = points.firstIndex { $0.isOn }
        let startPoint: CGPoint
        let order: [(point: CGPoint, isOn: Bool)]
        if let first {
            startPoint = points[first].point
            order = Array(points[(first + 1)...] + points[...first])
        }
        else {
            startPoint = middle(points[points.count - 1].point, points[0].point)
            order = points + [(startPoint, true)]
        }
        outline.elements.append(.move(startPoint))

        var control: CGPoint?
        for (point, isOn) in order {
            if isOn {
                if let pending = control {
                    outline.elements.append(.quad(pending, point))
                    control = nil
                }
                else {
                    outline.elements.append(.line(point))
                }
            }
            else {
                if let pending = control {
                    outline.elements.append(.quad(pending, middle(pending, point)))
                }
                control = point
            }
        }
        if let pending = control {
            outline.elements.append(.quad(pending, startPoint))
        }
        outline.elements.append(.close)
    }

    private func appendCompositeGlyph(at entry: Range<Int>, transform: OutlineTransform, depth: Int, to outline: inout STGlyphOutline) {
        var offset = entry.lowerBound + 10
        while offset + 4 <= entry.upperBound {
            let flags = bytes.u16(at: offset)
            let component = bytes.u16(at: offset + 2)
            offset += 4

            var dx: CGFloat = 0
            var dy: CGFloat = 0
            if flags & 0x0001 != 0 {
                if flags & 0x0002 != 0 {
                    dx = CGFloat(bytes.i16(at: offset))
                    dy = CGFloat(bytes.i16(at: offset + 2))
                }
                offset += 4
            }
            else {
                if flags & 0x0002 != 0 {
                    dx = CGFloat(Int8(bitPattern: bytes.u8(at: offset)))
                    dy = CGFloat(Int8(bitPattern: bytes.u8(at: offset + 1)))
                }
                offset += 2
            }

            func f2dot14(_ at: Int) -> CGFloat { CGFloat(bytes.i16(at: at)) / 16384 }
            var inner = OutlineTransform.identity
            if flags & 0x0008 != 0 {
                inner.xx = f2dot14(offset)
                inner.yy = inner.xx
                offset += 2
            }
            else if flags & 0x0040 != 0 {
                inner.xx = f2dot14(offset)
                inner.yy = f2dot14(offset + 2)
                offset += 4
            }
            else if flags & 0x0080 != 0 {
                inner.xx = f2dot14(offset)
                inner.yx = f2dot14(offset + 2)
                inner.xy = f2dot14(offset + 4)
                inner.yy = f2dot14(offset + 6)
                offset += 8
            }
            inner.dx = dx
            inner.dy = dy

            appendGlyfOutline(of: component, transform: transform.concatenating(inner), depth: depth + 1, to: &outline)
            if flags & 0x0020 == 0 { break }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - CFF
    //--------------------------------------------------------------//

    private func cffOutline(of glyph: STGlyph) -> STGlyphOutline? {
        guard let cff = cffTables, Int(glyph) < cff.charStrings.count else { return nil }
        let localSubrs: STCFFIndex
        if let fdSelect = cff.fdSelect {
            let fd = cff.fontDict(of: glyph, fdSelect: fdSelect)
            localSubrs = fd < cff.fdLocalSubrs.count ? cff.fdLocalSubrs[fd] : STCFFIndex.empty
        }
        else {
            localSubrs = cff.localSubrs
        }
        var interpreter = STType2Interpreter(bytes: bytes, globalSubrs: cff.globalSubrs, localSubrs: localSubrs, regionCounts: cff.isCFF2 ? cff.regionCounts : nil)
        interpreter.run(cff.charStrings.range(of: Int(glyph)), depth: 0)
        interpreter.closeContour()
        return interpreter.outline
    }
}

/// An INDEX of CFF: a count of items, and where each lies
struct STCFFIndex {
    let count: Int
    private let offsets: [Int]
    /// Where the INDEX ends
    let end: Int

    static let empty = STCFFIndex(count: 0, offsets: [0], end: 0)

    private init(count: Int, offsets: [Int], end: Int) {
        self.count = count
        self.offsets = offsets
        self.end = end
    }

    /// The INDEX at an offset: its count in two bytes in CFF, four in CFF2
    init(bytes: STFontBytes, at start: Int, isCFF2: Bool = false) {
        let countSize = isCFF2 ? 4 : 2
        let count = isCFF2 ? Int(bytes.u32(at: start)) : Int(bytes.u16(at: start))
        guard count > 0 else {
            self.init(count: 0, offsets: [0], end: start + countSize)
            return
        }
        let offSize = Int(bytes.u8(at: start + countSize))
        let offsetArray = start + countSize + 1
        func offset(_ index: Int) -> Int {
            var value = 0
            for byte in 0 ..< offSize {
                value = value << 8 | Int(bytes.u8(at: offsetArray + index * offSize + byte))
            }
            return value
        }
        let data = offsetArray + (count + 1) * offSize - 1
        let offsets = (0 ... count).map { data + offset($0) }
        self.init(count: count, offsets: offsets, end: offsets[count])
    }

    func range(of index: Int) -> Range<Int> {
        guard index >= 0, index < count else { return 0 ..< 0 }
        return offsets[index] ..< max(offsets[index], offsets[index + 1])
    }
}

/// What an outline is read from in a CFF table: the glyphs' charstrings,
/// the subroutines they call, and for a CID-keyed font (a CJK one) which
/// font dict, and so which local subroutines, each glyph has
final class STCFFTables {
    let charStrings: STCFFIndex
    let globalSubrs: STCFFIndex
    let localSubrs: STCFFIndex
    let fdSelect: Int?
    let fdLocalSubrs: [STCFFIndex]

    /// Whether the table is CFF2, a variable face's
    let isCFF2: Bool

    /// For each set of variation regions (vsindex) of a CFF2 table, how
    /// many it has: how many deltas a blend gives each value
    let regionCounts: [Int]

    private let bytes: STFontBytes

    init?(bytes: STFontBytes, table: Range<Int>) {
        self.bytes = bytes
        let base = table.lowerBound
        let top: [Int: [Double]]
        switch bytes.u8(at: base) {
        case 1:
            isCFF2 = false
            let names = STCFFIndex(bytes: bytes, at: base + Int(bytes.u8(at: base + 2)))
            let topDicts = STCFFIndex(bytes: bytes, at: names.end)
            let strings = STCFFIndex(bytes: bytes, at: topDicts.end)
            globalSubrs = STCFFIndex(bytes: bytes, at: strings.end)
            top = Self.dict(bytes: bytes, in: topDicts.range(of: 0))
        case 2:
            // The top dict straight after the header, its length given there
            isCFF2 = true
            let start = base + Int(bytes.u8(at: base + 2))
            let end = start + Int(bytes.u16(at: base + 3))
            top = Self.dict(bytes: bytes, in: start ..< end)
            globalSubrs = STCFFIndex(bytes: bytes, at: end, isCFF2: true)
        default:
            return nil
        }

        guard let charStringsOffset = top[17]?.first else { return nil }
        charStrings = STCFFIndex(bytes: bytes, at: base + Int(charStringsOffset), isCFF2: isCFF2)

        localSubrs = Self.localSubrs(bytes: bytes, base: base, privateEntry: top[18], isCFF2: isCFF2)

        // CID-keyed, and every CFF2: a font dict for each group of glyphs,
        // each with its own private dict
        if let fdArrayOffset = top[1236]?.first {
            let fdArray = STCFFIndex(bytes: bytes, at: base + Int(fdArrayOffset), isCFF2: isCFF2)
            let isCFF2 = isCFF2
            fdLocalSubrs = (0 ..< fdArray.count).map { index in
                let fd = Self.dict(bytes: bytes, in: fdArray.range(of: index))
                return Self.localSubrs(bytes: bytes, base: base, privateEntry: fd[18], isCFF2: isCFF2)
            }
            fdSelect = top[1237]?.first.map { base + Int($0) }
        }
        else {
            fdLocalSubrs = []
            fdSelect = nil
        }

        // The regions of each set of variation data (ItemVariationStore),
        // after the two bytes of its length
        var regionCounts = [Int]()
        if isCFF2, let storeOffset = top[24]?.first {
            let store = base + Int(storeOffset) + 2
            let dataCount = Int(bytes.u16(at: store + 6))
            for index in 0 ..< dataCount {
                let data = store + Int(bytes.u32(at: store + 8 + index * 4))
                regionCounts.append(Int(bytes.u16(at: data + 4)))
            }
        }
        self.regionCounts = regionCounts
    }

    /// The font dict a glyph's charstring is read with (FDSelect, format 0
    /// or 3)
    func fontDict(of glyph: STGlyph, fdSelect: Int) -> Int {
        switch bytes.u8(at: fdSelect) {
        case 4:
            // Ranges of four-byte glyphs (CFF2)
            let rangeCount = Int(bytes.u32(at: fdSelect + 1))
            var low = 0
            var high = rangeCount - 1
            while low <= high {
                let middle = (low + high) / 2
                let record = fdSelect + 5 + middle * 6
                let first = Int(bytes.u32(at: record))
                let next = Int(bytes.u32(at: record + 6))
                if Int(glyph) < first { high = middle - 1 }
                else if Int(glyph) >= next { low = middle + 1 }
                else { return Int(bytes.u16(at: record + 4)) }
            }
            return 0
        case 0:
            return Int(bytes.u8(at: fdSelect + 1 + Int(glyph)))
        case 3:
            let rangeCount = Int(bytes.u16(at: fdSelect + 1))
            var low = 0
            var high = rangeCount - 1
            while low <= high {
                let middle = (low + high) / 2
                let record = fdSelect + 3 + middle * 3
                let first = Int(bytes.u16(at: record))
                let next = Int(bytes.u16(at: record + 3))
                if Int(glyph) < first { high = middle - 1 }
                else if Int(glyph) >= next { low = middle + 1 }
                else { return Int(bytes.u8(at: record + 2)) }
            }
            return 0
        default:
            return 0
        }
    }

    /// The local subroutines of a private dict, given as its size and offset
    private static func localSubrs(bytes: STFontBytes, base: Int, privateEntry: [Double]?, isCFF2: Bool) -> STCFFIndex {
        guard let entry = privateEntry, entry.count == 2 else { return .empty }
        let start = base + Int(entry[1])
        let privateDict = dict(bytes: bytes, in: start ..< start + Int(entry[0]))
        guard let subrs = privateDict[19]?.first else { return .empty }
        return STCFFIndex(bytes: bytes, at: start + Int(subrs), isCFF2: isCFF2)
    }

    /// The operands of a DICT by operator, an escaped one (12 x) as 1200 + x
    private static func dict(bytes: STFontBytes, in range: Range<Int>) -> [Int: [Double]] {
        var entries = [Int: [Double]]()
        var operands = [Double]()
        var offset = range.lowerBound
        while offset < range.upperBound {
            let b0 = Int(bytes.u8(at: offset))
            switch b0 {
            // Operators, CFF2's vsindex, blend and vstore (22 to 24) among them
            case 0 ... 27:
                var key = b0
                offset += 1
                if b0 == 12 {
                    key = 1200 + Int(bytes.u8(at: offset))
                    offset += 1
                }
                entries[key] = operands
                operands = []
            case 28:
                operands.append(Double(bytes.i16(at: offset + 1)))
                offset += 3
            case 29:
                operands.append(Double(Int32(bitPattern: bytes.u32(at: offset + 1))))
                offset += 5
            case 30:
                // A real, in nibbles: read past it, its value unused here
                offset += 1
                while offset < range.upperBound {
                    let byte = bytes.u8(at: offset)
                    offset += 1
                    if byte & 0x0F == 0x0F || byte >> 4 == 0x0F { break }
                }
                operands.append(0)
            case 32 ... 246:
                operands.append(Double(b0 - 139))
                offset += 1
            case 247 ... 250:
                operands.append(Double((b0 - 247) * 256 + Int(bytes.u8(at: offset + 1)) + 108))
                offset += 2
            case 251 ... 254:
                operands.append(Double(-(b0 - 251) * 256 - Int(bytes.u8(at: offset + 1)) - 108))
                offset += 2
            default:
                offset += 1
            }
        }
        return entries
    }
}

/// Runs a Type 2 charstring, drawing what it says into an outline
struct STType2Interpreter {
    let bytes: STFontBytes
    let globalSubrs: STCFFIndex
    let localSubrs: STCFFIndex

    var outline = STGlyphOutline()
    private var stack = [CGFloat]()
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var stemCount = 0
    private var hasWidth = false
    private var isOpen = false
    private var isDone = false

    /// For CFF2, the regions of each set of variation data, and the set the
    /// charstring blends with
    private let regionCounts: [Int]?
    private var variationSet = 0

    /// For CFF2, given the regions of its variation data: a charstring
    /// there gives no width, and draws the face's default instance
    init(bytes: STFontBytes, globalSubrs: STCFFIndex, localSubrs: STCFFIndex, regionCounts: [Int]? = nil) {
        self.bytes = bytes
        self.globalSubrs = globalSubrs
        self.localSubrs = localSubrs
        self.regionCounts = regionCounts
        self.hasWidth = regionCounts != nil
    }

    private static func bias(_ index: STCFFIndex) -> Int {
        index.count < 1240 ? 107 : index.count < 33900 ? 1131 : 32768
    }

    mutating func closeContour() {
        if isOpen {
            outline.elements.append(.close)
            isOpen = false
        }
    }

    private mutating func moveTo(_ dx: CGFloat, _ dy: CGFloat) {
        closeContour()
        x += dx
        y += dy
        outline.elements.append(.move(CGPoint(x: x, y: y)))
        isOpen = true
    }

    private mutating func lineTo(_ dx: CGFloat, _ dy: CGFloat) {
        x += dx
        y += dy
        outline.elements.append(.line(CGPoint(x: x, y: y)))
    }

    private mutating func curveTo(_ dx1: CGFloat, _ dy1: CGFloat, _ dx2: CGFloat, _ dy2: CGFloat, _ dx3: CGFloat, _ dy3: CGFloat) {
        let first = CGPoint(x: x + dx1, y: y + dy1)
        let second = CGPoint(x: first.x + dx2, y: first.y + dy2)
        x = second.x + dx3
        y = second.y + dy3
        outline.elements.append(.cubic(first, second, CGPoint(x: x, y: y)))
    }

    /// The width a glyph may start with, before the first operator that
    /// clears the stack: there where the operator is given one more operand
    /// than it takes
    private mutating func takeWidth(ifOdd: Bool, orMoreThan count: Int? = nil) {
        guard !hasWidth else { return }
        hasWidth = true
        let extra = count.map { stack.count > $0 } ?? (ifOdd && stack.count % 2 == 1)
        if extra, !stack.isEmpty { stack.removeFirst() }
    }

    mutating func run(_ range: Range<Int>, depth: Int) {
        guard depth < 12 else { return }
        var offset = range.lowerBound
        while offset < range.upperBound, !isDone {
            let b0 = Int(bytes.u8(at: offset))
            offset += 1
            switch b0 {
            case 32 ... 246:
                stack.append(CGFloat(b0 - 139))
            case 247 ... 250:
                stack.append(CGFloat((b0 - 247) * 256 + Int(bytes.u8(at: offset)) + 108))
                offset += 1
            case 251 ... 254:
                stack.append(CGFloat(-(b0 - 251) * 256 - Int(bytes.u8(at: offset)) - 108))
                offset += 1
            case 28:
                stack.append(CGFloat(bytes.i16(at: offset)))
                offset += 2
            case 255:
                stack.append(CGFloat(Int32(bitPattern: bytes.u32(at: offset))) / 65536)
                offset += 4

            case 1, 3, 18, 23: // hstem, vstem, hstemhm, vstemhm
                takeWidth(ifOdd: true)
                stemCount += stack.count / 2
                stack.removeAll()
            case 19, 20: // hintmask, cntrmask
                takeWidth(ifOdd: true)
                stemCount += stack.count / 2
                stack.removeAll()
                offset += (stemCount + 7) / 8

            case 21: // rmoveto
                takeWidth(ifOdd: false, orMoreThan: 2)
                if stack.count >= 2 { moveTo(stack[stack.count - 2], stack[stack.count - 1]) }
                stack.removeAll()
            case 22: // hmoveto
                takeWidth(ifOdd: false, orMoreThan: 1)
                if let dx = stack.last { moveTo(dx, 0) }
                stack.removeAll()
            case 4: // vmoveto
                takeWidth(ifOdd: false, orMoreThan: 1)
                if let dy = stack.last { moveTo(0, dy) }
                stack.removeAll()

            case 5: // rlineto
                var index = 0
                while index + 1 < stack.count {
                    lineTo(stack[index], stack[index + 1])
                    index += 2
                }
                stack.removeAll()
            case 6, 7: // hlineto, vlineto
                var isHorizontal = b0 == 6
                for value in stack {
                    if isHorizontal { lineTo(value, 0) } else { lineTo(0, value) }
                    isHorizontal.toggle()
                }
                stack.removeAll()

            case 8: // rrcurveto
                var index = 0
                while index + 5 < stack.count {
                    curveTo(stack[index], stack[index + 1], stack[index + 2], stack[index + 3], stack[index + 4], stack[index + 5])
                    index += 6
                }
                stack.removeAll()
            case 24: // rcurveline
                var index = 0
                while index + 5 < stack.count - 2 {
                    curveTo(stack[index], stack[index + 1], stack[index + 2], stack[index + 3], stack[index + 4], stack[index + 5])
                    index += 6
                }
                if index + 1 < stack.count { lineTo(stack[index], stack[index + 1]) }
                stack.removeAll()
            case 25: // rlinecurve
                var index = 0
                while index + 1 < stack.count - 6 {
                    lineTo(stack[index], stack[index + 1])
                    index += 2
                }
                if index + 5 < stack.count {
                    curveTo(stack[index], stack[index + 1], stack[index + 2], stack[index + 3], stack[index + 4], stack[index + 5])
                }
                stack.removeAll()
            case 26: // vvcurveto
                var index = 0
                var dx1: CGFloat = 0
                if stack.count % 4 == 1 {
                    dx1 = stack[0]
                    index = 1
                }
                while index + 3 < stack.count {
                    curveTo(dx1, stack[index], stack[index + 1], stack[index + 2], 0, stack[index + 3])
                    dx1 = 0
                    index += 4
                }
                stack.removeAll()
            case 27: // hhcurveto
                var index = 0
                var dy1: CGFloat = 0
                if stack.count % 4 == 1 {
                    dy1 = stack[0]
                    index = 1
                }
                while index + 3 < stack.count {
                    curveTo(stack[index], dy1, stack[index + 1], stack[index + 2], stack[index + 3], 0)
                    dy1 = 0
                    index += 4
                }
                stack.removeAll()
            case 30, 31: // vhcurveto, hvcurveto
                var isHorizontal = b0 == 31
                var index = 0
                while index + 3 < stack.count {
                    let extra = stack.count - index == 5 ? stack[index + 4] : 0
                    if isHorizontal {
                        curveTo(stack[index], 0, stack[index + 1], stack[index + 2], extra, stack[index + 3])
                    }
                    else {
                        curveTo(0, stack[index], stack[index + 1], stack[index + 2], stack[index + 3], extra)
                    }
                    isHorizontal.toggle()
                    index += 4
                }
                stack.removeAll()

            case 10, 29: // callsubr, callgsubr
                guard let number = stack.popLast() else { return }
                let subrs = b0 == 10 ? localSubrs : globalSubrs
                run(subrs.range(of: Int(number) + Self.bias(subrs)), depth: depth + 1)
            case 11: // return
                return
            case 14: // endchar
                takeWidth(ifOdd: stack.count == 1 || stack.count == 5)
                closeContour()
                isDone = true
                return

            case 15 where regionCounts != nil: // vsindex
                variationSet = Int(stack.popLast() ?? 0)
                stack.removeAll()
            case 16 where regionCounts != nil: // blend
                // The default of each value, its deltas for the regions
                // dropped
                guard let count = stack.popLast().map(Int.init), count >= 0 else { return }
                let regions = regionCounts.flatMap { $0.indices.contains(variationSet) ? $0[variationSet] : nil } ?? 0
                let deltas = count * regions
                guard stack.count >= count + deltas else { return }
                stack.removeLast(deltas)

            case 12:
                let b1 = Int(bytes.u8(at: offset))
                offset += 1
                flex(b1)
                stack.removeAll()
            default:
                stack.removeAll()
            }
        }
    }

    /// The flex operators, drawn as the two curves they stand for
    private mutating func flex(_ op: Int) {
        let s = stack
        switch op {
        case 35 where s.count >= 12: // flex
            curveTo(s[0], s[1], s[2], s[3], s[4], s[5])
            curveTo(s[6], s[7], s[8], s[9], s[10], s[11])
        case 34 where s.count >= 7: // hflex
            let startY = y
            curveTo(s[0], 0, s[1], s[2], s[3], 0)
            curveTo(s[4], 0, s[5], startY - y, s[6], 0)
        case 36 where s.count >= 9: // hflex1
            let startY = y
            curveTo(s[0], s[1], s[2], s[3], s[4], 0)
            curveTo(s[5], 0, s[6], s[7], s[8], startY - y - s[7])
        case 37 where s.count >= 11: // flex1
            let startX = x
            let startY = y
            let dx = s[0] + s[2] + s[4] + s[6] + s[8]
            let dy = s[1] + s[3] + s[5] + s[7] + s[9]
            curveTo(s[0], s[1], s[2], s[3], s[4], s[5])
            // The last point ends level with the start, or above it,
            // whichever way the flex runs further
            let ending = abs(dx) > abs(dy)
                ? CGPoint(x: x + s[6] + s[8] + s[10], y: startY)
                : CGPoint(x: startX, y: y + s[7] + s[9] + s[10])
            curveTo(s[6], s[7], s[8], s[9], ending.x - (x + s[6] + s[8]), ending.y - (y + s[7] + s[9]))
        default:
            break
        }
    }
}
