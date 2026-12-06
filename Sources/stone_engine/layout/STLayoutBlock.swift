/*
STLayoutBlock.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A block of the text as the layout reads it: where it begins, how it is
/// set, and the boxes it stands in, outermost first.
///
/// A block is one paragraph of the runs, or more where a line was broken
/// inside it: the runs of a block run from the character it begins at up to
/// the one the next begins at
struct STLayoutBlock: Hashable {
    /// The character, and so the run, it begins at: the first of the
    /// figures put beside it, where it has any
    var charStart: Int

    /// The character its own text begins at, past the figures
    var contentStart: Int

    var style: STParagraphStyle

    /// The boxes it stands in, outermost first, by `STContext.containers`
    var containerIds: [Int]

    /// Whether it is an attachment set on lines of its own
    var isAttachment: Bool

    /// The table and the cell of it it stands in, by `STContext.tables` and
    /// `STLayoutTable.cells`. Minus one where it stands in none
    var tableId: Int = -1
    var cellIndex: Int = -1
}

/// A table as the layout reads it — see `STTable`. Its cells hold blocks,
/// which are among the blocks of the text, each saying the cell it stands in
struct STLayoutTable: Hashable {
    var style: STTableStyle
    var headerRowCount: Int
    var rowCount: Int
    var columnCount: Int

    /// The cells, in the order they were given, which is the order of their
    /// blocks
    var cells: [STLayoutCell]

    /// The boxes it stands in, outermost first
    var containerIds: [Int]
}

/// A cell of a table, as the layout reads it
struct STLayoutCell: Hashable {
    /// Where it stands, and how far it reaches
    var row: Int
    var column: Int
    var rowSpan: Int
    var columnSpan: Int

    /// The characters of its blocks
    var charRange: Range<Int>

    var backgroundColor: STColor?
}

/// A figure the text runs around, as the layout reads it — see `STFloat`
struct STLayoutFloat: Hashable {
    /// The character, and so the run, it stands as
    var charIndex: Int

    var side: STFloatSide

    /// How far the text is kept from it along the line, in ems
    var margin: CGFloat

    /// The boxes it stands in, outermost first
    var containerIds: [Int]
}
