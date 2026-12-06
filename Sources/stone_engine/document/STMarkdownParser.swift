/*
STMarkdownParser.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Reads Markdown into a document.
///
/// Read by the engine's own reader (`STMarkdownReader`), alike wherever the
/// engine runs, and what it finds is put into the terms a Japanese text is
/// set in. Emphasis, which is italic in Latin text, has no
/// italic to go to here: it is marked with sesame dots beside the characters,
/// which is how Japanese marks it. Strong emphasis is bold.
///
/// A heading is a paragraph in bold. An item of a list is a paragraph begun
/// with its bullet or its number, set in by an em for each list it stands in,
/// and an item with a bullet hangs it out in front of its lines. A quotation
/// and a block of code are set in boxes of their own. An image is set as the
/// text written for it, and a thematic break is left out. A table is a table, its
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
        let reader = STMarkdownReader(text: text)
        var blocks = [STBlock]()
        for block in reader.blocks {
            append(block, list: nil, reader: reader, into: &blocks)
        }
        return STDocument(blocks: blocks)
    }

    //--------------------------------------------------------------//
    // MARK: - Blocks
    //--------------------------------------------------------------//

    /// The list a block stands in: how deep in lists, and whether the
    /// innermost of them is numbered
    private struct ListPlace {
        var depth: Int
        var isOrdered: Bool
    }

    /// What a block of code is set in
    static let codeStyle = STBoxStyle(
        startPadding: 0.5, endPadding: 0.5,
        backgroundColor: STColor.gray(white: 0.5, alpha: 0.12)
    )

    /// What a table is set in
    static let tableStyle = STTableStyle(headerBackgroundColor: STColor.gray(white: 0.5, alpha: 0.12))

    /// Adds the blocks a block of Markdown is set as. An item of a list begins
    /// with `prefix`, its bullet or its number
    private func append(
        _ block: STMarkdownReader.Block, list: ListPlace?, prefix: [STInline] = [],
        reader: STMarkdownReader, into blocks: inout [STBlock]
    ) {
        let style = paragraphStyle(in: list, isFirstInItem: !prefix.isEmpty)
        switch block {
        case .paragraph(let source):
            blocks.append(.paragraph(STParagraph(prefix + inlines(reader.inlines(source), base: .plain), style: style)))

        case .heading(let source):
            blocks.append(.paragraph(STParagraph(prefix + inlines(reader.inlines(source), base: strongStyle), style: style)))

        case .code(let code):
            appendPrefix(prefix, style: style, into: &blocks)
            let paragraph = STParagraph(code.isEmpty ? [] : [.text(code)], style: paragraphStyle(in: list, isFirstInItem: false))
            blocks.append(.container(STContainer(style: Self.codeStyle, blocks: [.paragraph(paragraph)])))

        case .quote(let children):
            appendPrefix(prefix, style: style, into: &blocks)
            var inner = [STBlock]()
            for child in children {
                append(child, list: list, reader: reader, into: &inner)
            }
            blocks.append(.container(STContainer(style: .quotation, blocks: inner)))

        case .list(let isOrdered, let start, let items):
            appendPrefix(prefix, style: style, into: &blocks)
            let place = ListPlace(depth: (list?.depth ?? 0) + 1, isOrdered: isOrdered)
            for (index, item) in items.enumerated() {
                // Its bullet or its number, before the first of its blocks
                let marker: [STInline] = [.text(isOrdered ? "\(start + index). " : "・")]
                guard let first = item.first else {
                    blocks.append(.paragraph(STParagraph(marker, style: paragraphStyle(in: place, isFirstInItem: true))))
                    continue
                }
                append(first, list: place, prefix: marker, reader: reader, into: &blocks)
                for child in item.dropFirst() {
                    append(child, list: place, reader: reader, into: &blocks)
                }
            }

        case .table(let alignments, let rows):
            appendPrefix(prefix, style: style, into: &blocks)
            blocks.append(.table(table(alignments: alignments, rows: rows, reader: reader)))

        case .thematicBreak:
            appendPrefix(prefix, style: style, into: &blocks)
        }
    }

    /// The bullet of an item that begins with no paragraph, on a line of its own
    private func appendPrefix(_ prefix: [STInline], style: STParagraphStyle, into blocks: inout [STBlock]) {
        guard !prefix.isEmpty else { return }
        blocks.append(.paragraph(STParagraph(prefix, style: style)))
    }

    /// How a paragraph in a list is set: in by an em for each list it stands
    /// in, and the first of an item with a bullet hung out in front of its lines
    private func paragraphStyle(in list: ListPlace?, isFirstInItem: Bool) -> STParagraphStyle {
        guard let list = list else { return .plain }
        if list.isOrdered {
            return STParagraphStyle(startIndent: CGFloat(list.depth - 1))
        }
        return isFirstInItem
            ? STParagraphStyle(firstLineIndent: -1, startIndent: CGFloat(list.depth))
            : STParagraphStyle(startIndent: CGFloat(list.depth))
    }

    /// A table of the rows read: the first its head, in bold, each cell in its
    /// column, and a cell left out or left empty an empty cell
    private func table(alignments: [STTextAlign?], rows: [[String]], reader: STMarkdownReader) -> STTable {
        let columnCount = alignments.count
        var style = Self.tableStyle
        style.columns = alignments.map { STTableColumn(textAlign: $0) }
        return STTable(
            rows: rows.enumerated().map { rowIndex, cells in
                STTableRow(cells: (0 ..< columnCount).map { column in
                    guard column < cells.count, !cells[column].isEmpty else { return STTableCell(blocks: []) }
                    let content = inlines(reader.inlines(cells[column]), base: rowIndex == 0 ? strongStyle : .plain)
                    return STTableCell(blocks: [.paragraph(STParagraph(content))])
                })
            },
            style: style,
            headerRowCount: rows.isEmpty ? 0 : 1
        )
    }

    //--------------------------------------------------------------//
    // MARK: - Inlines
    //--------------------------------------------------------------//

    /// A piece of a paragraph, in the style and the link it is in
    private enum Piece {
        case text(String, STStyle, URL?)
        case softBreak(URL?)
        case lineBreak(URL?)
    }

    /// The inlines of a paragraph read, in its style
    private func inlines(_ read: [STMarkdownReader.Inline], base: STStyle) -> [STInline] {
        var pieces = [Piece]()
        gather(read, style: base, link: nil, into: &pieces)

        // A line break read as a space goes between words of a Latin text,
        // and not between the characters of a Japanese one
        var resolved = [Piece]()
        for (index, piece) in pieces.enumerated() {
            guard case .softBreak(let link) = piece else {
                resolved.append(piece)
                continue
            }
            let before = pieces[..<index].reversed().lazy.compactMap { piece -> Character? in
                if case .text(let text, _, _) = piece { return text.last }
                return nil
            }.first
            let after = pieces[(index + 1)...].lazy.compactMap { piece -> Character? in
                if case .text(let text, _, _) = piece { return text.first }
                return nil
            }.first
            guard (before?.isASCII ?? true) && (after?.isASCII ?? true) else { continue }
            var style = base
            if case .text(_, let previous, _)? = resolved.last { style = previous }
            resolved.append(.text(" ", style, link))
        }

        // Text in the same style and the same link together, the links
        // made of what is in them
        var result = [STInline]()
        var link: URL?
        var linkInlines = [STInline]()
        var text = ""
        var textStyle = STStyle.plain

        func flushText() {
            guard !text.isEmpty else { return }
            let styled = self.styled(inlines(fromText: text), style: textStyle)
            if link != nil { linkInlines += styled } else { result += styled }
            text = ""
        }
        func flushLink() {
            flushText()
            guard let url = link else { return }
            result.append(.link(STLink(url: url), linkInlines))
            link = nil
            linkInlines = []
        }

        for piece in resolved {
            let pieceLink: URL?
            switch piece {
            case .text(_, _, let url), .softBreak(let url), .lineBreak(let url): pieceLink = url
            }
            if pieceLink != link {
                flushLink()
                link = pieceLink
            }
            switch piece {
            case .text(let string, let style, _):
                if style != textStyle {
                    flushText()
                    textStyle = style
                }
                text += string
            case .lineBreak:
                flushText()
                if link != nil { linkInlines.append(.lineBreak) } else { result.append(.lineBreak) }
            case .softBreak:
                break
            }
        }
        flushLink()
        return result
    }

    /// The pieces of inlines read, each in the style of the emphasis it
    /// stands in and the link it is in
    private func gather(_ read: [STMarkdownReader.Inline], style: STStyle, link: URL?, into pieces: inout [Piece]) {
        for inline in read {
            switch inline {
            case .text(let text), .code(let text):
                pieces.append(.text(text, style, link))
            case .softBreak:
                pieces.append(.softBreak(link))
            case .lineBreak:
                pieces.append(.lineBreak(link))
            case .emphasis(let children):
                gather(children, style: style.applying(emphasisStyle), link: link, into: &pieces)
            case .strong(let children):
                gather(children, style: style.applying(strongStyle), link: link, into: &pieces)
            case .strikethrough(let children):
                gather(children, style: style.applying(STStyle(lineDecoration: .strikethrough)), link: link, into: &pieces)
            case .link(let destination, let children):
                gather(children, style: style, link: URL(string: destination) ?? link, into: &pieces)
            case .image(let children):
                gather(children, style: style, link: link, into: &pieces)
            }
        }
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

    /// The inlines in a style
    private func styled(_ inlines: [STInline], style: STStyle) -> [STInline] {
        style.isPlain ? inlines : [.span(style, inlines)]
    }
}
