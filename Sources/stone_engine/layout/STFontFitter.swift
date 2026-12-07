/*
STFontFitter.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// Finds the largest size a text still fits the room it is given at, for
/// `STContext.adjustsFontSizeToFitWidth`.
///
/// The text is laid out at the size it asks for, and where the whole of it is
/// shown there is nothing to do. Otherwise it is laid out at the smallest size
/// it may be set down to, and where even that does not hold it, it is left
/// there showing as much as it can. Between the two the scale is closed in on
/// by halves until it is near enough, which leaves the text laid out at a
/// scale that fits.
///
/// Whoever lays the text out hands it over, so that a label parses its
/// content its own way and the engine's Android bridge parses its own: what
/// is shared is the search, which is the part worth having in one place
public struct STFontFitter {
    /// The smallest the text may be set down to, as a part of the size it
    /// asks for. Nothing is done at nought: a text is either set at its own
    /// size or not set down at all
    public let minimumScaleFactor: CGFloat

    public init(minimumScaleFactor: CGFloat) {
        self.minimumScaleFactor = minimumScaleFactor
    }

    /// How near two scales come before the search gives up telling them
    /// apart: a twentieth, which is below what a reader would see
    static let tolerance: CGFloat = 0.05

    /// How small a gap between the largest size known to fit and the
    /// smallest known not to counts as no gap at all.
    ///
    /// Without it the search closes that gap by halves without ever landing
    /// inside it, which it cannot do once the two are a float apart: a text
    /// whose size falls exactly on one of the sizes tried would be laid out
    /// some fifty times over rather than a handful.
    ///
    /// A hundredth of the size the text asks for, which is well inside the
    /// twentieth the search already settles for, and under a fifth of a point
    /// at the sizes text is read at
    static let leastGap: CGFloat = 0.01

    /// Lays the text out at the size that fits.
    ///
    /// - Parameter layOut: lays the text out at the scale it is given, and
    ///   says whether the whole of it was shown there. It is called at least
    ///   once, and the text is left laid out as the last call left it
    public func fit(_ layOut: (CGFloat) -> Bool) {
        // Check max and min scale
        guard minimumScaleFactor > 0 else { return }
        var maxScale: CGFloat = 1
        guard !layOut(maxScale) else { return }
        var minScale = minimumScaleFactor
        guard layOut(minScale) else { return }

        // Adjust scale
        var prevScale = minScale
        var scale = minScale + (maxScale - minScale) * 0.5
        var isAdjusted = false
        while abs(1.0 - prevScale / scale) > Self.tolerance || !isAdjusted {
            // Set prev scale
            prevScale = scale

            // Lay out with scale
            isAdjusted = layOut(scale)

            // Decide next scale
            if isAdjusted {
                scale = scale + (maxScale - scale) * 0.5
                minScale = prevScale
            }
            else {
                scale = minScale + (scale - minScale) * 0.5
                maxScale = prevScale
            }

            // Where the gap has closed and nothing in it fitted, the largest
            // size that did is the answer: `minScale` is only ever a size the
            // text was shown whole at, so the text is laid out at it and left
            if !isAdjusted, scale - minScale < Self.leastGap {
                _ = layOut(minScale)
                return
            }
        }
    }
}
