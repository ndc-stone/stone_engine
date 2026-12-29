/*
StoneDocument.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
import stone_engine

/// A plain text being edited, laid out a paragraph at a time.
///
/// Nothing in a plain text reaches from one paragraph into the next but where
/// the lines have come to, so each paragraph is parsed and laid out as a text
/// of its own, and what came of it is kept. A key pressed lays out the
/// paragraph it was pressed in; the ones after it are only counted further
/// on.
///
/// Places in the text are UTF-16 offsets, as a page counts. Places on the page
/// are in the lines' own terms: which line, and how far along it. What is to
/// be drawn is given in the page's: `x` runs left from 0 at the right edge of
/// the first line for vertical text, and `y` down from 0 at the top of the
/// first line for horizontal text, whatever the size of the view
final class StoneDocument {
    /// A character as it was laid out
    struct Cell {
        /// Where it begins in its paragraph, in UTF-16
        var offset: Int32

        /// The line of the paragraph it is on
        var line: Int32

        var glyph: STGlyph
        var fontId: Int16
        var flags: Flags

        /// Where its glyph is drawn, and the frame it takes, as if its
        /// paragraph began the text
        var x: Float
        var y: Float
        var frame: (x: Float, y: Float, width: Float, height: Float)
    }

    struct Flags: OptionSet {
        let rawValue: UInt8
        static let newline = Flags(rawValue: 1)
        static let clockwise = Flags(rawValue: 2)
        /// No face registered has it: the page draws it in one of its own
        static let foreign = Flags(rawValue: 4)
        static let hidden = Flags(rawValue: 8)
    }

    /// The characters from one newline to the next, the newline with them.
    /// The last paragraph has none, and may be empty
    struct Paragraph {
        var text: String
        var length: Int
        var cells = [Cell]()

        /// The cells on each line. Empty until laid out
        var lines = [Range<Int>]()
    }

    let context = STContext()
    private(set) var paragraphs = [Paragraph(text: "", length: 0)]

    /// Where each paragraph begins, in UTF-16 and in lines, and the whole last
    private var offsets = [0, 0]
    private var firstLines = [0, 1]

    /// How long a line is
    private var lineLength: CGFloat = 0

    private var needsLayout = true

    var isVertical: Bool { context.direction == .tbRl }
    var length: Int { offsets[paragraphs.count] }
    var lineCount: Int { firstLines[paragraphs.count] }
    var pitch: CGFloat { context.lineHeight }

    /// How many paragraphs the last call to `layout` laid out
    private(set) var laidOutCount = 0

    init() {
        context.fontManager.refresh()
    }

    //--------------------------------------------------------------//
    // MARK: - Text
    //--------------------------------------------------------------//

    func setText(_ text: String) {
        paragraphs = Self.split(text)
        count()
    }

    /// Puts a text in place of a range. Only the paragraphs the range touches
    /// are to be laid out again
    func replace(_ start: Int, _ end: Int, with text: String) {
        let start = max(0, min(start, length))
        let end = max(start, min(end, length))
        var first = paragraph(at: start)
        let last = paragraph(at: end)

        // A carriage return the text goes on after may turn out to be half
        // of a newline
        if first > 0, start == offsets[first], paragraphs[first - 1].text.utf8.last == 0x0d {
            first -= 1
        }

        let head = paragraphs[first].text.utf16.prefix(start - offsets[first])
        let tail = paragraphs[last].text.utf16.dropFirst(end - offsets[last])
        let joined = (String(head) ?? "") + text + (String(tail) ?? "")
        var replacements = Self.split(joined)

        // Split leaves an empty paragraph after a newline, which stands for
        // the end of the text and goes nowhere else
        if last < paragraphs.count - 1, replacements.count > 1, replacements[replacements.count - 1].length == 0 {
            replacements.removeLast()
        }
        paragraphs.replaceSubrange(first ... last, with: replacements)
        count()
    }

    private static func split(_ text: String) -> [Paragraph] {
        var result = [Paragraph]()
        var start = text.startIndex
        var index = start
        while index < text.endIndex {
            let next = text.index(after: index)
            if text[index].isNewline {
                let part = String(text[start ..< next])
                result.append(Paragraph(text: part, length: part.utf16.count))
                start = next
            }
            index = next
        }
        let rest = String(text[start...])
        result.append(Paragraph(text: rest, length: rest.utf16.count))
        return result
    }

    /// Counts where each paragraph begins
    private func count() {
        offsets.removeAll(keepingCapacity: true)
        firstLines.removeAll(keepingCapacity: true)
        var offset = 0
        var line = 0
        for paragraph in paragraphs {
            offsets.append(offset)
            firstLines.append(line)
            offset += paragraph.length
            line += max(paragraph.lines.count, 1)
        }
        offsets.append(offset)
        firstLines.append(line)
    }

    //--------------------------------------------------------------//
    // MARK: - Layout
    //--------------------------------------------------------------//

    /// To be called when anything the text is set by has changed
    func setNeedsLayout() {
        needsLayout = true
    }

    /// Lays out what has changed
    func layout(lineLength: CGFloat) {
        if needsLayout || lineLength != self.lineLength {
            for index in paragraphs.indices { paragraphs[index].lines = [] }
        }
        needsLayout = false
        self.lineLength = lineLength
        laidOutCount = 0
        for index in paragraphs.indices where paragraphs[index].lines.isEmpty {
            layout(paragraph: index)
            laidOutCount += 1
        }
        if laidOutCount > 0 { count() }
    }

    /// Set in place of an emoji, which no face registered draws: as wide as a
    /// kana, and broken before and after as one
    private static let emojiStandIn: Character = "〓"

    private static func isEmoji(_ character: Character) -> Bool {
        // Nearly every character is told apart by its first scalar
        let scalars = character.unicodeScalars
        guard let first = scalars.first, first.value >= 0x23 else { return false }
        if first.properties.isEmojiPresentation { return true }
        guard scalars.count > 1, first.properties.isEmoji else { return false }
        return scalars.contains { $0.value == 0xfe0f || $0.properties.isEmojiModifier || $0.value == 0x200d }
    }

    private func layout(paragraph index: Int) {
        let text = paragraphs[index].text

        // Nothing on the line at all
        guard !text.isEmpty else {
            paragraphs[index].cells = []
            paragraphs[index].lines = [0 ..< 0]
            return
        }

        // Stand something in for the emoji. A character is a run whichever
        // it is, so the runs still go by the characters of the text
        var offsets = [Int32]()
        var emoji = Set<Int>()
        var offset: Int32 = 0
        for (index, character) in text.enumerated() {
            offsets.append(offset)
            offset += Int32(character.utf16.count)
            if Self.isEmoji(character) { emoji.insert(index) }
        }
        let set = emoji.isEmpty ? text : String(text.enumerated().map { emoji.contains($0.offset) ? Self.emojiStandIn : $0.element })

        // Lay it out as a text of its own
        context.renderSize = isVertical
            ? CGSize(width: 0, height: lineLength)
            : CGSize(width: lineLength, height: 0)
        STParser(context: context).parse(text: set)
        STLayout(context: context).layout()

        // Keep what came of it, put as if the first line began at 0
        let em = context.adjustFontSize
        let dx = isVertical ? -context.blockShift - em : 0
        let dy = isVertical ? 0 : -context.blockShift + context.emAscent
        var cells = [Cell]()
        cells.reserveCapacity(context.runs.count)
        var lines = [Range<Int>]()
        for (index, run) in context.runs.enumerated() {
            while lines.count <= run.line { lines.append(index ..< index) }
            lines[run.line] = lines[run.line].lowerBound ..< index + 1

            var flags = Flags()
            if run.isNewline { flags.insert(.newline) }
            if run.isHidden { flags.insert(.hidden) }
            if emoji.contains(index) || run.glyph == 0 && !run.isNewline { flags.insert(.foreign) }
            if context.isClockwise(run: run) { flags.insert(.clockwise) }
            cells.append(Cell(
                offset: index < offsets.count ? offsets[index] : offset,
                line: Int32(run.line),
                glyph: run.glyph,
                fontId: Int16(run.fontId),
                flags: flags,
                x: Float(run.position.x + dx),
                y: Float(run.position.y + dy),
                frame: (Float(run.frame.minX + dx), Float(run.frame.minY + dy), Float(run.frame.width), Float(run.frame.height))
            ))
        }
        paragraphs[index].cells = cells
        paragraphs[index].lines = lines
    }

    //--------------------------------------------------------------//
    // MARK: - Places
    //--------------------------------------------------------------//

    /// The last of the numbers, which only go up, that is not past the value
    private static func lastIndex(in values: [Int], upTo value: Int, count: Int) -> Int {
        var low = 0
        var high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if values[middle] <= value { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private func paragraph(at offset: Int) -> Int {
        Self.lastIndex(in: offsets, upTo: offset, count: paragraphs.count)
    }

    private func paragraph(atLine line: Int) -> Int {
        Self.lastIndex(in: firstLines, upTo: line, count: paragraphs.count)
    }

    /// The first cell that begins at the offset or after it
    private func cell(at offset: Int, in paragraph: Int) -> Int {
        let cells = paragraphs[paragraph].cells
        var low = 0
        var high = cells.count
        while low < high {
            let middle = (low + high) / 2
            if Int(cells[middle].offset) < offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func inlineRange(of cell: Cell) -> (start: Float, end: Float) {
        isVertical
            ? (cell.frame.y, cell.frame.y + cell.frame.height)
            : (cell.frame.x, cell.frame.x + cell.frame.width)
    }

    /// Where a caret stands: the line, and how far along it. Between a line
    /// and the one it goes over onto, at the start of the second, or at the
    /// end of the first where that is asked for
    func caret(at offset: Int, isUpstream: Bool) -> (line: Int, inline: Float) {
        let offset = max(0, min(offset, length))
        let p = paragraph(at: offset)
        let cells = paragraphs[p].cells
        let index = cell(at: offset - offsets[p], in: p)
        let first = firstLines[p]
        guard !cells.isEmpty else { return (first, 0) }
        if index > 0, index == cells.count || isUpstream && cells[index].line != cells[index - 1].line {
            return (first + Int(cells[index - 1].line), inlineRange(of: cells[index - 1]).end)
        }
        return (first + Int(cells[index].line), inlineRange(of: cells[index]).start)
    }

    /// The place on a line nearest a point, and whether it is the end of the
    /// line rather than the start of the next, which has the same offset
    func closestOffset(line: Int, x: Float, y: Float) -> (offset: Int, isUpstream: Bool) {
        let line = max(0, min(line, lineCount - 1))
        let p = paragraph(atLine: line)
        let lineInParagraph = line - firstLines[p]
        guard lineInParagraph < paragraphs[p].lines.count else { return (offsets[p], false) }
        let range = paragraphs[p].lines[lineInParagraph]
        guard !range.isEmpty else { return (offsets[p], false) }

        // The nearer half of the nearest character, as the engine finds it.
        // The digits set side by side down a column are told apart across it
        let cells = paragraphs[p].cells
        let shift = Float(firstLines[p]) * Float(pitch)
        let px = isVertical ? x + shift : x
        let py = isVertical ? y : y - shift
        var best = (distance: Float.greatestFiniteMagnitude, index: range.lowerBound)
        for index in range {
            let cell = cells[index]
            let frame = cell.frame
            func consider(_ along: Float, _ place: Int) {
                let dx = px - (isVertical ? frame.x + frame.width * 0.5 : frame.x + frame.width * along)
                let dy = py - (isVertical ? frame.y + frame.height * along : frame.y + frame.height * 0.5)
                let distance = dx * dx + dy * dy
                if distance < best.distance { best = (distance, place) }
            }
            if cell.flags.contains(.newline) { consider(0.5, index) }
            else {
                consider(0.25, index)
                consider(0.75, index + 1)
            }
        }
        let isEnd = best.index == range.upperBound
        let offset = best.index < cells.count ? Int(cells[best.index].offset) : paragraphs[p].length
        return (offsets[p] + offset, isEnd && best.index < cells.count)
    }

    /// The first place on a line, and the last a caret can stand on: before
    /// the newline that ends it
    func lineRange(_ line: Int) -> (start: Int, end: Int) {
        let line = max(0, min(line, lineCount - 1))
        let p = paragraph(atLine: line)
        let cells = paragraphs[p].cells
        let lineInParagraph = line - firstLines[p]
        guard lineInParagraph < paragraphs[p].lines.count else { return (offsets[p], offsets[p]) }
        let range = paragraphs[p].lines[lineInParagraph]
        guard !range.isEmpty else { return (offsets[p], offsets[p]) }
        let start = offsets[p] + Int(cells[range.lowerBound].offset)
        if cells[range.upperBound - 1].flags.contains(.newline) {
            return (start, offsets[p] + Int(cells[range.upperBound - 1].offset))
        }
        let end = range.upperBound < cells.count ? Int(cells[range.upperBound].offset) : paragraphs[p].length
        return (start, offsets[p] + end)
    }

    /// The place a number of characters on, or back
    func step(from offset: Int, by count: Int) -> Int {
        var p = paragraph(at: max(0, min(offset, length)))
        var index = cell(at: offset - offsets[p], in: p) + count
        while index < 0, p > 0 {
            p -= 1
            index += paragraphs[p].cells.count
        }
        while index >= paragraphs[p].cells.count, p < paragraphs.count - 1 {
            index -= paragraphs[p].cells.count
            p += 1
        }
        let cells = paragraphs[p].cells
        if index < 0 { return 0 }
        return offsets[p] + (index < cells.count ? Int(cells[index].offset) : paragraphs[p].length)
    }

    //--------------------------------------------------------------//
    // MARK: - Drawing
    //--------------------------------------------------------------//

    /// Goes through the lines given, with the cells on each and how far its
    /// paragraph is from the beginning of the text
    private func forEachLine(
        _ lines: Range<Int>, _ body: (_ line: Int, _ paragraph: Int, _ cells: ArraySlice<Cell>, _ shift: Float) -> Void
    ) {
        let lines = lines.clamped(to: 0 ..< lineCount)
        guard !lines.isEmpty else { return }
        var p = paragraph(atLine: lines.lowerBound)
        var line = lines.lowerBound
        while line < lines.upperBound, p < paragraphs.count {
            let shift = Float(firstLines[p]) * Float(pitch)
            let paragraph = paragraphs[p]
            while line < min(lines.upperBound, firstLines[p + 1]) {
                let index = line - firstLines[p]
                if index < paragraph.lines.count { body(line, p, paragraph.cells[paragraph.lines[index]], shift) }
                line += 1
            }
            p += 1
        }
    }

    /// What the lines given draw, three numbers at a time:
    ///
    ///     -1  font  1 on its side       the glyphs after it are of this face
    ///     -2  offset  length            a character the page draws itself, …
    ///         x  y  0                   … about this point
    ///     glyph  x  y
    func display(lines: Range<Int>, into result: inout [Float]) {
        var fontId = Int16(-1)
        var isClockwise = false
        forEachLine(lines) { _, p, cells, shift in
            let dx = isVertical ? -shift : 0
            let dy = isVertical ? 0 : shift
            for (index, cell) in zip(cells.indices, cells) {
                guard cell.flags.isDisjoint(with: [.newline, .hidden]) else { continue }
                if cell.flags.contains(.foreign) {
                    let all = paragraphs[p].cells
                    let end = index + 1 < all.count ? Int(all[index + 1].offset) : paragraphs[p].length
                    result += [-2, Float(offsets[p] + Int(cell.offset)), Float(end - Int(cell.offset))]
                    result += [cell.frame.x + cell.frame.width * 0.5 + dx, cell.frame.y + cell.frame.height * 0.5 + dy, 0]
                    continue
                }
                if cell.fontId != fontId || cell.flags.contains(.clockwise) != isClockwise {
                    fontId = cell.fontId
                    isClockwise = cell.flags.contains(.clockwise)
                    result += [-1, Float(fontId), isClockwise ? 1 : 0]
                }
                result += [Float(cell.glyph), cell.x + dx, cell.y + dy]
            }
        }
    }

    /// How far along each of the lines given a range reaches: line, start,
    /// end. A newline counts as half a character, for a line with nothing
    /// else on it to be seen selected
    func ranges(from start: Int, to end: Int, lines: Range<Int>, into result: inout [Float]) {
        let half = Float(context.fontSize) * 0.5
        forEachLine(lines) { line, p, cells, _ in
            var low = Float.greatestFiniteMagnitude
            var high = -Float.greatestFiniteMagnitude
            for cell in cells {
                let offset = offsets[p] + Int(cell.offset)
                guard offset >= start, offset < end else { continue }
                let range = inlineRange(of: cell)
                low = min(low, range.start)
                high = max(high, cell.flags.contains(.newline) ? range.start + half : range.end)
            }
            if low < high { result += [Float(line), low, high] }
        }
    }
}

//--------------------------------------------------------------//
// MARK: - Exports
//--------------------------------------------------------------//

// The functions a page edits a document by. What is more than a number is
// left as Float32s in the buffer stone_floats_ptr gives; each function says
// how many

private var documents = [Int32: StoneDocument]()
private var nextDocument: Int32 = 1

/// The numbers the last call left
private var floats = [Float]()

@_expose(wasm, "stone_floats_ptr")
@_cdecl("stone_floats_ptr")
public func stone_floats_ptr() -> UnsafeRawPointer? {
    floats.withUnsafeBytes { $0.baseAddress }
}

private func setFloats(_ values: [Float]) -> Int32 {
    floats = values
    return Int32(values.count)
}

@_expose(wasm, "stone_doc_create")
@_cdecl("stone_doc_create")
public func stone_doc_create() -> Int32 {
    let handle = nextDocument
    nextDocument += 1
    documents[handle] = StoneDocument()
    return handle
}

@_expose(wasm, "stone_doc_destroy")
@_cdecl("stone_doc_destroy")
public func stone_doc_destroy(_ handle: Int32) {
    documents[handle] = nil
}

/// The faces the text is set in, by their PostScript names: Japanese, and
/// everything else
@_expose(wasm, "stone_doc_set_fonts")
@_cdecl("stone_doc_set_fonts")
public func stone_doc_set_fonts(_ handle: Int32, _ japanese: UnsafeRawPointer?, _ japaneseLength: Int32, _ latin: UnsafeRawPointer?, _ latinLength: Int32) {
    guard let document = documents[handle] else { return }
    let japanese = string(japanese, japaneseLength)
    let latin = string(latin, latinLength)
    for script in STScript.allCases {
        document.context.fontManager.setFontNames([script == .japanese ? japanese : latin], script: script)
    }
    document.setNeedsLayout()
}

/// The file and the face a font number stands for: "path#index"
@_expose(wasm, "stone_doc_font")
@_cdecl("stone_doc_font")
public func stone_doc_font(_ handle: Int32, _ fontId: Int32) -> Int32 {
    guard let document = documents[handle] else { return setResult("") }
    let font = document.context.fontManager.drawingFont(fontId: Int(fontId), size: 1)
    return setResult("\(font.path ?? "")#\(font.collectionIndex)")
}

/// How the text is set: direction (0 lrTb, 1 tbRl), font size, line height
/// scale, align (0 leading, 1 justify), whether every character is given the
/// same width
@_expose(wasm, "stone_doc_set_properties")
@_cdecl("stone_doc_set_properties")
public func stone_doc_set_properties(_ handle: Int32, _ direction: Int32, _ fontSize: Float, _ lineHeightScale: Float, _ align: Int32, _ isFixedWidth: Int32) {
    guard let document = documents[handle] else { return }
    let context = document.context
    context.direction = STDirection(rawValue: Int(direction)) ?? .tbRl
    context.fontSize = CGFloat(fontSize)
    context.lineHeightScale = CGFloat(lineHeightScale)
    context.textAlign = align == 1 ? .justify : .leading
    context.isFixedWidth = isFixedWidth != 0
    document.setNeedsLayout()
}

@_expose(wasm, "stone_doc_set_text")
@_cdecl("stone_doc_set_text")
public func stone_doc_set_text(_ handle: Int32, _ text: UnsafeRawPointer?, _ length: Int32) {
    documents[handle]?.setText(string(text, length))
}

@_expose(wasm, "stone_doc_replace")
@_cdecl("stone_doc_replace")
public func stone_doc_replace(_ handle: Int32, _ start: Int32, _ end: Int32, _ text: UnsafeRawPointer?, _ length: Int32) {
    documents[handle]?.replace(Int(start), Int(end), with: string(text, length))
}

/// Lays out what has changed, in lines of the length given: how many lines
/// there are
@_expose(wasm, "stone_doc_layout")
@_cdecl("stone_doc_layout")
public func stone_doc_layout(_ handle: Int32, _ lineLength: Float) -> Int32 {
    guard let document = documents[handle] else { return 0 }
    document.layout(lineLength: CGFloat(lineLength))
    return Int32(document.lineCount)
}

/// How many paragraphs the last layout laid out
@_expose(wasm, "stone_doc_laid_out")
@_cdecl("stone_doc_laid_out")
public func stone_doc_laid_out(_ handle: Int32) -> Int32 {
    Int32(documents[handle]?.laidOutCount ?? 0)
}

/// What the lines draw: see `StoneDocument.display`
@_expose(wasm, "stone_doc_display")
@_cdecl("stone_doc_display")
public func stone_doc_display(_ handle: Int32, _ firstLine: Int32, _ endLine: Int32) -> Int32 {
    floats.removeAll(keepingCapacity: true)
    documents[handle]?.display(lines: Int(firstLine) ..< Int(max(firstLine, endLine)), into: &floats)
    return Int32(floats.count)
}

/// How far along the lines a range reaches: line, start, end
@_expose(wasm, "stone_doc_ranges")
@_cdecl("stone_doc_ranges")
public func stone_doc_ranges(_ handle: Int32, _ start: Int32, _ end: Int32, _ firstLine: Int32, _ endLine: Int32) -> Int32 {
    floats.removeAll(keepingCapacity: true)
    documents[handle]?.ranges(from: Int(start), to: Int(end), lines: Int(firstLine) ..< Int(max(firstLine, endLine)), into: &floats)
    return Int32(floats.count)
}

/// Where a caret stands: line, inline
@_expose(wasm, "stone_doc_caret")
@_cdecl("stone_doc_caret")
public func stone_doc_caret(_ handle: Int32, _ offset: Int32, _ isUpstream: Int32) -> Int32 {
    guard let document = documents[handle] else { return setFloats([0, 0]) }
    let caret = document.caret(at: Int(offset), isUpstream: isUpstream != 0)
    return setFloats([Float(caret.line), caret.inline])
}

/// The place on a line nearest a point, and whether it is the end of the
/// line, in the lowest bit, with the offset above it
@_expose(wasm, "stone_doc_closest")
@_cdecl("stone_doc_closest")
public func stone_doc_closest(_ handle: Int32, _ line: Int32, _ x: Float, _ y: Float) -> Int32 {
    guard let document = documents[handle] else { return 0 }
    let closest = document.closestOffset(line: Int(line), x: x, y: y)
    return Int32(closest.offset << 1 | (closest.isUpstream ? 1 : 0))
}

@_expose(wasm, "stone_doc_line_start")
@_cdecl("stone_doc_line_start")
public func stone_doc_line_start(_ handle: Int32, _ line: Int32) -> Int32 {
    Int32(documents[handle]?.lineRange(Int(line)).start ?? 0)
}

@_expose(wasm, "stone_doc_line_end")
@_cdecl("stone_doc_line_end")
public func stone_doc_line_end(_ handle: Int32, _ line: Int32) -> Int32 {
    Int32(documents[handle]?.lineRange(Int(line)).end ?? 0)
}

@_expose(wasm, "stone_doc_step")
@_cdecl("stone_doc_step")
public func stone_doc_step(_ handle: Int32, _ offset: Int32, _ count: Int32) -> Int32 {
    Int32(documents[handle]?.step(from: Int(offset), by: Int(count)) ?? 0)
}
