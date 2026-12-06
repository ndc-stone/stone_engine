/*
STDocumentFlattener.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A text as the parser takes it: the characters to be set, and tables beside
/// them saying what each character carries.
///
/// What a document and a string written in a ruby notation both come down to.
/// Every table is counted in the characters of the text, which is also how
/// the runs are counted — the parser makes one run of every character, in
/// order — so a range here is a range of runs as it stands.
///
/// A table that would say nothing is left empty, which is what a plain text
/// has for all of them
struct STFlatText {
    /// What is to be set
    var text: String

    /// How many characters the tables were counted against, where any of them
    /// says anything. The text is read again as characters, and two
    /// characters put side by side can read back as one — a letter and a mark
    /// that combines with it, a return and a newline. The tables are then out
    /// of step with the text, and are better not read at all
    var charCount: Int?

    /// How large each character is set, against the size the text as a whole
    /// is set at. Empty where nothing is scaled
    var fontScales: [CGFloat] = []

    /// The readings, in the order they were met
    var rubies: [STRubyCharRanges] = []

    /// The styles the characters are set in. The first is the plain style,
    /// and is all there is where nothing is styled
    var styles: [STStyle] = [.plain]

    /// Which of the styles each character is set in. Empty where every
    /// character is set in the plain style
    var styleIds: [Int] = []

    /// The links, each with the characters it covers. The ranges do not
    /// overlap
    var links: [(charRange: Range<Int>, link: STLink)] = []

    /// The attachments, each with the character it stands as
    var attachments: [(charIndex: Int, attachment: STAttachment)] = []

    /// The blocks, each by the character it begins at, where any of them is
    /// set otherwise than a plain paragraph is. Empty where none is
    var blocks: [STLayoutBlock] = []

    /// The boxes the blocks stand in, by `STLayoutBlock.containerIds`
    var containers: [STBoxStyle] = []

    /// The figures the text runs around, in order
    var floats: [STLayoutFloat] = []

    /// The tables, by `STLayoutBlock.tableId`
    var tables: [STLayoutTable] = []

    /// Whether anything is said beside the text
    var hasTables: Bool {
        !fontScales.isEmpty || !rubies.isEmpty || !styleIds.isEmpty || !links.isEmpty || !attachments.isEmpty
            || !blocks.isEmpty
    }
}

extension STFlatText {
    /// The text a ruby notation was read into
    init(scan: STRubyScan) {
        self.text = scan.text
        self.charCount = scan.fontScales.isEmpty ? nil : scan.fontScales.count
        self.fontScales = scan.fontScales
        self.rubies = scan.rubies
    }

    /// How many characters are read: the text, less the readings set over it
    var readCharacterCount: Int {
        let count = charCount ?? text.count
        return count - rubies.reduce(0) { $0 + $1.readingRange.count }
    }
}

/// Takes a document apart into a text and the tables beside it.
///
/// The paragraphs are joined with a newline, which is what ends a paragraph in
/// a plain text as well: a document of plain paragraphs comes out as the very
/// text it was made from.
///
/// A style is resolved here, once for each character, by laying each span
/// over the style of what it stands in, and the styles that come out are
/// numbered so that each is kept once. A link is resolved to the innermost
/// link around a character, so the links never overlap
enum STDocumentFlattener {
    static func flatten(_ document: STDocument, readingFontScale: CGFloat, linkStyle: STStyle = .plain) -> STFlatText {
        var flattener = Flattener(readingFontScale: readingFontScale, linkStyle: linkStyle)
        flattener.append(document.blocks, containerIds: [])
        return flattener.result()
    }

    private struct Flattener {
        let readingFontScale: CGFloat
        let linkStyle: STStyle

        private var chars = [Character]()
        private var fontScales = [CGFloat]()
        private var styleIds = [Int]()
        private var linkIds = [Int]()
        private var rubies = [STRubyCharRanges]()
        private var styles: [STStyle] = [.plain]
        private var styleIdsByStyle: [STStyle: Int] = [.plain: 0]
        private var links = [STLink]()
        private var attachments = [(charIndex: Int, attachment: STAttachment)]()
        private var blocks = [STLayoutBlock]()
        private var containers = [STBoxStyle]()
        private var floats = [STLayoutFloat]()
        private var tables = [STLayoutTable]()
        private var isStructured = false

        /// The cell of a table blocks are put down in
        struct CellRef {
            var tableId: Int
            var cellIndex: Int
            var textAlign: STTextAlign?
        }

        /// The block begun for the figures put down since the last block,
        /// which the next block takes over
        private var floatBlockIndex: Int?

        init(readingFontScale: CGFloat, linkStyle: STStyle) {
            self.readingFontScale = readingFontScale
            self.linkStyle = linkStyle
        }

        /// The number of a style, numbering it where it is new
        private mutating func styleId(of style: STStyle) -> Int {
            if let id = styleIdsByStyle[style] { return id }
            let id = styles.count
            styles.append(style)
            styleIdsByStyle[style] = id
            return id
        }

        mutating func append(_ newChars: [Character], fontScale: CGFloat, styleId: Int, linkId: Int) {
            chars.append(contentsOf: newChars)
            fontScales.append(contentsOf: repeatElement(fontScale, count: newChars.count))
            styleIds.append(contentsOf: repeatElement(styleId, count: newChars.count))
            linkIds.append(contentsOf: repeatElement(linkId, count: newChars.count))
        }

        /// Puts the blocks down one after another, each begun on a line of
        /// its own, and says where each begins and what it stands in.
        ///
        /// In a cell of a table, every block is set as paragraphs: a box as
        /// the blocks it holds, a table as the blocks of its cells, a figure
        /// as a block of its own
        mutating func append(_ blocks: [STBlock], containerIds: [Int], cell: CellRef? = nil) {
            for block in blocks {
                switch block {
                case .paragraph(let paragraph):
                    var style = paragraph.style
                    if let cell = cell, style.textAlign == nil {
                        style.textAlign = cell.textAlign
                    }
                    beginBlock(style: style, containerIds: containerIds, isAttachment: false, cell: cell)
                    append(paragraph.inlines, style: .plain, linkId: -1)

                case .container(let container):
                    if cell != nil {
                        append(container.blocks, containerIds: containerIds, cell: cell)
                        continue
                    }
                    let id = containers.count
                    containers.append(container.style)
                    isStructured = true
                    append(container.blocks, containerIds: containerIds + [id])

                case .attachment(let attachment):
                    appendBlockAttachment(attachment, containerIds: containerIds, cell: cell)

                case .float(let float):
                    if cell != nil {
                        appendBlockAttachment(float.attachment, containerIds: containerIds, cell: cell)
                        continue
                    }

                    // Put down at the head of the block after it, which it is
                    // set beside: on no line of its own
                    if floatBlockIndex == nil {
                        beginBlock(style: .plain, containerIds: containerIds, isAttachment: false)
                        floatBlockIndex = self.blocks.count - 1
                    }
                    isStructured = true
                    floats.append(STLayoutFloat(
                        charIndex: chars.count, side: float.side, margin: float.margin, containerIds: containerIds
                    ))
                    attachments.append((chars.count, float.attachment))
                    append([STAttachment.character], fontScale: 1, styleId: 0, linkId: -1)
                    self.blocks[self.blocks.count - 1].contentStart = chars.count

                case .table(let table):
                    if cell != nil {
                        for row in table.rows {
                            for tableCell in row.cells {
                                append(tableCell.blocks, containerIds: containerIds, cell: cell)
                            }
                        }
                        continue
                    }
                    appendTable(table, containerIds: containerIds)
                }
            }
        }

        private mutating func appendBlockAttachment(_ attachment: STAttachment, containerIds: [Int], cell: CellRef?) {
            beginBlock(style: .plain, containerIds: containerIds, isAttachment: true, cell: cell)
            isStructured = true
            attachments.append((chars.count, attachment))
            append([STAttachment.character], fontScale: 1, styleId: 0, linkId: -1)
        }

        /// Puts the cells of a table down one after another, each saying
        /// where in the table it stands: in the first place of its row the
        /// cells above have left free
        private mutating func appendTable(_ table: STTable, containerIds: [Int]) {
            guard !table.rows.isEmpty else { return }
            isStructured = true

            // A table begins on a line of its own, never beside a figure
            floatBlockIndex = nil

            let tableId = tables.count
            tables.append(STLayoutTable(
                style: table.style, headerRowCount: table.headerRowCount,
                rowCount: table.rows.count, columnCount: 0, cells: [], containerIds: containerIds
            ))

            var occupied = [[Bool]](repeating: [], count: table.rows.count)
            func isOccupied(_ row: Int, _ column: Int) -> Bool {
                column < occupied[row].count && occupied[row][column]
            }
            var cells = [STLayoutCell]()
            var columnCount = 0
            for (rowIndex, row) in table.rows.enumerated() {
                var column = 0
                for tableCell in row.cells {
                    while isOccupied(rowIndex, column) { column += 1 }
                    let rowSpan = max(1, min(tableCell.rowSpan, table.rows.count - rowIndex))
                    let columnSpan = max(1, tableCell.columnSpan)
                    for r in rowIndex ..< rowIndex + rowSpan {
                        if occupied[r].count < column + columnSpan {
                            occupied[r] += [Bool](repeating: false, count: column + columnSpan - occupied[r].count)
                        }
                        for c in column ..< column + columnSpan { occupied[r][c] = true }
                    }
                    columnCount = max(columnCount, column + columnSpan)

                    // Its blocks, an empty paragraph where it has none
                    let ref = CellRef(
                        tableId: tableId, cellIndex: cells.count,
                        textAlign: table.style.column(column).textAlign
                    )
                    let blockCount = self.blocks.count
                    if tableCell.blocks.isEmpty {
                        beginBlock(style: .plain, containerIds: containerIds, isAttachment: false, cell: ref)
                    }
                    else {
                        append(tableCell.blocks, containerIds: containerIds, cell: ref)
                    }
                    let start = blockCount < self.blocks.count ? self.blocks[blockCount].charStart : chars.count
                    cells.append(STLayoutCell(
                        row: rowIndex, column: column, rowSpan: rowSpan, columnSpan: columnSpan,
                        charRange: start ..< chars.count, backgroundColor: tableCell.backgroundColor
                    ))
                    column += columnSpan
                }
            }
            tables[tableId].cells = cells
            tables[tableId].columnCount = max(columnCount, 1)
        }

        /// Ends the block before, where there is one, and begins another —
        /// or takes over the one begun for the figures put down before it
        private mutating func beginBlock(
            style: STParagraphStyle, containerIds: [Int], isAttachment: Bool, cell: CellRef? = nil
        ) {
            if style != .plain { isStructured = true }
            if let index = floatBlockIndex {
                floatBlockIndex = nil
                blocks[index].style = style
                blocks[index].containerIds = containerIds
                blocks[index].isAttachment = isAttachment
                blocks[index].contentStart = chars.count
                return
            }
            if !blocks.isEmpty {
                append(["\n"], fontScale: 1, styleId: 0, linkId: -1)
            }
            blocks.append(STLayoutBlock(
                charStart: chars.count, contentStart: chars.count, style: style,
                containerIds: containerIds, isAttachment: isAttachment,
                tableId: cell?.tableId ?? -1, cellIndex: cell?.cellIndex ?? -1
            ))
        }

        mutating func append(_ inlines: [STInline], style: STStyle, linkId: Int) {
            for inline in inlines {
                switch inline {
                case .text(let text):
                    append(Array(text), fontScale: style.effectiveFontScale, styleId: styleId(of: style), linkId: linkId)

                case .span(let spanStyle, let children):
                    append(children, style: style.applying(spanStyle), linkId: linkId)

                case .link(let link, let children):
                    let id = links.count
                    links.append(link)
                    append(children, style: style.applying(linkStyle), linkId: id)

                case .ruby(let base, let reading):
                    appendRuby(
                        base: Array(base), reading: Array(reading),
                        fontScale: style.effectiveFontScale, styleId: styleId(of: style), linkId: linkId
                    )

                case .lineBreak:
                    append(["\n"], fontScale: 1, styleId: styleId(of: style), linkId: linkId)

                case .attachment(let attachment):
                    attachments.append((chars.count, attachment))
                    append([STAttachment.character], fontScale: 1, styleId: styleId(of: style), linkId: linkId)
                }
            }
        }

        /// Puts the word down, then the reading, and says that the two belong
        /// together — as a ruby notation does, and with the same exceptions.
        /// A reading left empty is a word with nothing set over it, and a
        /// word or a reading that runs over a line break is no pair: a
        /// reading sits on one line with its word
        private mutating func appendRuby(base: [Character], reading: [Character], fontScale: CGFloat, styleId: Int, linkId: Int) {
            // The word
            let baseStart = chars.count
            append(base, fontScale: fontScale, styleId: styleId, linkId: linkId)

            // A word with nothing set over it
            guard !base.isEmpty, !reading.isEmpty,
                  !base.contains(where: \.isNewline), !reading.contains(where: \.isNewline)
            else { return }

            // The reading
            let readingStart = chars.count
            append(reading, fontScale: readingFontScale * fontScale, styleId: styleId, linkId: linkId)

            // And that the two belong together
            rubies.append(.init(baseRange: baseStart ..< readingStart, readingRange: readingStart ..< chars.count))
        }

        func result() -> STFlatText {
            // Gather the links into the runs of characters each covers
            var linkRanges = [(charRange: Range<Int>, link: STLink)]()
            var start = 0
            while start < linkIds.count {
                let id = linkIds[start]
                var end = start + 1
                while end < linkIds.count, linkIds[end] == id { end += 1 }
                if id >= 0 { linkRanges.append((start ..< end, links[id])) }
                start = end
            }

            // Leave out what says nothing
            let isStyled = styles.count > 1
            return STFlatText(
                text: String(chars),
                charCount: chars.count,
                fontScales: fontScales.contains { $0 != 1 } ? fontScales : [],
                rubies: rubies,
                styles: styles,
                styleIds: isStyled ? styleIds : [],
                links: linkRanges,
                attachments: attachments,
                blocks: isStructured ? blocks : [],
                containers: isStructured ? containers : [],
                floats: floats,
                tables: tables
            )
        }
    }
}
