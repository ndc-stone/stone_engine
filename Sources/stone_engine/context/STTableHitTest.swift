/*
STTableHitTest.swift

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
    /// The table drawn at a point, and the cell of it the point is in, where
    /// there is one.
    ///
    /// A table set in a cell of another is the one found, rather than the
    /// table round it. A point on a border between cells is in the table but
    /// in none of its cells
    public func table(at point: CGPoint) -> STTableTap? {
        // The innermost, which is the smallest of those round the point
        let boxes = tableBoxes.filter { $0.rect.contains(point) }
        guard let box = boxes.min(by: { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }) else { return nil }
        let cell = box.cells.first { $0.rect.contains(point) }
        return STTableTap(tableIndex: box.tableIndex, box: box, cell: cell)
    }
}
