/*
StoneEngineJNI.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import CJNI
import Foundation
import stone_engine

/// The text set by the engine and handed to Java in one go: the glyphs of a
/// paragraph grouped by the face and the way they are drawn, so that Java
/// draws each group with one `Canvas.drawGlyphs` and crosses the JNI a
/// handful of times for the whole paragraph rather than once a glyph.
///
/// What comes back to `StoneEngine.layout` is an `Object[]` of
///
/// 0. `String[]` the font file of each group
/// 1. `int[]` for each group: the face's index in its file, 1 where its
///    glyphs are laid on their side, and how many glyphs it has
/// 2. `float[]` for each group: the size its glyphs are drawn at
/// 3. `int[]` the glyphs, group after group
/// 4. `float[]` where each glyph is drawn, x and y, its baseline, top down
/// 5. `float[]` the width and height the text came to, and the microseconds
///    the engine took to parse and lay it out, and to group the glyphs
private struct Group: Hashable {
    var fontId: Int
    var fontScale: Int
    var isClockwise: Bool
}

/// One context for every paragraph, so that the faces, and the glyphs looked
/// up in them, are kept from one to the next
private let context: STContext = {
    let context = STContext()
    context.fontManager.refresh()
    return context
}()

@_cdecl("Java_jp_ndc_stone_sample_StoneEngine_layout")
public func StoneEngine_layout(
    _ env: UnsafeMutablePointer<JNIEnv?>,
    _ cls: jclass,
    _ jtext: jstring,
    _ fontSize: jfloat,
    _ lineHeightScale: jfloat,
    _ width: jfloat,
    _ height: jfloat,
    _ isVertical: jboolean
) -> jobjectArray? {
    let jni = JNI(env: env)
    let text = jni.string(jtext)

    // Set and laid out
    let start = DispatchTime.now().uptimeNanoseconds
    context.direction = isVertical != 0 ? .tbRl : .lrTb
    context.fontSize = CGFloat(fontSize)
    context.lineHeightScale = CGFloat(lineHeightScale)
    context.renderSize = CGSize(width: CGFloat(width), height: CGFloat(height))
    STParser(context: context).parse(text: text)
    STLayout(context: context).layout()
    let laidOut = DispatchTime.now().uptimeNanoseconds

    // Grouped by how they are drawn
    var groupIndexes = [Group: Int]()
    var groups = [Group]()
    var groupGlyphs = [[Int32]]()
    var groupPositions = [[Float]]()
    // Glyph 0 is the face's mark for a character it has none for — a box in
    // Android's faces — and stands for what is not drawn: a line's end
    for run in context.runs where run.visibility == .visible && !run.isHidden
        && !run.flags.contains(.attachment) && run.glyph != 0 {
        let group = Group(
            fontId: run.fontId,
            fontScale: Int(run.fontScale * 1000),
            isClockwise: context.isClockwise(run: run)
        )
        let index: Int
        if let found = groupIndexes[group] {
            index = found
        }
        else {
            index = groups.count
            groupIndexes[group] = index
            groups.append(group)
            groupGlyphs.append([])
            groupPositions.append([])
        }
        groupGlyphs[index].append(Int32(run.glyph))
        groupPositions[index].append(Float(run.position.x))
        groupPositions[index].append(Float(run.position.y))
    }

    var paths = [String]()
    var groupInts = [Int32]()
    var groupSizes = [Float]()
    for (index, group) in groups.enumerated() {
        let font = context.fontManager.drawingFont(
            fontId: group.fontId,
            size: context.adjustFontSize * CGFloat(group.fontScale) / 1000
        )
        paths.append(font.path ?? "")
        groupInts += [Int32(font.collectionIndex), group.isClockwise ? 1 : 0, Int32(groupGlyphs[index].count)]
        groupSizes.append(Float(font.size))
    }
    let glyphs = groupGlyphs.flatMap { $0 }
    let positions = groupPositions.flatMap { $0 }
    let grouped = DispatchTime.now().uptimeNanoseconds

    let info: [Float] = [
        Float(context.renderedSize.width),
        Float(context.renderedSize.height),
        Float(laidOut - start) / 1000,
        Float(grouped - laidOut) / 1000,
    ]

    // Handed over
    guard let result = jni.objectArray(count: 6, className: "java/lang/Object") else { return nil }
    jni.set(result, 0, jni.stringArray(paths))
    jni.set(result, 1, jni.intArray(groupInts))
    jni.set(result, 2, jni.floatArray(groupSizes))
    jni.set(result, 3, jni.intArray(glyphs))
    jni.set(result, 4, jni.floatArray(positions))
    jni.set(result, 5, jni.floatArray(info))
    return result
}

/// The few calls of the JNI this needs
private struct JNI {
    let env: UnsafeMutablePointer<JNIEnv?>

    private var functions: JNINativeInterface { env.pointee!.pointee }

    func string(_ jstring: jstring) -> String {
        let length = Int(functions.GetStringLength(env, jstring))
        guard let chars = functions.GetStringChars(env, jstring, nil) else { return "" }
        defer { functions.ReleaseStringChars(env, jstring, chars) }
        return String(decoding: UnsafeBufferPointer(start: chars, count: length), as: UTF16.self)
    }

    func objectArray(count: Int, className: String) -> jobjectArray? {
        guard let cls = functions.FindClass(env, className) else { return nil }
        defer { functions.DeleteLocalRef(env, cls) }
        return functions.NewObjectArray(env, jsize(count), cls, nil)
    }

    func set(_ array: jobjectArray, _ index: Int, _ value: jobject?) {
        functions.SetObjectArrayElement(env, array, jsize(index), value)
        if let value { functions.DeleteLocalRef(env, value) }
    }

    func stringArray(_ strings: [String]) -> jobjectArray? {
        guard let array = objectArray(count: strings.count, className: "java/lang/String") else { return nil }
        for (index, string) in strings.enumerated() {
            set(array, index, functions.NewStringUTF(env, string))
        }
        return array
    }

    func intArray(_ values: [Int32]) -> jintArray? {
        guard let array = functions.NewIntArray(env, jsize(values.count)) else { return nil }
        values.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.SetIntArrayRegion(env, array, 0, jsize(values.count), base)
            }
        }
        return array
    }

    func floatArray(_ values: [Float]) -> jfloatArray? {
        guard let array = functions.NewFloatArray(env, jsize(values.count)) else { return nil }
        values.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.SetFloatArrayRegion(env, array, 0, jsize(values.count), base)
            }
        }
        return array
    }
}
