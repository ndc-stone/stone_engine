/*
STTable.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A table: rows of cells, each cell holding blocks of its own.
///
/// The rows follow one another across the lines and the cells of a row along
/// them: going across the page, the rows go down and the cells to the right;
/// going down the page, the rows go to the left and the cells down, as a
/// table in vertical Japanese text is set.
///
/// The lines of a cell are set as any other lines are, and on the same pitch:
/// a row takes as many whole lines as its tallest cell, so the lines of the
/// cells beside one another, and of the text after the table, stay on the
/// pitch — 行取り. The borders between the rows go in the space between two
/// lines.
///
/// A cell may reach over more than one row or column. It is put in the first
/// place of its row left free by the cells above that reach down into it, as
/// a table in HTML is.
///
/// What a cell holds is set as paragraphs: a box in it is set as the
/// paragraphs it holds, a table as the paragraphs of its cells, and a figure
/// the text would run around as a block of its own
public struct STTable: Hashable {
    public var rows: [STTableRow]
    public var style: STTableStyle

    /// How many of the first rows are the table's head
    public var headerRowCount: Int

    public init(rows: [STTableRow], style: STTableStyle = STTableStyle(), headerRowCount: Int = 0) {
        self.rows = rows
        self.style = style
        self.headerRowCount = headerRowCount
    }

    public init(style: STTableStyle = STTableStyle(), headerRowCount: Int = 0, @STTableBuilder _ content: () -> [STTableRow]) {
        self.rows = content()
        self.style = style
        self.headerRowCount = headerRowCount
    }

    /// The text of the table, as it is read: a row to a line, the cells set
    /// apart by tabs
    public var plainText: String {
        rows.map { $0.cells.map(\.plainText).joined(separator: "\t") }.joined(separator: "\n")
    }
}

/// A row of a table
public struct STTableRow: Hashable {
    public var cells: [STTableCell]

    public init(cells: [STTableCell]) {
        self.cells = cells
    }

    public init(@STTableRowBuilder _ content: () -> [STTableCell]) {
        self.cells = content()
    }
}

/// A cell of a table
public struct STTableCell: Hashable {
    public var blocks: [STBlock]

    /// How many rows and columns it reaches over
    public var rowSpan: Int
    public var columnSpan: Int

    /// The colour it is filled with, over the table's own
    public var backgroundColor: STColor?

    public init(blocks: [STBlock], rowSpan: Int = 1, columnSpan: Int = 1, backgroundColor: STColor? = nil) {
        self.blocks = blocks
        self.rowSpan = rowSpan
        self.columnSpan = columnSpan
        self.backgroundColor = backgroundColor
    }

    public init(
        rowSpan: Int = 1,
        columnSpan: Int = 1,
        backgroundColor: STColor? = nil,
        @STDocumentBuilder _ content: () -> [STBlock]
    ) {
        self.init(blocks: content(), rowSpan: rowSpan, columnSpan: columnSpan, backgroundColor: backgroundColor)
    }

    /// A cell of a single paragraph of text
    public init(_ text: String, rowSpan: Int = 1, columnSpan: Int = 1) {
        self.init(blocks: [.paragraph(STParagraph([.text(text)]))], rowSpan: rowSpan, columnSpan: columnSpan)
    }

    /// The text of the cell, as it is read
    public var plainText: String {
        blocks.map(\.plainText).joined(separator: "\n")
    }
}

/// How wide a column of a table is
public enum STTableColumnWidth: Hashable {
    /// As wide as what is in it asks, and as the room allows: each column is
    /// given what its widest line would take, and where the room is too
    /// short for all of them, what is short is taken from them in proportion
    case auto

    /// So many ems
    case fixed(CGFloat)

    /// So much of the room the table is set in, from nought to one
    case fraction(CGFloat)
}

/// A column of a table
public struct STTableColumn: Hashable {
    public var width: STTableColumnWidth

    /// How the lines of its cells are aligned, where a paragraph of a cell
    /// says nothing of its own
    public var textAlign: STTextAlign?

    public init(width: STTableColumnWidth = .auto, textAlign: STTextAlign? = nil) {
        self.width = width
        self.textAlign = textAlign
    }
}

/// How a table is set: its columns, the room round the text of its cells,
/// and what is drawn of it
public struct STTableStyle: Hashable {
    /// The columns, from the first. One left out is as wide as it asks
    public var columns: [STTableColumn]

    /// Whether the columns as wide as they ask are made wider to fill the
    /// room. Otherwise the table is no wider than they make it
    public var fillsWidth: Bool

    /// How long, in ems, a column as wide as it asks is at the least, where
    /// a line of its cells is as long. A column whose lines are all shorter
    /// is as long as the longest. The columns may then be wider than the
    /// room, and the table runs past it. Where none is given, a column may
    /// be as short as its longest word
    public var minimumColumnLength: CGFloat?

    /// How far the text of a cell is set in from either end of it, in ems
    public var cellPadding: CGFloat

    /// How many lines are left empty in a cell, before its first line and
    /// after its last
    public var cellPaddingBefore: Int
    public var cellPaddingAfter: Int

    /// How many lines are left empty before and after the table
    public var spaceBefore: Int
    public var spaceAfter: Int

    /// The colour and width of the lines between the cells and round them
    public var borderColor: STColor?
    public var borderWidth: CGFloat

    /// The colour the table is filled with, and its head
    public var backgroundColor: STColor?
    public var headerBackgroundColor: STColor?

    public init(
        columns: [STTableColumn] = [],
        fillsWidth: Bool = false,
        minimumColumnLength: CGFloat? = nil,
        cellPadding: CGFloat = 0.5,
        cellPaddingBefore: Int = 0,
        cellPaddingAfter: Int = 0,
        spaceBefore: Int = 0,
        spaceAfter: Int = 0,
        borderColor: STColor? = STTableStyle.defaultBorderColor,
        borderWidth: CGFloat = 1,
        backgroundColor: STColor? = nil,
        headerBackgroundColor: STColor? = nil
    ) {
        self.columns = columns
        self.fillsWidth = fillsWidth
        self.minimumColumnLength = minimumColumnLength
        self.cellPadding = cellPadding
        self.cellPaddingBefore = cellPaddingBefore
        self.cellPaddingAfter = cellPaddingAfter
        self.spaceBefore = spaceBefore
        self.spaceAfter = spaceAfter
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.backgroundColor = backgroundColor
        self.headerBackgroundColor = headerBackgroundColor
    }

    /// The colour the lines of a table are drawn in unless it is told
    /// otherwise
    public static var defaultBorderColor: STColor {
        .defaultSeparatorColor
    }

    /// The column at an index, which is as wide as it asks where none was
    /// given
    func column(_ index: Int) -> STTableColumn {
        index < columns.count ? columns[index] : STTableColumn()
    }
}

/// A table, where it was laid out
public struct STTableBox {
    /// Which table of the document it is, counting from 0 in the order they
    /// come, the tables in boxes and in the cells of other tables among them
    public var tableIndex: Int

    /// Where it is drawn
    public var rect: CGRect

    /// How it is drawn
    public var style: STTableStyle

    /// How many rows and columns it has
    public var rowCount: Int
    public var columnCount: Int

    /// Its cells
    public var cells: [STTableCellBox]
}

/// A cell of a table, where it was laid out
public struct STTableCellBox {
    /// Where it is drawn, its borders running along its edges
    public var rect: CGRect

    /// Where it stands, and how far it reaches
    public var row: Int
    public var column: Int
    public var rowSpan: Int
    public var columnSpan: Int

    /// Whether it is in the table's head
    public var isHeader: Bool

    /// The colour it is filled with, where it was given one of its own
    public var backgroundColor: STColor?
}

/// A tap on a table: which table it is, where it is drawn, and the cell
/// the tap fell in, where it fell in one rather than on a border
public struct STTableTap {
    /// Which table of the document it is (`STTableBox.tableIndex`)
    public var tableIndex: Int

    /// The table as it was laid out
    public var box: STTableBox

    /// The cell tapped
    public var cell: STTableCellBox?
}

//--------------------------------------------------------------//
// MARK: - Builder
//--------------------------------------------------------------//

/// Builds the rows of a table
@resultBuilder
public enum STTableBuilder {
    public static func buildExpression(_ row: STTableRow) -> [STTableRow] { [row] }
    public static func buildExpression(_ rows: [STTableRow]) -> [STTableRow] { rows }
    public static func buildBlock(_ components: [STTableRow]...) -> [STTableRow] { components.flatMap { $0 } }
    public static func buildOptional(_ component: [STTableRow]?) -> [STTableRow] { component ?? [] }
    public static func buildEither(first component: [STTableRow]) -> [STTableRow] { component }
    public static func buildEither(second component: [STTableRow]) -> [STTableRow] { component }
    public static func buildArray(_ components: [[STTableRow]]) -> [STTableRow] { components.flatMap { $0 } }
}

/// Builds the cells of a row. A string is a cell of a single paragraph
@resultBuilder
public enum STTableRowBuilder {
    public static func buildExpression(_ cell: STTableCell) -> [STTableCell] { [cell] }
    public static func buildExpression(_ text: String) -> [STTableCell] { [STTableCell(text)] }
    public static func buildExpression(_ cells: [STTableCell]) -> [STTableCell] { cells }
    public static func buildBlock(_ components: [STTableCell]...) -> [STTableCell] { components.flatMap { $0 } }
    public static func buildOptional(_ component: [STTableCell]?) -> [STTableCell] { component ?? [] }
    public static func buildEither(first component: [STTableCell]) -> [STTableCell] { component }
    public static func buildEither(second component: [STTableCell]) -> [STTableCell] { component }
    public static func buildArray(_ components: [[STTableCell]]) -> [STTableCell] { components.flatMap { $0 } }
}
