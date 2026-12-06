/*
STDrawingFont.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A face as a platform that draws the glyphs itself is to draw it: Android's
/// Canvas, say, which is handed the glyphs the engine has set and draws them
/// from the same file the engine measured them in
public struct STDrawingFont: Hashable {
    /// The PostScript name of the face
    public let name: String

    /// The file the face is in, nil where the engine does not read the files
    /// itself (CoreText on Apple's platforms)
    public let path: String?

    /// Which face of the file it is, for a collection of more than one
    public let collectionIndex: Int

    /// The size the glyphs are drawn at, the face's own scale applied
    public let size: CGFloat
}

extension STFontManager {
    /// The face a font ID is drawn with at the size given — the context's
    /// `adjustFontSize` by the run's `fontScale`
    public func drawingFont(fontId: Int, size: CGFloat) -> STDrawingFont {
        let name = fontName(fontId: fontId)
        let scaledSize = size * fontScale(fontId: fontId)

        #if STONE_APPLE && !STONE_OPENTYPE_FONTS
        return STDrawingFont(name: name, path: nil, collectionIndex: 0, size: scaledSize)
        #else
        let face = (platformFont(fontId: fontId, size: size) as STOpenTypeFontBackend.Font).face
        return STDrawingFont(
            name: name,
            path: face?.file.path,
            collectionIndex: face?.collectionIndex ?? 0,
            size: scaledSize
        )
        #endif
    }
}
