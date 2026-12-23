/*
STParagraphLayouter.swift

Author: Makoto Kinoshita (mkino@hmdt.jp)

Copyright 2024 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif

/// A place beside the lines the text is kept out of: a figure it runs
/// around, and the margin round it, in the lines' own terms
struct STExclusion {
    var side: STFloatSide
    var inlineStart: CGFloat
    var inlineEnd: CGFloat
    var blockStart: CGFloat
    var blockEnd: CGFloat

    /// Whether it reaches over the lines between two places across them
    func overlaps(blockStart start: CGFloat, blockEnd end: CGFloat) -> Bool {
        blockStart < end - 0.001 && blockEnd > start + 0.001
    }
}

/// Sets the runs of a paragraph into lines.
///
/// A paragraph is the runs up to and including a newline, or to the end of
/// the text. This is where a line is filled and broken: the kinsoku, the
/// punctuation that gives up half its width, the readings set over their
/// words. What happens to the lines once they are all set — where the block
/// of them stands, how each is aligned — is `STLayout`'s.
///
/// The way through the text is kept in the line's own terms. `inline` is how
/// far along the line the next run goes, `block` how far the line is from the
/// edge the lines begin at. Only a run is set in the page's terms, since a
/// glyph turned on its side or set upright is a glyph of the page. One
/// layouter takes every paragraph of a text in turn, and the lines go on from
/// one paragraph to the next
final class STParagraphLayouter {
    // Context
    let context: STContext

    /// The readings, by the runs of their words and of themselves
    let rubyIndex: STRunRangeIndex

    /// The ascent the line's em box is measured from
    let emAscent: CGFloat

    /// What room a line is given, by the number of the line and where its em
    /// box stands across the lines
    let lineRoom: (_ line: Int, _ blockStart: CGFloat, _ blockSize: CGFloat) -> STLineRoom

    /// The room each line was given, by line
    private(set) var rooms = [STLineRoom]()

    /// How many line pitches were left empty before each line, all told:
    /// the line is set that many pitches further on than its number says
    private(set) var lineSkips = [Int]()

    /// How each line is aligned in its room
    private(set) var lineAligns = [STTextAlign]()

    /// How many line pitches have been left empty so far
    private(set) var skippedLines = 0

    /// The places beside the lines the text is kept out of: the figures it
    /// runs around. Laid down by `STLayout` as it comes to them
    var exclusions = [STExclusion]()

    /// How many line pitches the line just begun was moved on by, for a
    /// figure that left it no room
    private var exclusionSkip = 0

    /// How the paragraph being set is set in its room: how far in from
    /// either end, and how much further its first line begins
    private var roomInset: (start: CGFloat, end: CGFloat) = (0, 0)
    private var firstLineIndent: CGFloat = 0
    private var textAlign: STTextAlign
    private var isAtParagraphStart = false

    /// How far a punctuation mark hung at the end of a line reaches past it,
    /// for the fixed width layout. Zero when nothing hangs
    private(set) var hangingOverhang: CGFloat = 0

    // Current run
    private var runId: Int = 0
    private var lineStartRunId: Int = 0

    // Where the next run goes, along the line and across the lines
    private var inline: CGFloat = 0
    private var block: CGFloat = 0

    // How far the digits set side by side in a column have come across it,
    // for tate chu yoko
    private var tateChuYokoOffset: CGFloat = 0

    // The room of the line being set
    private var room = STLineRoom(start: 0, end: 0)

    private let isVertical: Bool

    /// Whether the text has any figure it runs around
    private let hasFloats: Bool

    //--------------------------------------------------------------//
    // MARK: - Initialize
    //--------------------------------------------------------------//

    init(
        context: STContext,
        rubyIndex: STRunRangeIndex,
        emAscent: CGFloat,
        lineRoom: @escaping (_ line: Int, _ blockStart: CGFloat, _ blockSize: CGFloat) -> STLineRoom
    ) {
        self.context = context
        self.rubyIndex = rubyIndex
        self.emAscent = emAscent
        self.lineRoom = lineRoom
        self.isVertical = context.direction == .tbRl
        self.hasFloats = !context.floats.isEmpty
        self.textAlign = context.textAlign

        // Begin the first line
        beginLine()
    }

    //--------------------------------------------------------------//
    // MARK: - Page
    //--------------------------------------------------------------//

    // Where the next run goes, in the terms of the page. Lines going down the
    // page follow one another to the left, so the further a line is from the
    // edge they begin at, the further left it is
    private var x: CGFloat { isVertical ? -block + tateChuYokoOffset : inline }
    private var y: CGFloat { isVertical ? inline : block }

    /// How long a run is set, along the line
    private func inlineLength(of frame: CGRect) -> CGFloat {
        isVertical ? frame.height : frame.width
    }

    /// Moves a run along the line
    private func shiftAlongLine(runId: Int, by delta: CGFloat) {
        if isVertical {
            context.runs[runId].position.y += delta
            context.runs[runId].frame.origin.y += delta
        }
        else {
            context.runs[runId].position.x += delta
            context.runs[runId].frame.origin.x += delta
        }
    }

    /// Makes a run take so long a part of the line
    private func setInlineLength(runId: Int, _ length: CGFloat) {
        if isVertical {
            context.runs[runId].frame.size.height = length
        }
        else {
            context.runs[runId].frame.size.width = length
        }
    }

    /// Half the em a punctuation mark gives up, along the line. Across the
    /// page it is half of the glyph's own width, down it half of the em box,
    /// which every glyph down a column is sent on by
    private func halfEm(of run: STRun) -> CGFloat {
        isVertical ? context.adjustFontSize * run.fontScale * 0.5 : run.advance.width * 0.5
    }

    /// Where a run sits across the line, against where the text around it
    /// sits.
    ///
    /// Going across, the distance its baseline is raised or lowered: a
    /// superscript goes up and a subscript down, and anything else stays on
    /// the line's baseline, however small it is set. Going down, the distance
    /// from the left of the line's em box to the left of its own, which is
    /// smaller where the run is set smaller: it is centred in the line, a
    /// superscript is put to the right, where the readings go, and a
    /// subscript to the left
    private func crossLineOffset(of run: STRun) -> CGFloat {
        // Nothing to move
        let verticalPosition = run.styleId == 0
            ? STVerticalPosition.normal
            : context.styles[run.styleId].verticalPosition ?? .normal
        guard run.fontScale != 1 || verticalPosition != .normal else { return 0 }

        let fontSize = context.adjustFontSize
        if isVertical {
            let room = fontSize - fontSize * run.fontScale
            switch verticalPosition {
            case .normal: return room * 0.5
            case .superscript: return room
            case .subscript: return 0
            }
        }
        else {
            switch verticalPosition {
            case .normal: return 0
            case .superscript: return -fontSize * Self.superscriptRise
            case .subscript: return fontSize * Self.subscriptDrop
            }
        }
    }

    /// How far a superscript is raised, and a subscript lowered, going
    /// across, against the size of the text
    static let superscriptRise: CGFloat = 0.35
    static let subscriptDrop: CGFloat = 0.15

    //--------------------------------------------------------------//
    // MARK: - Line
    //--------------------------------------------------------------//

    /// Starts the line `context.lineCount` at the place across the lines the
    /// cursor has come to
    private func beginLine() {
        // Ask what room the line has, and set the paragraph in it. A room
        // never comes out shorter than a character, so that something can
        // always be set in it
        let em = context.adjustFontSize
        exclusionSkip = 0
        while true {
            room = lineRoom(context.lineCount, block, em)
            room.start += roomInset.start
            room.end -= roomInset.end

            // Keep out of the figures beside the line. A line they leave
            // less than a character is passed over, for the one after it
            if !exclusions.isEmpty {
                var isNarrowed = false
                for exclusion in exclusions where exclusion.overlaps(blockStart: block, blockEnd: block + em) {
                    isNarrowed = true
                    switch exclusion.side {
                    case .start: room.start = max(room.start, exclusion.inlineEnd)
                    case .end: room.end = min(room.end, exclusion.inlineStart)
                    }
                }
                if isNarrowed, room.end - room.start < em, exclusionSkip < Self.maxExclusionSkip {
                    block += context.adjustLineHeight
                    skippedLines += 1
                    exclusionSkip += 1
                    continue
                }
            }
            break
        }
        room.start += isAtParagraphStart ? firstLineIndent : 0
        room.end = max(room.end, room.start + em)
        rooms.append(room)
        lineSkips.append(skippedLines)
        lineAligns.append(textAlign)

        // Go to its start
        inline = room.start
        tateChuYokoOffset = 0
    }

    /// Begins a paragraph on the line that has just begun, and has nothing on
    /// it yet: that many line pitches further on, and in the room the
    /// paragraph is set in
    func beginParagraph(
        roomInset: (start: CGFloat, end: CGFloat),
        firstLineIndent: CGFloat,
        textAlign: STTextAlign,
        skipLines: Int
    ) {
        // Take back the line as it was begun, and where it was moved on to
        rooms.removeLast()
        lineSkips.removeLast()
        lineAligns.removeLast()
        block -= CGFloat(exclusionSkip) * context.adjustLineHeight
        skippedLines -= exclusionSkip
        exclusionSkip = 0

        // And begin it again
        block += CGFloat(skipLines) * context.adjustLineHeight
        skippedLines += skipLines
        self.roomInset = roomInset
        self.firstLineIndent = firstLineIndent
        self.textAlign = textAlign
        isAtParagraphStart = true
        beginLine()
        isAtParagraphStart = false
    }

    /// Where the next line would begin across the lines, against the first,
    /// before the figures beside it are kept out of: the line begun after a
    /// paragraph, which the next block begins again
    var nextLineBlock: CGFloat { block - CGFloat(exclusionSkip) * context.adjustLineHeight }

    /// Where the line being set begins across the lines
    var currentLineBlock: CGFloat { block }

    /// How many lines a line is moved on by at most, for figures beside it
    static let maxExclusionSkip = 1000

    /// Goes on to the next line across the lines
    private func advanceLine(lineStartRunId: Int) {
        block += context.adjustLineHeight
        context.lineCount += 1
        self.lineStartRunId = lineStartRunId
        beginLine()
    }

    //--------------------------------------------------------------//
    // MARK: - Run
    //--------------------------------------------------------------//

    private func layoutRunLrTb() {
        // Get local reference to current run
        var currentRun = context.runs[runId]
        let x = self.x
        let y = self.y

        // Set line
        currentRun.line = context.lineCount

        // For new line
        if currentRun.isNewline {
            // Layout run with 0 width
            currentRun.position = .init(x: x, y: y)
            currentRun.frame = .init(
                x: x,
                y: y - context.fontManager.ascent(fontId: currentRun.fontId, size: context.adjustFontSize),
                width: 0,
                height: context.fontSize)
        }
        // For an attachment, as long as it is, in the line's em box. Where it
        // is drawn in that box is the context's to say - see
        // STContext.rect(of:)
        else if currentRun.flags.contains(.attachment) {
            currentRun.position = .init(x: x, y: y)
            currentRun.frame = .init(
                x: x,
                y: y - emAscent,
                width: currentRun.flags.contains(.blockAttachment) ? room.length : currentRun.advance.width,
                height: context.adjustFontSize)
        }
        // For other
        else {
            // Cache frequently accessed values
            let advanceWidth = currentRun.advance.width
            let punctuation = currentRun.punctuation

            // Decide position x and frame width
            var posX: CGFloat = x
            var width: CGFloat = advanceWidth
            if context.isFixedWidth {
                posX += (context.fontSize - width) * 0.5
                width = context.fontSize
            }
            else {
                switch context.punctuationMode {
                case .whole:
                    // Do nothing
                    break
                case .half:
                    // Set position x and frame
                    switch punctuation {
                    case .whole:
                        break
                    case .firstHalf:
                        width = advanceWidth * 0.5
                    case .secondHalf:
                        posX = x - advanceWidth * 0.5
                        width = advanceWidth * 0.5
                    case .quarter:
                        posX = x - advanceWidth * 0.25
                        width = advanceWidth * 0.5
                    }
                case .stone:
                    // Check with prev run.
                    //
                    // Only within the line. The run before the first one of a line
                    // sits on the line above, where it is no neighbour: squeezing
                    // against it here and then again in goNextLine(), which has its
                    // own rule for an opening bracket at the start of a line, pulls
                    // the line half an em too far left. It then ends short of the
                    // measure, and the bracket is drawn half outside the block.
                    if runId > lineStartRunId {
                        let prevPunctuation = context.runs[runId - 1].punctuation
                        // For first half and second half, like '」「'
                        if prevPunctuation == .firstHalf && punctuation == .secondHalf {
                            posX = x - advanceWidth * 0.5
                            width = advanceWidth * 0.5
                        }
                        // For second half and second half, like '「「'
                        else if prevPunctuation == .secondHalf && punctuation == .secondHalf {
                            posX = x - advanceWidth * 0.5
                            width = advanceWidth * 0.5
                        }
                        // For quater and second half, like '・「'
                        else if prevPunctuation == .quarter && punctuation == .secondHalf {
                            posX = x - advanceWidth * 0.5
                            width = advanceWidth * 0.5
                        }
                    }

                    // Check with next run
                    if runId + 1 < context.runs.count {
                        let nextPunctuation = context.runs[runId + 1].punctuation
                        // For first half and first half, like '。」'
                        if punctuation == .firstHalf && nextPunctuation == .firstHalf {
                            width = advanceWidth * 0.5
                        }
                        // For first half and quarter, like '」・'
                        else if punctuation == .firstHalf && nextPunctuation == .quarter {
                            width = advanceWidth * 0.5
                        }
                    }
                }
            }

            // Layout run
            if context.fontManager.needsToFlip(fontId: currentRun.fontId, glyph: currentRun.glyph) {
                // An emoji is drawn from its own font at its own scale, so neither
                // its advance nor its bounding box matches the text around it, and
                // its ascent reaches far above the baseline - AppleColorEmoji sets
                // it at about 1.25 em. Measuring its frame from that ascent puts
                // the frame where the glyph is not: the ink lands lower and taller
                // than the frame says, the line's runs no longer share a box, and
                // the box the line occupies spills into the next one.
                //
                // Give it the line's em box instead, and centre its ink in it, the
                // way the vertical layout already does. The flipped draw path puts
                // the ink at
                // [position.y - boundingRect.maxY - boundingRect.height,
                //  position.y - boundingRect.maxY], hence the y below.
                let boundingRect = currentRun.boundingRect
                let emTop = y - emAscent
                let inkTop = emTop + (context.adjustFontSize - boundingRect.height) * 0.5
                currentRun.position = .init(
                    x: posX,
                    y: inkTop + boundingRect.height + boundingRect.maxY + crossLineOffset(of: currentRun))
                currentRun.frame = .init(
                    x: x,
                    y: emTop,
                    width: width,
                    height: context.adjustFontSize)
            }
            else {
                // On the baseline, raised or lowered where it is a superscript
                // or a subscript. The frame stays the line's, whatever size
                // the glyph is set at, so that what is drawn along the line
                // and what is picked from it lines up with the rest
                currentRun.position = .init(x: posX, y: y + crossLineOffset(of: currentRun))
                currentRun.frame = .init(
                    x: x,
                    y: y - context.fontManager.ascent(fontId: currentRun.fontId, size: context.adjustFontSize),
                    width: width,
                    height: context.adjustFontSize * context.fontManager.fontScale(fontId: currentRun.fontId))
            }
        }

        // Update the run in the array
        context.runs[runId] = currentRun
    }

    private func layoutRunTbRl() {
        // Get local reference to current run
        var currentRun = context.runs[runId]
        let x = self.x
        let y = self.y

        // Set line
        currentRun.line = context.lineCount

        // For new line
        if currentRun.isNewline {
            // Layout run with 0 height
            currentRun.position = .init(
                x: x,
                y: y + context.adjustFontSize - context.fontManager.descent(fontId: currentRun.fontId, size: context.adjustFontSize))
            currentRun.frame = .init(
                x: x,
                y: y,
                width: context.fontSize,
                height: 0)
        }
        // For an attachment, set upright whatever it is: as long along the
        // line as it is high, in the line's em box
        else if currentRun.flags.contains(.attachment) {
            currentRun.position = .init(x: x, y: y)
            currentRun.frame = .init(
                x: x,
                y: y,
                width: context.adjustFontSize,
                height: currentRun.flags.contains(.blockAttachment) ? room.length : currentRun.advance.height)
        }
        // For clockwise
        else if context.isClockwise(run: currentRun) {
            // Cache frequently accessed values
            let advanceWidth = currentRun.advance.width

            // Layout run in clockwise
            var posY = y
            var height = advanceWidth
            if context.isFixedWidth {
                posY += (context.fontSize - advanceWidth) * 0.5
                height = context.fontSize
            }

            let fontSize = context.adjustFontSize * currentRun.fontScale
            currentRun.position = .init(
                x: x + crossLineOffset(of: currentRun) + context.fontManager.descent(fontId: currentRun.fontId, size: fontSize),
                y: posY)
            currentRun.frame = .init(
                x: x,
                y: y,
                width: context.adjustFontSize,
                height: height)
        }
        // For not clockwise
        else {
            // Cache frequently accessed values
            let punctuation = currentRun.punctuation
            let fontId = currentRun.fontId
            // The size the run is set at, which is the text's unless the
            // run was set smaller
            let adjustFontSize = context.adjustFontSize * currentRun.fontScale

            // Decide position y and frame height
            var posY = y + adjustFontSize - context.fontManager.descent(fontId: fontId, size: adjustFontSize)
            var height = adjustFontSize
            switch context.punctuationMode {
            case .whole:
                // Do nothing
                break
            case .half:
                // Set position y and frame
                switch punctuation {
                case .whole:
                    break
                case .firstHalf:
                    height = adjustFontSize * 0.5
                case .secondHalf:
                    posY -= adjustFontSize * 0.5
                    height = adjustFontSize * 0.5
                case .quarter:
                    posY -= adjustFontSize * 0.25
                    height = adjustFontSize * 0.5
                }
            case .stone:
                // Check with prev run. Only within the line - see layoutRunLrTb.
                if runId > lineStartRunId {
                    let prevPunctuation = context.runs[runId - 1].punctuation
                    // For first half and second half, like '」「'
                    if prevPunctuation == .firstHalf && punctuation == .secondHalf {
                        posY -= adjustFontSize * 0.5
                        height = adjustFontSize * 0.5
                    }
                    // For second half and second half, like '「「'
                    else if prevPunctuation == .secondHalf && punctuation == .secondHalf {
                        posY -= adjustFontSize * 0.5
                        height = adjustFontSize * 0.5
                    }
                    // For quater and second half, like '・「'
                    else if prevPunctuation == .quarter && punctuation == .secondHalf {
                        posY -= adjustFontSize * 0.5
                        height = adjustFontSize * 0.5
                    }
                }

                // Check with next run
                if runId + 1 < context.runs.count {
                    let nextPunctuation = context.runs[runId + 1].punctuation
                    // For first half and first half, like '。」'
                    if punctuation == .firstHalf && nextPunctuation == .firstHalf {
                        height = adjustFontSize * 0.5
                    }
                    // For first half and quarter, like '」・'
                    else if punctuation == .firstHalf && nextPunctuation == .quarter {
                        height = adjustFontSize * 0.5
                    }
                }
            }

            // Layout run
            if context.fontManager.needsToFlip(fontId: fontId, glyph: currentRun.glyph) {
                // An emoji is drawn from its own font at its own scale, so neither
                // its advance nor its bounding box matches the text around it and
                // putting it on the baseline would leave it off the grid. Centre
                // its bounding box in the em box instead, on both axes.
                // The flipped draw path puts the ink at
                // [position.y - boundingRect.maxY - boundingRect.height,
                //  position.y - boundingRect.maxY], hence the y below.
                let boundingRect = currentRun.boundingRect
                currentRun.position = .init(
                    x: x + (context.adjustFontSize - currentRun.advance.width) * 0.5,
                    y: y + (adjustFontSize + boundingRect.height) * 0.5 + boundingRect.maxY)
            }
            else {
                currentRun.position = .init(
                    x: x + crossLineOffset(of: currentRun),
                    y: posY)
            }

            // The frame is as wide as the line's em box, whatever size the
            // glyph is set at - see layoutRunLrTb(). The digits set side by
            // side across the column take their own advances, as the next of
            // them is put past this one's frame (goNextChar) and the whole
            // is centred by their advances (STLayout.applyTateChuYokoTbRl)
            let takesAdvance = currentRun.fontScale == 1 || context.isTateChuYoko(run: currentRun)
            currentRun.frame = .init(
                x: x,
                y: y,
                width: takesAdvance ? currentRun.advance.width : context.adjustFontSize,
                height: height)
        }

        // Update the run in the array
        context.runs[runId] = currentRun
    }

    /// Sets a figure the text runs around on the line it is put beside, as
    /// long as nothing
    private func setFloatRun() {
        var run = context.runs[runId]
        run.line = context.lineCount
        run.position = .init(x: x, y: y)
        run.frame = .init(x: x, y: isVertical ? y : y - emAscent, width: 0, height: 0)
        context.runs[runId] = run
    }

    private func layoutRun() {
        // Switch by direction
        if isVertical {
            layoutRunTbRl()
        }
        else {
            layoutRunLrTb()
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Char and line
    //--------------------------------------------------------------//

    /// How far past the end of the room a character may come and still be
    /// in the line. The lengths are added one character at a time, and a
    /// line exactly as long as the room, as a table column made as long as
    /// its text is, comes out a hair longer
    static let fitTolerance: CGFloat = 0.001

    private func goNextLine() {
        // Process kinsoku
        processNotEndingAndStarting()

        // For not fixed width, in stone mode
        if !context.isFixedWidth, context.punctuationMode == .stone {
            // For second half begin run, like '「'
            if context.runs[lineStartRunId].punctuation == .secondHalf {
                // Pull the line back by the half the bracket gives up. The
                // bracket's glyph is drawn half outside its cell, and the cell
                // itself stays where the line begins, half as long
                let delta = halfEm(of: context.runs[lineStartRunId])
                if isVertical {
                    context.runs[lineStartRunId].position.y -= delta
                }
                else {
                    context.runs[lineStartRunId].position.x -= delta
                }
                setInlineLength(runId: lineStartRunId, delta)

                // Shift rest runs
                if lineStartRunId + 1 < runId {
                    for runId in lineStartRunId + 1 ..< runId + 1 {
                        shiftAlongLine(runId: runId, by: -delta)
                    }
                }
            }

            // For first half end run, link '。'
            if context.runs[runId].punctuation == .firstHalf {
                // Set frame
                setInlineLength(runId: runId, halfEm(of: context.runs[runId]))
            }
        }

        // Go next line
        advanceLine(lineStartRunId: runId + 1)
    }

    private func goNextChar() {
        // Cache current run reference
        let currentRun = context.runs[runId]

        // Check tate chu yoko
        if isVertical, context.isTateChuYoko(run: currentRun) {
            // For not last. The digits of a token are set side by side across
            // the column, and the column goes on only after the last of them
            guard context.isLastInToken(run: currentRun) else {
                tateChuYokoOffset += currentRun.frame.width
                return
            }

            // Back to the column
            tateChuYokoOffset = 0
        }

        // Move position
        if context.isFixedWidth {
            inline += context.fontSize
        }
        else {
            inline += inlineLength(of: currentRun.frame)
        }

        // Check next run
        if runId + 1 < context.runs.count {
            // Cache current and next run data
            let tokenId = currentRun.tokenId
            let nextRun = context.runs[runId + 1]
            let nextTokenId = nextRun.tokenId

            // Check with token advance
            if tokenId != nextTokenId {
                if inline + context.advance(token: context.tokens[nextTokenId]) > room.end + Self.fitTolerance {
                    // Go next line
                    goNextLine()
                }
            }
            // Check with run advance. Down a column a glyph is sent on by its
            // em box rather than by its advance
            else {
                let nextLength = isVertical ? context.adjustFontSize * nextRun.fontScale : nextRun.advance.width
                if inline + nextLength > room.end + Self.fitTolerance {
                    // Go next line
                    goNextLine()
                }
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Process kinshoku
    //--------------------------------------------------------------//

    private func processNotEndingAndStartingForHanging() {
        // For new line
        guard !context.runs[runId].isNewline else { return }

        // Decide next line start run
        var nextStartRun: STRun?
        if runId < context.runs.count {
            if runId + 1 < context.runs.count {
                nextStartRun = context.runs[runId + 1]
            }
        }

        // For hanging
        if let run = nextStartRun, run.flags.contains(.hanging) {
            // Increment run ID
            runId += 1

            // Layout run
            layoutRun()

            // Let the hanging run be drawn past the end of the line. The render
            // size is left alone: it is what the following lines break at, and
            // growing it for every hanging run let them take more characters as
            // the text went on, out of the grid of the manuscript paper
            hangingOverhang = context.fontSize * 0.25
        }
    }

    private func processNotEndingAndStarting() {
        // Check features
        guard !context.isFixedWidth else {
            processNotEndingAndStartingForHanging()
            return
        }
        guard context.isKinsokuAvailable else { return }

        // For new line
        guard !context.runs[runId].isNewline else { return }

        // Declare closure for decrease run ID
        let decreaseRunId: (() -> Void) = {
            // Get token at prev run ID
            let tokenId = self.context.runs[self.runId - 1].tokenId
            let token = self.context.tokens[tokenId]

            // Decrease run ID
            self.runId = token.runIdRange.lowerBound - 1
            if self.runId < self.lineStartRunId {
                self.runId = self.lineStartRunId
            }
        }

        // Process not ending and stataring
        while runId > lineStartRunId {
            // Decide line end and next line start run
            var endRun: STRun?
            var nextStartRun: STRun?
            if runId < context.runs.count {
                endRun = context.runs[runId]
                if runId + 1 < context.runs.count {
                    nextStartRun = context.runs[runId + 1]
                }
            }

            // For not ending or starting
            if let run = endRun, run.flags.contains(.notEnding) {
                // Decrease run ID
                decreaseRunId()
                continue
            }

            // For not starting
            if let run = nextStartRun, run.flags.contains(.notStarting) {
                // Decrease run ID
                decreaseRunId()
                continue
            }

            break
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

    /// The ruby whose word begins at a run
    private func ruby(startingAt runId: Int) -> STRuby? {
        guard let ruby = ruby(containing: runId), ruby.rbcRunIdRange.lowerBound == runId else { return nil }
        return ruby
    }

    /// Takes the layout back to the start of a ruby where it is about to begin
    /// in the middle of one.
    ///
    /// A reading and the word it is set over are laid out together, by the
    /// word: the reading is never laid out on its own. Laying out can begin
    /// part way through a ruby all the same — a line broken and then laid
    /// again begins wherever the break left it — and the reading would then
    /// be set as ordinary text, in the line beside the word instead of over it
    private func rewindToRuby() {
        // Check the run
        guard let ruby = ruby(containing: runId) else { return }
        guard runId != ruby.rbcRunIdRange.lowerBound else { return }

        // Take it back to the word
        runId = ruby.rbcRunIdRange.lowerBound
    }

    /// Moves to the next line because a reading will not fit on this one.
    ///
    /// Not `goNextLine()`, which is the end of a line reached by setting text
    /// into it: that one works the kinsoku over the run it stopped at and
    /// takes the next line to begin after it. Nothing has been set here. The
    /// line is left as it stands and the ruby begins the next one
    private func goNextLineForRuby() {
        advanceLine(lineStartRunId: runId)
    }

    /// Sets a reading over the word it belongs to, going across the page.
    ///
    /// The word and the reading are each set as a run of their own glyphs and
    /// the wider of the two decides how much room the pair takes; the narrower
    /// is centred in it. A reading is never broken away from its word, so the
    /// pair is carried to the next line whole.
    private func applyRubyLrTb(_ ruby: STRuby) {
        // Calculate rbc width
        var rbcWidth: CGFloat = 0
        for i in ruby.rbcRunIdRange {
            rbcWidth += context.runs[i].advance.width
        }

        // Calculate rtc width
        var rtcWidth: CGFloat = 0
        for i in ruby.rtcRunIdRange {
            rtcWidth += context.runs[i].advance.width
        }

        // Ruby width is the larger of the two (don't break inside ruby)
        let rubyWidth = max(rbcWidth, rtcWidth)

        // Wrap to next line first if ruby would exceed line end
        if inline + rubyWidth > room.end, runId > lineStartRunId {
            goNextLineForRuby()
        }
        let x = self.x
        let y = self.y

        // Layout rbc runs as normal text, centered within rubyWidth
        var rbcX = x + (rubyWidth - rbcWidth) * 0.5
        var rbcTotalHeight: CGFloat = 0
        for i in ruby.rbcRunIdRange {
            var run = context.runs[i]
            run.line = context.lineCount
            let runFontSize = context.adjustFontSize * run.fontScale
            let ascent = context.fontManager.ascent(fontId: run.fontId, size: runFontSize)
            run.position = .init(x: rbcX, y: y)
            run.frame = .init(
                x: rbcX,
                y: y - ascent,
                width: run.advance.width,
                height: runFontSize * context.fontManager.fontScale(fontId: run.fontId)
            )
            context.runs[i] = run
            rbcX += run.advance.width
            rbcTotalHeight += run.frame.height
        }
        let rbcHeight = rbcTotalHeight / CGFloat(ruby.rbcRunIdRange.count)

        // Layout rtc runs above rbc, centered within rubyWidth
        var rtcX = x + (rubyWidth - rtcWidth) * 0.5
        for i in ruby.rtcRunIdRange {
            var run = context.runs[i]
            run.line = context.lineCount
            let runFontSize = context.adjustFontSize * run.fontScale
            let ascent = context.fontManager.ascent(fontId: run.fontId, size: runFontSize)
            let rtcBaselineY = y - rbcHeight + context.fontManager.descent(fontId: run.fontId, size: runFontSize)
            run.position = .init(x: rtcX, y: rtcBaselineY)
            run.frame = .init(
                x: rtcX,
                y: rtcBaselineY - ascent,
                width: run.advance.width,
                height: runFontSize * context.fontManager.fontScale(fontId: run.fontId)
            )
            context.runs[i] = run
            rtcX += run.advance.width
        }

        // Advance past ruby
        inline += rubyWidth
    }

    /// Sets a reading beside the word it belongs to, going down the page.
    private func applyRubyTbRl(_ ruby: STRuby) {
        // Calculate rbc height. Down a column a character is sent on by its em
        // box rather than by the width of its glyph, and a reading is sent on
        // by an em box of its own size.
        var rbcHeight: CGFloat = 0
        for i in ruby.rbcRunIdRange {
            rbcHeight += context.adjustFontSize * context.runs[i].fontScale
        }

        // Calculate rtc height
        var rtcHeight: CGFloat = 0
        for i in ruby.rtcRunIdRange {
            rtcHeight += context.adjustFontSize * context.runs[i].fontScale
        }

        // Ruby height is the larger of the two (don't break inside ruby)
        let rubyHeight = max(rbcHeight, rtcHeight)

        // Wrap to next line first if ruby would exceed line end
        if inline + rubyHeight > room.end, runId > lineStartRunId {
            goNextLineForRuby()
        }
        let x = self.x
        let y = self.y

        // Layout rbc runs as normal text, centered within rubyHeight
        var rbcY = y + (rubyHeight - rbcHeight) * 0.5
        var rbcTotalWidth: CGFloat = 0
        for i in ruby.rbcRunIdRange {
            var run = context.runs[i]
            run.line = context.lineCount
            let runFontSize = context.adjustFontSize * run.fontScale
            let descent = context.fontManager.descent(fontId: run.fontId, size: runFontSize)
            run.position = .init(x: x, y: rbcY + runFontSize - descent)
            run.frame = .init(
                x: x,
                y: rbcY,
                width: run.advance.width,
                height: runFontSize
            )
            context.runs[i] = run
            rbcY += runFontSize
            rbcTotalWidth += run.frame.width
        }
        let rbcWidth = rbcTotalWidth / CGFloat(ruby.rbcRunIdRange.count)

        // Layout rtc runs to the right of rbc, centered within rubyHeight. A
        // column is read down the page and the lines run right to left, so the
        // room beside a column on its right is the gap the line before it left.
        var rtcY = y + (rubyHeight - rtcHeight) * 0.5
        for i in ruby.rtcRunIdRange {
            var run = context.runs[i]
            run.line = context.lineCount
            let runFontSize = context.adjustFontSize * run.fontScale
            let descent = context.fontManager.descent(fontId: run.fontId, size: runFontSize)
            run.position = .init(x: x + rbcWidth, y: rtcY + runFontSize - descent)
            run.frame = .init(
                x: x + rbcWidth,
                y: rtcY,
                width: run.advance.width,
                height: runFontSize
            )
            context.runs[i] = run
            rtcY += runFontSize
        }

        // Advance past ruby
        inline += rubyHeight
    }

    /// Sets the reading whose word begins at the current run, where one does.
    ///
    /// - Returns: whether a ruby began here and was laid out
    private func applyRuby() -> Bool {
        // Nothing to look for in a text that carries no reading, which is most
        // of them
        guard !rubyIndex.isEmpty, let ruby = ruby(startingAt: runId) else { return false }

        // Switch by direction
        if isVertical {
            applyRubyTbRl(ruby)
        }
        else {
            applyRubyLrTb(ruby)
        }

        // Move runId
        runId = ruby.rtcRunIdRange.upperBound

        return true
    }

    //--------------------------------------------------------------//
    // MARK: - Layout
    //--------------------------------------------------------------//

    /// Sets the runs of one paragraph, going on from where the paragraph
    /// before it left the lines
    func layout(runIdRange: Range<Int>) {
        runId = runIdRange.lowerBound

        // Layout
        while runId < runIdRange.upperBound {
            // Begin at the word a reading belongs to, never inside the pair
            rewindToRuby()

            // Set the reading over its word.
            //
            // One reading may be followed straight away by another, in a word
            // where every character carries its own, so where the last one
            // left off is offered to the next rather than being laid out as
            // ordinary text
            if applyRuby() {
                continue
            }
            guard runId < runIdRange.upperBound else { break }

            // A figure the text runs around takes no room in the line. It is
            // put where `STLayout` says
            if hasFloats, context.isFloat(runId: runId) {
                setFloatRun()
                runId += 1
                continue
            }

            // Layout run
            layoutRun()

            // For new line
            if context.runs[runId].isNewline {
                // Get next line
                goNextLine()
            }
            // For other
            else {
                // Go next char
                goNextChar()
            }

            // Increment run ID
            runId += 1
        }
    }
}
