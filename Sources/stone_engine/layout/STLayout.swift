/*
STLayout.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Lays a text out.
///
/// The text is taken a paragraph at a time, and each paragraph is set into
/// lines by `STParagraphLayouter`, in the lines' own terms. What is done here
/// is what needs every line at once: putting the block of them where it is
/// asked for, aligning each line in its room, saying how large the text came
/// out, and which of it is shown. The lines are then kept as `STLineBox`es,
/// which is what is asked when the text is asked where it is
public class STLayout {
    // Told to whoever listens, on Apple's platforms, where views wait on them
    #if canImport(Darwin)
    public static let willLayout = Notification.Name("STLayoutWillLayout")
    public static let didLayout = Notification.Name("STLayoutDidLayout")
    #endif

    // Context
    public let context: STContext

    // How far a punctuation mark hung at the end of a line reaches past it, for
    // the fixed width layout. Zero when nothing hangs
    private var hangingOverhang: CGFloat = 0

    // The ascent the line's em box is measured from, for this layout pass
    private var emAscent: CGFloat = 0

    /// The readings, by the runs of their words and of themselves
    private var rubyIndex = STRunRangeIndex.empty

    /// The lines as they are being set: the runs on each and its room
    private var lineBoxes = [STLineBox]()

    /// How many line pitches were left empty before each line, all told, and
    /// after the last one: the space after a block set on lines of its own,
    /// and the boxes closed at the end of the text
    private var lineSkips = [Int]()
    private var trailingSkip = 0

    /// How each line is aligned in its room
    private var lineAligns = [STTextAlign]()

    /// The boxes round the blocks, across the lines as the layout counts
    /// them — where a line's em box begins at its `blockStart` — and along
    /// them as the room is
    private struct PendingBox {
        var containerId: Int
        var depth: Int
        var blockStart: CGFloat
        var blockEnd: CGFloat
        var inlineStart: CGFloat
        var inlineEnd: CGFloat
        var firstLine: Int
        var lastLine: Int
    }
    private var pendingBoxes = [PendingBox]()

    /// The figures the text runs around, where they were put: in the lines'
    /// terms, as the boxes are, and across the lines over the whole lines
    /// they take as well as where they are drawn in them
    private struct PendingFloat {
        var runId: Int
        var inlineStart: CGFloat
        var inlineLength: CGFloat
        var blockStart: CGFloat
        var blockLength: CGFloat
        var extentStart: CGFloat
        var extentEnd: CGFloat
    }
    private var pendingFloats = [PendingFloat]()

    /// The tables, where they were put: along the lines, where each column
    /// begins and the last ends; across them, where each row begins and the
    /// last ends, as the next line after it would begin
    private struct PendingTable {
        var tableId: Int
        var columnBoundaries: [CGFloat]
        var rowTops: [CGFloat]
        var firstLine: Int
    }
    private var pendingTables = [PendingTable]()

    /// How far the block of lines was moved across, once laid out
    private var blockShift: CGFloat = 0

    /// How many line pitches the lines shown take, the pitches left empty
    /// among them included
    private var shownBlockLines: Int {
        let shown = shownLineCount
        guard shown > 0, !lineSkips.isEmpty else { return shown }
        let isAllShown = shown >= context.lineCount
        return blockLines(ofFirst: shown, trailing: isAllShown ? trailingSkip : 0)
    }

    /// How many line pitches all the lines take
    private var totalBlockLines: Int {
        blockLines(ofFirst: context.lineCount, trailing: trailingSkip)
    }

    /// How many line pitches the first lines given reach over, the pitches
    /// left empty among them included, and those given after the last.
    ///
    /// The lines follow one another across the page, but for those of the
    /// cells of a row of a table, which go back to the top of the row: the
    /// furthest of them is then not always the last
    private func blockLines(ofFirst count: Int, trailing: Int) -> Int {
        let lineCount = min(count, lineSkips.count)
        guard lineCount > 0 else { return count + trailing }
        let last = lineCount + lineSkips[lineCount - 1] + (count - lineCount) + trailing
        guard !pendingTables.isEmpty else { return last }
        var lines = last
        for line in 0 ..< lineCount {
            lines = max(lines, line + lineSkips[line] + 1)
        }
        return lines
    }

    private var isVertical: Bool { context.direction == .tbRl }

    /// How many of the lines laid out are drawn — all of them, unless the
    /// text is held to a count
    private var shownLineCount: Int {
        // Decide shown line count
        guard context.maxLineCount > 0 else { return context.lineCount }
        return min(context.lineCount, context.maxLineCount)
    }

    //--------------------------------------------------------------//
    // MARK: - Initialize
    //--------------------------------------------------------------//

    public init(context: STContext) {
        self.context = context
    }

    //--------------------------------------------------------------//
    // MARK: - Room
    //--------------------------------------------------------------//

    /// The room every line is given: the length of the area the text is set
    /// in, along the way the lines run. A text set on a single line is never
    /// broken, so its line has no end
    private func lineRoom() -> STLineRoom {
        // For single line
        guard !context.isSingleLine else {
            return STLineRoom(start: 0, end: .greatestFiniteMagnitude)
        }

        // Switch by direction
        switch context.direction {
        case .lrTb: return STLineRoom(start: 0, end: context.renderSize.width)
        case .tbRl: return STLineRoom(start: 0, end: context.renderSize.height)
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Paragraph
    //--------------------------------------------------------------//

    /// The paragraphs of the text: the runs up to and including each newline,
    /// and those after the last of them
    private func paragraphRanges() -> [Range<Int>] {
        var ranges = [Range<Int>]()
        var start = 0
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count where runs[i].isNewline {
                ranges.append(start ..< i + 1)
                start = i + 1
            }
            if start < runs.count {
                ranges.append(start ..< runs.count)
            }
        }
        return ranges
    }

    //--------------------------------------------------------------//
    // MARK: - Block
    //--------------------------------------------------------------//

    /// Sets the paragraphs into lines, each in the room its block is set in,
    /// with the lines left empty between the blocks and the boxes round them.
    ///
    /// What goes across the lines is counted in whole lines. A space before
    /// or after a block is laid against the one beside it, the larger of the
    /// two being left, but not across the edge of a box: what is inside a box
    /// stays inside it. A space at the very beginning or the very end of the
    /// text is left out, as there is nothing for it to keep apart
    private func layoutBlocks(with layouter: STParagraphLayouter, room: STLineRoom) {
        let blocks = context.blocks
        let containers = context.containers
        let em = context.adjustFontSize
        let pitch = context.adjustLineHeight
        let gap = pitch - em

        var blockIndex = -1
        var previous: STLayoutBlock?
        var openContainers = [Int]()
        var openBoxes = [Int: PendingBox]()
        var pendingSpace = 0
        var attachmentSkip = 0
        var isAtStart = true
        let floats = context.floats
        var floatIndex = 0

        // Which of the figures put so far were put inside each box, by the
        // figures' places in `layouter.exclusions`
        var floatContainers = [[Int]]()

        // The table being set: where its columns and rows are, so far as it
        // has come, the cell being set, and where each cell set so far ends
        struct OpenTable {
            var id: Int
            var columnBoundaries: [CGFloat]
            var rowTops: [CGFloat]
            var finishedRows: Int
            var cellEnds: [CGFloat?]
            var cellIndex: Int
            var firstLine: Int
        }
        let tables = context.tables
        var openTable: OpenTable?

        // How far in from either end of the room the blocks inside a run of
        // boxes are set, and the boxes themselves
        func inset(of containerIds: [Int]) -> (start: CGFloat, end: CGFloat) {
            var inset: (start: CGFloat, end: CGFloat) = (0, 0)
            for id in containerIds {
                let style = containers[id]
                inset.start += (style.startMargin + style.startPadding) * em
                inset.end += (style.endMargin + style.endPadding) * em
            }
            return inset
        }

        // Where the next line would begin, the lines to be skipped counted in.
        // At the end of the text, the line after the one being set
        var isAtEnd = false
        func cursor(_ skip: Int) -> CGFloat {
            let next = isAtEnd ? layouter.currentLineBlock + pitch : layouter.nextLineBlock
            return next + CGFloat(skip) * pitch
        }

        // The lines to be skipped for the next line to begin past the
        // figures given
        func clearSkip(_ skip: Int, past isCleared: (Int) -> Bool) -> Int {
            var skip = skip
            for (index, exclusion) in layouter.exclusions.enumerated() where isCleared(index) {
                while exclusion.blockEnd > cursor(skip) + 0.001 {
                    skip += 1
                }
            }
            return skip
        }

        // The lines to be skipped for the next line to begin at a place
        func skipLines(to place: CGFloat) -> Int {
            Int(((place - cursor(0)) / pitch).rounded())
        }

        // Ends the cell being set where the next line would begin
        func finishCell(skip: Int) {
            guard let table = openTable else { return }
            let style = tables[table.id].style
            openTable?.cellEnds[table.cellIndex] = cursor(skip) + CGFloat(style.cellPaddingAfter) * pitch
        }

        // Ends the rows before the one given: each as far on as the furthest
        // of the cells that end in it, and a line at least
        func finishRows(before row: Int) {
            guard var table = openTable else { return }
            let layoutTable = tables[table.id]
            let style = layoutTable.style
            let least = CGFloat(style.cellPaddingBefore + 1 + style.cellPaddingAfter) * pitch
            while table.finishedRows < min(row, layoutTable.rowCount) {
                let k = table.finishedRows
                var end = table.rowTops[k] + least
                for (index, cell) in layoutTable.cells.enumerated() where cell.row + cell.rowSpan - 1 == k {
                    if let cellEnd = table.cellEnds[index] {
                        end = max(end, cellEnd)
                    }
                }
                table.rowTops[k + 1] = end
                table.finishedRows += 1
            }
            openTable = table
        }

        // Ends the table, where its rows end, and goes on past it
        func closeTable(skip: inout Int) {
            guard openTable != nil else { return }
            finishCell(skip: skip)
            finishRows(before: .max)
            guard let table = openTable else { return }
            let end = table.rowTops[table.finishedRows]
            pendingTables.append(PendingTable(
                tableId: table.id, columnBoundaries: table.columnBoundaries,
                rowTops: Array(table.rowTops[0 ... table.finishedRows]), firstLine: table.firstLine
            ))
            openTable = nil
            skip = skipLines(to: end)
            pendingSpace = tables[table.id].style.spaceAfter
        }

        // Closes the boxes from the one given inwards
        func closeBoxes(downTo count: Int, skip: inout Int, lastLine: Int) {
            while openContainers.count > count {
                let id = openContainers.removeLast()
                let style = containers[id]

                // What is left inside it stays inside it, the figures put in
                // it as well
                skip += pendingSpace
                skip = clearSkip(skip) { floatContainers[$0].contains(id) }
                skip += style.paddingAfter
                pendingSpace = style.spaceAfter
                if var box = openBoxes.removeValue(forKey: id) {
                    box.blockEnd = cursor(skip) - gap * 0.5
                    box.lastLine = lastLine
                    pendingBoxes.append(box)
                }
            }
        }

        for runIdRange in paragraphRanges() {
            // Find the block the paragraph stands in
            var isBlockStart = false
            while blockIndex + 1 < blocks.count, blocks[blockIndex + 1].charStart <= runIdRange.lowerBound {
                blockIndex += 1
                isBlockStart = true
            }

            // Begin the block
            if isBlockStart, blockIndex >= 0 {
                let block = blocks[blockIndex]
                var skip = attachmentSkip
                attachmentSkip = 0
                var isCellStart = false

                // Leave the table it does not stand in, or go on to the next
                // cell: at the top of its row, which the rows before it end
                // at
                if let table = openTable, block.tableId != table.id {
                    closeTable(skip: &skip)
                    previous = nil
                }
                else if let table = openTable, block.cellIndex != table.cellIndex {
                    finishCell(skip: skip)
                    let cell = tables[table.id].cells[block.cellIndex]
                    finishRows(before: cell.row)
                    if let table = openTable {
                        skip = skipLines(to: table.rowTops[cell.row] + CGFloat(tables[table.id].style.cellPaddingBefore) * pitch)
                    }
                    openTable?.cellIndex = block.cellIndex
                    previous = nil
                    pendingSpace = 0
                    isCellStart = true
                }

                // Lay the space after the block before against this one
                if let previous = previous {
                    pendingSpace = max(pendingSpace, previous.style.spaceAfter)
                }

                // Leave the boxes it does not stand in
                var common = 0
                while common < openContainers.count, common < block.containerIds.count,
                      openContainers[common] == block.containerIds[common] {
                    common += 1
                }
                closeBoxes(downTo: common, skip: &skip, lastLine: context.lineCount - 1)

                // Go into the boxes it stands in
                for (depth, id) in block.containerIds.enumerated().dropFirst(common) {
                    let style = containers[id]
                    pendingSpace = max(pendingSpace, style.spaceBefore)
                    skip += isAtStart ? 0 : pendingSpace
                    pendingSpace = 0
                    isAtStart = false

                    let outer = inset(of: Array(block.containerIds.prefix(depth)))
                    openBoxes[id] = PendingBox(
                        containerId: id,
                        depth: depth,
                        blockStart: cursor(skip) - gap * 0.5,
                        blockEnd: 0,
                        inlineStart: room.start + outer.start + style.startMargin * em,
                        inlineEnd: room.end - outer.end - style.endMargin * em,
                        firstLine: context.lineCount,
                        lastLine: context.lineCount
                    )
                    openContainers.append(id)
                    skip += style.paddingBefore
                }

                // Begin a table: past every figure, with its columns as wide
                // as they come to in the room
                if block.tableId >= 0, openTable == nil {
                    let table = tables[block.tableId]
                    pendingSpace = max(pendingSpace, table.style.spaceBefore)
                    skip += isAtStart ? 0 : pendingSpace
                    pendingSpace = 0
                    isAtStart = false
                    skip = clearSkip(skip) { _ in true }

                    let outer = inset(of: table.containerIds)
                    var rowTops = [CGFloat](repeating: 0, count: table.rowCount + 1)
                    rowTops[0] = cursor(skip)
                    openTable = OpenTable(
                        id: block.tableId,
                        columnBoundaries: columnBoundaries(
                            of: block.tableId, from: room.start + outer.start, to: room.end - outer.end
                        ),
                        rowTops: rowTops,
                        finishedRows: 0,
                        cellEnds: [CGFloat?](repeating: nil, count: table.cells.count),
                        cellIndex: block.cellIndex,
                        firstLine: context.lineCount
                    )
                    let cell = table.cells[block.cellIndex]
                    finishRows(before: cell.row)
                    if let openTable = openTable {
                        skip = skipLines(to: openTable.rowTops[cell.row] + CGFloat(table.style.cellPaddingBefore) * pitch)
                    }
                    isCellStart = true
                }

                // And the space before the block itself, which a block that
                // begins a cell has none of
                if isCellStart {
                    pendingSpace = 0
                }
                else {
                    pendingSpace = max(pendingSpace, block.style.spaceBefore)
                    skip += isAtStart ? 0 : pendingSpace
                    pendingSpace = 0
                }
                isAtStart = false

                // Begin past the figures it is not to run around
                if block.style.clear != .none, block.tableId < 0 {
                    let exclusions = layouter.exclusions
                    skip = clearSkip(skip) { block.style.clear.clears(exclusions[$0].side) }
                }

                // Put the figures it is set beside
                while floatIndex < floats.count, floats[floatIndex].charIndex < block.contentStart {
                    let float = floats[floatIndex]
                    floatIndex += 1
                    guard float.charIndex >= block.charStart else { continue }
                    let outer = inset(of: float.containerIds)
                    putFloat(
                        float, at: cursor(skip),
                        inlineStart: room.start + outer.start, inlineEnd: room.end - outer.end,
                        layouter: layouter
                    )
                    floatContainers.append(float.containerIds)
                }

                // Begin it, in its cell where it stands in a table
                var blockInset = inset(of: block.containerIds)
                if let table = openTable, block.tableId == table.id {
                    let cell = tables[table.id].cells[block.cellIndex]
                    let padding = tables[table.id].style.cellPadding * em
                    blockInset = (
                        table.columnBoundaries[cell.column] + padding - room.start,
                        room.end - table.columnBoundaries[cell.column + cell.columnSpan] + padding
                    )
                }
                layouter.beginParagraph(
                    roomInset: (
                        blockInset.start + block.style.startIndent * em,
                        blockInset.end + block.style.endIndent * em
                    ),
                    firstLineIndent: block.style.firstLineIndent * em,
                    textAlign: block.style.textAlign ?? context.textAlign,
                    skipLines: skip
                )

                // A block set on lines of its own takes as many more as it
                // reaches over
                if block.isAttachment, block.contentStart < context.runs.count {
                    let size = context.runs[block.contentStart].advance
                    let length = isVertical ? size.width : size.height
                    attachmentSkip = Int((max(length - em, 0) / pitch - 0.0001).rounded(.up))
                }
                previous = block
            }

            layouter.layout(runIdRange: runIdRange)
        }

        // Close what is left open at the end, and end past every figure.
        // The next line is then the one after the line being set
        isAtEnd = true
        var skip = attachmentSkip
        closeTable(skip: &skip)
        pendingSpace = 0
        closeBoxes(downTo: 0, skip: &skip, lastLine: context.lineCount)
        for exclusion in layouter.exclusions {
            while exclusion.blockEnd > cursor(skip) - gap + 0.001 {
                skip += 1
            }
        }
        trailingSkip = skip
    }

    //--------------------------------------------------------------//
    // MARK: - Table
    //--------------------------------------------------------------//

    /// How long the text of a cell is along the line: on one line, as long
    /// as its longest paragraph; broken wherever it can be, as long as its
    /// longest word
    private func measure(cell: STLayoutCell, of table: STLayoutTable) -> (min: CGFloat, max: CGFloat) {
        let em = context.adjustFontSize
        let runs = context.runs
        let range = cell.charRange.clamped(to: 0 ..< runs.count)

        // How long a run is along the line, a reading counting for nothing
        func length(_ run: STRun) -> CGFloat {
            guard !run.isNewline, !run.flags.contains(.rubyText) else { return 0 }
            if isVertical {
                return run.flags.contains(.attachment) ? run.advance.height : em * run.fontScale
            }
            return run.advance.width
        }

        // The paragraph styles of its blocks, to count their indents in
        var indent: CGFloat = 0
        for block in context.blocks where block.tableId >= 0 && range.contains(block.charStart) {
            let style = block.style
            indent = max(indent, (style.startIndent + style.endIndent + max(style.firstLineIndent, 0)) * em)
        }

        var longestLine: CGFloat = 0
        var longestToken: CGFloat = 0
        var line: CGFloat = 0
        var token: CGFloat = 0
        var tokenId = -1
        for runId in range {
            let run = runs[runId]
            if run.tokenId != tokenId {
                longestToken = max(longestToken, token)
                token = 0
                tokenId = run.tokenId
            }
            if run.isNewline {
                longestLine = max(longestLine, line)
                line = 0
                continue
            }
            let runLength = length(run)
            line += runLength
            token += runLength
        }
        longestLine = max(longestLine, line)
        longestToken = max(longestToken, token)
        return (longestToken + indent, longestLine + indent)
    }

    /// Where the columns of a table begin, and the last ends, along the
    /// lines of the room given.
    ///
    /// A column of a width of its own has it. The rest share what is left:
    /// each is as wide as its widest line where they all fit, and where they
    /// do not, as wide as its longest word and as much more as there is room
    /// for, shared out by how much more each would take. A column kept from
    /// being shorter than a length may take more than the room
    private func columnBoundaries(of tableId: Int, from start: CGFloat, to end: CGFloat) -> [CGFloat] {
        let table = context.tables[tableId]
        let style = table.style
        let em = context.adjustFontSize
        let count = table.columnCount
        let padding = style.cellPadding * em * 2
        let room = max(end - start, 0)

        // What the text of the cells asks of each column. A cell over more
        // than one column asks it of them all, shared out evenly where they
        // do not give it already
        var mins = [CGFloat](repeating: padding + em, count: count)
        var maxes = mins
        let measures = table.cells.map { measure(cell: $0, of: table) }
        for (cell, measure) in zip(table.cells, measures) where cell.columnSpan == 1 && cell.column < count {
            mins[cell.column] = max(mins[cell.column], measure.min + padding)
            maxes[cell.column] = max(maxes[cell.column], measure.max + padding)
        }
        for (cell, measure) in zip(table.cells, measures) where cell.columnSpan > 1 {
            let columns = cell.column ..< min(cell.column + cell.columnSpan, count)
            guard !columns.isEmpty else { continue }
            let share = CGFloat(columns.count)
            let minShort = measure.min + padding - columns.reduce(0) { $0 + mins[$1] }
            let maxShort = measure.max + padding - columns.reduce(0) { $0 + maxes[$1] }
            for column in columns {
                if minShort > 0 { mins[column] += minShort / share }
                if maxShort > 0 { maxes[column] += maxShort / share }
            }
        }

        // A column is kept from being shorter than the length asked of it, or
        // than its longest line where that is shorter, however little room
        // there is
        if let length = style.minimumColumnLength {
            for column in 0 ..< count {
                mins[column] = max(mins[column], min(length * em + padding, maxes[column]))
            }
        }

        // The columns of widths of their own
        var widths = [CGFloat](repeating: 0, count: count)
        var autoColumns = [Int]()
        for column in 0 ..< count {
            switch style.column(column).width {
            case .auto: autoColumns.append(column)
            case .fixed(let width): widths[column] = width * em
            case .fraction(let fraction): widths[column] = fraction * room
            }
        }

        // And the rest. Where they do not all fit, a column whose widest
        // line fits in an even share of what is left is given it whole,
        // until none of those left does
        var left = max(room - widths.reduce(0, +), 0)
        if !style.fillsWidth, autoColumns.reduce(0, { $0 + maxes[$1] }) > left {
            var isSettled = false
            while !isSettled, !autoColumns.isEmpty {
                isSettled = true
                let share = left / CGFloat(autoColumns.count)
                for column in autoColumns where maxes[column] <= share {
                    widths[column] = maxes[column]
                    left -= maxes[column]
                    isSettled = false
                }
                autoColumns.removeAll { widths[$0] > 0 }
            }
        }
        let sumMin = autoColumns.reduce(0) { $0 + mins[$1] }
        let sumMax = autoColumns.reduce(0) { $0 + maxes[$1] }
        for column in autoColumns {
            if sumMax <= left {
                widths[column] = style.fillsWidth && sumMax > 0 ? maxes[column] * left / sumMax : maxes[column]
            }
            else if sumMin < left {
                widths[column] = mins[column] + (maxes[column] - mins[column]) * (left - sumMin) / (sumMax - sumMin)
            }
            else {
                widths[column] = mins[column]
            }
        }

        var boundaries = [start]
        for width in widths {
            boundaries.append(boundaries[boundaries.count - 1] + width)
        }
        return boundaries
    }

    /// Puts the tables where their lines came to be, leaving out those whose
    /// first line is not shown
    private func makeTableBoxes() {
        guard !pendingTables.isEmpty else {
            context.tableBoxes = []
            return
        }

        let em = context.adjustFontSize
        let gap = context.adjustLineHeight - em
        let shownLines = shownLineCount

        // A place across the lines, and along them, in the page's terms
        func rect(blockStart: CGFloat, blockEnd: CGFloat, inlineStart: CGFloat, inlineEnd: CGFloat) -> CGRect {
            switch context.direction {
            case .lrTb:
                return CGRect(
                    x: inlineStart, y: blockStart - emAscent + blockShift,
                    width: inlineEnd - inlineStart, height: blockEnd - blockStart
                )
            case .tbRl:
                return CGRect(
                    x: -blockEnd + em + blockShift, y: inlineStart,
                    width: blockEnd - blockStart, height: inlineEnd - inlineStart
                )
            }
        }

        var boxes = [STTableBox]()
        for pending in pendingTables where pending.firstLine < shownLines {
            let table = context.tables[pending.tableId]
            let rows = pending.rowTops.count - 1
            let columns = pending.columnBoundaries.count - 1
            guard rows > 0, columns > 0 else { continue }
            var cells = [STTableCellBox]()
            for cell in table.cells where cell.row < rows && cell.column < columns {
                let lastRow = min(cell.row + cell.rowSpan, rows)
                let lastColumn = min(cell.column + cell.columnSpan, columns)
                cells.append(STTableCellBox(
                    rect: rect(
                        blockStart: pending.rowTops[cell.row] - gap * 0.5,
                        blockEnd: pending.rowTops[lastRow] - gap * 0.5,
                        inlineStart: pending.columnBoundaries[cell.column],
                        inlineEnd: pending.columnBoundaries[lastColumn]
                    ),
                    row: cell.row,
                    column: cell.column,
                    rowSpan: lastRow - cell.row,
                    columnSpan: lastColumn - cell.column,
                    isHeader: cell.row < table.headerRowCount,
                    backgroundColor: cell.backgroundColor
                ))
            }
            boxes.append(STTableBox(
                tableIndex: pending.tableId,
                rect: rect(
                    blockStart: pending.rowTops[0] - gap * 0.5,
                    blockEnd: pending.rowTops[rows] - gap * 0.5,
                    inlineStart: pending.columnBoundaries[0],
                    inlineEnd: pending.columnBoundaries[columns]
                ),
                style: table.style,
                rowCount: rows,
                columnCount: columns,
                cells: cells
            ))
        }
        context.tableBoxes = boxes
    }

    /// Puts a figure the text runs around against an end of the room, at a
    /// place across the lines, or further on where the figures already put
    /// leave it no room there; and keeps the text out of it
    private func putFloat(
        _ float: STLayoutFloat,
        at blockStart: CGFloat,
        inlineStart roomStart: CGFloat,
        inlineEnd roomEnd: CGFloat,
        layouter: STParagraphLayouter
    ) {
        let em = context.adjustFontSize
        let pitch = context.adjustLineHeight
        let size = context.runs[float.charIndex].advance
        let inlineLength = isVertical ? size.height : size.width
        let blockLength = isVertical ? size.width : size.height

        // As many whole lines as it reaches over
        let lines = 1 + Int((max(blockLength - em, 0) / pitch - 0.0001).rounded(.up))
        let extent = CGFloat(lines - 1) * pitch + em

        // Find the first line it fits beside the figures already there
        var top = blockStart
        var start = roomStart
        var end = roomEnd
        for _ in 0 ..< STParagraphLayouter.maxExclusionSkip {
            let overlapping = layouter.exclusions.filter { $0.overlaps(blockStart: top, blockEnd: top + extent) }
            start = roomStart
            end = roomEnd
            for exclusion in overlapping {
                switch exclusion.side {
                case .start: start = max(start, exclusion.inlineEnd)
                case .end: end = min(end, exclusion.inlineStart)
                }
            }
            guard end - start < inlineLength - 0.001, let nextEnd = overlapping.map({ $0.blockEnd }).min() else { break }

            // Go on past the first of them to end
            repeat { top += pitch } while top < nextEnd - 0.001
        }

        // Put it, and keep the text out of it and its margin
        let margin = float.margin * em
        let inlinePosition: CGFloat
        let exclusion: STExclusion
        switch float.side {
        case .start:
            inlinePosition = start
            exclusion = STExclusion(
                side: .start, inlineStart: start, inlineEnd: start + inlineLength + margin,
                blockStart: top, blockEnd: top + extent
            )
        case .end:
            inlinePosition = end - inlineLength
            exclusion = STExclusion(
                side: .end, inlineStart: end - inlineLength - margin, inlineEnd: end,
                blockStart: top, blockEnd: top + extent
            )
        }
        layouter.exclusions.append(exclusion)
        pendingFloats.append(PendingFloat(
            runId: float.charIndex,
            inlineStart: inlinePosition,
            inlineLength: inlineLength,
            blockStart: top + (extent - blockLength) * 0.5,
            blockLength: blockLength,
            extentStart: top,
            extentEnd: top + extent
        ))
    }

    /// Puts the figures the text runs around where they were put, as the
    /// frames of their runs
    private func makeFloatFrames() {
        let em = context.adjustFontSize
        for float in pendingFloats {
            let rect: CGRect
            switch context.direction {
            case .lrTb:
                rect = CGRect(
                    x: float.inlineStart,
                    y: float.blockStart - emAscent + blockShift,
                    width: float.inlineLength,
                    height: float.blockLength
                )
            case .tbRl:
                rect = CGRect(
                    x: -(float.blockStart + float.blockLength) + em + blockShift,
                    y: float.inlineStart,
                    width: float.blockLength,
                    height: float.inlineLength
                )
            }
            context.runs[float.runId].position = rect.origin
            context.runs[float.runId].frame = rect
        }
    }

    /// Puts the boxes round the blocks where the lines they hold came to be,
    /// leaving out those that draw nothing and those whose lines are not shown
    private func makeBlockBoxes() {
        guard !pendingBoxes.isEmpty else {
            context.blockBoxes = []
            return
        }

        let em = context.adjustFontSize
        let shownLines = shownLineCount
        var boxes = [STBlockBox]()
        for box in pendingBoxes.sorted(by: { ($0.depth, $0.firstLine) < ($1.depth, $1.firstLine) }) {
            let style = context.containers[box.containerId]
            guard style.isDrawn, box.firstLine < shownLines else { continue }

            // Down to the last line shown, where it goes on past it
            var blockEnd = box.blockEnd
            if box.lastLine >= shownLines, shownLines - 1 < lineSkips.count, shownLines > 0 {
                let lastShown = shownLines - 1
                let pitch = context.adjustLineHeight
                blockEnd = CGFloat(lastShown + lineSkips[lastShown]) * pitch + em + (pitch - em) * 0.5
            }

            let rect: CGRect
            switch context.direction {
            case .lrTb:
                rect = CGRect(
                    x: box.inlineStart,
                    y: box.blockStart - emAscent + blockShift,
                    width: box.inlineEnd - box.inlineStart,
                    height: blockEnd - box.blockStart
                )
            case .tbRl:
                rect = CGRect(
                    x: -blockEnd + em + blockShift,
                    y: box.inlineStart,
                    width: blockEnd - box.blockStart,
                    height: box.inlineEnd - box.inlineStart
                )
            }
            boxes.append(STBlockBox(rect: rect, style: style, depth: box.depth, lineRange: box.firstLine ..< box.lastLine + 1))
        }
        context.blockBoxes = boxes
    }

    //--------------------------------------------------------------//
    // MARK: - Line box
    //--------------------------------------------------------------//

    /// Gathers the runs of each line, once the lines are all set.
    ///
    /// Every line is kept, the empty one after a newline that ends the text
    /// as well: a caret can stand on it
    private func collectLineBoxes(rooms: [STLineRoom]) {
        let lineCount = context.lineCount
        let runCount = context.runs.count

        // Find the first and the last run of each line. The runs are set in
        // order, so the lines they are on only ever go up
        var lowers = [Int](repeating: -1, count: lineCount)
        var uppers = [Int](repeating: -1, count: lineCount)
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                let line = runs[i].line
                guard line >= 0, line < lineCount else { continue }
                if lowers[line] == -1 { lowers[line] = i }
                uppers[line] = i
            }
        }

        // Make the lines. Each line's em box stands a line pitch on from the
        // one before it
        let pitch = context.adjustLineHeight
        let emSize = context.adjustFontSize
        let fallbackRoom = lineRoom()
        var boxes = [STLineBox]()
        boxes.reserveCapacity(lineCount)
        for line in 0 ..< lineCount {
            let runIdRange = lowers[line] == -1 ? runCount ..< runCount : lowers[line] ..< uppers[line] + 1
            boxes.append(STLineBox(
                runIdRange: runIdRange,
                blockStart: CGFloat(line + (line < lineSkips.count ? lineSkips[line] : 0)) * pitch,
                blockSize: emSize,
                room: line < rooms.count ? rooms[line] : fallbackRoom
            ))
        }
        lineBoxes = boxes
    }

    //--------------------------------------------------------------//
    // MARK: - Post layout
    //--------------------------------------------------------------//

    private func shiftPositionLrTb() {
        // Shift against the grid the lines sit on, not against the run frames.
        //
        // A run's frame is its own font's ascent above the shared baseline, and
        // fonts do not agree on that. A newline run carries no glyph at all and
        // only inherits the font of the character before it. Measuring the block
        // from those means the whole document moves depending on which fonts
        // happen to land on the first line, and the text stops sitting on the
        // grid the visible area is sized to - a line then reaches into the next
        // line's box, and a scroll cannot show both edges whole.
        let lineHeight = context.adjustLineHeight
        let renderHeight = context.renderSize.height

        // The grid the lines sit on
        let gridTop = -emAscent
        let gridBottom = gridTop + lineHeight * CGFloat(totalBlockLines)

        // How far the glyphs actually reach. A font whose ascent is taller than
        // the one the grid is measured from would otherwise be cut at the top, so
        // the block has to hold both. Shifting by one amount keeps the lines a
        // line height apart whichever it turns out to be.
        var inkTop = CGFloat.greatestFiniteMagnitude
        var inkBottom = -CGFloat.greatestFiniteMagnitude
        for run in context.runs {
            // Skip the runs that carry no glyph of their own. A newline only
            // inherits the font of the character before it.
            guard !run.isNewline else { continue }
            inkTop = min(inkTop, run.frame.minY)
            inkBottom = max(inkBottom, run.frame.maxY)
        }

        // And how far the boxes round the blocks reach, and the figures
        for box in pendingBoxes {
            inkTop = min(inkTop, box.blockStart - emAscent)
            inkBottom = max(inkBottom, box.blockEnd - emAscent)
        }
        for float in pendingFloats {
            inkTop = min(inkTop, float.blockStart - emAscent)
            inkBottom = max(inkBottom, float.blockStart + float.blockLength - emAscent)
        }
        let halfGap = (lineHeight - context.adjustFontSize) * 0.5
        for table in pendingTables {
            inkTop = min(inkTop, (table.rowTops.first ?? 0) - halfGap - emAscent)
            inkBottom = max(inkBottom, (table.rowTops.last ?? 0) - halfGap - emAscent)
        }

        let blockTop = min(gridTop, inkTop)
        let blockBottom = max(gridBottom, inkBottom == -CGFloat.greatestFiniteMagnitude ? gridBottom : inkBottom)
        let blockHeight = blockBottom - blockTop

        // Decide dy. Every case is expressed against the pre-shift coordinates.
        let dy: CGFloat
        switch context.directionAlign {
        case .start: dy = -blockTop
        case .middle: dy = -blockTop + (renderHeight - blockHeight) * 0.5
        case .end: dy = renderHeight - blockBottom
        }
        blockShift = dy

        // Walk the runs in place. Going through context.runs for every element
        // costs a uniqueness check and a bounds check on each access.
        context.runs.withUnsafeMutableBufferPointer { runs in
            // Shift y
            for i in 0 ..< runs.count {
                runs[i].position.y += dy
                runs[i].frame = runs[i].frame.shift(dx: 0, dy: dy)
            }
        }
    }

    /// Moves a run along its line
    private func shiftAlongLine(runId: Int, by delta: CGFloat) {
        if isVertical {
            context.runs[runId].position.y += delta
            context.runs[runId].frame = context.runs[runId].frame.shift(dx: 0, dy: delta)
        }
        else {
            context.runs[runId].position.x += delta
            context.runs[runId].frame = context.runs[runId].frame.shift(dx: delta, dy: 0)
        }
    }

    /// How much of its line a run takes, for aligning it.
    ///
    /// Down a column, the digits set side by side in it take the room of one
    /// of them, which is counted once, by the first
    private func alignedLength(of run: STRun) -> CGFloat {
        // For lrTb
        guard isVertical else { return run.frame.width }

        // For tate chu yoko
        if context.isTateChuYoko(run: run) {
            return run.tokenRunIndex == 0 ? run.frame.height : 0
        }
        return run.frame.height
    }

    private func alignText(lineBox: STLineBox) {
        let runIdRange = lineBox.runIdRange
        guard !runIdRange.isEmpty else { return }

        // Calc total length. A reading is set over the word rather than beside
        // it, so it adds nothing to the length of the line and counts as none
        // of its tokens
        var total: CGFloat = 0
        var tokenCount = 0
        var prevTokeId: Int = .max
        let hasFloats = !context.floats.isEmpty
        for i in runIdRange {
            // Check the reading, and a figure the text runs around, which is
            // beside the line rather than in it
            guard !context.runs[i].flags.contains(.rubyText), !(hasFloats && context.isFloat(runId: i)) else { continue }

            // Add length
            total += alignedLength(of: context.runs[i])

            // Check token ID
            if context.runs[i].tokenId != prevTokeId {
                tokenCount += 1
                prevTokeId = context.runs[i].tokenId
            }
        }

        // Add what the readings reach past the words they are set over
        total += rubyOverhang(runIdRange: runIdRange)

        // A line of nothing but figures has nothing to align
        guard tokenCount > 0 else { return }

        // Calc gap and diff. The line is aligned in its room, as far as the
        // area the text is drawn in goes: a single line has no end to its
        // room, and is aligned in the area
        let room = lineBox.room
        let renderLength = isVertical ? context.renderSize.height : context.renderSize.width
        let diff = min(room.end, renderLength) - room.start - total
        let gap = diff / CGFloat(max(tokenCount - 1, 1))

        // Switch by text align: the paragraph's, where it was given one
        let line = context.runs[runIdRange.lowerBound].line
        let textAlign = line >= 0 && line < lineAligns.count ? lineAligns[line] : context.textAlign
        switch textAlign {
        case .leading:
            // Do nothing
            break
        case .center:
            // Align to center. Down a column, the middle of the room the line
            // was broken in
            let delta = isVertical ? (room.length - total) * 0.5 : diff * 0.5
            for i in runIdRange {
                shiftAlongLine(runId: i, by: delta)
            }
        case .trailng:
            // Align to trailing
            for i in runIdRange {
                shiftAlongLine(runId: i, by: diff)
            }
        case .justify:
            // Check last run
            guard runIdRange.upperBound < context.runs.count else { return }
            guard !context.runs[runIdRange.upperBound - 1].isNewline else { break }

            // Align to justify. Only the gaps are added, and the runs keep the
            // spacing the layout gave them - which is what `total` above was
            // measured from, so the line comes out exactly the measure wide.
            //
            // Rebuilding every position from a running cursor instead, advancing
            // by frame.maxX - position.x, counts the overhang of a squeezed
            // opening bracket twice: stone mode draws such a bracket half an em
            // left of its cell, so that difference is not the cell's width. Two
            // of them on one line pushed it a whole character past the measure.
            var delta: CGFloat = 0
            var firstIndex = 0
            while hasFloats, firstIndex < runIdRange.count - 1, context.isFloat(runId: runIdRange.lowerBound + firstIndex) {
                firstIndex += 1
            }
            var prevTokeId = context.runs[runIdRange.lowerBound + firstIndex].tokenId
            for index in firstIndex ..< runIdRange.count {
                // For first
                if index == firstIndex { continue }

                // Get run ID
                let i = runIdRange.lowerBound + index

                // A reading opens no gap of its own. It goes where the word it
                // is read from went, which is wherever the gaps before it left
                // that word
                if context.runs[i].flags.contains(.rubyText) {
                    shiftAlongLine(runId: i, by: delta)
                    continue
                }

                // Check token ID
                if context.runs[i].tokenId != prevTokeId {
                    // Increase delta
                    delta += gap

                    // Set token ID
                    prevTokeId = context.runs[i].tokenId
                }

                // Shift along the line
                shiftAlongLine(runId: i, by: delta)
            }
        }
    }

    private func alignText() {
        // Check fixed width
        guard !context.isFixedWidth else { return }

        // Align each line
        for lineBox in lineBoxes {
            alignText(lineBox: lineBox)
        }
    }

    private func updateRenderedSizeLrTb() {
        // Decide max X and max Y. Lines the text is not allowed are left out
        // of it: they are not drawn, and a size measured with them in would be
        // the size of a text that is not there
        var maxX: CGFloat = 0
        var maxY: CGFloat = 0
        let context = self.context
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                guard context.isShownLine(runs[i].line) else { continue }
                maxX = max(maxX, runs[i].frame.maxX)
                maxY = max(maxY, runs[i].frame.maxY)
            }
        }

        // Set rendered size
        for box in context.blockBoxes {
            maxY = max(maxY, box.rect.maxY)
        }
        for box in context.tableBoxes {
            maxX = max(maxX, box.rect.maxX)
            maxY = max(maxY, box.rect.maxY)
        }
        let height = max(context.lineHeight * CGFloat(shownBlockLines), maxY)
        context.renderedSize = .init(width: maxX, height: height)
    }

    private func updateVisibility() {
        // Set visibility. Multi-line text grows along the block axis to fit its
        // content, so only the inline axis can ever clip it. Leaving the block
        // axis bounded would hide runs whenever the render size lags the content.
        var renderFrame = CGRect(origin: .zero, size: context.renderSize)

        // A hanging punctuation mark sits past the end of the line, and is shown
        switch context.direction {
        case .lrTb: renderFrame.size.width += hangingOverhang
        case .tbRl: renderFrame.size.height += hangingOverhang
        }

        if !context.isSingleLine {
            let unbounded = CGFloat.greatestFiniteMagnitude
            switch context.direction {
            case .lrTb:
                renderFrame.origin.y = -unbounded * 0.25
                renderFrame.size.height = unbounded * 0.5
            case .tbRl:
                renderFrame.origin.x = -unbounded * 0.25
                renderFrame.size.width = unbounded * 0.5
            }
        }
        /// The last run drawn where what came after it was left out
        var lastShownRunId: Int = -1

        // Walk the runs in place
        let context = self.context
        context.runs.withUnsafeMutableBufferPointer { runs in
            let runCount = runs.count
            for i in 0 ..< runCount {
                // Check the lines the text is allowed. A run on a line past
                // them is not drawn, whether it fell inside the room or not:
                // it is the count that says it is not to be there
                guard context.isShownLine(runs[i].line) else {
                    runs[i].visibility = .invisible
                    continue
                }

                // Decide shown. What comes next counts as shown only if it is
                // on a line the text is allowed as well as inside the room:
                // the run before a line that is not to be there is the last
                // one shown
                let isShown = renderFrame.overlaps(runs[i].frame)
                let nextIsShown: Bool
                if i < runCount - 1 {
                    nextIsShown = context.isShownLine(runs[i + 1].line)
                        && renderFrame.contains(runs[i + 1].frame)
                }
                else {
                    nextIsShown = true
                }

                // Decide visibility
                if isShown && !nextIsShown {
                    runs[i].visibility = .visible
                    lastShownRunId = i
                }
                else {
                    runs[i].visibility = isShown ? .visible : .invisible
                }
            }
        }

        // Mark what is left out
        applyEllipsis(lastShownRunId: lastShownRunId)
    }

    private func postLayoutLrTb() {
        // Post layout
        shiftPositionLrTb()
        alignText()
        makeBlockBoxes()
        makeTableBoxes()
        makeFloatFrames()
        updateRenderedSizeLrTb()
        updateVisibility()
    }

    private func shiftPositionTbRl() {
        // Hoist everything read from the context
        let lastLine = context.lineCount - 1
        let pitch = context.adjustLineHeight
        let pendingBoxes = self.pendingBoxes
        let pendingFloats = self.pendingFloats
        let pendingTables = self.pendingTables
        let trailingSkip = self.trailingSkip
        let totalBlockLines = self.totalBlockLines
        let renderWidth = context.renderSize.width
        let adjustFontSize = context.adjustFontSize
        let directionAlign = context.directionAlign

        // Walk the runs in place
        var shift: CGFloat = 0
        defer { blockShift = shift }
        context.runs.withUnsafeMutableBufferPointer { runs in
            // Decide min x and max x
            var minX: CGFloat = .greatestFiniteMagnitude
            for i in (0 ..< runs.count).reversed() {
                minX = min(minX, runs[i].frame.minX)
                guard runs[i].line == lastLine else { break }
            }
            var maxX: CGFloat = 0
            for i in 0 ..< runs.count {
                maxX = max(maxX, runs[i].frame.maxX)
                guard runs[i].line == 0 else { break }
            }

            // And how far the boxes round the blocks reach, and the lines
            // left empty after the last
            for box in pendingBoxes {
                maxX = max(maxX, -box.blockStart + adjustFontSize)
                minX = min(minX, -box.blockEnd + adjustFontSize)
            }
            for float in pendingFloats {
                maxX = max(maxX, -float.blockStart + adjustFontSize)
                minX = min(minX, -(float.blockStart + float.blockLength) + adjustFontSize)
            }
            let halfGap = (pitch - adjustFontSize) * 0.5
            for table in pendingTables {
                maxX = max(maxX, -(table.rowTops.first ?? 0) + halfGap + adjustFontSize)
                minX = min(minX, -(table.rowTops.last ?? 0) + halfGap + adjustFontSize)
            }
            if trailingSkip > 0 || !pendingTables.isEmpty {
                minX = min(minX, -CGFloat(totalBlockLines - 1) * pitch)
            }
            guard minX < .greatestFiniteMagnitude && maxX > .greatestFiniteMagnitude * -1 else { return }

            // Decide dx
            let dx: CGFloat
            switch directionAlign {
            case .start: dx = renderWidth - maxX
            case .middle: dx = renderWidth - adjustFontSize - (renderWidth - (maxX - minX)) * 0.5
            case .end: dx = -minX
            }
            shift = dx

            // Shift x
            for i in 0 ..< runs.count {
                runs[i].position.x += dx
                runs[i].frame = runs[i].frame.shift(dx: dx, dy: 0)
            }
        }
    }

    private func applyTateChuYokoTbRl() {
        // For tate chu yoko
        for token in context.tokens {
            // Check tate chu yoko
            guard context.isTateChuYoko(token: token) else { continue }

            // Calc total advance
            var total: CGFloat = 0
            for runId in token.runIdRange {
                total += context.runs[runId].advance.width
            }

            // Shift x
            let dx = (context.adjustFontSize - total) * 0.5
            for runId in token.runIdRange {
                context.runs[runId].position.x += dx
                context.runs[runId].frame = context.runs[runId].frame.shift(dx: dx, dy: 0)
            }
        }
    }

    private func updateRenderedSizeTbRl() {
        // Decide min X, max X, min Y and max Y
        var minX: CGFloat = .greatestFiniteMagnitude
        var maxX: CGFloat = 0
        var minY: CGFloat = .greatestFiniteMagnitude
        var maxY: CGFloat = 0
        let context = self.context
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                guard context.isShownLine(runs[i].line) else { continue }
                minX = min(minX, runs[i].frame.minX)
                maxX = max(maxX, runs[i].frame.maxX)
                minY = min(minY, runs[i].frame.minY)
                maxY = max(maxY, runs[i].frame.maxY)
            }
        }

        // Set rendered size
        for box in context.blockBoxes {
            minX = min(minX, box.rect.minX)
            maxX = max(maxX, box.rect.maxX)
        }
        for box in context.tableBoxes {
            minX = min(minX, box.rect.minX)
            maxX = max(maxX, box.rect.maxX)
            minY = min(minY, box.rect.minY)
            maxY = max(maxY, box.rect.maxY)
        }
        if minX < .greatestFiniteMagnitude && maxX > 0 {
            context.renderedSize.width = max(context.lineHeight * CGFloat(shownBlockLines), maxX - minX)
        }
        else {
            context.renderedSize.width = context.lineHeight * CGFloat(shownBlockLines)
        }
        if minY < .greatestFiniteMagnitude && maxY > 0 {
            context.renderedSize.height = maxY - minY
        }
        else {
            context.renderedSize.height = 0
        }
    }

    private func postLayoutTbRl() {
        // Post layout
        shiftPositionTbRl()
        applyTateChuYokoTbRl()
        alignText()
        makeBlockBoxes()
        makeTableBoxes()
        makeFloatFrames()
        updateRenderedSizeTbRl()
        updateVisibility()
    }

    private func postLayout() {
        // Switch by direction
        switch context.direction {
        case .lrTb: postLayoutLrTb()
        case .tbRl: postLayoutTbRl()
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Ruby
    //--------------------------------------------------------------//

    /// The ruby a run belongs to, whether it is one of the word's own runs or
    /// one of the reading's
    private func ruby(containing runId: Int) -> STRuby? {
        guard let id = rubyIndex.id(containing: runId) else { return nil }
        return context.rubies[id]
    }

    /// How far the readings on a line reach past the words they are set over.
    ///
    /// A reading is set over the word rather than beside it, so it lengthens
    /// the line only by what it cannot fit above. A line is as long as its
    /// words, unless a reading is wider than the word it belongs to: the
    /// layout then sets the word in from the edge to make room, and the line
    /// is as long as the reading.
    ///
    /// Counted for the readings that begin on this line. A reading is never
    /// split from its word, so the pair is always on the one line.
    private func rubyOverhang(runIdRange: Range<Int>) -> CGFloat {
        // Nothing to look for in a text that carries no reading
        guard !rubyIndex.isEmpty else { return 0 }

        // Measure along the way the line runs
        func length(of run: STRun) -> CGFloat {
            isVertical ? run.frame.height : run.frame.width
        }

        // Add up what each reading that begins on this line reaches past its
        // word
        var overhang: CGFloat = 0
        for runId in runIdRange {
            // Check the reading begins here
            guard let ruby = ruby(containing: runId), ruby.rtcRunIdRange.lowerBound == runId else { continue }

            // Measure the word and the reading
            var baseLength: CGFloat = 0
            for i in ruby.rbcRunIdRange where runIdRange.contains(i) {
                baseLength += length(of: context.runs[i])
            }
            var readingLength: CGFloat = 0
            for i in ruby.rtcRunIdRange where runIdRange.contains(i) {
                readingLength += length(of: context.runs[i])
            }

            // A reading that fits above the word adds nothing
            overhang += max(0, readingLength - baseLength)
        }

        return overhang
    }

    //--------------------------------------------------------------//
    // MARK: - Ellipsis
    //--------------------------------------------------------------//

    /// Where a glyph begins, along the way the lines run
    private func runStart(_ run: STRun) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.minX
        case .tbRl: return run.frame.minY
        }
    }

    /// Where a glyph ends, along the way the lines run
    private func runEnd(_ run: STRun) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.maxX
        case .tbRl: return run.frame.maxY
        }
    }

    /// How far the mark may reach: the end of the room the text is drawn in,
    /// along the way the lines run
    private var ellipsisLimit: CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return context.renderSize.width
        case .tbRl: return context.renderSize.height
        }
    }

    /// Where the mark set in place of a glyph would end
    private func ellipsisEnd(of run: STRun, advance: CGFloat) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.minX + advance
        case .tbRl: return run.frame.minY + advance
        }
    }

    /// Whether a glyph is drawn wholly inside the room, along the way the
    /// lines run. A glyph that is only partly in it is cut through by the edge
    private func isInsideRoom(_ run: STRun) -> Bool {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.maxX <= ellipsisLimit
        case .tbRl: return run.frame.maxY <= ellipsisLimit
        }
    }

    /// Sets the mark that says the text goes on, in place of the last glyphs
    /// shown.
    ///
    /// The mark is a glyph of its own, and a wider one than most of those it
    /// stands in for: set in place of a single narrow glyph it would be drawn
    /// past the end of the line and cut off there. The glyphs at the end of
    /// the line are given up one by one until the room they leave takes it
    private func applyEllipsis(lastShownRunId: Int) {
        // Check whether anything is to be marked
        guard context.isShownEllipsis else { return }
        guard lastShownRunId >= 0, lastShownRunId < context.runs.count else { return }

        // The line the text stops on. The mark says that line goes on, and
        // moving it to the line before would say it of the wrong one
        let line = context.runs[lastShownRunId].line

        // Find the glyph the mark is set in place of, before anything is given
        // up: a line with nowhere to put the mark keeps the words it has,
        // which is better than a line left with nothing on it at all
        var runId = lastShownRunId
        var markRunId: Int?
        while runId >= 0, context.runs[runId].line == line {
            // A reading is passed over for the text it is set above. The mark
            // stands in for a glyph of the line, in the size the line is set
            // in: set on a reading it would be drawn small and above the line,
            // where it reads as a reading of the word below rather than as the
            // text going on
            if let ruby = ruby(containing: runId), ruby.rtcRunIdRange.contains(runId) {
                runId = ruby.rbcRunIdRange.upperBound - 1
                continue
            }

            // Check the mark fits where that glyph is set. The room, rather
            // than the width of what is given up: a line can be set past the
            // end of the room it was given — a word with nowhere to break, a
            // mark hung past the edge — and a mark put where that glyph was
            // would be drawn outside the room and cut off by it
            let candidate = context.runs[runId]
            let ellipsisAdvance = context.fontManager.ellipsisAdvance(
                fontId: candidate.fontId,
                size: context.adjustFontSize * candidate.fontScale,
                direction: context.direction
            )
            if ellipsisEnd(of: candidate, advance: ellipsisAdvance) <= ellipsisLimit {
                markRunId = runId
                break
            }

            // Look further back
            runId -= 1
        }

        // For nowhere to put the mark, the line stands as it is
        guard let markRunId = markRunId else { return }

        // The reading of a word the mark cuts into is not given up with the
        // rest: it is set over the word as a whole, above the line, and what
        // of it falls in the room reads as much as the text under it does. It
        // is held to the room on its own, below
        let markRuby = ruby(containing: markRunId)

        // Give up the glyphs the mark stands in for. There may be none: the
        // mark can stand in for the last glyph of the line and no more
        if markRunId < lastShownRunId {
            for i in (markRunId + 1) ... lastShownRunId
                where context.runs[i].line == line
                    && !(markRuby?.rtcRunIdRange.contains(i) ?? false)
            {
                context.runs[i].visibility = .invisible
            }
        }

        // Set what is left of the word's reading over what is left of the word
        if let ruby = markRuby {
            for i in ruby.rbcRunIdRange where i > markRunId {
                context.runs[i].visibility = .invisible
            }
            shiftEllipsisRuby(ruby, markRunId: markRunId)
        }

        // Set the mark
        context.runs[markRunId].visibility = .ellipsis
    }

    /// Sets a reading over what is left of the word it belongs to.
    ///
    /// A reading is set over the whole of a word, and a word the mark has cut
    /// into is no longer the word it was set over: left where it was, the
    /// reading stands over the glyphs that went — past the mark, and as often
    /// as not outside the room altogether, where none of it is read at all.
    /// Moved over the text still shown, it goes on reading for it, as far as
    /// the room takes it
    private func shiftEllipsisRuby(_ ruby: STRuby, markRunId: Int) {
        // Get what is left of the word. The mark is not part of it: it stands
        // for what went, and a reading set over it would read for nothing
        let shownRbcIds = ruby.rbcRunIdRange.filter { $0 < markRunId }
        guard let firstRbcId = shownRbcIds.first, let lastRbcId = shownRbcIds.last else {
            // Nothing of the word is left, so neither is its reading
            for i in ruby.rtcRunIdRange { context.runs[i].visibility = .invisible }
            return
        }

        // Measure the word and its reading along the way the line runs
        let wordStart = runStart(context.runs[firstRbcId])
        let wordEnd = runEnd(context.runs[lastRbcId])
        var rtcStart: CGFloat = .greatestFiniteMagnitude
        var rtcEnd: CGFloat = -.greatestFiniteMagnitude
        for i in ruby.rtcRunIdRange {
            rtcStart = min(rtcStart, runStart(context.runs[i]))
            rtcEnd = max(rtcEnd, runEnd(context.runs[i]))
        }
        guard rtcStart < .greatestFiniteMagnitude else { return }

        // Set it over the middle of what is left where it fits, and from the
        // beginning of it where it does not: a reading with less room than it
        // needs is read from its start, as the text is
        let word = wordEnd - wordStart
        let reading = rtcEnd - rtcStart
        let shift = (reading <= word ? wordStart + (word - reading) * 0.5 : wordStart) - rtcStart

        // Move the reading, and give up what the room does not take
        for i in ruby.rtcRunIdRange {
            switch context.direction {
            case .lrTb:
                context.runs[i].position.x += shift
                context.runs[i].frame = context.runs[i].frame.shift(dx: shift, dy: 0)
            case .tbRl:
                context.runs[i].position.y += shift
                context.runs[i].frame = context.runs[i].frame.shift(dx: 0, dy: shift)
            }
            context.runs[i].visibility = isInsideRoom(context.runs[i]) ? .visible : .invisible
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Layout
    //--------------------------------------------------------------//

    public func layout() {
        // Notify it
        #if canImport(Darwin)
        NotificationCenter.default.post(name: Self.willLayout, object: self)
        #endif

        // Update layout version
        context.layoutVersion += 1

        // Initialize
        emAscent = context.fontManager.primaryAscent(size: context.adjustFontSize)
        context.lineCount = 0
        hangingOverhang = 0
        rubyIndex = context.rubies.isEmpty
            ? .empty
            : STRunRangeIndex(rubies: context.rubies, runCount: context.runs.count)

        // Set the paragraphs into lines, one after another
        let room = lineRoom()
        let paragraphLayouter = STParagraphLayouter(
            context: context,
            rubyIndex: rubyIndex,
            emAscent: emAscent,
            lineRoom: { _, _, _ in room }
        )
        pendingBoxes = []
        pendingFloats = []
        pendingTables = []
        trailingSkip = 0
        if context.blocks.isEmpty {
            for runIdRange in paragraphRanges() {
                paragraphLayouter.layout(runIdRange: runIdRange)
            }
        }
        else {
            layoutBlocks(with: paragraphLayouter, room: room)
        }
        hangingOverhang = paragraphLayouter.hangingOverhang
        lineSkips = paragraphLayouter.lineSkips
        lineAligns = paragraphLayouter.lineAligns

        // Increment line count
        context.lineCount += 1

        // Gather the lines
        collectLineBoxes(rooms: paragraphLayouter.rooms)

        // Post layout
        postLayout()

        // Keep the lines
        context.lineBoxes = lineBoxes
        context.blockShift = blockShift
        context.emAscent = emAscent

        // Notify it
        #if canImport(Darwin)
        NotificationCenter.default.post(name: Self.didLayout, object: self)
        #endif
    }
}

extension CGRect {
    func shift(dx: CGFloat, dy: CGFloat) -> CGRect {
        // Shift itself
        return .init(x: minX + dx, y: minY + dy, width: width, height: height)
    }
}
