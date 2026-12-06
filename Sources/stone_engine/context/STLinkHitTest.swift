/*
STLinkHitTest.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

extension STContext {
    /// Where a link is drawn: a rectangle for each line it is set on, round
    /// the runs of it that are shown — the readings set over its words among
    /// them, which are as much the link as the words.
    ///
    /// Empty for a link that is not shown at all, one cut off with the lines
    /// after the last there is room for
    public func rects(of link: STLinkRange) -> [CGRect] {
        var rects = [CGRect]()
        var line = -1
        let upper = min(link.runIdRange.upperBound, runs.count)
        let lower = min(max(link.runIdRange.lowerBound, 0), upper)
        for runId in lower ..< upper {
            let run = runs[runId]
            guard run.visibility == .visible, !run.isNewline else { continue }

            // Go on with the line, or begin another
            if run.line == line, let last = rects.last {
                rects[rects.count - 1] = last.union(run.frame)
            }
            else {
                rects.append(run.frame)
                line = run.line
            }
        }
        return rects
    }

    /// The link drawn at a point, where there is one.
    ///
    /// A link a little way off counts as well, within the distance given, so
    /// that a finger that falls just short of a short link still reaches it.
    /// Where more than one is within reach, the nearest is the one
    public func link(at point: CGPoint, tolerance: CGFloat = 0) -> STLinkRange? {
        var nearest: (link: STLinkRange, distance: CGFloat)?
        for link in links {
            for rect in rects(of: link) {
                // Inside it
                if rect.contains(point) { return link }

                // Or near enough
                let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
                let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
                let distance = (dx * dx + dy * dy).squareRoot()
                guard distance <= tolerance else { continue }
                if nearest == nil || distance < nearest!.distance {
                    nearest = (link, distance)
                }
            }
        }
        return nearest?.link
    }
}
