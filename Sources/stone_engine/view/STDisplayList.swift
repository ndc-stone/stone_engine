/*
STDisplayList.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Everything a laid out text draws, in the order it is drawn, as a platform
/// that draws the text itself is to draw it: Android's Canvas, say, which
/// the engine cannot reach to draw into.
///
/// What the labels of Apple's platforms draw, worked out the same way and
/// handed over rather than drawn: the boxes round the blocks and the tables,
/// the colours under the characters, the glyphs grouped as they can be drawn
/// in one go, the images set among them, and the lines and marks over them.
/// The views set in the text are given where they go, for the platform to
/// put its own there.
///
/// The whole text is given. A platform draws what of it falls in the part
/// being drawn, each item carrying the rectangle it covers
public struct STDisplayList {
    /// A rectangle filled with a colour
    public struct Fill {
        public var rect: CGRect
        public var color: STColor
    }

    /// Glyphs of one face at one size, drawn in one colour and one way
    public struct GlyphRun {
        /// The face, and the size it is drawn at
        public var font: STDrawingFont

        /// Laid on their side, each turned a quarter clockwise about its own
        /// origin, as a Latin word is in vertical text
        public var isClockwise: Bool

        /// Drawn from colour bitmaps that come out upside down where the text
        /// is drawn top down. Drawn by CoreText alone; a platform that draws
        /// bitmaps the right way up draws these as it does the others
        public var needsToFlip: Bool

        public var color: STColor

        /// The width of the outline drawn round each glyph in its own colour,
        /// for a bold the face has no weight of its own for. 0 for none
        public var boldWidth: CGFloat

        public var glyphs: [STGlyph]

        /// Where each glyph's origin is, on its baseline, top down
        public var positions: [CGPoint]

        /// What the glyphs cover, with room round them for what reaches past
        /// the frames of their runs
        public var bounds: CGRect
    }

    /// An emphasis mark beside a character, drawn in the box given
    public struct Mark {
        public var mark: STEmphasisMark
        public var rect: CGRect
        public var color: STColor
    }

    /// An image or a view set in the text, and where it goes
    public struct Attachment {
        public var attachment: STAttachment
        public var rect: CGRect
    }

    /// The boxes round the blocks and the tables, outer before inner
    public var boxFills = [Fill]()

    /// The colours under the characters
    public var backgroundFills = [Fill]()

    /// The glyphs
    public var glyphRuns = [GlyphRun]()

    /// The images, drawn over the glyphs
    public var images = [Attachment]()

    /// The lines over and through the characters
    public var lineFills = [Fill]()

    /// The emphasis marks
    public var marks = [Mark]()

    /// The views, for the platform to put its own in
    public var views = [Attachment]()

    /// How wide an outline is drawn round a bold glyph, against its size
    public static let boldStrokeScale: CGFloat = 0.04

    /// The text of the context given, as it has been laid out
    public init(context: STContext) {
        let everything = CGRect(x: -CGFloat.greatestFiniteMagnitude / 2, y: -CGFloat.greatestFiniteMagnitude / 2,
                                width: .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)

        // Boxes
        STDecorations.forEachBlockBoxFill(context.blockBoxes, direction: context.direction, dirtyRect: everything) {
            boxFills.append(Fill(rect: $0, color: $1))
        }
        STDecorations.forEachTableBoxFill(context.tableBoxes, direction: context.direction, dirtyRect: everything) {
            boxFills.append(Fill(rect: $0, color: $1))
        }

        // Decorations, under and over
        let decorations = STDecorations(context: context)
        decorations.forEachBackgroundFill(dirtyRect: everything, isShown: { _ in true }) {
            backgroundFills.append(Fill(rect: $0, color: $1))
        }
        decorations.forEachLineFill(dirtyRect: everything, isShown: { _ in true }) {
            lineFills.append(Fill(rect: $0, color: $1))
        }
        decorations.forEachMark(dirtyRect: everything, isShown: { _ in true }) {
            marks.append(Mark(mark: $0, rect: $1, color: $2))
        }

        // Glyphs
        glyphRuns = Self.glyphRuns(of: context)

        // Attachments
        for (attachmentRun, rect) in context.shownAttachments() {
            let attachment = Attachment(attachment: attachmentRun.attachment, rect: rect)
            switch attachmentRun.attachment.content {
            case .image: images.append(attachment)
            case .view: views.append(attachment)
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Glyphs
    //--------------------------------------------------------------//

    private struct GroupKey: Hashable {
        var fontId: Int
        var fontScale: Int
        var isClockwise: Bool
        var needsToFlip: Bool
        var styleId: Int
    }

    /// The glyphs grouped as the labels group them to draw: by face, size,
    /// the way they are turned and the style that paints them
    private static func glyphRuns(of context: STContext) -> [GlyphRun] {
        // The styles that paint the glyphs differently from the text. A style
        // that only draws beside them leaves them in the text's group
        let paintStyleIds = context.styles.enumerated().map { id, style in
            style.color == nil && style.isBold != true ? 0 : id
        }

        var indexes = [GroupKey: Int]()
        var runs = [GlyphRun]()
        for run in context.runs {
            guard !run.isHidden, !run.flags.contains(.attachment) else { continue }

            // The glyph, the ellipsis standing in for the text cut off, or
            // nothing. Glyph 0 is a face's mark for a character it has none
            // for, and what the engine sets where nothing is drawn
            let glyph: STGlyph
            switch run.visibility {
            case .visible: glyph = run.glyph
            case .ellipsis: glyph = context.fontManager.ellipsisGlyph(fontId: run.fontId, direction: context.direction)
            case .invisible: continue
            }
            guard glyph != 0 else { continue }

            let styleId = run.styleId < paintStyleIds.count ? paintStyleIds[run.styleId] : 0
            let key = GroupKey(
                fontId: run.fontId,
                fontScale: Int(run.fontScale * 1000),
                isClockwise: context.isClockwise(run: run),
                needsToFlip: context.fontManager.needsToFlip(fontId: run.fontId, glyph: glyph),
                styleId: styleId
            )

            let index: Int
            if let found = indexes[key] {
                index = found
            }
            else {
                let size = context.adjustFontSize * run.fontScale
                let style = context.styles[styleId]
                index = runs.count
                indexes[key] = index
                runs.append(GlyphRun(
                    font: context.fontManager.drawingFont(fontId: run.fontId, size: size),
                    isClockwise: key.isClockwise,
                    needsToFlip: key.needsToFlip,
                    color: style.color ?? context.textColor,
                    boldWidth: style.isBold == true && !key.needsToFlip ? size * boldStrokeScale : 0,
                    glyphs: [],
                    positions: [],
                    bounds: .null
                ))
            }
            runs[index].glyphs.append(glyph)
            runs[index].positions.append(run.position)
            runs[index].bounds = runs[index].bounds.union(run.frame)
        }

        // Glyphs reach past the frames of their runs: an accent, a swash
        for index in runs.indices {
            let margin = runs[index].font.size
            runs[index].bounds = runs[index].bounds.insetBy(dx: -margin, dy: -margin)
        }
        return runs
    }
}
