/*
STPortableCheck.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// Built only by `STONE_PORTABLE_CHECK=1 swift build --target stone_engine`
// (see Package.swift).
//
// On a Mac, Foundation brings CoreGraphics and CoreFoundation in with it, so
// the core would build here leaning on them and then fail to build where they
// do not exist. Declared in this module, these names hide the ones Foundation
// brings, and any use of them in the core stops the build. The geometry
// Foundation has everywhere — CGFloat, CGPoint, CGSize, CGRect — is left alone.
//
// Elsewhere Foundation gives that geometry what the core uses of it — `.zero`,
// being Hashable — but on a Mac those come with CoreGraphics, so it is
// imported here, for them alone: the names above still hide the rest

#if STONE_PORTABLE_CHECK
import CoreGraphics

@available(*, unavailable, message: "Not on every platform. Use STGlyph")
typealias CGGlyph = Never

@available(*, unavailable, message: "Not on every platform. Use STImage")
typealias CGImage = Never

@available(*, unavailable, message: "Not on every platform. Use STAffineTransform")
typealias CGAffineTransform = Never

@available(*, unavailable, message: "Not on every platform. Use STColor")
typealias CGColor = Never

@available(*, unavailable, message: "Not on every platform. Draw it in a file built only with STONE_APPLE")
typealias CGContext = Never

@available(*, unavailable, message: "Not on every platform. Draw it in a file built only with STONE_APPLE")
typealias CGPath = Never

@available(*, unavailable, message: "Not on every platform. Draw it in a file built only with STONE_APPLE")
typealias CGMutablePath = Never

@available(*, unavailable, message: "Not on every platform. Use UInt16")
typealias UniChar = Never

@available(*, unavailable, message: "Not on every platform. Go through STFontBackend")
typealias CFData = Never

@available(*, unavailable, message: "Not on every platform. Go through STFontBackend")
typealias CFString = Never

// Foundation reads Markdown into these on Apple's platforms only
@available(*, unavailable, message: "Only in Apple's Foundation")
typealias PresentationIntent = Never

@available(*, unavailable, message: "Only in Apple's Foundation")
typealias InlinePresentationIntent = Never
#endif
