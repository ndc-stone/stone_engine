/*
STLayout.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if os(iOS)
import UIKit
#elseif os(macOS)
import Cocoa
#endif

/// Lays a text out.
///
/// The text is taken a paragraph at a time, and each paragraph is set into
/// lines by `STParagraphLayouter`, in the lines' own terms. What is done here
/// is what needs every line at once: putting the block of them where it is
/// asked for, aligning each line in its room, saying how large the text came
/// out, and which of it is shown. The lines are then kept as `STLineBox`es,
/// which is what is asked when the text is asked where it is
public class STLayout {
    public static let willLayout = Notification.Name("STLayoutWillLayout")
    public static let didLayout = Notification.Name("STLayoutDidLayout")

    // Context
    public let context: STContext

    // How far a punctuation mark hung at the end of a line reaches past it, for
    // the fixed width layout. Zero when nothing hangs
    private var hangingOverhang: CGFloat = 0

    // The ascent the line's em box is measured from, for this layout pass
    private var emAscent: CGFloat = 0

    /// The readings, by the runs of their words and of themselves
    private var rubyIndex = STRunRangeIndex.empty

    /// The lines as they are being set: the runs on each and its room
    private var lineBoxes = [STLineBox]()

    private var isVertical: Bool { context.direction == .tbRl }

    /// How many of the lines laid out are drawn — all of them, unless the
    /// text is held to a count
    private var shownLineCount: Int {
        // Decide shown line count
        guard context.maxLineCount > 0 else { return context.lineCount }
        return min(context.lineCount, context.maxLineCount)
    }

    //--------------------------------------------------------------//
    // MARK: - Initialize
    //--------------------------------------------------------------//

    public init(context: STContext) {
        self.context = context
    }

    //--------------------------------------------------------------//
    // MARK: - Room
    //--------------------------------------------------------------//

    /// The room every line is given: the length of the area the text is set
    /// in, along the way the lines run. A text set on a single line is never
    /// broken, so its line has no end
    private func lineRoom() -> STLineRoom {
        // For single line
        guard !context.isSingleLine else {
            return STLineRoom(start: 0, end: .greatestFiniteMagnitude)
        }

        // Switch by direction
        switch context.direction {
        case .lrTb: return STLineRoom(start: 0, end: context.renderSize.width)
        case .tbRl: return STLineRoom(start: 0, end: context.renderSize.height)
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Paragraph
    //--------------------------------------------------------------//

    /// The paragraphs of the text: the runs up to and including each newline,
    /// and those after the last of them
    private func paragraphRanges() -> [Range<Int>] {
        var ranges = [Range<Int>]()
        var start = 0
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count where runs[i].isNewline {
                ranges.append(start ..< i + 1)
                start = i + 1
            }
            if start < runs.count {
                ranges.append(start ..< runs.count)
            }
        }
        return ranges
    }

    //--------------------------------------------------------------//
    // MARK: - Line box
    //--------------------------------------------------------------//

    /// Gathers the runs of each line, once the lines are all set.
    ///
    /// Every line is kept, the empty one after a newline that ends the text
    /// as well: a caret can stand on it
    private func collectLineBoxes(rooms: [STLineRoom]) {
        let lineCount = context.lineCount
        let runCount = context.runs.count

        // Find the first and the last run of each line. The runs are set in
        // order, so the lines they are on only ever go up
        var lowers = [Int](repeating: -1, count: lineCount)
        var uppers = [Int](repeating: -1, count: lineCount)
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                let line = runs[i].line
                guard line >= 0, line < lineCount else { continue }
                if lowers[line] == -1 { lowers[line] = i }
                uppers[line] = i
            }
        }

        // Make the lines. Each line's em box stands a line pitch on from the
        // one before it
        let pitch = context.adjustLineHeight
        let emSize = context.adjustFontSize
        let fallbackRoom = lineRoom()
        var boxes = [STLineBox]()
        boxes.reserveCapacity(lineCount)
        for line in 0 ..< lineCount {
            let runIdRange = lowers[line] == -1 ? runCount ..< runCount : lowers[line] ..< uppers[line] + 1
            boxes.append(STLineBox(
                runIdRange: runIdRange,
                blockStart: CGFloat(line) * pitch,
                blockSize: emSize,
                room: line < rooms.count ? rooms[line] : fallbackRoom
            ))
        }
        lineBoxes = boxes
    }

    //--------------------------------------------------------------//
    // MARK: - Post layout
    //--------------------------------------------------------------//

    private func shiftPositionLrTb() {
        // Shift against the grid the lines sit on, not against the run frames.
        //
        // A run's frame is its own font's ascent above the shared baseline, and
        // fonts do not agree on that. A newline run carries no glyph at all and
        // only inherits the font of the character before it. Measuring the block
        // from those means the whole document moves depending on which fonts
        // happen to land on the first line, and the text stops sitting on the
        // grid the visible area is sized to - a line then reaches into the next
        // line's box, and a scroll cannot show both edges whole.
        let lineHeight = context.adjustLineHeight
        let renderHeight = context.renderSize.height

        // The grid the lines sit on
        let gridTop = -emAscent
        let gridBottom = gridTop + lineHeight * CGFloat(context.lineCount)

        // How far the glyphs actually reach. A font whose ascent is taller than
        // the one the grid is measured from would otherwise be cut at the top, so
        // the block has to hold both. Shifting by one amount keeps the lines a
        // line height apart whichever it turns out to be.
        var inkTop = CGFloat.greatestFiniteMagnitude
        var inkBottom = -CGFloat.greatestFiniteMagnitude
        for run in context.runs {
            // Skip the runs that carry no glyph of their own. A newline only
            // inherits the font of the character before it.
            guard !run.isNewline else { continue }
            inkTop = min(inkTop, run.frame.minY)
            inkBottom = max(inkBottom, run.frame.maxY)
        }

        let blockTop = min(gridTop, inkTop)
        let blockBottom = max(gridBottom, inkBottom == -CGFloat.greatestFiniteMagnitude ? gridBottom : inkBottom)
        let blockHeight = blockBottom - blockTop

        // Decide dy. Every case is expressed against the pre-shift coordinates.
        let dy: CGFloat
        switch context.directionAlign {
        case .start: dy = -blockTop
        case .middle: dy = -blockTop + (renderHeight - blockHeight) * 0.5
        case .end: dy = renderHeight - blockBottom
        }

        // Walk the runs in place. Going through context.runs for every element
        // costs a uniqueness check and a bounds check on each access.
        context.runs.withUnsafeMutableBufferPointer { runs in
            // Shift y
            for i in 0 ..< runs.count {
                runs[i].position.y += dy
                runs[i].frame = runs[i].frame.shift(dx: 0, dy: dy)
            }
        }
    }

    /// Moves a run along its line
    private func shiftAlongLine(runId: Int, by delta: CGFloat) {
        if isVertical {
            context.runs[runId].position.y += delta
            context.runs[runId].frame = context.runs[runId].frame.shift(dx: 0, dy: delta)
        }
        else {
            context.runs[runId].position.x += delta
            context.runs[runId].frame = context.runs[runId].frame.shift(dx: delta, dy: 0)
        }
    }

    /// How much of its line a run takes, for aligning it.
    ///
    /// Down a column, the digits set side by side in it take the room of one
    /// of them, which is counted once, by the first
    private func alignedLength(of run: STRun) -> CGFloat {
        // For lrTb
        guard isVertical else { return run.frame.width }

        // For tate chu yoko
        if context.isTateChuYoko(run: run) {
            return run.tokenRunIndex == 0 ? run.frame.height : 0
        }
        return run.frame.height
    }

    private func alignText(lineBox: STLineBox) {
        let runIdRange = lineBox.runIdRange
        guard !runIdRange.isEmpty else { return }

        // Calc total length. A reading is set over the word rather than beside
        // it, so it adds nothing to the length of the line and counts as none
        // of its tokens
        var total: CGFloat = 0
        var tokenCount = 0
        var prevTokeId: Int = .max
        for i in runIdRange {
            // Check the reading
            guard !context.runs[i].flags.contains(.rubyText) else { continue }

            // Add length
            total += alignedLength(of: context.runs[i])

            // Check token ID
            if context.runs[i].tokenId != prevTokeId {
                tokenCount += 1
                prevTokeId = context.runs[i].tokenId
            }
        }

        // Add what the readings reach past the words they are set over
        total += rubyOverhang(runIdRange: runIdRange)

        // Calc gap and diff. The line is aligned in its room, as far as the
        // area the text is drawn in goes: a single line has no end to its
        // room, and is aligned in the area
        let room = lineBox.room
        let renderLength = isVertical ? context.renderSize.height : context.renderSize.width
        let diff = min(room.end, renderLength) - room.start - total
        let gap = diff / CGFloat(max(tokenCount - 1, 1))

        // Switch by text align
        switch context.textAlign {
        case .leading:
            // Do nothing
            break
        case .center:
            // Align to center. Down a column, the middle of the room the line
            // was broken in
            let delta = isVertical ? (room.length - total) * 0.5 : diff * 0.5
            for i in runIdRange {
                shiftAlongLine(runId: i, by: delta)
            }
        case .trailng:
            // Align to trailing
            for i in runIdRange {
                shiftAlongLine(runId: i, by: diff)
            }
        case .justify:
            // Check last run
            guard runIdRange.upperBound < context.runs.count else { return }
            guard !context.runs[runIdRange.upperBound - 1].isNewline else { break }

            // Align to justify. Only the gaps are added, and the runs keep the
            // spacing the layout gave them - which is what `total` above was
            // measured from, so the line comes out exactly the measure wide.
            //
            // Rebuilding every position from a running cursor instead, advancing
            // by frame.maxX - position.x, counts the overhang of a squeezed
            // opening bracket twice: stone mode draws such a bracket half an em
            // left of its cell, so that difference is not the cell's width. Two
            // of them on one line pushed it a whole character past the measure.
            var delta: CGFloat = 0
            var prevTokeId = context.runs[runIdRange.lowerBound].tokenId
            for index in 0 ..< runIdRange.count {
                // For first
                if index == 0 { continue }

                // Get run ID
                let i = runIdRange.lowerBound + index

                // A reading opens no gap of its own. It goes where the word it
                // is read from went, which is wherever the gaps before it left
                // that word
                if context.runs[i].flags.contains(.rubyText) {
                    shiftAlongLine(runId: i, by: delta)
                    continue
                }

                // Check token ID
                if context.runs[i].tokenId != prevTokeId {
                    // Increase delta
                    delta += gap

                    // Set token ID
                    prevTokeId = context.runs[i].tokenId
                }

                // Shift along the line
                shiftAlongLine(runId: i, by: delta)
            }
        }
    }

    private func alignText() {
        // Check fixed width
        guard !context.isFixedWidth else { return }

        // Align each line
        for lineBox in lineBoxes {
            alignText(lineBox: lineBox)
        }
    }

    private func updateRenderedSizeLrTb() {
        // Decide max X and max Y. Lines the text is not allowed are left out
        // of it: they are not drawn, and a size measured with them in would be
        // the size of a text that is not there
        var maxX: CGFloat = 0
        var maxY: CGFloat = 0
        let context = self.context
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                guard context.isShownLine(runs[i].line) else { continue }
                maxX = max(maxX, runs[i].frame.maxX)
                maxY = max(maxY, runs[i].frame.maxY)
            }
        }

        // Set rendered size
        let height = max(context.lineHeight * CGFloat(shownLineCount), maxY)
        context.renderedSize = .init(width: maxX, height: height)
    }

    private func updateVisibility() {
        // Set visibility. Multi-line text grows along the block axis to fit its
        // content, so only the inline axis can ever clip it. Leaving the block
        // axis bounded would hide runs whenever the render size lags the content.
        var renderFrame = CGRect(origin: .zero, size: context.renderSize)

        // A hanging punctuation mark sits past the end of the line, and is shown
        switch context.direction {
        case .lrTb: renderFrame.size.width += hangingOverhang
        case .tbRl: renderFrame.size.height += hangingOverhang
        }

        if !context.isSingleLine {
            let unbounded = CGFloat.greatestFiniteMagnitude
            switch context.direction {
            case .lrTb:
                renderFrame.origin.y = -unbounded * 0.25
                renderFrame.size.height = unbounded * 0.5
            case .tbRl:
                renderFrame.origin.x = -unbounded * 0.25
                renderFrame.size.width = unbounded * 0.5
            }
        }
        /// The last run drawn where what came after it was left out
        var lastShownRunId: Int = -1

        // Walk the runs in place
        let context = self.context
        context.runs.withUnsafeMutableBufferPointer { runs in
            let runCount = runs.count
            for i in 0 ..< runCount {
                // Check the lines the text is allowed. A run on a line past
                // them is not drawn, whether it fell inside the room or not:
                // it is the count that says it is not to be there
                guard context.isShownLine(runs[i].line) else {
                    runs[i].visibility = .invisible
                    continue
                }

                // Decide shown. What comes next counts as shown only if it is
                // on a line the text is allowed as well as inside the room:
                // the run before a line that is not to be there is the last
                // one shown
                let isShown = renderFrame.intersects(runs[i].frame)
                let nextIsShown: Bool
                if i < runCount - 1 {
                    nextIsShown = context.isShownLine(runs[i + 1].line)
                        && renderFrame.contains(runs[i + 1].frame)
                }
                else {
                    nextIsShown = true
                }

                // Decide visibility
                if isShown && !nextIsShown {
                    runs[i].visibility = .visible
                    lastShownRunId = i
                }
                else {
                    runs[i].visibility = isShown ? .visible : .invisible
                }
            }
        }

        // Mark what is left out
        applyEllipsis(lastShownRunId: lastShownRunId)
    }

    private func postLayoutLrTb() {
        // Post layout
        shiftPositionLrTb()
        alignText()
        updateRenderedSizeLrTb()
        updateVisibility()
    }

    private func shiftPositionTbRl() {
        // Hoist everything read from the context
        let lastLine = context.lineCount - 1
        let renderWidth = context.renderSize.width
        let adjustFontSize = context.adjustFontSize
        let directionAlign = context.directionAlign

        // Walk the runs in place
        context.runs.withUnsafeMutableBufferPointer { runs in
            // Decide min x and max x
            var minX: CGFloat = .greatestFiniteMagnitude
            for i in (0 ..< runs.count).reversed() {
                minX = min(minX, runs[i].frame.minX)
                guard runs[i].line == lastLine else { break }
            }
            var maxX: CGFloat = 0
            for i in 0 ..< runs.count {
                maxX = max(maxX, runs[i].frame.maxX)
                guard runs[i].line == 0 else { break }
            }
            guard minX < .greatestFiniteMagnitude && maxX > .greatestFiniteMagnitude * -1 else { return }

            // Decide dx
            let dx: CGFloat
            switch directionAlign {
            case .start: dx = renderWidth - maxX
            case .middle: dx = renderWidth - adjustFontSize - (renderWidth - (maxX - minX)) * 0.5
            case .end: dx = -minX
            }

            // Shift x
            for i in 0 ..< runs.count {
                runs[i].position.x += dx
                runs[i].frame = runs[i].frame.shift(dx: dx, dy: 0)
            }
        }
    }

    private func applyTateChuYokoTbRl() {
        // For tate chu yoko
        for token in context.tokens {
            // Check tate chu yoko
            guard context.isTateChuYoko(token: token) else { continue }

            // Calc total advance
            var total: CGFloat = 0
            for runId in token.runIdRange {
                total += context.runs[runId].advance.width
            }

            // Shift x
            let dx = (context.adjustFontSize - total) * 0.5
            for runId in token.runIdRange {
                context.runs[runId].position.x += dx
                context.runs[runId].frame = context.runs[runId].frame.shift(dx: dx, dy: 0)
            }
        }
    }

    private func updateRenderedSizeTbRl() {
        // Decide min X, max X, min Y and max Y
        var minX: CGFloat = .greatestFiniteMagnitude
        var maxX: CGFloat = 0
        var minY: CGFloat = .greatestFiniteMagnitude
        var maxY: CGFloat = 0
        let context = self.context
        context.runs.withUnsafeBufferPointer { runs in
            for i in 0 ..< runs.count {
                guard context.isShownLine(runs[i].line) else { continue }
                minX = min(minX, runs[i].frame.minX)
                maxX = max(maxX, runs[i].frame.maxX)
                minY = min(minY, runs[i].frame.minY)
                maxY = max(maxY, runs[i].frame.maxY)
            }
        }

        // Set rendered size
        if minX < .greatestFiniteMagnitude && maxX > 0 {
            context.renderedSize.width = max(context.lineHeight * CGFloat(shownLineCount), maxX - minX)
        }
        else {
            context.renderedSize.width = context.lineHeight * CGFloat(shownLineCount)
        }
        if minY < .greatestFiniteMagnitude && maxY > 0 {
            context.renderedSize.height = maxY - minY
        }
        else {
            context.renderedSize.height = 0
        }
    }

    private func postLayoutTbRl() {
        // Post layout
        shiftPositionTbRl()
        applyTateChuYokoTbRl()
        alignText()
        updateRenderedSizeTbRl()
        updateVisibility()
    }

    private func postLayout() {
        // Switch by direction
        switch context.direction {
        case .lrTb: postLayoutLrTb()
        case .tbRl: postLayoutTbRl()
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Ruby
    //--------------------------------------------------------------//

    /// The ruby a run belongs to, whether it is one of the word's own runs or
    /// one of the reading's
    private func ruby(containing runId: Int) -> STRuby? {
        guard let id = rubyIndex.id(containing: runId) else { return nil }
        return context.rubies[id]
    }

    /// How far the readings on a line reach past the words they are set over.
    ///
    /// A reading is set over the word rather than beside it, so it lengthens
    /// the line only by what it cannot fit above. A line is as long as its
    /// words, unless a reading is wider than the word it belongs to: the
    /// layout then sets the word in from the edge to make room, and the line
    /// is as long as the reading.
    ///
    /// Counted for the readings that begin on this line. A reading is never
    /// split from its word, so the pair is always on the one line.
    private func rubyOverhang(runIdRange: Range<Int>) -> CGFloat {
        // Nothing to look for in a text that carries no reading
        guard !rubyIndex.isEmpty else { return 0 }

        // Measure along the way the line runs
        func length(of run: STRun) -> CGFloat {
            isVertical ? run.frame.height : run.frame.width
        }

        // Add up what each reading that begins on this line reaches past its
        // word
        var overhang: CGFloat = 0
        for runId in runIdRange {
            // Check the reading begins here
            guard let ruby = ruby(containing: runId), ruby.rtcRunIdRange.lowerBound == runId else { continue }

            // Measure the word and the reading
            var baseLength: CGFloat = 0
            for i in ruby.rbcRunIdRange where runIdRange.contains(i) {
                baseLength += length(of: context.runs[i])
            }
            var readingLength: CGFloat = 0
            for i in ruby.rtcRunIdRange where runIdRange.contains(i) {
                readingLength += length(of: context.runs[i])
            }

            // A reading that fits above the word adds nothing
            overhang += max(0, readingLength - baseLength)
        }

        return overhang
    }

    //--------------------------------------------------------------//
    // MARK: - Ellipsis
    //--------------------------------------------------------------//

    /// Where a glyph begins, along the way the lines run
    private func runStart(_ run: STRun) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.minX
        case .tbRl: return run.frame.minY
        }
    }

    /// Where a glyph ends, along the way the lines run
    private func runEnd(_ run: STRun) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.maxX
        case .tbRl: return run.frame.maxY
        }
    }

    /// How far the mark may reach: the end of the room the text is drawn in,
    /// along the way the lines run
    private var ellipsisLimit: CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return context.renderSize.width
        case .tbRl: return context.renderSize.height
        }
    }

    /// Where the mark set in place of a glyph would end
    private func ellipsisEnd(of run: STRun, advance: CGFloat) -> CGFloat {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.minX + advance
        case .tbRl: return run.frame.minY + advance
        }
    }

    /// Whether a glyph is drawn wholly inside the room, along the way the
    /// lines run. A glyph that is only partly in it is cut through by the edge
    private func isInsideRoom(_ run: STRun) -> Bool {
        // Switch by direction
        switch context.direction {
        case .lrTb: return run.frame.maxX <= ellipsisLimit
        case .tbRl: return run.frame.maxY <= ellipsisLimit
        }
    }

    /// Sets the mark that says the text goes on, in place of the last glyphs
    /// shown.
    ///
    /// The mark is a glyph of its own, and a wider one than most of those it
    /// stands in for: set in place of a single narrow glyph it would be drawn
    /// past the end of the line and cut off there. The glyphs at the end of
    /// the line are given up one by one until the room they leave takes it
    private func applyEllipsis(lastShownRunId: Int) {
        // Check whether anything is to be marked
        guard context.isShownEllipsis else { return }
        guard lastShownRunId >= 0, lastShownRunId < context.runs.count else { return }

        // The line the text stops on. The mark says that line goes on, and
        // moving it to the line before would say it of the wrong one
        let line = context.runs[lastShownRunId].line

        // Find the glyph the mark is set in place of, before anything is given
        // up: a line with nowhere to put the mark keeps the words it has,
        // which is better than a line left with nothing on it at all
        var runId = lastShownRunId
        var markRunId: Int?
        while runId >= 0, context.runs[runId].line == line {
            // A reading is passed over for the text it is set above. The mark
            // stands in for a glyph of the line, in the size the line is set
            // in: set on a reading it would be drawn small and above the line,
            // where it reads as a reading of the word below rather than as the
            // text going on
            if let ruby = ruby(containing: runId), ruby.rtcRunIdRange.contains(runId) {
                runId = ruby.rbcRunIdRange.upperBound - 1
                continue
            }

            // Check the mark fits where that glyph is set. The room, rather
            // than the width of what is given up: a line can be set past the
            // end of the room it was given — a word with nowhere to break, a
            // mark hung past the edge — and a mark put where that glyph was
            // would be drawn outside the room and cut off by it
            let candidate = context.runs[runId]
            let ellipsisAdvance = context.fontManager.ellipsisAdvance(
                fontId: candidate.fontId,
                size: context.adjustFontSize * candidate.fontScale,
                direction: context.direction
            )
            if ellipsisEnd(of: candidate, advance: ellipsisAdvance) <= ellipsisLimit {
                markRunId = runId
                break
            }

            // Look further back
            runId -= 1
        }

        // For nowhere to put the mark, the line stands as it is
        guard let markRunId = markRunId else { return }

        // The reading of a word the mark cuts into is not given up with the
        // rest: it is set over the word as a whole, above the line, and what
        // of it falls in the room reads as much as the text under it does. It
        // is held to the room on its own, below
        let markRuby = ruby(containing: markRunId)

        // Give up the glyphs the mark stands in for. There may be none: the
        // mark can stand in for the last glyph of the line and no more
        if markRunId < lastShownRunId {
            for i in (markRunId + 1) ... lastShownRunId
                where context.runs[i].line == line
                    && !(markRuby?.rtcRunIdRange.contains(i) ?? false)
            {
                context.runs[i].visibility = .invisible
            }
        }

        // Set what is left of the word's reading over what is left of the word
        if let ruby = markRuby {
            for i in ruby.rbcRunIdRange where i > markRunId {
                context.runs[i].visibility = .invisible
            }
            shiftEllipsisRuby(ruby, markRunId: markRunId)
        }

        // Set the mark
        context.runs[markRunId].visibility = .ellipsis
    }

    /// Sets a reading over what is left of the word it belongs to.
    ///
    /// A reading is set over the whole of a word, and a word the mark has cut
    /// into is no longer the word it was set over: left where it was, the
    /// reading stands over the glyphs that went — past the mark, and as often
    /// as not outside the room altogether, where none of it is read at all.
    /// Moved over the text still shown, it goes on reading for it, as far as
    /// the room takes it
    private func shiftEllipsisRuby(_ ruby: STRuby, markRunId: Int) {
        // Get what is left of the word. The mark is not part of it: it stands
        // for what went, and a reading set over it would read for nothing
        let shownRbcIds = ruby.rbcRunIdRange.filter { $0 < markRunId }
        guard let firstRbcId = shownRbcIds.first, let lastRbcId = shownRbcIds.last else {
            // Nothing of the word is left, so neither is its reading
            for i in ruby.rtcRunIdRange { context.runs[i].visibility = .invisible }
            return
        }

        // Measure the word and its reading along the way the line runs
        let wordStart = runStart(context.runs[firstRbcId])
        let wordEnd = runEnd(context.runs[lastRbcId])
        var rtcStart: CGFloat = .greatestFiniteMagnitude
        var rtcEnd: CGFloat = -.greatestFiniteMagnitude
        for i in ruby.rtcRunIdRange {
            rtcStart = min(rtcStart, runStart(context.runs[i]))
            rtcEnd = max(rtcEnd, runEnd(context.runs[i]))
        }
        guard rtcStart < .greatestFiniteMagnitude else { return }

        // Set it over the middle of what is left where it fits, and from the
        // beginning of it where it does not: a reading with less room than it
        // needs is read from its start, as the text is
        let word = wordEnd - wordStart
        let reading = rtcEnd - rtcStart
        let shift = (reading <= word ? wordStart + (word - reading) * 0.5 : wordStart) - rtcStart

        // Move the reading, and give up what the room does not take
        for i in ruby.rtcRunIdRange {
            switch context.direction {
            case .lrTb:
                context.runs[i].position.x += shift
                context.runs[i].frame = context.runs[i].frame.shift(dx: shift, dy: 0)
            case .tbRl:
                context.runs[i].position.y += shift
                context.runs[i].frame = context.runs[i].frame.shift(dx: 0, dy: shift)
            }
            context.runs[i].visibility = isInsideRoom(context.runs[i]) ? .visible : .invisible
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Layout
    //--------------------------------------------------------------//

    public func layout() {
        // Notify it
        NotificationCenter.default.post(name: Self.willLayout, object: self)

        // Update layout version
        context.layoutVersion += 1

        // Initialize
        emAscent = context.fontManager.primaryAscent(size: context.adjustFontSize)
        context.lineCount = 0
        hangingOverhang = 0
        rubyIndex = context.rubies.isEmpty
            ? .empty
            : STRunRangeIndex(rubies: context.rubies, runCount: context.runs.count)

        // Set the paragraphs into lines, one after another
        let room = lineRoom()
        let paragraphLayouter = STParagraphLayouter(
            context: context,
            rubyIndex: rubyIndex,
            emAscent: emAscent,
            lineRoom: { _, _, _ in room }
        )
        for runIdRange in paragraphRanges() {
            paragraphLayouter.layout(runIdRange: runIdRange)
        }
        hangingOverhang = paragraphLayouter.hangingOverhang

        // Increment line count
        context.lineCount += 1

        // Gather the lines
        collectLineBoxes(rooms: paragraphLayouter.rooms)

        // Post layout
        postLayout()

        // Keep the lines
        context.lineBoxes = lineBoxes

        // Notify it
        NotificationCenter.default.post(name: Self.didLayout, object: self)
    }
}

extension CGRect {
    func shift(dx: CGFloat, dy: CGFloat) -> CGRect {
        // Shift itself
        return .init(x: minX + dx, y: minY + dy, width: width, height: height)
    }
}
