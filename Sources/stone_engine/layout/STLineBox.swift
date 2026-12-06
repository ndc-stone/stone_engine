/*
STLineBox.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// The room a line may be set in, along the way the line runs.
///
/// Said in the line's own terms rather than the page's: across the page for
/// text set across it, down the page for text set down it. The layout asks for
/// it as each line begins, and breaks the line where the room ends. Every line
/// is given the same room today. Something set beside the text — a figure the
/// text runs around — makes the lines it stands beside shorter, and this is
/// where that is said
public struct STLineRoom: Equatable {
    /// Where the line may begin
    public var start: CGFloat

    /// Where the line has to end
    public var end: CGFloat

    /// How long the line may be
    public var length: CGFloat { end - start }

    public init(start: CGFloat, end: CGFloat) {
        self.start = start
        self.end = end
    }
}

/// One line, as the layout set it.
///
/// Said in the line's own terms. Along the line — the inline axis — is the
/// room it was set in. Across it — the block axis, the way the lines follow
/// one another — is where its em box stands, measured from the edge the
/// lines begin at: the top for text set across the page, the right for text
/// set down it.
///
/// The lines are what everything that asks where the text is goes through —
/// where a caret stands on a line, which line a point is nearest, which runs
/// a line holds — so that a line set anywhere other than on a fixed pitch is
/// found where it was set rather than where the pitch says it should be
public struct STLineBox: Equatable {
    /// The runs set on the line, in order. Empty for a line with nothing on
    /// it, which is the one after a newline that ends the text
    public var runIdRange: Range<Int>

    /// Where the line's em box begins, across the line, from the edge the
    /// lines begin at
    public var blockStart: CGFloat

    /// How far the em box reaches across the line
    public var blockSize: CGFloat

    /// The room the line was set in
    public var room: STLineRoom

    public init(runIdRange: Range<Int>, blockStart: CGFloat, blockSize: CGFloat, room: STLineRoom) {
        self.runIdRange = runIdRange
        self.blockStart = blockStart
        self.blockSize = blockSize
        self.room = room
    }
}

/// Which of a set of ranges of runs a run falls in.
///
/// The ranges do not overlap, which every table of ranges the layout reads
/// comes down to once the text has been taken apart: a reading and its word,
/// a link. Looked up in place, a run at a time, rather than by going through
/// the ranges for each run, which costs as many lookups as there are ranges
/// for every run of the text.
///
/// Nothing is kept for a text with no ranges at all, which is most of them
struct STRunRangeIndex {
    /// The range each run falls in, as its number in the order the ranges
    /// were given, or -1
    private let rangeIds: [Int32]

    /// An index of nothing
    static let empty = STRunRangeIndex(rangeIds: [])

    private init(rangeIds: [Int32]) {
        self.rangeIds = rangeIds
    }

    /// Indexes ranges given as the number each stands for and the runs it
    /// covers. Several ranges may stand for the same number
    init(runCount: Int, ranges: [(id: Int, runIdRange: Range<Int>)]) {
        // Nothing to index
        guard !ranges.isEmpty, runCount > 0 else {
            self.rangeIds = []
            return
        }

        // Mark every run with the range it falls in
        var rangeIds = [Int32](repeating: -1, count: runCount)
        for range in ranges {
            let lower = max(range.runIdRange.lowerBound, 0)
            let upper = min(range.runIdRange.upperBound, runCount)
            guard lower < upper else { continue }
            for runId in lower ..< upper {
                rangeIds[runId] = Int32(range.id)
            }
        }
        self.rangeIds = rangeIds
    }

    /// Whether there is anything indexed at all
    var isEmpty: Bool { rangeIds.isEmpty }

    /// The number of the range the run falls in, if any
    func id(containing runId: Int) -> Int? {
        guard runId >= 0, runId < rangeIds.count else { return nil }
        let id = rangeIds[runId]
        return id >= 0 ? Int(id) : nil
    }
}

extension STRunRangeIndex {
    /// Indexes the readings, by both the word and the reading of each
    init(rubies: [STRuby], runCount: Int) {
        var ranges = [(id: Int, runIdRange: Range<Int>)]()
        ranges.reserveCapacity(rubies.count * 2)
        for (id, ruby) in rubies.enumerated() {
            ranges.append((id: id, runIdRange: ruby.rbcRunIdRange))
            ranges.append((id: id, runIdRange: ruby.rtcRunIdRange))
        }
        self.init(runCount: runCount, ranges: ranges)
    }
}
