/*
STAttachmentDrawing.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if STONE_APPLE
import CoreGraphics

/// Draws the images set among the characters
enum STAttachmentDrawing {
    /// Draws the images of the attachments given that have come out, each in
    /// its own rectangle. The page is drawn top down, and an image bottom up,
    /// so each is turned over in its rectangle
    static func drawImages(
        _ attachments: [(attachmentRun: STAttachmentRun, rect: CGRect)],
        context: STContext,
        in cgContext: CGContext,
        dirtyRect: CGRect,
        isShown: (Int) -> Bool
    ) {
        for (attachmentRun, rect) in attachments {
            guard case .image(let image) = attachmentRun.attachment.content,
                  rect.intersects(dirtyRect)
            else { continue }

            // Only once it has come out
            let runId = attachmentRun.runId
            let characterIndex = runId < context.revealIndexes.count ? context.revealIndexes[runId] : 0
            guard isShown(characterIndex) else { continue }

            cgContext.saveGState()
            cgContext.translateBy(x: rect.minX, y: rect.maxY)
            cgContext.scaleBy(x: 1, y: -1)
            cgContext.draw(image, in: CGRect(origin: .zero, size: rect.size))
            cgContext.restoreGState()
        }
    }
}
#endif
