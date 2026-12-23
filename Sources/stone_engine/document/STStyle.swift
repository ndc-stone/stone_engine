/*
STStyle.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// How a run of text is set apart from the text around it.
///
/// Every property is optional, and one left as nothing says nothing: a style
/// is laid over the style of what it stands in, and only what it says is
/// changed. A word in bold inside a red sentence is red and bold.
///
/// The set is held to what Japanese text is set with — weight, colour, a
/// smaller size, the marks set beside a word for emphasis — rather than to
/// everything a font can be asked for. A style is resolved into one of a few
/// fonts the text already has, so that the text keeps the measure and the
/// grid it is set on. The one way out is `fontName` and `fontNames`, a face
/// of its own for a word set apart — a letter in italic, say, or a bold face
/// for the Latin letters of a word and another for its Japanese.
///
/// The text is taken apart into runs with these, and the runs know which
/// they were given. A size, a place above or below the line, and a face are
/// taken into the layout; the rest is drawn over the layout and leaves it as
/// it is
public struct STStyle: Hashable {
    /// The colour of the glyphs
    public var color: STColor?

    /// Whether the text is set in bold.
    ///
    /// Drawn heavier by stroking the outline of the glyph as well as filling
    /// it, rather than from a bold face of the font: a face of its own would
    /// have glyphs of its own, measured differently, and the characters set in
    /// it would come off the grid the rest are set on. A glyph drawn from a
    /// colour bitmap, an emoji, is drawn as it is
    public var isBold: Bool?

    /// How large the text is set, against the size of the text around it.
    ///
    /// At most one. A larger run would need a taller line than the pitch the
    /// lines are set on
    public var fontScale: CGFloat?

    /// Whether the text is set above or below the line, as a superscript or a
    /// subscript is
    public var verticalPosition: STVerticalPosition?

    /// The colour laid under the glyphs
    public var backgroundColor: STColor?

    /// A line drawn along the text
    public var lineDecoration: STLineDecoration?

    /// The marks set beside each character for emphasis
    public var emphasisMark: STEmphasisMark?

    /// The face the characters are set in, by its PostScript name — an italic
    /// for a letter that stands for a number, say: `TimesNewRomanPS-ItalicMT`.
    ///
    /// A character the face has no glyph for, and every character where the
    /// platform has no face of that name, is set as it would be without it.
    /// The face takes the place of the one the character's script is set in,
    /// and is set as that script is: at its scale, and upright or on its
    /// side in vertical text as the script is. Its own widths are taken, so
    /// the line may come out longer or shorter than in the script's face
    public var fontName: String?

    /// The faces the characters are set in, one for each script, by their
    /// PostScript names — a bold Latin face for the Latin letters and a bold
    /// Japanese face for the rest: `[.latin: "HelveticaNeue-Bold", .japanese:
    /// "HiraginoSans-W6"]`.
    ///
    /// A character is given the face of the script it would be set as
    /// without the style, which is the script the engine sets it in: '…'
    /// and '―' are Japanese, and a letter no script claims (a Greek one, say)
    /// is the script of the face it is found in. Where the script has no
    /// face here, the character is given `fontName`. Otherwise as `fontName`
    /// is: a character the face has no glyph for is set as it would be
    /// without it, and an emoji keeps its own face, so `.emoji` is not asked
    public var fontNames: [STScript: String]?

    public init(
        color: STColor? = nil,
        isBold: Bool? = nil,
        fontScale: CGFloat? = nil,
        verticalPosition: STVerticalPosition? = nil,
        backgroundColor: STColor? = nil,
        lineDecoration: STLineDecoration? = nil,
        emphasisMark: STEmphasisMark? = nil,
        fontName: String? = nil,
        fontNames: [STScript: String]? = nil
    ) {
        self.color = color
        self.isBold = isBold
        self.fontScale = fontScale
        self.verticalPosition = verticalPosition
        self.backgroundColor = backgroundColor
        self.lineDecoration = lineDecoration
        self.emphasisMark = emphasisMark
        self.fontName = fontName
        self.fontNames = fontNames
    }

    /// The style that says nothing, which is what text is set in until it is
    /// told otherwise
    public static let plain = STStyle()

    /// Whether the style says nothing at all
    public var isPlain: Bool { self == .plain }

    /// This style with another laid over it: what the other says, and what
    /// this one says where the other is silent.
    ///
    /// The faces are said for each script. A `fontName` of the other says it
    /// for every script, so it takes the place of all the faces of this one;
    /// its `fontNames` take the place of this one's for the scripts they name
    public func applying(_ other: STStyle) -> STStyle {
        let fontName: String?
        let fontNames: [STScript: String]?
        if let otherFontName = other.fontName {
            fontName = otherFontName
            fontNames = other.fontNames
        }
        else {
            fontName = self.fontName
            fontNames = self.fontNames.map { $0.merging(other.fontNames ?? [:]) { _, new in new } } ?? other.fontNames
        }
        return STStyle(
            color: other.color ?? color,
            isBold: other.isBold ?? isBold,
            fontScale: other.fontScale ?? fontScale,
            verticalPosition: other.verticalPosition ?? verticalPosition,
            backgroundColor: other.backgroundColor ?? backgroundColor,
            lineDecoration: other.lineDecoration ?? lineDecoration,
            emphasisMark: other.emphasisMark ?? emphasisMark,
            fontName: fontName,
            fontNames: fontNames
        )
    }

    /// The face a character of the script is set in: the one `fontNames`
    /// gives the script, or `fontName` where it gives none
    public func fontName(script: STScript) -> String? {
        fontNames?[script] ?? fontName
    }

    /// Whether the style asks for a face of its own for any character
    var hasFontName: Bool {
        fontName != nil || !(fontNames?.isEmpty ?? true)
    }
}

extension STStyle {
    /// How much smaller a superscript or a subscript is set than the text it
    /// stands in
    public static let scriptFontScale: CGFloat = 0.7

    /// How large the text is set in the end, against the size of the text
    /// around it: the size it was given, held to at most one, and made
    /// smaller again where it is a superscript or a subscript
    public var effectiveFontScale: CGFloat {
        var scale = min(max(fontScale ?? 1, 0.1), 1)
        switch verticalPosition ?? .normal {
        case .normal: break
        case .superscript, .subscript: scale *= Self.scriptFontScale
        }
        return scale
    }

    /// Whether anything is drawn beside or under the glyphs
    var hasDecoration: Bool {
        backgroundColor != nil || lineDecoration != nil || emphasisMark != nil
    }

    /// The style a link is set in unless it is told otherwise: the colour
    /// the system sets links in
    public static var defaultLink: STStyle {
        STStyle(color: .defaultLinkColor)
    }

    /// Bold
    public static let bold = STStyle(isBold: true)

    /// Set in a colour
    public static func color(_ color: STColor) -> STStyle {
        STStyle(color: color)
    }

    /// Set above the line, smaller
    public static let superscript = STStyle(verticalPosition: .superscript)

    /// Set below the line, smaller
    public static let `subscript` = STStyle(verticalPosition: .subscript)

    /// Marked beside each character for emphasis
    public static func emphasis(_ mark: STEmphasisMark = .sesame) -> STStyle {
        STStyle(emphasisMark: mark)
    }
}

/// Where a run of text stands against the line
public enum STVerticalPosition: Int, CaseIterable, Hashable {
    /// On the line
    case normal

    /// Above it, as a superscript is. Down a column, to the right
    case superscript

    /// Below it, as a subscript is. Down a column, to the left
    case `subscript`
}

/// A line drawn along a run of text
public enum STLineDecoration: Int, CaseIterable, Hashable {
    /// Beside the text on the side a reader's eye leaves free: under it going
    /// across the page, to the right of it going down
    case underline

    /// Through the middle of the text
    case strikethrough
}

/// The mark set beside each character of a run for emphasis
public enum STEmphasisMark: Int, CaseIterable, Hashable {
    /// The sesame dot, ﹅, which is what emphasis is marked with in most
    /// Japanese text
    case sesame

    /// A small round dot, ・
    case dot

    /// An open circle, ○
    case circle
}
