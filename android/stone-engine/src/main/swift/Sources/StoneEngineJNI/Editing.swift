/*
Editing.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import CJNI
#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
import stone_engine

// What a text being edited asks of the engine (StoneTextView.kt).
//
// A plain text without ruby notation is set one run to a character, so a
// place in it is the number of characters (graphemes) before it, and the
// run there. Kotlin edits the text in UTF-16, as Android does, and turns its
// places into characters with the table `characterStarts` hands over.
// Everything is in dp, in the label's own space, after the last layout

/// Where each character of the text set begins, in UTF-16 units, and the
/// length of the whole after the last: a character's place to its offset
@_cdecl("Java_jp_ndc_stone_StoneNative_characterStarts")
public func StoneNative_characterStarts(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong) -> jintArray? {
    let text = label(handle).text ?? ""
    var starts = [Int32]()
    starts.reserveCapacity(text.count + 1)
    var offset: Int32 = 0
    for character in text {
        starts.append(offset)
        offset += Int32(character.utf16.count)
    }
    starts.append(offset)
    return JNI(env: env).intArray(starts)
}

/// The caret at a place, x, y, w, h
@_cdecl("Java_jp_ndc_stone_StoneNative_cursorFrame")
public func StoneNative_cursorFrame(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ index: jint) -> jfloatArray? {
    let context = label(handle).context
    let index = max(0, min(Int(index), context.runs.count))
    return JNI(env: env).floatArray(floats(context.cursorFrame(at: index)))
}

/// The place nearest a point: before the character it is in the first half
/// of, after one it is in the second half of
@_cdecl("Java_jp_ndc_stone_StoneNative_closestIndex")
public func StoneNative_closestIndex(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ x: jfloat, _ y: jfloat) -> jint {
    let context = label(handle).context
    return jint(context.closestRunIndex(to: CGPoint(x: CGFloat(x), y: CGFloat(y))))
}

/// The rectangles a range of characters covers, one to a line, x, y, w, h:
/// a selection's. A line break counts as wide as the caret, so that a
/// selected empty line shows
@_cdecl("Java_jp_ndc_stone_StoneNative_rangeRects")
public func StoneNative_rangeRects(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ start: jint, _ end: jint
) -> jfloatArray? {
    let context = label(handle).context
    let range = max(0, Int(start)) ..< max(Int(start), min(Int(end), context.runs.count))
    var rects = [CGRect]()
    var line = -1
    for index in range {
        let run = context.runs[index]
        var frame = run.frame
        if run.isNewline {
            let caret = context.cursorFrame(at: index)
            frame = context.direction == .lrTb
                ? CGRect(x: frame.minX, y: caret.minY, width: caret.width * 3, height: caret.height)
                : CGRect(x: caret.minX, y: frame.minY, width: caret.width, height: caret.height * 3)
        }
        if run.line == line, let last = rects.last {
            rects[rects.count - 1] = last.union(frame)
        }
        else {
            rects.append(frame)
            line = run.line
        }
    }
    return JNI(env: env).floatArray(rects.flatMap(floats))
}

/// The place a line up or down (lines: -1, 1) from the one given, nearest
/// the point given, across: where the caret goes for an arrow key. Before
/// the first line it is the start, past the last the end
@_cdecl("Java_jp_ndc_stone_StoneNative_indexOnLine")
public func StoneNative_indexOnLine(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ index: jint, _ lines: jint, _ x: jfloat, _ y: jfloat
) -> jint {
    let context = label(handle).context
    let count = context.runs.count
    guard count > 0 else { return 0 }
    let index = max(0, min(Int(index), count))
    let line = lineOf(index, in: context) + Int(lines)
    if line < 0 { return 0 }
    if line >= context.lineCount { return jint(count) }
    guard let range = context.runIndexes(line: line), !range.isEmpty, range.lowerBound < count else { return jint(count) }
    let found = context.closestRunIndex(to: CGPoint(x: CGFloat(x), y: CGFloat(y)), range: range)

    // Not past the line's break: that is the start of the next line
    let last = range.upperBound - 1
    if found > last, context.runs[last].isNewline { return jint(last) }
    return jint(found)
}

/// The first place of the line a place is on, and the place at its end
/// (before its line break): where Home and End go
@_cdecl("Java_jp_ndc_stone_StoneNative_lineRange")
public func StoneNative_lineRange(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ index: jint) -> jintArray? {
    let context = label(handle).context
    let count = context.runs.count
    guard count > 0 else { return JNI(env: env).intArray([0, 0]) }
    let index = max(0, min(Int(index), count))
    let line = lineOf(index, in: context)
    guard let range = context.runIndexes(line: line), !range.isEmpty, range.lowerBound < count else {
        return JNI(env: env).intArray([Int32(count), Int32(count)])
    }
    let end = context.runs[range.upperBound - 1].isNewline ? range.upperBound - 1 : range.upperBound
    return JNI(env: env).intArray([Int32(range.lowerBound), Int32(end)])
}

/// The line a place is on: the line of the character after it, or past
/// the end, of the last one — the next line if that is a line break
private func lineOf(_ index: Int, in context: STContext) -> Int {
    let count = context.runs.count
    if index < count { return context.runs[index].line }
    let last = context.runs[count - 1]
    return last.isNewline ? last.line + 1 : last.line
}
