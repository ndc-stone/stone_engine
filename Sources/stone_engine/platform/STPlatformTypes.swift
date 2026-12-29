/*
STPlatformTypes.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#if canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif
#endif

// The types the engine shares with the platform it runs on.
//
// On Apple's platforms each is the type the platform draws with, so that what
// the engine hands out goes straight to CoreGraphics and UIKit or AppKit.
// Elsewhere each is a plain value of the engine's own, holding what the engine
// needs of it and nothing it would have to draw

#if STONE_APPLE
import CoreGraphics
import QuartzCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The number of a glyph in its font
public typealias STGlyph = CGGlyph

/// An image set among the characters
public typealias STImage = CGImage

/// Where a character is drawn against where it comes to rest
public typealias STAffineTransform = CGAffineTransform

/// A colour
#if os(iOS)
public typealias STColor = UIColor
#elseif os(macOS)
public typealias STColor = NSColor
#endif

extension STColor {
    /// The colour text is drawn in unless told otherwise
    static var defaultTextColor: STColor {
        #if os(iOS)
        return .label
        #else
        return .black
        #endif
    }

    /// The colour a selection is laid in unless told otherwise
    static var defaultSelectedAreaColor: STColor {
        #if os(iOS)
        return .link
        #else
        return .blue
        #endif
    }

    /// The colour of a link
    static var defaultLinkColor: STColor {
        #if os(iOS)
        return .link
        #else
        return .linkColor
        #endif
    }

    /// The colour of a line drawn to set one thing off from another
    static var defaultSeparatorColor: STColor {
        #if os(iOS)
        return .separator
        #else
        return .separatorColor
        #endif
    }

    /// No colour at all
    static var transparentColor: STColor { .clear }

    /// A grey, from black at nought to white at one
    static func gray(white: CGFloat, alpha: CGFloat) -> STColor {
        STColor(white: white, alpha: alpha)
    }
}

#else

/// The number of a glyph in its font
public typealias STGlyph = UInt16

/// An image set among the characters. What it is belongs to whatever draws
/// it — the image itself, or a name it is known by: the engine only hands it
/// back
public typealias STImage = AnyHashable

/// Where a character is drawn against where it comes to rest: a point
/// `(x, y)` is drawn at `(a x + c y + tx, b x + d y + ty)`, as CoreGraphics has it
public struct STAffineTransform: Equatable, Sendable {
    public var a: CGFloat
    public var b: CGFloat
    public var c: CGFloat
    public var d: CGFloat
    public var tx: CGFloat
    public var ty: CGFloat

    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public static let identity = STAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public init(translationX x: CGFloat, y: CGFloat) {
        self.init(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y)
    }

    public init(scaleX x: CGFloat, y: CGFloat) {
        self.init(a: x, b: 0, c: 0, d: y, tx: 0, ty: 0)
    }

    public init(rotationAngle angle: CGFloat) {
        let cosine = CGFloat(cos(Double(angle)))
        let sine = CGFloat(sin(Double(angle)))
        self.init(a: cosine, b: sine, c: -sine, d: cosine, tx: 0, ty: 0)
    }

    /// This one done first, then the other
    public func concatenating(_ other: STAffineTransform) -> STAffineTransform {
        STAffineTransform(
            a: a * other.a + b * other.c,
            b: a * other.b + b * other.d,
            c: c * other.a + d * other.c,
            d: c * other.b + d * other.d,
            tx: tx * other.a + ty * other.c + other.tx,
            ty: tx * other.b + ty * other.d + other.ty
        )
    }

    public func translatedBy(x: CGFloat, y: CGFloat) -> STAffineTransform {
        STAffineTransform(translationX: x, y: y).concatenating(self)
    }

    public func scaledBy(x: CGFloat, y: CGFloat) -> STAffineTransform {
        STAffineTransform(scaleX: x, y: y).concatenating(self)
    }

    public func rotated(by angle: CGFloat) -> STAffineTransform {
        STAffineTransform(rotationAngle: angle).concatenating(self)
    }
}

/// A colour, in sRGB with its alpha
public struct STColor: Equatable, Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(white: CGFloat, alpha: CGFloat) {
        self.init(red: white, green: white, blue: white, alpha: alpha)
    }

    /// The same colour, as much of it as given
    public func withAlphaComponent(_ alpha: CGFloat) -> STColor {
        STColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public static let black = STColor(white: 0, alpha: 1)
    public static let white = STColor(white: 1, alpha: 1)
    public static let clear = STColor(white: 0, alpha: 0)
}

extension STColor {
    static var defaultTextColor: STColor { .black }
    static var defaultSelectedAreaColor: STColor { STColor(red: 0, green: 0.48, blue: 1, alpha: 1) }
    static var defaultLinkColor: STColor { STColor(red: 0, green: 0.48, blue: 1, alpha: 1) }
    static var defaultSeparatorColor: STColor { STColor(red: 0.24, green: 0.24, blue: 0.26, alpha: 0.29) }
    static var transparentColor: STColor { .clear }

    static func gray(white: CGFloat, alpha: CGFloat) -> STColor {
        STColor(white: white, alpha: alpha)
    }
}

#endif

/// The time things that move are measured by
enum STClock {
    /// Seconds from a moment the platform keeps, going on at the same pace
    /// whatever the clock on the wall says
    static func now() -> TimeInterval {
        #if STONE_APPLE
        return CACurrentMediaTime()
        #else
        return ProcessInfo.processInfo.systemUptime
        #endif
    }
}

extension CGRect {
    /// Whether the two have something in common, as CoreGraphics decides it
    /// on Apple's platforms: rectangles that only meet at an edge do not,
    /// and one with no width or height inside the other does. Foundation
    /// elsewhere counts those that meet at an edge as well, and a run just
    /// past the room would be drawn there
    func overlaps(_ other: CGRect) -> Bool {
        guard !isNull, !other.isNull else { return false }
        return minX < other.maxX && other.minX < maxX
            && minY < other.maxY && other.minY < maxY
    }
}
