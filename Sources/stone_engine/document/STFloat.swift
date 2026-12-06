/*
STFloat.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// An image or a view the text runs around — 回り込み.
///
/// Put against one end of the lines, beside the paragraph that comes after
/// it: going across the page against the left or the right, going down
/// against the top or the bottom. The lines beside it are shortened to leave
/// it room, and those of the paragraphs after it as well, for as far across
/// the lines as it reaches. A line left with less than a character of room
/// is passed over, and the text goes on in the line after.
///
/// Across the lines it takes whole lines, as a block set on lines of its own
/// does, and is set in the middle of them: the lines beside it and after it
/// stay on the pitch. Two put against the same end side by side, the second
/// beside the first where there is room, and below it where there is not.
///
/// A box ends past the figures put in it, and the text past all of them
public struct STFloat: Hashable {
    /// What is shown, and how large it is
    public var attachment: STAttachment

    /// Which end of the lines it is put against
    public var side: STFloatSide

    /// How far the text is kept from it along the line, in ems
    public var margin: CGFloat

    public init(_ attachment: STAttachment, side: STFloatSide = .start, margin: CGFloat = 1) {
        self.attachment = attachment
        self.side = side
        self.margin = margin
    }
}

/// The end of the lines a figure is put against. Going across the page,
/// start is the left; going down, the top
public enum STFloatSide: Int, Hashable {
    case start
    case end
}

/// The figures a paragraph begins past, rather than running around them
public enum STFloatClear: Int, Hashable {
    /// None
    case none

    /// Those put against the start of the lines
    case start

    /// Those put against the end
    case end

    /// All of them
    case both

    /// Whether a figure put against a side is begun past
    func clears(_ side: STFloatSide) -> Bool {
        switch self {
        case .none: return false
        case .start: return side == .start
        case .end: return side == .end
        case .both: return true
        }
    }
}
