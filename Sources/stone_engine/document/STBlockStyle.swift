/*
STBlockStyle.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if os(iOS)
import UIKit
#elseif os(macOS)
import Cocoa
#endif

/// How a paragraph is set in the room it is given.
///
/// Along the line, in ems of the text: how far the paragraph is set in from
/// either end of the room, and how much further its first line is — less far
/// where that is negative, for a hanging indent. Across the lines, in lines:
/// how many line pitches are left empty before and after it.
///
/// What goes across the lines is counted in whole lines, so that every line
/// of the text stays on the pitch the lines are set on — 行取り. Where two
/// paragraphs meet, the space between them is the larger of the space after
/// the first and the space before the second, rather than both
public struct STParagraphStyle: Hashable {
    /// How the lines are aligned in their room. The label's where nothing is
    /// said
    public var textAlign: STTextAlign?

    /// How much further in than the rest the first line begins, in ems. A
    /// negative one is a hanging indent
    public var firstLineIndent: CGFloat

    /// How far in from the start of the room every line begins, in ems
    public var startIndent: CGFloat

    /// How far in from the end of the room every line ends, in ems
    public var endIndent: CGFloat

    /// How many lines are left empty before the paragraph
    public var spaceBefore: Int

    /// How many lines are left empty after the paragraph
    public var spaceAfter: Int

    /// Which of the figures the text runs around the paragraph begins past —
    /// see `STFloat`. None by default: it runs around them as the text
    /// before it did
    public var clear: STFloatClear

    public init(
        textAlign: STTextAlign? = nil,
        firstLineIndent: CGFloat = 0,
        startIndent: CGFloat = 0,
        endIndent: CGFloat = 0,
        spaceBefore: Int = 0,
        spaceAfter: Int = 0,
        clear: STFloatClear = .none
    ) {
        self.textAlign = textAlign
        self.firstLineIndent = firstLineIndent
        self.startIndent = startIndent
        self.endIndent = endIndent
        self.spaceBefore = spaceBefore
        self.spaceAfter = spaceAfter
        self.clear = clear
    }

    /// The style that says nothing
    public static let plain = STParagraphStyle()

    /// 字下げ: the first line set in by one em, as a Japanese paragraph is
    public static let indented = STParagraphStyle(firstLineIndent: 1)
}

/// The sides of a box. Start and end go along the lines, before and after
/// across them: going across the page start is the left and before the top,
/// and going down start is the top and before the right
public struct STBoxEdges: OptionSet, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let start = STBoxEdges(rawValue: 1 << 0)
    public static let end = STBoxEdges(rawValue: 1 << 1)
    public static let before = STBoxEdges(rawValue: 1 << 2)
    public static let after = STBoxEdges(rawValue: 1 << 3)
    public static let all: STBoxEdges = [.start, .end, .before, .after]
}

/// How a box of blocks is set: its margin and padding, and what is drawn of
/// it.
///
/// Along the line, in ems: the margin goes outside the box and the padding
/// inside it, between its edge and the blocks it holds. Across the lines, in
/// whole lines as a paragraph's spaces are: the space before and after goes
/// outside, the padding inside. The box reaches half the gap between two lines
/// past the first line and the last, so that a box round a paragraph sits in
/// the space between the lines rather than on the text.
///
/// A space outside a box is laid against the one beside it, as a paragraph's
/// is, but never against those inside the box
public struct STBoxStyle: Hashable {
    /// How far the box is set in from either end of the room, in ems
    public var startMargin: CGFloat
    public var endMargin: CGFloat

    /// How far the blocks are set in from either end of the box, in ems
    public var startPadding: CGFloat
    public var endPadding: CGFloat

    /// How many lines are left empty outside the box, before and after it
    public var spaceBefore: Int
    public var spaceAfter: Int

    /// How many lines are left empty inside the box, before its first block
    /// and after its last
    public var paddingBefore: Int
    public var paddingAfter: Int

    /// The colour the box is filled with
    public var backgroundColor: STColor?

    /// The colour, width and sides of the box's border
    public var borderColor: STColor?
    public var borderWidth: CGFloat
    public var borderEdges: STBoxEdges

    public init(
        startMargin: CGFloat = 0,
        endMargin: CGFloat = 0,
        startPadding: CGFloat = 0,
        endPadding: CGFloat = 0,
        spaceBefore: Int = 0,
        spaceAfter: Int = 0,
        paddingBefore: Int = 0,
        paddingAfter: Int = 0,
        backgroundColor: STColor? = nil,
        borderColor: STColor? = nil,
        borderWidth: CGFloat = 1,
        borderEdges: STBoxEdges = .all
    ) {
        self.startMargin = startMargin
        self.endMargin = endMargin
        self.startPadding = startPadding
        self.endPadding = endPadding
        self.spaceBefore = spaceBefore
        self.spaceAfter = spaceAfter
        self.paddingBefore = paddingBefore
        self.paddingAfter = paddingAfter
        self.backgroundColor = backgroundColor
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.borderEdges = borderEdges
    }

    /// Whether anything of the box is drawn
    var isDrawn: Bool {
        backgroundColor != nil || (borderColor != nil && borderWidth > 0 && !borderEdges.isEmpty)
    }

    /// A quotation: set in by an em, with a line down its start side
    public static var quotation: STBoxStyle {
        #if os(iOS)
        let color = UIColor.separator
        #elseif os(macOS)
        let color = NSColor.separatorColor
        #endif
        return STBoxStyle(startMargin: 0.5, startPadding: 1, borderColor: color, borderWidth: 2, borderEdges: .start)
    }
}

/// A box drawn round blocks of the text, where it was laid out
public struct STBlockBox {
    /// Where it is drawn
    public var rect: CGRect

    /// How it is drawn
    public var style: STBoxStyle

    /// How many boxes it stands in
    public var depth: Int

    /// The lines it holds
    public var lineRange: Range<Int>
}
