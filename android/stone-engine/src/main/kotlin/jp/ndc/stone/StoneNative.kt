/*
StoneNative.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

/**
 * The engine, which is Swift, as Kotlin calls it (StoneNative.swift).
 *
 * A label is held by a number, made by [create] and let go by [destroy].
 * Each call crosses the JNI once, and what is laid out comes back in a
 * handful of arrays rather than a call for each glyph
 */
internal object StoneNative {
    init {
        System.loadLibrary("c++_shared")
        System.loadLibrary("StoneEngineJNI")
    }

    @JvmStatic external fun create(): Long
    @JvmStatic external fun destroy(handle: Long)

    @JvmStatic external fun setText(handle: Long, text: String)
    @JvmStatic external fun setDocument(handle: Long, json: String): Boolean
    @JvmStatic external fun setMarkdown(handle: Long, text: String)

    /** See [StoneLabelStyle.ints] and [StoneLabelStyle.floats] */
    @JvmStatic external fun setProperties(handle: Long, ints: IntArray, floats: FloatArray)

    /**
     * The faces one kind of writing is set in, most preferred first, by the
     * PostScript name each font file carries. An empty array puts that
     * writing back to the faces the engine picks itself
     */
    @JvmStatic external fun setFontNames(handle: Long, names: Array<String>, script: Int)

    /** The size the text comes to laid out in the size given, in dp */
    @JvmStatic external fun layout(handle: Long, width: Float, height: Float): FloatArray

    /** What the text last laid out draws (see [StoneDisplayList]) */
    @JvmStatic external fun displayList(handle: Long): Array<Any?>

    @JvmStatic external fun linkAt(handle: Long, x: Float, y: Float, tolerance: Float): Int
    @JvmStatic external fun linkValue(handle: Long, index: Int): String?
    @JvmStatic external fun linkRects(handle: Long, index: Int): FloatArray?

    @JvmStatic external fun plainText(handle: Long): String

    // Editing (Editing.swift): places are counted in characters

    /** Where each character of the text begins in UTF-16, and its length after the last */
    @JvmStatic external fun characterStarts(handle: Long): IntArray
    @JvmStatic external fun cursorFrame(handle: Long, index: Int): FloatArray
    @JvmStatic external fun closestIndex(handle: Long, x: Float, y: Float): Int
    @JvmStatic external fun rangeRects(handle: Long, start: Int, end: Int): FloatArray
    @JvmStatic external fun indexOnLine(handle: Long, index: Int, lines: Int, x: Float, y: Float): Int
    @JvmStatic external fun lineRange(handle: Long, index: Int): IntArray
}
