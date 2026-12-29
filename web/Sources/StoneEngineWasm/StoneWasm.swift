/*
StoneWasm.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#endif
import stone_engine

// The functions a page calls the engine by (demo/stone.js), as Kotlin calls
// it by StoneNative on Android.
//
// Strings and bytes go in through memory the page asks for (stone_alloc) and
// writes into; what comes back larger than a number is JSON, left in a
// buffer the page reads (stone_result_ptr, stone_result_len) before its next
// call

/// A label as the engine holds it for the page: as StoneNative.swift's
final class Label {
    let context = STContext()
    var text: String?
    var needsToParse = true
    var displayList: STDisplayList?

    init() {
        context.fontManager.refresh()
    }

    func layout(width: CGFloat, height: CGFloat) -> CGSize {
        context.renderSize = CGSize(width: width, height: height)
        if needsToParse {
            STParser(context: context).parse(text: text)
            needsToParse = false
        }
        STLayout(context: context).layout()
        displayList = nil
        return context.renderedSize
    }
}

/// The labels, by the number the page holds each by
private var labels = [Int32: Label]()
private var nextHandle: Int32 = 1

private func label(_ handle: Int32) -> Label? { labels[handle] }

/// What the last call returned that is not a number
private var result = [UInt8]()

func setResult(_ string: String) -> Int32 {
    result = Array(string.utf8)
    return Int32(result.count)
}

func string(_ pointer: UnsafeRawPointer?, _ length: Int32) -> String {
    guard let pointer, length > 0 else { return "" }
    return String(decoding: UnsafeRawBufferPointer(start: pointer, count: Int(length)), as: UTF8.self)
}

//--------------------------------------------------------------//
// MARK: - Memory
//--------------------------------------------------------------//

@_expose(wasm, "stone_alloc")
@_cdecl("stone_alloc")
public func stone_alloc(_ size: Int32) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer.allocate(byteCount: Int(max(size, 1)), alignment: 8)
}

@_expose(wasm, "stone_free")
@_cdecl("stone_free")
public func stone_free(_ pointer: UnsafeMutableRawPointer) {
    pointer.deallocate()
}

@_expose(wasm, "stone_result_ptr")
@_cdecl("stone_result_ptr")
public func stone_result_ptr() -> UnsafeRawPointer? {
    result.withUnsafeBytes { $0.baseAddress }
}

@_expose(wasm, "stone_result_len")
@_cdecl("stone_result_len")
public func stone_result_len() -> Int32 {
    Int32(result.count)
}

//--------------------------------------------------------------//
// MARK: - Fonts
//--------------------------------------------------------------//

/// Keeps a font the page fetched, under a name of its own: 1 where it is one
@_expose(wasm, "stone_register_font")
@_cdecl("stone_register_font")
public func stone_register_font(_ path: UnsafeRawPointer?, _ pathLength: Int32, _ bytes: UnsafeRawPointer?, _ length: Int32) -> Int32 {
    guard let bytes else { return 0 }
    return STFontFiles.register(UnsafeRawBufferPointer(start: bytes, count: Int(length)), path: string(path, pathLength)) ? 1 : 0
}

/// The outline of a glyph as SVG path data in font units, y up, after the
/// face's em and a space: `1000 M0 0 L…`. The length of it, 0 where the
/// glyph has none
@_expose(wasm, "stone_glyph_path")
@_cdecl("stone_glyph_path")
public func stone_glyph_path(_ path: UnsafeRawPointer?, _ pathLength: Int32, _ index: Int32, _ glyph: Int32) -> Int32 {
    guard let (outline, unitsPerEm) = STFontFiles.outline(of: STGlyph(glyph), path: string(path, pathLength), index: Int(index)) else {
        return setResult("")
    }
    return setResult(String(Int(unitsPerEm)) + " " + outline.svgPathData)
}

//--------------------------------------------------------------//
// MARK: - Labels
//--------------------------------------------------------------//

@_expose(wasm, "stone_create")
@_cdecl("stone_create")
public func stone_create() -> Int32 {
    let handle = nextHandle
    nextHandle += 1
    labels[handle] = Label()
    return handle
}

@_expose(wasm, "stone_destroy")
@_cdecl("stone_destroy")
public func stone_destroy(_ handle: Int32) {
    labels[handle] = nil
}

@_expose(wasm, "stone_set_text")
@_cdecl("stone_set_text")
public func stone_set_text(_ handle: Int32, _ text: UnsafeRawPointer?, _ length: Int32) {
    guard let label = label(handle) else { return }
    label.text = string(text, length)
    label.needsToParse = true
}

/// How the text is set: direction (0 lrTb, 1 tbRl), font size, line height
/// scale, ruby notation (0 none, 1 aozora, 2 braces)
@_expose(wasm, "stone_set_properties")
@_cdecl("stone_set_properties")
public func stone_set_properties(_ handle: Int32, _ direction: Int32, _ fontSize: Float, _ lineHeightScale: Float, _ rubyNotation: Int32) {
    guard let label = label(handle) else { return }
    let context = label.context
    context.direction = STDirection(rawValue: Int(direction)) ?? .tbRl
    context.fontSize = CGFloat(fontSize)
    context.lineHeightScale = CGFloat(lineHeightScale)
    switch rubyNotation {
    case 1: context.rubyNotation = .aozora
    case 2: context.rubyNotation = .braces
    default: context.rubyNotation = .none
    }
    label.needsToParse = true
}

/// How the lines are set besides: align (0 leading, 1 justify), and whether
/// every character is given the same width
@_expose(wasm, "stone_set_options")
@_cdecl("stone_set_options")
public func stone_set_options(_ handle: Int32, _ align: Int32, _ isFixedWidth: Int32) {
    guard let label = label(handle) else { return }
    label.context.textAlign = align == 1 ? .justify : .leading
    label.context.isFixedWidth = isFixedWidth != 0
    label.needsToParse = true
}

/// Where the lines stand in the room there is: an STTextAlign (0 leading,
/// 1 center, 2 trailing, 3 justify)
@_expose(wasm, "stone_set_align")
@_cdecl("stone_set_align")
public func stone_set_align(_ handle: Int32, _ align: Int32) {
    guard let label = label(handle) else { return }
    label.context.textAlign = STTextAlign(rawValue: Int(align)) ?? .leading
    label.needsToParse = true
}

/// The faces one kind of writing is set in, most preferred first, by their
/// PostScript names, one to a line. `script` is an STScript: 0 Latin,
/// 1 Japanese, 2 emoji. The faces the engine picks itself stay behind them,
/// and a name no font handed over carries is passed over
@_expose(wasm, "stone_set_font_names")
@_cdecl("stone_set_font_names")
public func stone_set_font_names(_ handle: Int32, _ script: Int32, _ names: UnsafeRawPointer?, _ length: Int32) {
    guard let label = label(handle), let script = STScript(rawValue: Int(script)) else { return }
    let defaults = STFontManager.defaultFontNames(script: script)
    let given = string(names, length).split(separator: "\n").map(String.init).filter { !defaults.contains($0) }
    let fontNames = given + defaults

    // The measured glyphs go with the faces, so not where nothing changes
    let fontManager = label.context.fontManager
    guard fontNames != fontManager.fontNames(script: script) else { return }
    fontManager.setFontNames(fontNames, script: script)
    label.needsToParse = true
}

/// Lays the text out in the size given: the size it came to, as JSON
@_expose(wasm, "stone_layout")
@_cdecl("stone_layout")
public func stone_layout(_ handle: Int32, _ width: Float, _ height: Float) -> Int32 {
    guard let label = label(handle) else { return setResult("null") }
    let size = label.layout(width: CGFloat(width), height: CGFloat(height))
    return setResult("[\(n(size.width)),\(n(size.height))]")
}

/// What the text last laid out draws, as JSON:
///
///     runs   [font file, face index, flags (1 on its side, 2 a bitmap),
///             colour as rgba(), size, bold width, [glyphs], [x, y, …]]
///     fills  [x, y, w, h, layer (0 boxes, 1 under the glyphs, 2 over), colour]
///     marks  [x, y, w, h, kind, colour]
///     foreign  [character, x, y, w, h] for each no font handed over has a
///            glyph for, an emoji say: room is left for it, and it is for the
///            page to draw
///     micros how long the engine took
@_expose(wasm, "stone_display_list")
@_cdecl("stone_display_list")
public func stone_display_list(_ handle: Int32) -> Int32 {
    guard let label = label(handle) else { return setResult("null") }
    let start = ContinuousClock.now
    let list = label.displayList ?? STDisplayList(context: label.context)
    label.displayList = list

    var json = "{\"runs\":["
    for (index, run) in list.glyphRuns.enumerated() {
        if index > 0 { json += "," }
        let flags = (run.isClockwise ? 1 : 0) | (run.needsToFlip ? 2 : 0)
        json += "[\"\(run.font.path ?? "")\",\(run.font.collectionIndex),\(flags),\"\(css(run.color))\","
        json += "\(n(run.font.size)),\(n(run.boldWidth)),["
        json += run.glyphs.map { String($0) }.joined(separator: ",")
        json += "],["
        json += run.positions.map { n($0.x) + "," + n($0.y) }.joined(separator: ",")
        json += "]]"
    }
    json += "],\"fills\":["
    var first = true
    for (layer, fills) in [list.boxFills, list.backgroundFills, list.lineFills].enumerated() {
        for fill in fills {
            if !first { json += "," }
            first = false
            json += "[\(rect(fill.rect)),\(layer),\"\(css(fill.color))\"]"
        }
    }
    json += "],\"marks\":["
    json += list.marks.map { "[\(rect($0.rect)),\($0.mark.rawValue),\"\(css($0.color))\"]" }.joined(separator: ",")
    json += "],\"foreign\":["
    first = true
    for (index, run) in label.context.runs.enumerated() where run.glyph == 0 && !run.isNewline && !run.isHidden {
        if !first { json += "," }
        first = false
        json += "[\(quoted(label.context.runChars[index])),\(rect(run.frame))]"
    }
    let took = start.duration(to: .now).components
    let micros = Double(took.seconds) * 1_000_000 + Double(took.attoseconds) / 1_000_000_000_000
    json += "],\"micros\":\(n(CGFloat(micros)))}"
    return setResult(json)
}

//--------------------------------------------------------------//
// MARK: - Editing
//--------------------------------------------------------------//

// As Editing.swift on Android: a place is a number of characters
// (graphemes), and the page turns its UTF-16 offsets into places with the
// table stone_character_starts hands over

/// Where each character begins in UTF-16 units, and the whole length last
@_expose(wasm, "stone_character_starts")
@_cdecl("stone_character_starts")
public func stone_character_starts(_ handle: Int32) -> Int32 {
    let text = label(handle)?.text ?? ""
    var starts = [Int]()
    var offset = 0
    for character in text {
        starts.append(offset)
        offset += character.utf16.count
    }
    starts.append(offset)
    return setResult("[" + starts.map(String.init).joined(separator: ",") + "]")
}

/// The caret at a place: [x, y, w, h]
@_expose(wasm, "stone_cursor_frame")
@_cdecl("stone_cursor_frame")
public func stone_cursor_frame(_ handle: Int32, _ index: Int32) -> Int32 {
    guard let context = label(handle)?.context else { return setResult("null") }
    let index = max(0, min(Int(index), context.runs.count))
    return setResult("[" + rect(context.cursorFrame(at: index)) + "]")
}

/// The place nearest a point
@_expose(wasm, "stone_closest_index")
@_cdecl("stone_closest_index")
public func stone_closest_index(_ handle: Int32, _ x: Float, _ y: Float) -> Int32 {
    guard let context = label(handle)?.context else { return 0 }
    return Int32(context.closestRunIndex(to: CGPoint(x: CGFloat(x), y: CGFloat(y))))
}

/// The box of each character of a range, [[x, y, w, h], …]: what an input
/// method is told, to put its window beside the text being composed
@_expose(wasm, "stone_character_rects")
@_cdecl("stone_character_rects")
public func stone_character_rects(_ handle: Int32, _ start: Int32, _ end: Int32) -> Int32 {
    guard let context = label(handle)?.context else { return setResult("[]") }
    let range = max(0, Int(start)) ..< max(Int(start), min(Int(end), context.runs.count))
    return setResult("[" + range.map { "[" + rect(context.runs[$0].frame) + "]" }.joined(separator: ",") + "]")
}

/// The rectangles a range covers, one to a line: a selection's
@_expose(wasm, "stone_range_rects")
@_cdecl("stone_range_rects")
public func stone_range_rects(_ handle: Int32, _ start: Int32, _ end: Int32) -> Int32 {
    guard let context = label(handle)?.context else { return setResult("[]") }
    let range = max(0, Int(start)) ..< max(Int(start), min(Int(end), context.runs.count))
    var rects = [CGRect]()
    var line = -1
    for index in range {
        let run = context.runs[index]
        if run.line == line, let last = rects.last {
            rects[rects.count - 1] = last.union(run.frame)
        }
        else {
            rects.append(run.frame)
            line = run.line
        }
    }
    return setResult("[" + rects.map { "[" + rect($0) + "]" }.joined(separator: ",") + "]")
}

//--------------------------------------------------------------//
// MARK: - Values
//--------------------------------------------------------------//

/// A number to two places, as short as it goes
private func n(_ value: CGFloat) -> String {
    guard value.isFinite else { return "0" }
    let hundredths = (value * 100).rounded()
    if hundredths.truncatingRemainder(dividingBy: 100) == 0 { return String(Int(hundredths / 100)) }
    return String(Double(hundredths) / 100)
}

/// A character as a JSON string
private func quoted(_ character: Character) -> String {
    var quoted = "\""
    for scalar in character.unicodeScalars {
        switch scalar {
        case "\"": quoted += "\\\""
        case "\\": quoted += "\\\\"
        case _ where scalar.value < 0x20: quoted += " "
        default: quoted.unicodeScalars.append(scalar)
        }
    }
    return quoted + "\""
}

private func rect(_ rect: CGRect) -> String {
    "\(n(rect.minX)),\(n(rect.minY)),\(n(rect.width)),\(n(rect.height))"
}

private func css(_ color: STColor) -> String {
    func byte(_ value: CGFloat) -> Int { Int(max(0, min(255, (value * 255).rounded()))) }
    return "rgba(\(byte(color.red)),\(byte(color.green)),\(byte(color.blue)),\(n(color.alpha)))"
}
