/*
StoneNative.swift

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

/// A label as the engine holds it for Kotlin: the context it is laid out in,
/// what it is to set, and what it last drew.
///
/// Kotlin holds it by a number (see StoneNative.kt), and lets it go once
final class Label {
    let context = STContext()
    var text: String?
    var document: STDocument?

    /// Whether the text is Markdown, read with the ruby notation the label
    /// is set to
    var isMarkdown = false

    /// Set again before the next layout
    var needsToParse = true

    /// The size laid out for last, and what that came to
    var laidOutSize: CGSize?
    var displayList: STDisplayList?

    init() {
        context.fontManager.refresh()
    }

    func layout(width: CGFloat, height: CGFloat) -> CGSize {
        let size = CGSize(width: width, height: height)
        if !needsToParse, laidOutSize == size { return context.renderedSize }

        context.renderSize = size
        context.adjustFontScale = 1

        // For setting the text down until it fits the room it is given
        if context.adjustsFontSizeToFitWidth {
            STFontFitter(minimumScaleFactor: context.minimumScaleFactor).fit { scale in
                context.adjustFontScale = scale
                parseAndLayout()
                return !context.isTruncated
            }
        }
        // For setting it at the size it asks for
        else {
            parseAndLayout()
        }

        needsToParse = false
        laidOutSize = size
        displayList = nil
        return context.renderedSize
    }

    /// Reads the content and lays it out at the scale the context stands at
    private func parseAndLayout() {
        let parser = STParser(context: context)
        if let document = document {
            parser.parse(document: document)
        }
        else if isMarkdown {
            parser.parse(document: STMarkdownParser(rubyNotation: context.rubyNotation).document(from: text ?? ""))
        }
        else {
            parser.parse(text: text)
        }
        STLayout(context: context).layout()
    }
}

func label(_ handle: jlong) -> Label {
    Unmanaged<Label>.fromOpaque(UnsafeRawPointer(bitPattern: Int(handle))!).takeUnretainedValue()
}

//--------------------------------------------------------------//
// MARK: - Life
//--------------------------------------------------------------//

@_cdecl("Java_jp_ndc_stone_StoneNative_create")
public func StoneNative_create(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass) -> jlong {
    jlong(Int(bitPattern: Unmanaged.passRetained(Label()).toOpaque()))
}

@_cdecl("Java_jp_ndc_stone_StoneNative_destroy")
public func StoneNative_destroy(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong) {
    Unmanaged<Label>.fromOpaque(UnsafeRawPointer(bitPattern: Int(handle))!).release()
}

//--------------------------------------------------------------//
// MARK: - Content
//--------------------------------------------------------------//

/// A plain text, read with the ruby notation the label is set to
@_cdecl("Java_jp_ndc_stone_StoneNative_setText")
public func StoneNative_setText(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ text: jstring) {
    let label = label(handle)
    label.text = JNI(env: env).string(text)
    label.document = nil
    label.isMarkdown = false
    label.needsToParse = true
}

/// A text in Markdown, read with the ruby notation the label is set to
@_cdecl("Java_jp_ndc_stone_StoneNative_setMarkdown")
public func StoneNative_setMarkdown(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ text: jstring) {
    let label = label(handle)
    label.text = JNI(env: env).string(text)
    label.document = nil
    label.isMarkdown = true
    label.needsToParse = true
}

/// A document, written as DocumentJSON reads it. False where it could not
/// be read, the label left as it was
@_cdecl("Java_jp_ndc_stone_StoneNative_setDocument")
public func StoneNative_setDocument(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ json: jstring) -> jboolean {
    let label = label(handle)
    guard let document = try? DocumentJSON.document(from: JNI(env: env).string(json)) else { return 0 }
    label.document = document
    label.text = nil
    label.isMarkdown = false
    label.needsToParse = true
    return 1
}

/// How the text is set, in two arrays read in the order StoneNative.kt
/// writes them
///
///     ints    direction, punctuation mode, text align, direction align,
///             kinsoku, fixed width, single line, tate-chu-yoko,
///             ruby notation (0 none, 1 aozora, 2 braces), max line count,
///             ellipsis, text colour, link colour (0 for the default),
///             shrink to fit
///     floats  font size, line height scale, ruby font scale,
///             minimum scale factor
///
/// The numbers past those a caller sends are left as they stand, so that a
/// Kotlin layer older than this one still sets what it knows
@_cdecl("Java_jp_ndc_stone_StoneNative_setProperties")
public func StoneNative_setProperties(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ jints: jintArray, _ jfloats: jfloatArray
) {
    let label = label(handle)
    let jni = JNI(env: env)
    let ints = jni.ints(jints)
    let floats = jni.floats(jfloats)
    guard ints.count >= 13, floats.count >= 3 else { return }

    let context = label.context
    context.direction = STDirection(rawValue: Int(ints[0])) ?? .tbRl
    context.punctuationMode = STPunctuationMode(rawValue: Int(ints[1])) ?? .stone
    context.textAlign = STTextAlign(rawValue: Int(ints[2])) ?? .leading
    context.directionAlign = STDirectionAlign(rawValue: Int(ints[3])) ?? .start
    context.isKinsokuAvailable = ints[4] != 0
    context.isFixedWidth = ints[5] != 0
    context.isSingleLine = ints[6] != 0
    context.isAllowedTateChuYoko = ints[7] != 0
    switch ints[8] {
    case 1: context.rubyNotation = .aozora
    case 2: context.rubyNotation = .braces
    default: context.rubyNotation = .none
    }
    context.maxLineCount = Int(ints[9])
    context.isShownEllipsis = ints[10] != 0
    context.textColor = DocumentJSON.color(Int(ints[11])) ?? .black
    var linkStyle = STStyle.defaultLink
    if ints[12] != 0 { linkStyle.color = DocumentJSON.color(Int(ints[12])) }
    context.linkStyle = linkStyle

    context.fontSize = CGFloat(floats[0])
    context.lineHeightScale = CGFloat(floats[1])
    context.rubyFontScale = CGFloat(floats[2])

    // Setting the text down to fit the room it is given
    if ints.count >= 14 { context.adjustsFontSizeToFitWidth = ints[13] != 0 }
    if floats.count >= 4 { context.minimumScaleFactor = CGFloat(floats[3]) }

    label.needsToParse = true
}

//--------------------------------------------------------------//
// MARK: - Font
//--------------------------------------------------------------//

/// The faces one kind of writing is set in, most preferred first, by the
/// PostScript name each font file carries.
///
/// The faces the engine picks itself are kept behind the ones given, so a
/// name the device has no font file for — one carried over from another
/// device, or from another platform, where the names differ — costs the
/// text nothing but the face it asked for. A character none of the chain
/// has is set in the face the system's matcher reaches for.
///
/// `script` is an STScript: 0 Latin, 1 Japanese, 2 emoji. An empty list
/// leaves that writing to the engine's own faces alone
@_cdecl("Java_jp_ndc_stone_StoneNative_setFontNames")
public func StoneNative_setFontNames(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ jnames: jobjectArray, _ script: jint
) {
    let label = label(handle)
    guard let script = STScript(rawValue: Int(script)) else { return }

    let defaults = STFontManager.defaultFontNames(script: script)
    let names = JNI(env: env).strings(jnames).filter { !$0.isEmpty && !defaults.contains($0) }
    let fontNames = names + defaults

    // Nothing to do where the faces are the ones already set: setFontNames
    // throws the measured glyphs away, and a layout would follow
    guard fontNames != label.context.fontManager.fontNames(script: script) else { return }

    label.context.fontManager.setFontNames(fontNames, script: script)
    label.needsToParse = true
}

//--------------------------------------------------------------//
// MARK: - Layout
//--------------------------------------------------------------//

/// Lays the text out in the size given, and says what size it came to
@_cdecl("Java_jp_ndc_stone_StoneNative_layout")
public func StoneNative_layout(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ width: jfloat, _ height: jfloat
) -> jfloatArray? {
    let size = label(handle).layout(width: CGFloat(width), height: CGFloat(height))
    return JNI(env: env).floatArray([Float(size.width), Float(size.height)])
}

/// What the text last laid out draws, as StoneDisplayList.kt reads it:
///
///  0. `String[]` the font file of each glyph run
///  1. `int[]` for each run: the face's index in its file, flags (1 on its
///     side, 2 drawn from bitmaps), colour, glyph count
///  2. `float[]` for each run: size, bold width, bounds (x, y, w, h)
///  3. `int[]` the glyphs, run after run
///  4. `float[]` where each glyph goes, x and y
///  5. `float[]` the rectangles filled, x, y, w, h
///  6. `int[]` for each: its layer (0 boxes, 1 under the glyphs, 2 over
///     them) and colour
///  7. `float[]` the boxes the emphasis marks are drawn in
///  8. `int[]` for each mark: its kind (STEmphasisMark) and colour
///  9. `String[]` the name of each image or view set in the text
/// 10. `int[]` for each: 0 an image, 1 a view
/// 11. `float[]` where each goes
/// 12. `float[]` the size the text came to, and the microseconds this took
@_cdecl("Java_jp_ndc_stone_StoneNative_displayList")
public func StoneNative_displayList(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong) -> jobjectArray? {
    let label = label(handle)
    let start = ContinuousClock.now
    let list = label.displayList ?? STDisplayList(context: label.context)
    label.displayList = list

    var paths = [String]()
    var runInts = [Int32]()
    var runFloats = [Float]()
    var glyphs = [Int32]()
    var positions = [Float]()
    for run in list.glyphRuns {
        paths.append(run.font.path ?? "")
        runInts += [
            Int32(run.font.collectionIndex),
            (run.isClockwise ? 1 : 0) | (run.needsToFlip ? 2 : 0),
            argb(run.color),
            Int32(run.glyphs.count),
        ]
        runFloats += [Float(run.font.size), Float(run.boldWidth)] + floats(run.bounds)
        glyphs += run.glyphs.map { Int32($0) }
        for position in run.positions {
            positions += [Float(position.x), Float(position.y)]
        }
    }

    var fillRects = [Float]()
    var fillInfo = [Int32]()
    for (layer, fills) in [list.boxFills, list.backgroundFills, list.lineFills].enumerated() {
        for fill in fills {
            fillRects += floats(fill.rect)
            fillInfo += [Int32(layer), argb(fill.color)]
        }
    }

    var markRects = [Float]()
    var markInfo = [Int32]()
    for mark in list.marks {
        markRects += floats(mark.rect)
        markInfo += [Int32(mark.mark.rawValue), argb(mark.color)]
    }

    var attachmentIds = [String]()
    var attachmentKinds = [Int32]()
    var attachmentRects = [Float]()
    for (kind, attachments) in [list.images, list.views].enumerated() {
        for item in attachments {
            switch item.attachment.content {
            case .image(let id): attachmentIds.append(String(describing: id.base))
            case .view(let id): attachmentIds.append(String(describing: id.base))
            }
            attachmentKinds.append(Int32(kind))
            attachmentRects += floats(item.rect)
        }
    }

    let took = start.duration(to: .now).components
    let micros = Float(took.seconds) * 1_000_000 + Float(took.attoseconds) / 1_000_000_000_000
    let size = label.context.renderedSize

    let jni = JNI(env: env)
    guard let result = jni.objectArray(count: 13, className: "java/lang/Object") else { return nil }
    jni.set(result, 0, jni.stringArray(paths))
    jni.set(result, 1, jni.intArray(runInts))
    jni.set(result, 2, jni.floatArray(runFloats))
    jni.set(result, 3, jni.intArray(glyphs))
    jni.set(result, 4, jni.floatArray(positions))
    jni.set(result, 5, jni.floatArray(fillRects))
    jni.set(result, 6, jni.intArray(fillInfo))
    jni.set(result, 7, jni.floatArray(markRects))
    jni.set(result, 8, jni.intArray(markInfo))
    jni.set(result, 9, jni.stringArray(attachmentIds))
    jni.set(result, 10, jni.intArray(attachmentKinds))
    jni.set(result, 11, jni.floatArray(attachmentRects))
    jni.set(result, 12, jni.floatArray([Float(size.width), Float(size.height), micros]))
    return result
}

//--------------------------------------------------------------//
// MARK: - Links
//--------------------------------------------------------------//

/// The link at a point, as its index among the text's links, or -1
@_cdecl("Java_jp_ndc_stone_StoneNative_linkAt")
public func StoneNative_linkAt(
    _ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ x: jfloat, _ y: jfloat, _ tolerance: jfloat
) -> jint {
    let context = label(handle).context
    guard let link = context.link(at: CGPoint(x: CGFloat(x), y: CGFloat(y)), tolerance: CGFloat(tolerance)),
          let index = context.links.firstIndex(of: link)
    else { return -1 }
    return jint(index)
}

/// Where a link leads, as it was written
@_cdecl("Java_jp_ndc_stone_StoneNative_linkValue")
public func StoneNative_linkValue(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ index: jint) -> jstring? {
    let links = label(handle).context.links
    guard links.indices.contains(Int(index)) else { return nil }
    return JNI(env: env).newString(String(describing: links[Int(index)].link.value.base))
}

/// The rectangles a link covers, a line at a time, x, y, w, h
@_cdecl("Java_jp_ndc_stone_StoneNative_linkRects")
public func StoneNative_linkRects(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong, _ index: jint) -> jfloatArray? {
    let context = label(handle).context
    guard context.links.indices.contains(Int(index)) else { return nil }
    return JNI(env: env).floatArray(context.rects(of: context.links[Int(index)]).flatMap(floats))
}

/// The text as read out: what accessibility services are given
@_cdecl("Java_jp_ndc_stone_StoneNative_plainText")
public func StoneNative_plainText(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass, _ handle: jlong) -> jstring? {
    let label = label(handle)
    return JNI(env: env).newString(label.document?.plainText ?? label.text ?? "")
}

//--------------------------------------------------------------//
// MARK: - Values
//--------------------------------------------------------------//

func floats(_ rect: CGRect) -> [Float] {
    [Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height)]
}

private func argb(_ color: STColor) -> Int32 {
    func byte(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
    let value = byte(color.alpha) << 24 | byte(color.red) << 16 | byte(color.green) << 8 | byte(color.blue)
    return Int32(bitPattern: value)
}
