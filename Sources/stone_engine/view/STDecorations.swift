/*
STDecorations.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if os(iOS)
import UIKit
#elseif os(macOS)
import Cocoa
#endif

/// What is drawn beside and under the glyphs of a styled text: the colour
/// laid under them, a line drawn along them, and the marks set beside them
/// for emphasis.
///
/// Worked out from the runs once they have been laid out, and drawn over them
/// without moving anything: the layout knows nothing of these. Each is held
/// for one run, so that a text coming out a character at a time brings them
/// out with its characters, and the pieces of one line that meet are drawn as
/// one when they are drawn.
///
/// Where they go, against the line the run is set on:
/// - the colour fills the line's em box along the run;
/// - an underline goes along the bottom of the em box going across, and down
///   its right going down, where a sideline is drawn in Japanese;
/// - a strike goes through the middle;
/// - an emphasis mark goes above the character going across and to its
///   right going down, outside the reading where the character has one
struct STDecorations {
    /// One thing to draw, for one run
    struct Item {
        enum Kind {
            case background
            case line
            case mark(STEmphasisMark)
        }

        var kind: Kind

        /// What it covers. For a mark, the box the mark is drawn in
        var rect: CGRect

        var color: CGColor

        /// The run it was drawn for, and the line that run is on
        var runId: Int
        var line: Int

        /// The character it comes out with
        var characterIndex: Int
    }

    /// Under the glyphs, in the order of the runs
    private(set) var backgrounds = [Item]()

    /// Over the glyphs, in the order of the runs
    private(set) var lines = [Item]()
    private(set) var marks = [Item]()

    static let empty = STDecorations()

    var isEmpty: Bool {
        backgrounds.isEmpty && lines.isEmpty && marks.isEmpty
    }

    //--------------------------------------------------------------//
    // MARK: - Geometry
    //--------------------------------------------------------------//

    /// How thick a line is, against the size of the text
    static let lineThickness: CGFloat = 0.05

    /// How large an emphasis mark is, against the size of the text
    static let markSize: CGFloat = 0.3

    private init() {}

    /// The decorations of the runs given, as they have been laid out
    init(context: STContext, runRange: Range<Int>? = nil) {
        // Nothing styled to be drawn
        guard context.styles.contains(where: \.hasDecoration) else { return }

        let runRange = (runRange ?? 0 ..< context.runs.count).clamped(to: 0 ..< context.runs.count)
        guard !runRange.isEmpty else { return }

        let isVertical = context.direction == .tbRl
        let fontSize = context.adjustFontSize
        let thickness = max(fontSize * Self.lineThickness, 1)
        let markSize = fontSize * Self.markSize
        let textColor = context.textColor.cgColor
        let rubyIndex = STRunRangeIndex(rubies: context.rubies, runCount: context.runs.count)

        // How far across each line its em box goes. Read from the runs of
        // the line, a reading set over them aside
        var blockExtents = [Int: (min: CGFloat, max: CGFloat)]()
        func blockExtent(line: Int, around runId: Int) -> (min: CGFloat, max: CGFloat) {
            if let extent = blockExtents[line] { return extent }
            var extent = (min: CGFloat.infinity, max: -CGFloat.infinity)
            if let runIds = context.runIndexes(line: line) {
                for id in runIds {
                    let run = context.runs[id]
                    guard !run.isNewline, !run.flags.contains(.rubyText) else { continue }
                    extent.min = min(extent.min, isVertical ? run.frame.minX : run.frame.minY)
                    extent.max = max(extent.max, isVertical ? run.frame.maxX : run.frame.maxY)
                }
            }
            if extent.min > extent.max {
                let frame = context.runs[runId].frame
                extent = isVertical ? (frame.minX, frame.maxX) : (frame.minY, frame.maxY)
            }
            blockExtents[line] = extent
            return extent
        }

        for runId in runRange {
            // Only a run that is drawn, and is no reading
            let run = context.runs[runId]
            guard run.styleId != 0,
                  run.visibility == .visible,
                  !run.isNewline,
                  !run.flags.contains(.rubyText)
            else { continue }
            let style = context.styles[run.styleId]
            guard style.hasDecoration else { continue }

            let extent = blockExtent(line: run.line, around: runId)
            let frame = run.frame
            let characterIndex = runId < context.revealIndexes.count ? context.revealIndexes[runId] : 0
            func item(_ kind: Item.Kind, _ rect: CGRect, _ color: CGColor) -> Item {
                Item(kind: kind, rect: rect, color: color, runId: runId, line: run.line, characterIndex: characterIndex)
            }

            // Along the run, across the line between two points
            func band(from start: CGFloat, to end: CGFloat) -> CGRect {
                isVertical
                    ? CGRect(x: start, y: frame.minY, width: end - start, height: frame.height)
                    : CGRect(x: frame.minX, y: start, width: frame.width, height: end - start)
            }

            // The colour under it
            if let backgroundColor = style.backgroundColor {
                backgrounds.append(item(.background, band(from: extent.min, to: extent.max), backgroundColor.cgColor))
            }

            // A line along it
            let color = style.color?.cgColor ?? textColor
            switch style.lineDecoration {
            case .underline:
                lines.append(item(.line, band(from: extent.max - thickness, to: extent.max), color))
            case .strikethrough:
                let middle = (extent.min + extent.max) * 0.5
                lines.append(item(.line, band(from: middle - thickness * 0.5, to: middle + thickness * 0.5), color))
            case nil:
                break
            }

            // A mark beside it, but not beside a space or a punctuation mark,
            // which are not read
            if let mark = style.emphasisMark {
                let char = context.runChars[runId]
                if !char.isWhitespace, !char.isPunctuation, !char.isSymbol {
                    // Outside the reading, where the character has one
                    var outer = isVertical ? extent.max : extent.min
                    if let rubyId = rubyIndex.id(containing: runId),
                       context.rubies[rubyId].rbcRunIdRange.contains(runId) {
                        for readingId in context.rubies[rubyId].rtcRunIdRange {
                            let readingFrame = context.runs[readingId].frame
                            outer = isVertical ? max(outer, readingFrame.maxX) : min(outer, readingFrame.minY)
                        }
                    }

                    let center = isVertical
                        ? CGPoint(x: outer + markSize * 0.6, y: frame.midY)
                        : CGPoint(x: frame.midX, y: outer - markSize * 0.6)
                    let rect = CGRect(
                        x: center.x - markSize * 0.5, y: center.y - markSize * 0.5,
                        width: markSize, height: markSize
                    )
                    marks.append(item(.mark(mark), rect, color))
                }
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Draw
    //--------------------------------------------------------------//

    /// Draws what goes under the glyphs
    func drawBackgrounds(in cgContext: CGContext, dirtyRect: CGRect, isShown: (Int) -> Bool) {
        fill(backgrounds, in: cgContext, dirtyRect: dirtyRect, isShown: isShown)
    }

    /// Draws what goes over the glyphs
    func drawForegrounds(in cgContext: CGContext, dirtyRect: CGRect, isShown: (Int) -> Bool) {
        fill(lines, in: cgContext, dirtyRect: dirtyRect, isShown: isShown)

        for item in marks where item.rect.intersects(dirtyRect) && isShown(item.characterIndex) {
            guard case .mark(let mark) = item.kind else { continue }
            Self.draw(mark, in: item.rect, color: item.color, cgContext: cgContext)
        }
    }

    /// Fills the items that have come out, those of one line that meet
    /// filled as one, so that no seam shows between two characters
    private func fill(_ items: [Item], in cgContext: CGContext, dirtyRect: CGRect, isShown: (Int) -> Bool) {
        var pending: Item?
        func flush() {
            guard let item = pending else { return }
            cgContext.setFillColor(item.color)
            cgContext.fill(item.rect)
            pending = nil
        }

        for item in items {
            guard item.rect.intersects(dirtyRect), isShown(item.characterIndex) else { continue }

            // Joined to the one before, where it goes on from it
            if var last = pending,
               last.line == item.line,
               last.runId + 1 == item.runId,
               last.color == item.color,
               Self.meets(last.rect, item.rect) {
                last.rect = last.rect.union(item.rect)
                last.runId = item.runId
                pending = last
                continue
            }

            flush()
            pending = item
        }
        flush()
    }

    private static func meets(_ a: CGRect, _ b: CGRect) -> Bool {
        a.insetBy(dx: -1, dy: -1).intersects(b)
    }

    /// Draws the boxes round the blocks: each one's colour, then its border
    /// inside its edges, the outer boxes before those inside them
    static func drawBlockBoxes(_ boxes: [STBlockBox], direction: STDirection, in cgContext: CGContext, dirtyRect: CGRect) {
        guard !boxes.isEmpty else { return }
        cgContext.saveGState()
        for box in boxes where box.rect.intersects(dirtyRect) {
            let style = box.style
            if let backgroundColor = style.backgroundColor {
                cgContext.setFillColor(backgroundColor.cgColor)
                cgContext.fill(box.rect)
            }

            // The border, a band inside each edge asked for. Start and end go
            // along the lines, before and after across them
            guard let borderColor = style.borderColor, style.borderWidth > 0 else { continue }
            cgContext.setFillColor(borderColor.cgColor)
            let rect = box.rect
            let width = min(style.borderWidth, rect.width * 0.5, rect.height * 0.5)
            let isVertical = direction == .tbRl
            let start = isVertical ? CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: width)
                : CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
            let end = isVertical ? CGRect(x: rect.minX, y: rect.maxY - width, width: rect.width, height: width)
                : CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height)
            let before = isVertical ? CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height)
                : CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: width)
            let after = isVertical ? CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
                : CGRect(x: rect.minX, y: rect.maxY - width, width: rect.width, height: width)
            if style.borderEdges.contains(.start) { cgContext.fill(start) }
            if style.borderEdges.contains(.end) { cgContext.fill(end) }
            if style.borderEdges.contains(.before) { cgContext.fill(before) }
            if style.borderEdges.contains(.after) { cgContext.fill(after) }
        }
        cgContext.restoreGState()
    }

    /// Draws the tables given: the table's colour, the head's and each
    /// cell's own, then the lines. A line between two cells is centred on
    /// where they meet, and the lines round the table are inside it
    static func drawTableBoxes(_ tables: [STTableBox], direction: STDirection, in cgContext: CGContext, dirtyRect: CGRect) {
        guard !tables.isEmpty else { return }
        let isVertical = direction == .tbRl
        cgContext.saveGState()
        for table in tables where table.rect.intersects(dirtyRect) {
            let style = table.style

            // The colours
            if let color = style.backgroundColor {
                cgContext.setFillColor(color.cgColor)
                cgContext.fill(table.rect)
            }
            for cell in table.cells {
                guard let color = cell.backgroundColor ?? (cell.isHeader ? style.headerBackgroundColor : nil) else { continue }
                cgContext.setFillColor(color.cgColor)
                cgContext.fill(cell.rect)
            }

            // The lines. Each cell draws the line before it and the one at
            // its start, and the table the two at its far edges
            guard let borderColor = style.borderColor, style.borderWidth > 0 else { continue }
            cgContext.setFillColor(borderColor.cgColor)
            let width = style.borderWidth
            let outer = table.rect

            // A line across the lines at a place, between two places along them
            func beforeLine(at place: CGFloat, from start: CGFloat, to end: CGFloat) -> CGRect {
                isVertical
                    ? CGRect(x: place - width * 0.5, y: start, width: width, height: end - start)
                    : CGRect(x: start, y: place - width * 0.5, width: end - start, height: width)
            }
            // A line along the lines at a place, between two places across them
            func startLine(at place: CGFloat, from start: CGFloat, to end: CGFloat) -> CGRect {
                isVertical
                    ? CGRect(x: start, y: place - width * 0.5, width: end - start, height: width)
                    : CGRect(x: place - width * 0.5, y: start, width: width, height: end - start)
            }

            // The edges round the table, inside it
            let blockMin = isVertical ? outer.minX : outer.minY
            let blockMax = isVertical ? outer.maxX : outer.maxY
            let inlineMin = isVertical ? outer.minY : outer.minX
            let inlineMax = isVertical ? outer.maxY : outer.maxX
            let tableBefore = isVertical ? blockMax - width * 0.5 : blockMin + width * 0.5
            let tableAfter = isVertical ? blockMin + width * 0.5 : blockMax - width * 0.5
            cgContext.fill(beforeLine(at: tableBefore, from: inlineMin, to: inlineMax))
            cgContext.fill(beforeLine(at: tableAfter, from: inlineMin, to: inlineMax))
            cgContext.fill(startLine(at: inlineMin + width * 0.5, from: blockMin, to: blockMax))
            cgContext.fill(startLine(at: inlineMax - width * 0.5, from: blockMin, to: blockMax))

            // And between the cells
            for cell in table.cells {
                let rect = cell.rect
                let cellInlineMin = isVertical ? rect.minY : rect.minX
                let cellInlineMax = isVertical ? rect.maxY : rect.maxX
                let cellBlockMin = isVertical ? rect.minX : rect.minY
                let cellBlockMax = isVertical ? rect.maxX : rect.maxY
                if cell.row > 0 {
                    cgContext.fill(beforeLine(
                        at: isVertical ? cellBlockMax : cellBlockMin, from: cellInlineMin, to: cellInlineMax
                    ))
                }
                if cell.column > 0 {
                    cgContext.fill(startLine(at: cellInlineMin, from: cellBlockMin, to: cellBlockMax))
                }
            }
        }
        cgContext.restoreGState()
    }

    /// Lays a highlight under the rectangles given, with its corners rounded
    static func drawHighlight(_ rects: [CGRect], color: CGColor, in cgContext: CGContext) {
        cgContext.saveGState()
        cgContext.setFillColor(color)
        for rect in rects {
            let radius = min(4, rect.width * 0.25, rect.height * 0.25)
            cgContext.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        }
        cgContext.fillPath()
        cgContext.restoreGState()
    }

    /// Draws one emphasis mark in the box given
    static func draw(_ mark: STEmphasisMark, in rect: CGRect, color: CGColor, cgContext: CGContext) {
        cgContext.saveGState()
        cgContext.setFillColor(color)
        cgContext.setStrokeColor(color)

        switch mark {
        case .dot:
            let size = rect.width * 0.6
            cgContext.fillEllipse(in: CGRect(x: rect.midX - size * 0.5, y: rect.midY - size * 0.5, width: size, height: size))

        case .circle:
            let lineWidth = rect.width * 0.12
            let size = rect.width * 0.75 - lineWidth
            cgContext.setLineWidth(lineWidth)
            cgContext.strokeEllipse(in: CGRect(x: rect.midX - size * 0.5, y: rect.midY - size * 0.5, width: size, height: size))

        case .sesame:
            // A drop, round at the bottom and drawn out to a point at the top
            // right, as the sesame mark is written
            let r = rect.width * 0.28
            let center = CGPoint(x: rect.midX - r * 0.2, y: rect.midY + r * 0.35)
            let tip = CGPoint(x: rect.midX + r * 0.9, y: rect.midY - r * 1.4)
            let path = CGMutablePath()
            path.move(to: tip)
            path.addQuadCurve(
                to: CGPoint(x: center.x - r, y: center.y),
                control: CGPoint(x: center.x - r * 0.9, y: center.y - r * 1.2)
            )
            path.addArc(center: center, radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
            path.addQuadCurve(to: tip, control: CGPoint(x: center.x + r * 0.9, y: center.y - r * 0.6))
            path.closeSubpath()
            cgContext.addPath(path)
            cgContext.fillPath()
        }

        cgContext.restoreGState()
    }
}
