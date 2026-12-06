/*
STAttachment.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Something set in a line among the characters: an image, or a view the
/// label is given to put there.
///
/// Set as one character is. It takes room along the line as long as it is
/// long, a line may be broken either side of it, and it is selected, counted
/// out and linked as a character would be. Across the line it is centred on
/// the line's em box, or sat on the baseline, and it keeps to the pitch the
/// lines are set on: one taller than the em box reaches out into the space
/// between the lines rather than pushing them apart.
///
/// Its size is given in points at the label's font size, and is scaled with
/// the text where the text is made smaller to fit. Going down the page it is
/// set upright, its height along the line and its width across it
public struct STAttachment: Hashable {
    /// What is shown
    public enum Content: Hashable {
        /// An image, drawn by the label
        case image(STImage)

        /// A view, which the label asks for by the value given — see
        /// `STLabel.attachmentViewProvider`
        case view(AnyHashable)
    }

    /// Where it sits across the line
    public enum Alignment: Int, Hashable {
        /// In the middle of the line's em box
        case center

        /// On the baseline, going across. Going down, where there is no
        /// baseline to sit on, it is centred
        case baseline
    }

    public var content: Content

    /// How large it is, in points at the label's font size
    public var size: CGSize

    public var alignment: Alignment

    public init(_ content: Content, size: CGSize, alignment: Alignment = .center) {
        self.content = content
        self.size = size
        self.alignment = alignment
    }

    /// An image
    public static func image(_ image: STImage, size: CGSize, alignment: Alignment = .center) -> STAttachment {
        STAttachment(.image(image), size: size, alignment: alignment)
    }

    /// A view, asked for by the value given
    public static func view(_ id: AnyHashable, size: CGSize, alignment: Alignment = .center) -> STAttachment {
        STAttachment(.view(id), size: size, alignment: alignment)
    }

    /// The character an attachment stands in the text as
    public static let character: Character = "\u{FFFC}"
}

/// An attachment, and the run it is set as
public struct STAttachmentRun: Hashable {
    public var runId: Int
    public var attachment: STAttachment

    public init(runId: Int, attachment: STAttachment) {
        self.runId = runId
        self.attachment = attachment
    }
}
