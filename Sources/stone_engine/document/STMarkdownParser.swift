/*
STMarkdownParser.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// Read by Foundation's Markdown reader, which only Apple's Foundation has
#if STONE_APPLE
import Foundation

/// Reads Markdown into a document.
///
/// Read by Foundation's own reader, and what it finds is put into the terms a
/// Japanese text is set in. Emphasis, which is italic in Latin text, has no
/// italic to go to here: it is marked with sesame dots beside the characters,
/// which is how Japanese marks it. Strong emphasis is bold.
///
/// A heading is a paragraph in bold. An item of a list is a paragraph begun
/// with its bullet or its number, set in by an em for each list it stands in,
/// and an item with a bullet hangs it out in front of its lines. A quotation
/// and a block of code are set in boxes of their own. A table is a table, its
/// head in bold and its columns aligned as the Markdown asks.
///
/// A line break that Markdown reads as a space — a line of the source that
/// simply goes on — is left out where it falls between Japanese characters,
/// which are not set apart by spaces
public struct STMarkdownParser: STTextParser, Equatable {
    /// How a reading is written into the text, where one is written at all
    public var rubyNotation: STRubyNotation

    /// What `*emphasis*` is set in
    public var emphasisStyle: STStyle

    /// What `**strong emphasis**` is set in, and a heading
    public var strongStyle: STStyle

    public init(
        rubyNotation: STRubyNotation = .none,
        emphasisStyle: STStyle = .emphasis(.sesame),
        strongStyle: STStyle = .bold
    ) {
        self.rubyNotation = rubyNotation
        self.emphasisStyle = emphasisStyle
        self.strongStyle = strongStyle
    }

    public func document(from text: String) -> STDocument {
        // Read the Markdown
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let attributed = try? AttributedString(markdown: text, options: options) else {
            return STDocument(text: text)
        }

        var builder = Builder(parser: self)
        let characters = attributed.characters
        for run in attributed.runs {
            // Begin a new paragraph where the block changes
            builder.enter(block: run.presentationIntent)

            // A line break
            let inlineIntent = run.inlinePresentationIntent ?? []
            if inlineIntent.contains(.lineBreak) {
                builder.append([.lineBreak], link: run.link)
                continue
            }

            // A line break read as a space, which goes between words of a
            // Latin text and not between the characters of a Japanese one
            var string = String(characters[run.range])
            if inlineIntent.contains(.softBreak) {
                let before = run.range.lowerBound > characters.startIndex
                    ? characters[characters.index(before: run.range.lowerBound)] : nil
                let after = run.range.upperBound < characters.endIndex
                    ? characters[run.range.upperBound] : nil
                let isLatin = (before?.isASCII ?? true) && (after?.isASCII ?? true)
                guard isLatin else { continue }
                string = " "
            }

            // The text, in its style
            builder.append(
                styled(inlines(fromText: string), intent: inlineIntent, isHeading: builder.isHeading),
                link: run.link
            )
        }

        return builder.finish()
    }

    /// The text as it is set, with the readings written in it taken out
    private func inlines(fromText text: String) -> [STInline] {
        // Nothing to look for
        guard rubyNotation != .none else { return [.text(text)] }

        // Take the readings out
        let scan = STRubyScanner.scan(text: text, notation: rubyNotation, readingFontScale: 1)
        guard !scan.rubies.isEmpty else { return [.text(scan.text)] }

        // And put the text back together around them
        let chars = Array(scan.text)
        var inlines = [STInline]()
        var index = 0
        for ruby in scan.rubies {
            if index < ruby.baseRange.lowerBound {
                inlines.append(.text(String(chars[index ..< ruby.baseRange.lowerBound])))
            }
            inlines.append(.ruby(
                base: String(chars[ruby.baseRange]),
                reading: String(chars[ruby.readingRange])
            ))
            index = ruby.readingRange.upperBound
        }
        if index < chars.count {
            inlines.append(.text(String(chars[index...])))
        }
        return inlines
    }

    /// The inlines in the style Markdown asked for
    private func styled(_ inlines: [STInline], intent: InlinePresentationIntent, isHeading: Bool) -> [STInline] {
        var style = STStyle.plain
        if intent.contains(.stronglyEmphasized) || isHeading { style = style.applying(strongStyle) }
        if intent.contains(.emphasized) { style = style.applying(emphasisStyle) }
        if intent.contains(.strikethrough) { style = style.applying(STStyle(lineDecoration: .strikethrough)) }
        return style.isPlain ? inlines : [.span(style, inlines)]
    }

    //--------------------------------------------------------------//
    // MARK: - Builder
    //--------------------------------------------------------------//

    /// Gathers the runs Foundation read into paragraphs
    private struct Builder {
        let parser: STMarkdownParser

        /// The cell of a table a paragraph is
        struct Cell {
            var table: Int
            var row: Int
            var column: Int
            var isHeader: Bool
            var alignments: [STTextAlign?]
        }

        /// The paragraphs, each with the boxes it stands in, outermost first,
        /// and the cell of a table it is
        private var paragraphs = [Item]()
        typealias Item = (paragraph: STParagraph, boxes: [(id: Int, style: STBoxStyle)], cell: Cell?)
        private var cell: Cell?
        private var paragraphStyle = STParagraphStyle.plain
        private var boxes = [(id: Int, style: STBoxStyle)]()
        private var isCode = false
        private var inlines = [STInline]()
        private var blockIdentity: Int?
        private var hasBlock = false
        private(set) var isHeading = false

        // The link being gathered: the runs of one link come one after
        // another, styled differently perhaps, and are one link
        private var link: URL?
        private var linkInlines = [STInline]()

        init(parser: STMarkdownParser) {
            self.parser = parser
        }

        /// Goes into the block a run stands in, beginning a paragraph where it
        /// is not the one the run before stood in
        mutating func enter(block intent: PresentationIntent?) {
            // The paragraph the run belongs to. A cell of a table is a
            // paragraph of its own
            let components = intent?.components ?? []
            let identity = components.first?.identity

            // For the same paragraph
            if hasBlock, identity == blockIdentity {
                return
            }

            // Begin a new one
            flushParagraph()
            hasBlock = true
            blockIdentity = identity
            cell = Self.cell(of: components)
            isHeading = components.contains { if case .header = $0.kind { return true }; return false }
                || cell?.isHeader == true
            paragraphStyle = style(of: components)
            boxes = components.reversed().compactMap { component in
                switch component.kind {
                case .blockQuote: return (component.identity, STBoxStyle.quotation)
                case .codeBlock: return (component.identity, Self.codeStyle)
                default: return nil
                }
            }
            isCode = components.contains { if case .codeBlock = $0.kind { return true }; return false }
            appendRaw(prefix(of: components))
        }

        /// What a block of code is set in
        static let codeStyle = STBoxStyle(
            startPadding: 0.5, endPadding: 0.5,
            backgroundColor: STColor.gray(white: 0.5, alpha: 0.12)
        )

        /// How deep in lists a block stands
        private func listDepth(of components: [PresentationIntent.IntentType]) -> Int {
            components.filter { if case .listItem = $0.kind { return true }; return false }.count
        }

        /// How an item of a list is set: in by an em for each list it stands
        /// in, and with its bullet hung out in front of its lines
        private func style(of components: [PresentationIntent.IntentType]) -> STParagraphStyle {
            let depth = listDepth(of: components)
            guard depth > 0 else { return .plain }
            let isOrdered = components.contains { if case .orderedList = $0.kind { return true }; return false }
            return isOrdered
                ? STParagraphStyle(startIndent: CGFloat(depth - 1))
                : STParagraphStyle(firstLineIndent: -1, startIndent: CGFloat(depth))
        }

        /// The cell of a table a block is, where it is one
        private static func cell(of components: [PresentationIntent.IntentType]) -> Cell? {
            guard components.count > 2, case .tableCell(let column) = components[0].kind else { return nil }
            var isHeader = false
            switch components[1].kind {
            case .tableHeaderRow: isHeader = true
            case .tableRow: break
            default: return nil
            }
            guard case .table(let columns) = components[2].kind else { return nil }
            let alignments: [STTextAlign?] = columns.map {
                switch $0.alignment {
                case .center: return .center
                case .right: return .trailng
                default: return nil
                }
            }
            return Cell(
                table: components[2].identity, row: components[1].identity, column: column,
                isHeader: isHeader, alignments: alignments
            )
        }

        /// What a table is set in
        static let tableStyle = STTableStyle(headerBackgroundColor: STColor.gray(white: 0.5, alpha: 0.12))

        /// What an item of a list begins with: its bullet or its number
        private func prefix(of components: [PresentationIntent.IntentType]) -> [STInline] {
            guard let itemIndex = components.firstIndex(where: { if case .listItem = $0.kind { return true }; return false }),
                  case .listItem(let ordinal) = components[itemIndex].kind,
                  itemIndex + 1 < components.count
            else { return [] }

            // Its bullet or its number
            switch components[itemIndex + 1].kind {
            case .orderedList: return [.text("\(ordinal). ")]
            default: return [.text("・")]
            }
        }

        /// Adds text to the paragraph, outside any link
        private mutating func appendRaw(_ newInlines: [STInline]) {
            guard !newInlines.isEmpty else { return }
            flushLink()
            inlines.append(contentsOf: newInlines)
        }

        /// Adds text to the paragraph, in the link it leads to where it leads
        /// anywhere
        mutating func append(_ newInlines: [STInline], link: URL?) {
            // Go on with the link being gathered
            if let link = link, link == self.link {
                linkInlines.append(contentsOf: newInlines)
                return
            }

            // Or begin another
            flushLink()
            if let link = link {
                self.link = link
                linkInlines = newInlines
            }
            else {
                inlines.append(contentsOf: newInlines)
            }
        }

        private mutating func flushLink() {
            guard let link = link else { return }
            inlines.append(.link(STLink(url: link), linkInlines))
            self.link = nil
            linkInlines = []
        }

        private mutating func flushParagraph() {
            flushLink()
            guard hasBlock else { return }

            // A block of code ends with the end of its last line, which is no
            // line of its own
            if isCode, case .text(let text)? = inlines.last, text.hasSuffix("\n") {
                inlines[inlines.count - 1] = .text(String(text.dropLast()))
            }

            paragraphs.append((STParagraph(inlines, style: paragraphStyle), boxes, cell))
            inlines = []
        }

        mutating func finish() -> STDocument {
            flushParagraph()
            return STDocument(blocks: Self.nest(paragraphs[...], depth: 0))
        }

        /// A table of the cells given: a row of each row they stand in, each
        /// cell in its column, and a column left out an empty cell
        private static func table(of items: ArraySlice<Item>) -> STTable {
            var rows = [(id: Int, isHeader: Bool, cells: [Int: STParagraph])]()
            var alignments = [STTextAlign?]()
            for item in items {
                guard let cell = item.cell else { continue }
                alignments = cell.alignments
                if rows.last?.id != cell.row {
                    rows.append((cell.row, cell.isHeader, [:]))
                }
                rows[rows.count - 1].cells[cell.column] = item.paragraph
            }
            let columnCount = max(alignments.count, rows.map { ($0.cells.keys.max() ?? -1) + 1 }.max() ?? 0)
            var style = tableStyle
            style.columns = (0 ..< columnCount).map {
                STTableColumn(textAlign: $0 < alignments.count ? alignments[$0] : nil)
            }
            return STTable(
                rows: rows.map { row in
                    STTableRow(cells: (0 ..< columnCount).map { column in
                        STTableCell(blocks: row.cells[column].map { [.paragraph($0)] } ?? [])
                    })
                },
                style: style,
                headerRowCount: rows.prefix { $0.isHeader }.count
            )
        }

        /// Puts the paragraphs that stand in the same box into it, and those
        /// in boxes inside it into those
        private static func nest(_ paragraphs: ArraySlice<Item>, depth: Int) -> [STBlock] {
            var blocks = [STBlock]()
            var index = paragraphs.startIndex
            while index < paragraphs.endIndex {
                let item = paragraphs[index]

                // Standing in no box deeper than this
                guard item.boxes.count > depth else {
                    // The cells of a table, together
                    if let cell = item.cell {
                        var end = index + 1
                        while end < paragraphs.endIndex, paragraphs[end].cell?.table == cell.table {
                            end += 1
                        }
                        blocks.append(.table(table(of: paragraphs[index ..< end])))
                        index = end
                        continue
                    }
                    blocks.append(.paragraph(item.paragraph))
                    index += 1
                    continue
                }

                // Gather those in the same box
                let box = item.boxes[depth]
                var end = index + 1
                while end < paragraphs.endIndex,
                      paragraphs[end].boxes.count > depth,
                      paragraphs[end].boxes[depth].id == box.id {
                    end += 1
                }
                blocks.append(.container(STContainer(style: box.style, blocks: nest(paragraphs[index ..< end], depth: depth + 1))))
                index = end
            }
            return blocks
        }
    }
}
#endif
