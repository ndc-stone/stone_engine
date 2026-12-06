/*
STDocument.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A text with its structure: the blocks it is made of, and within each the
/// runs of text, the styles and links and readings they carry.
///
/// What a label is given where a plain string is not enough. A plain string is
/// a document of paragraphs with nothing in them but text — see
/// `init(text:)` — and a document is taken apart into the same runs a string
/// is, with tables beside them saying which runs carry what. The layout reads
/// those tables, never the tree.
///
/// Made by hand, with the builder:
///
/// ```swift
/// let document = STDocument {
///     STParagraph {
///         "吾輩は"
///         STInline.span(.bold) { "猫" }
///         "である。"
///         STInline.ruby("晴天", reading: "せいてん")
///     }
/// }
/// ```
///
/// or read from a markup with an `STTextParser`, such as
/// `STMarkdownParser`
public struct STDocument: Hashable {
    /// The blocks, in order
    public var blocks: [STBlock]

    public init(blocks: [STBlock] = []) {
        self.blocks = blocks
    }

    public init(@STDocumentBuilder _ content: () -> [STBlock]) {
        self.blocks = content()
    }

    /// A document of a plain text: a paragraph of each line of it.
    ///
    /// Taken apart, it is the same text as the string it was made from
    public init(text: String) {
        self.blocks = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { .paragraph(STParagraph([.text(String($0))])) }
    }

    /// The text of the document, as it is read: the paragraphs one to a
    /// line, a reading left out for the word it is set over
    public var plainText: String {
        blocks.map(\.plainText).joined(separator: "\n")
    }
}

/// One block of a document.
///
/// Each begins on a line of its own, except a figure the text runs around,
/// which is put beside the block after it and takes no line
public enum STBlock: Hashable {
    /// Text set in lines
    case paragraph(STParagraph)

    /// Blocks set in a box of their own: a quotation, a note
    case container(STContainer)

    /// An image or a view set between the paragraphs, on lines of its own.
    ///
    /// Set in the middle of the room along the line, and across the lines on
    /// as many line pitches as it needs, so that the lines after it stay on
    /// the pitch
    case attachment(STAttachment)

    /// An image or a view the text after it runs around — see `STFloat`
    case float(STFloat)

    /// Rows of cells — see `STTable`
    case table(STTable)

    /// The text of the block, as it is read
    public var plainText: String {
        switch self {
        case .paragraph(let paragraph): return paragraph.plainText
        case .container(let container): return container.blocks.map(\.plainText).joined(separator: "\n")
        case .attachment, .float: return String(STAttachment.character)
        case .table(let table): return table.plainText
        }
    }
}

/// Blocks set in a box
public struct STContainer: Hashable {
    public var blocks: [STBlock]
    public var style: STBoxStyle

    public init(style: STBoxStyle, blocks: [STBlock]) {
        self.style = style
        self.blocks = blocks
    }

    public init(style: STBoxStyle, @STDocumentBuilder _ content: () -> [STBlock]) {
        self.style = style
        self.blocks = content()
    }
}

/// A paragraph: text set in lines, broken where the room runs out
public struct STParagraph: Hashable {
    /// What is set in it, in order
    public var inlines: [STInline]

    /// How it is set in its room
    public var style: STParagraphStyle

    public init(_ inlines: [STInline] = [], style: STParagraphStyle = .plain) {
        self.inlines = inlines
        self.style = style
    }

    public init(style: STParagraphStyle = .plain, @STInlineBuilder _ content: () -> [STInline]) {
        self.inlines = content()
        self.style = style
    }

    /// The text of the paragraph, as it is read
    public var plainText: String {
        inlines.map(\.plainText).joined()
    }
}

/// What a paragraph is made of.
///
/// A tree: a style or a link holds the text it applies to, and may hold
/// another inside it. The innermost says the last word — a style is laid over
/// the styles around it, and a link inside a link is the one a reader reaches
public indirect enum STInline: Hashable {
    /// Text.
    ///
    /// A newline in it begins a new line, as `lineBreak` does
    case text(String)

    /// Text set in a style, laid over the style it stands in
    case span(STStyle, [STInline])

    /// Text that leads somewhere
    case link(STLink, [STInline])

    /// A word and how it is read, set over it
    case ruby(base: String, reading: String)

    /// The end of a line, without the end of the paragraph
    case lineBreak

    /// An image or a view, set among the characters as one of them
    case attachment(STAttachment)

    /// The text, as it is read
    public var plainText: String {
        switch self {
        case .text(let text): return text
        case .span(_, let inlines), .link(_, let inlines): return inlines.map(\.plainText).joined()
        case .ruby(let base, _): return base
        case .lineBreak: return "\n"
        case .attachment: return String(STAttachment.character)
        }
    }
}

extension STInline {
    /// Text set in a style
    public static func span(_ style: STStyle, @STInlineBuilder content: () -> [STInline]) -> STInline {
        .span(style, content())
    }

    /// Text that leads somewhere
    public static func link(_ link: STLink, @STInlineBuilder content: () -> [STInline]) -> STInline {
        .link(link, content())
    }

    /// Text that leads to a URL
    public static func link(_ url: URL, @STInlineBuilder content: () -> [STInline]) -> STInline {
        .link(STLink(url: url), content())
    }

    /// A word and how it is read
    public static func ruby(_ base: String, reading: String) -> STInline {
        .ruby(base: base, reading: reading)
    }
}

/// Where a link leads.
///
/// Anything that tells one link from another: a URL, the key of an entry, a
/// value of the app's own. The text says nothing of what it means — it is
/// handed back as it was given when a link is asked for
public struct STLink: Hashable {
    /// What the link leads to
    public var value: AnyHashable

    public init(_ value: AnyHashable) {
        self.value = value
    }

    public init(url: URL) {
        self.value = AnyHashable(url)
    }

    /// The URL the link leads to, where it leads to one
    public var url: URL? {
        value.base as? URL
    }
}

//--------------------------------------------------------------//
// MARK: - Builder
//--------------------------------------------------------------//

/// Builds what a paragraph is made of. A string is text
@resultBuilder
public enum STInlineBuilder {
    public static func buildExpression(_ text: String) -> [STInline] {
        [.text(text)]
    }

    public static func buildExpression(_ inline: STInline) -> [STInline] {
        [inline]
    }

    public static func buildExpression(_ inlines: [STInline]) -> [STInline] {
        inlines
    }

    public static func buildBlock(_ components: [STInline]...) -> [STInline] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [STInline]?) -> [STInline] {
        component ?? []
    }

    public static func buildEither(first component: [STInline]) -> [STInline] {
        component
    }

    public static func buildEither(second component: [STInline]) -> [STInline] {
        component
    }

    public static func buildArray(_ components: [[STInline]]) -> [STInline] {
        components.flatMap { $0 }
    }

    public static func buildLimitedAvailability(_ component: [STInline]) -> [STInline] {
        component
    }
}

/// Builds the blocks of a document. A string is a paragraph of plain text
@resultBuilder
public enum STDocumentBuilder {
    public static func buildExpression(_ text: String) -> [STBlock] {
        [.paragraph(STParagraph([.text(text)]))]
    }

    public static func buildExpression(_ paragraph: STParagraph) -> [STBlock] {
        [.paragraph(paragraph)]
    }

    public static func buildExpression(_ block: STBlock) -> [STBlock] {
        [block]
    }

    public static func buildExpression(_ container: STContainer) -> [STBlock] {
        [.container(container)]
    }

    public static func buildExpression(_ attachment: STAttachment) -> [STBlock] {
        [.attachment(attachment)]
    }

    public static func buildExpression(_ float: STFloat) -> [STBlock] {
        [.float(float)]
    }

    public static func buildExpression(_ table: STTable) -> [STBlock] {
        [.table(table)]
    }

    public static func buildExpression(_ blocks: [STBlock]) -> [STBlock] {
        blocks
    }

    public static func buildBlock(_ components: [STBlock]...) -> [STBlock] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [STBlock]?) -> [STBlock] {
        component ?? []
    }

    public static func buildEither(first component: [STBlock]) -> [STBlock] {
        component
    }

    public static func buildEither(second component: [STBlock]) -> [STBlock] {
        component
    }

    public static func buildArray(_ components: [[STBlock]]) -> [STBlock] {
        components.flatMap { $0 }
    }

    public static func buildLimitedAvailability(_ component: [STBlock]) -> [STBlock] {
        component
    }
}

//--------------------------------------------------------------//
// MARK: - Text parser
//--------------------------------------------------------------//

/// Reads a markup into a document.
///
/// What a label is given to read its text with, where the text is written in
/// something other than plain characters: Markdown, a dictionary's own XML,
/// anything an app keeps its text in. The label hands the text over whole and
/// sets the document that comes back, so the markup is read once for each
/// time the text changes rather than each time it is laid out
public protocol STTextParser {
    /// The document a text is read as
    func document(from text: String) -> STDocument

    /// Whether another parser reads every text as this one does, so that what
    /// this one read need not be read again.
    ///
    /// Already answered for a parser that is `Equatable`. Any other is taken
    /// to read differently from every parser, itself included
    func isEqual(to other: STTextParser) -> Bool
}

extension STTextParser {
    public func isEqual(to other: STTextParser) -> Bool {
        false
    }
}

extension STTextParser where Self: Equatable {
    public func isEqual(to other: STTextParser) -> Bool {
        (other as? Self) == self
    }
}
