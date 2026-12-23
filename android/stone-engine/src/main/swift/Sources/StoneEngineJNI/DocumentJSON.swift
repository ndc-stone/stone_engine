/*
DocumentJSON.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
import stone_engine

/// A document as Kotlin writes it (see StoneDocument.kt), read into the
/// engine's own.
///
/// Every key is optional where the engine has a default for it, and short:
/// a document is written out each time it is set
///
///     document   {"blocks": [block]}
///     block      {"p": paragraph} | {"box": container} | {"att": attachment}
///                | {"float": float} | {"table": table}
///     paragraph  {"in": [inline], "style": paragraphStyle}
///     inline     {"t": "text"} | {"span": {"style": style, "in": [inline]}}
///                | {"link": {"value": "…", "in": [inline]}}
///                | {"ruby": {"base": "…", "reading": "…"}} | {"br": true}
///                | {"att": attachment}
///     attachment {"kind": "image"|"view", "id": "…", "w": n, "h": n,
///                 "align": "center"|"baseline"}
///
/// Colours are ARGB, as Android writes them
enum DocumentJSON {
    static func document(from json: String) throws -> STDocument {
        let decoded = try JSONDecoder().decode(DocumentDTO.self, from: Data(json.utf8))
        return STDocument(blocks: decoded.blocks.map(\.block))
    }

    static func color(_ argb: Int?) -> STColor? {
        guard let argb = argb else { return nil }
        let value = UInt32(truncatingIfNeeded: argb)
        return STColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: CGFloat((value >> 24) & 0xFF) / 255
        )
    }
}

private struct DocumentDTO: Decodable {
    var blocks: [BlockDTO]
}

private indirect enum BlockDTO: Decodable {
    case paragraph(ParagraphDTO)
    case container(ContainerDTO)
    case attachment(AttachmentDTO)
    case float(FloatDTO)
    case table(TableDTO)

    private enum Key: String, CodingKey {
        case p, box, att, float, table
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        if let value = try container.decodeIfPresent(ParagraphDTO.self, forKey: .p) { self = .paragraph(value) }
        else if let value = try container.decodeIfPresent(ContainerDTO.self, forKey: .box) { self = .container(value) }
        else if let value = try container.decodeIfPresent(AttachmentDTO.self, forKey: .att) { self = .attachment(value) }
        else if let value = try container.decodeIfPresent(FloatDTO.self, forKey: .float) { self = .float(value) }
        else if let value = try container.decodeIfPresent(TableDTO.self, forKey: .table) { self = .table(value) }
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no block"))
        }
    }

    var block: STBlock {
        switch self {
        case .paragraph(let value): return .paragraph(value.paragraph)
        case .container(let value): return .container(STContainer(style: value.style?.boxStyle ?? STBoxStyle(), blocks: value.blocks.map(\.block)))
        case .attachment(let value): return .attachment(value.attachment)
        case .float(let value): return .float(value.float)
        case .table(let value): return .table(value.table)
        }
    }
}

private struct ParagraphDTO: Decodable {
    var `in`: [InlineDTO]?
    var style: ParagraphStyleDTO?

    var paragraph: STParagraph {
        STParagraph((self.in ?? []).map(\.inline), style: style?.paragraphStyle ?? .plain)
    }
}

private struct ParagraphStyleDTO: Decodable {
    var align: Int?
    var firstIndent: Double?
    var startIndent: Double?
    var endIndent: Double?
    var spaceBefore: Int?
    var spaceAfter: Int?
    var clear: Int?

    var paragraphStyle: STParagraphStyle {
        STParagraphStyle(
            textAlign: align.flatMap(STTextAlign.init(rawValue:)),
            firstLineIndent: CGFloat(firstIndent ?? 0),
            startIndent: CGFloat(startIndent ?? 0),
            endIndent: CGFloat(endIndent ?? 0),
            spaceBefore: spaceBefore ?? 0,
            spaceAfter: spaceAfter ?? 0,
            clear: clear.flatMap(STFloatClear.init(rawValue:)) ?? .none
        )
    }
}

private struct ContainerDTO: Decodable {
    var blocks: [BlockDTO]
    var style: BoxStyleDTO?
}

private struct BoxStyleDTO: Decodable {
    var startMargin: Double?
    var endMargin: Double?
    var startPadding: Double?
    var endPadding: Double?
    var spaceBefore: Int?
    var spaceAfter: Int?
    var paddingBefore: Int?
    var paddingAfter: Int?
    var background: Int?
    var border: Int?
    var borderWidth: Double?
    var borderEdges: Int?

    var boxStyle: STBoxStyle {
        STBoxStyle(
            startMargin: CGFloat(startMargin ?? 0),
            endMargin: CGFloat(endMargin ?? 0),
            startPadding: CGFloat(startPadding ?? 0),
            endPadding: CGFloat(endPadding ?? 0),
            spaceBefore: spaceBefore ?? 0,
            spaceAfter: spaceAfter ?? 0,
            paddingBefore: paddingBefore ?? 0,
            paddingAfter: paddingAfter ?? 0,
            backgroundColor: DocumentJSON.color(background),
            borderColor: DocumentJSON.color(border),
            borderWidth: CGFloat(borderWidth ?? 1),
            borderEdges: borderEdges.map(STBoxEdges.init(rawValue:)) ?? .all
        )
    }
}

private indirect enum InlineDTO: Decodable {
    case text(String)
    case span(StyleDTO, [InlineDTO])
    case link(String, [InlineDTO])
    case ruby(String, String)
    case lineBreak
    case attachment(AttachmentDTO)

    private enum Key: String, CodingKey {
        case t, span, link, ruby, br, att
    }
    private struct Span: Decodable {
        var style: StyleDTO?
        var `in`: [InlineDTO]?
    }
    private struct Link: Decodable {
        var value: String
        var `in`: [InlineDTO]?
    }
    private struct Ruby: Decodable {
        var base: String
        var reading: String
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        if let value = try container.decodeIfPresent(String.self, forKey: .t) { self = .text(value) }
        else if let value = try container.decodeIfPresent(Span.self, forKey: .span) { self = .span(value.style ?? StyleDTO(), value.in ?? []) }
        else if let value = try container.decodeIfPresent(Link.self, forKey: .link) { self = .link(value.value, value.in ?? []) }
        else if let value = try container.decodeIfPresent(Ruby.self, forKey: .ruby) { self = .ruby(value.base, value.reading) }
        else if try container.decodeIfPresent(Bool.self, forKey: .br) == true { self = .lineBreak }
        else if let value = try container.decodeIfPresent(AttachmentDTO.self, forKey: .att) { self = .attachment(value) }
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no inline"))
        }
    }

    var inline: STInline {
        switch self {
        case .text(let text): return .text(text)
        case .span(let style, let inlines): return .span(style.style, inlines.map(\.inline))
        case .link(let value, let inlines): return .link(STLink(AnyHashable(value)), inlines.map(\.inline))
        case .ruby(let base, let reading): return .ruby(base: base, reading: reading)
        case .lineBreak: return .lineBreak
        case .attachment(let value): return .attachment(value.attachment)
        }
    }
}

private struct StyleDTO: Decodable {
    var color: Int?
    var bold: Bool?
    var scale: Double?
    var position: Int?
    var background: Int?
    var line: Int?
    var mark: Int?
    var font: String?
    var fontLatin: String?
    var fontJapanese: String?

    var fontNames: [STScript: String]? {
        var fontNames = [STScript: String]()
        fontNames[.latin] = fontLatin
        fontNames[.japanese] = fontJapanese
        return fontNames.isEmpty ? nil : fontNames
    }

    var style: STStyle {
        STStyle(
            color: DocumentJSON.color(color),
            isBold: bold,
            fontScale: scale.map { CGFloat($0) },
            verticalPosition: position.flatMap(STVerticalPosition.init(rawValue:)),
            backgroundColor: DocumentJSON.color(background),
            lineDecoration: line.flatMap(STLineDecoration.init(rawValue:)),
            emphasisMark: mark.flatMap(STEmphasisMark.init(rawValue:)),
            fontName: font,
            fontNames: fontNames
        )
    }
}

private struct AttachmentDTO: Decodable {
    var kind: String
    var id: String
    var w: Double
    var h: Double
    var align: String?

    var attachment: STAttachment {
        let size = CGSize(width: w, height: h)
        let alignment: STAttachment.Alignment = align == "baseline" ? .baseline : .center
        // An image is known by the name Kotlin gives it, and drawn by Kotlin
        return kind == "view"
            ? .view(AnyHashable(id), size: size, alignment: alignment)
            : .image(AnyHashable(id), size: size, alignment: alignment)
    }
}

private struct FloatDTO: Decodable {
    var att: AttachmentDTO
    var side: Int?
    var margin: Double?

    var float: STFloat {
        STFloat(att.attachment, side: side.flatMap(STFloatSide.init(rawValue:)) ?? .start, margin: CGFloat(margin ?? 1))
    }
}

private struct TableDTO: Decodable {
    var rows: [[CellDTO]]
    var header: Int?
    var style: TableStyleDTO?

    var table: STTable {
        STTable(
            rows: rows.map { STTableRow(cells: $0.map(\.cell)) },
            style: style?.tableStyle ?? STTableStyle(),
            headerRowCount: header ?? 0
        )
    }
}

private struct CellDTO: Decodable {
    var blocks: [BlockDTO]
    var rowSpan: Int?
    var colSpan: Int?
    var background: Int?

    var cell: STTableCell {
        STTableCell(
            blocks: blocks.map(\.block),
            rowSpan: rowSpan ?? 1,
            columnSpan: colSpan ?? 1,
            backgroundColor: DocumentJSON.color(background)
        )
    }
}

private struct TableStyleDTO: Decodable {
    /// For each column: its width, a fixed length where positive, a fraction
    /// of what is left where negative, and worked out from its cells where 0
    var columns: [Double]?
    var columnAligns: [Int]?
    var fillsWidth: Bool?
    var minimumColumnLength: Double?
    var cellPadding: Double?
    var cellPaddingBefore: Int?
    var cellPaddingAfter: Int?
    var spaceBefore: Int?
    var spaceAfter: Int?
    var border: Int?
    var noBorder: Bool?
    var borderWidth: Double?
    var background: Int?
    var headerBackground: Int?

    var tableStyle: STTableStyle {
        let columns = (columns ?? []).enumerated().map { index, width -> STTableColumn in
            let align = columnAligns.flatMap { index < $0.count ? STTextAlign(rawValue: $0[index]) : nil }
            switch width {
            case 0: return STTableColumn(width: .auto, textAlign: align)
            case ..<0: return STTableColumn(width: .fraction(CGFloat(-width)), textAlign: align)
            default: return STTableColumn(width: .fixed(CGFloat(width)), textAlign: align)
            }
        }
        return STTableStyle(
            columns: columns,
            fillsWidth: fillsWidth ?? false,
            minimumColumnLength: minimumColumnLength.map { CGFloat($0) },
            cellPadding: CGFloat(cellPadding ?? 0.5),
            cellPaddingBefore: cellPaddingBefore ?? 0,
            cellPaddingAfter: cellPaddingAfter ?? 0,
            spaceBefore: spaceBefore ?? 0,
            spaceAfter: spaceAfter ?? 0,
            borderColor: noBorder == true ? nil : (DocumentJSON.color(border) ?? STTableStyle.defaultBorderColor),
            borderWidth: CGFloat(borderWidth ?? 1),
            backgroundColor: DocumentJSON.color(background),
            headerBackgroundColor: DocumentJSON.color(headerBackground)
        )
    }
}
