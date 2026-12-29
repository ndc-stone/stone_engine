/*
STMemoryFontLocator.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// The fonts handed over as bytes (`STFontFile.register(_:path:)`): a
/// browser's, where a page has no system fonts to read, only the ones it
/// fetches.
///
/// A face is found by the PostScript name its file carries. A character the
/// face it is set in has nothing for is set in the first face handed over
/// that has it, in the order they were
final class STMemoryFontLocator: STFontLocator {
    /// The faces of the files handed over, read once each, in their order
    private var faces = [STFontFace]()
    private var readPaths = Set<String>()

    func path(forFontNamed name: String) -> String? {
        readRegistered()
        return faces.first { $0.postScriptName == name }?.file.path
    }

    func fallbackFontName(for text: String, near name: String) -> String? {
        readRegistered()
        guard let first = text.unicodeScalars.first?.value else { return nil }
        return faces.first { $0.glyph(for: first) != 0 }?.postScriptName
    }

    /// The faces of the files handed over since the last look
    private func readRegistered() {
        for path in STFontFile.registeredPaths where readPaths.insert(path).inserted {
            guard let file = STFontFile(path: path) else { continue }
            faces += file.faceOffsets.compactMap { STFontFace(file: file, offset: $0) }
        }
    }
}

/// The fonts read from their files in Swift, for a platform that hands the
/// engine its fonts and draws their glyphs from the outlines given back: a
/// browser's
public enum STFontFiles {
    /// Keeps a copy of a font's bytes, to be found by the PostScript names of
    /// its faces and opened by the path given as a file would be. False where
    /// they are no font, or the path is taken
    @discardableResult
    public static func register(_ bytes: UnsafeRawBufferPointer, path: String) -> Bool {
        STFontFile.register(bytes, path: path)
    }

    /// The outline of a glyph of the face at the index given in the file at
    /// the path given, in font units, y up, and the face's em in them
    public static func outline(of glyph: STGlyph, path: String, index: Int) -> (outline: STGlyphOutline, unitsPerEm: CGFloat)? {
        guard let face = face(path: path, index: index), let outline = face.outline(of: glyph) else { return nil }
        return (outline, face.unitsPerEm)
    }

    /// The faces opened for their outlines, by path and index
    private static var faces = [String: STFontFace]()

    private static func face(path: String, index: Int) -> STFontFace? {
        let key = path + "#" + String(index)
        if let face = faces[key] { return face }
        guard let file = STFontFile(path: path), index < file.faceOffsets.count,
              let face = STFontFace(file: file, offset: file.faceOffsets[index])
        else { return nil }
        faces[key] = face
        return face
    }
}
