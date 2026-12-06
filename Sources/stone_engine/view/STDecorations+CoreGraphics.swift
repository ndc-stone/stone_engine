/*
STDecorations+CoreGraphics.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if STONE_APPLE
import CoreGraphics

/// The decorations drawn with CoreGraphics. Where each goes is worked out in
/// STDecorations.swift; this only fills it in
extension STDecorations {
    //--------------------------------------------------------------//
    // MARK: - Draw
    //--------------------------------------------------------------//

    /// Draws what goes under the glyphs
    func drawBackgrounds(in cgContext: CGContext, dirtyRect: CGRect, isShown: (Int) -> Bool) {
        forEachBackgroundFill(dirtyRect: dirtyRect, isShown: isShown) { rect, color in
            cgContext.setFillColor(color.cgColor)
            cgContext.fill(rect)
        }
    }

    /// Draws what goes over the glyphs
    func drawForegrounds(in cgContext: CGContext, dirtyRect: CGRect, isShown: (Int) -> Bool) {
        forEachLineFill(dirtyRect: dirtyRect, isShown: isShown) { rect, color in
            cgContext.setFillColor(color.cgColor)
            cgContext.fill(rect)
        }
        forEachMark(dirtyRect: dirtyRect, isShown: isShown) { mark, rect, color in
            Self.draw(mark, in: rect, color: color.cgColor, cgContext: cgContext)
        }
    }

    /// Draws the boxes round the blocks
    static func drawBlockBoxes(_ boxes: [STBlockBox], direction: STDirection, in cgContext: CGContext, dirtyRect: CGRect) {
        guard !boxes.isEmpty else { return }
        cgContext.saveGState()
        forEachBlockBoxFill(boxes, direction: direction, dirtyRect: dirtyRect) { rect, color in
            cgContext.setFillColor(color.cgColor)
            cgContext.fill(rect)
        }
        cgContext.restoreGState()
    }

    /// Draws the tables given
    static func drawTableBoxes(_ tables: [STTableBox], direction: STDirection, in cgContext: CGContext, dirtyRect: CGRect) {
        guard !tables.isEmpty else { return }
        cgContext.saveGState()
        forEachTableBoxFill(tables, direction: direction, dirtyRect: dirtyRect) { rect, color in
            cgContext.setFillColor(color.cgColor)
            cgContext.fill(rect)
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
#endif
