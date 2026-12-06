/*
STAndroidFontLocator.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if os(Android)
import CStoneAndroid
import Foundation

/// The fonts of Android, as the NDK lists them (API 29 and later).
///
/// The system says where each font file is but not its PostScript name, so
/// the names are read from the files, each mapped once and its faces kept by
/// name. The files looked in first are those the system's matcher sets a
/// letter, a kana, a kanji, an emoji and a flag in, which hold the faces a text is
/// set in unless told otherwise; the matcher answers in a fraction of a
/// millisecond. Only a face not in them sends the locator through the
/// system's list of every font, which takes the NDK some 80 ms to open on a
/// Pixel 6a — as far as the face, and taken up again where it was left for
/// the next. A face the text falls back to is the one the matcher would set
/// it in, read from the file it names
final class STAndroidFontLocator: STFontLocator {
    /// The family the matcher starts from
    var familyName: String

    /// The languages the matcher prefers, as BCP 47, most preferred first —
    /// "ja-JP" to have a Han character set in a Japanese face
    var locales: String

    init(familyName: String = "sans-serif", locales: String = "ja-JP") {
        self.familyName = familyName
        self.locales = locales
    }

    deinit {
        if let matcher { AFontMatcher_destroy(matcher) }
        if let iterator { ASystemFontIterator_close(iterator) }
    }

    /// What the matcher is asked to set first: a letter, a kana, a kanji,
    /// an emoji and a flag, which Android 15 and later keep apart from the
    /// other emoji
    static let seedTexts = ["A", "あ", "漢", "\u{1F600}", "\u{1F1EF}\u{1F1F5}"]

    func path(forFontNamed name: String) -> String? {
        if let path = pathsByName[name] { return path }

        // The faces the matcher sets the commonest characters in
        if !isSeeded {
            isSeeded = true
            for text in Self.seedTexts {
                _ = matchedFace(for: text)
            }
            if let path = pathsByName[name] { return path }
        }

        // Further down the system's list, as far as the name
        if !isExhausted, iterator == nil {
            iterator = ASystemFontIterator_open()
            isExhausted = iterator == nil
        }
        while !isExhausted, let iterator {
            guard let font = ASystemFontIterator_next(iterator) else {
                ASystemFontIterator_close(iterator)
                self.iterator = nil
                isExhausted = true
                break
            }
            let path = String(cString: AFont_getFontFilePath(font))
            AFont_close(font)
            readNames(at: path)
            if let found = pathsByName[name] { return found }
        }
        return nil
    }

    func fallbackFontName(for text: String, near name: String) -> String? {
        matchedFace(for: text)
    }

    /// The name of the face the matcher sets the start of the text in, its
    /// file read for the names of all its faces
    private func matchedFace(for text: String) -> String? {
        let units = Array(text.utf16)
        guard !units.isEmpty else { return nil }

        let matcher = self.matcher ?? makeMatcher()
        var runLength: UInt32 = 0
        let matched: OpaquePointer? = units.withUnsafeBufferPointer { buffer in
            AFontMatcher_match(matcher, familyName, buffer.baseAddress!, UInt32(buffer.count), &runLength)
        }
        guard let font = matched else { return nil }
        defer { AFont_close(font) }

        let path = String(cString: AFont_getFontFilePath(font))
        readNames(at: path)
        return namesByFace[FaceKey(path: path, index: Int(AFont_getCollectionIndex(font)))]
    }

    //--------------------------------------------------------------//
    // MARK: - System fonts
    //--------------------------------------------------------------//

    private struct FaceKey: Hashable {
        let path: String
        let index: Int
    }

    private var pathsByName = [String: String]()
    private var namesByFace = [FaceKey: String]()
    private var readPaths = Set<String>()
    private var iterator: OpaquePointer?
    private var isExhausted = false
    private var isSeeded = false
    private var matcher: OpaquePointer?

    /// The names of the faces of a file, read once. A file is listed once for
    /// each face, weight and locale it serves
    private func readNames(at path: String) {
        guard readPaths.insert(path).inserted, let file = STFontFile(path: path) else { return }
        for (index, offset) in file.faceOffsets.enumerated() {
            guard let face = STFontFace(file: file, offset: offset), !face.postScriptName.isEmpty else { continue }
            namesByFace[FaceKey(path: path, index: index)] = face.postScriptName
            if pathsByName[face.postScriptName] == nil {
                pathsByName[face.postScriptName] = path
            }
        }
    }

    private func makeMatcher() -> OpaquePointer {
        let matcher = AFontMatcher_create()
        AFontMatcher_setLocales(matcher, locales)
        self.matcher = matcher
        return matcher
    }
}
#endif
