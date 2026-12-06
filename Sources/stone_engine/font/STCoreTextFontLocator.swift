/*
STCoreTextFontLocator.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if STONE_APPLE
import Foundation
import CoreText

/// Finds the files of the faces installed on a Mac or an iPhone, by asking
/// CoreText where they are.
///
/// Lets the fonts be read from their files on Apple's platforms too, as they
/// are read elsewhere (`STOpenTypeFontBackend`), so that the two can be held
/// against each other here
final class STCoreTextFontLocator: STFontLocator {
    func path(forFontNamed name: String) -> String? {
        let descriptor = CTFontDescriptorCreateWithNameAndSize(name as CFString, 0)
        let font = CTFontCreateWithFontDescriptor(descriptor, 0, nil)

        // CoreText answers with some other face where it has none of the name
        guard CTFontCopyPostScriptName(font) as String == name,
              let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
        else { return nil }
        return url.path
    }

    func fallbackFontName(for text: String, near name: String) -> String? {
        let base = CTFontCreateWithName(name as CFString, 17, nil)
        let font = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: (text as NSString).length))
        return CTFontCopyPostScriptName(font) as String
    }
}
#endif
