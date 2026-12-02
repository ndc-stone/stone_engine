/*
STLayoutBlock.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import CoreGraphics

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
