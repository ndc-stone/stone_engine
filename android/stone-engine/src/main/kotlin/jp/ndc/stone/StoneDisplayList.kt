/*
StoneDisplayList.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.graphics.fonts.Font
import android.util.Log
import java.io.File
import java.io.IOException

/**
 * What a laid out text draws, as the engine handed it over (STDisplayList),
 * and the drawing of it on a Canvas.
 *
 * Read from the arrays StoneNative.displayList returns, in the order said
 * there. Everything is in dp, top down; the canvas is scaled to dp before it
 * is drawn on
 */
internal class StoneDisplayList(arrays: Array<Any?>) {
    internal val fontPaths = arrays[0] as Array<String>
    private val runInts = arrays[1] as IntArray
    private val runFloats = arrays[2] as FloatArray
    private val glyphs = arrays[3] as IntArray
    private val positions = arrays[4] as FloatArray
    private val fillRects = arrays[5] as FloatArray
    private val fillInfo = arrays[6] as IntArray
    private val markRects = arrays[7] as FloatArray
    private val markInfo = arrays[8] as IntArray
    val attachmentIds = arrays[9] as Array<String>
    private val attachmentKinds = arrays[10] as IntArray
    private val attachmentRects = arrays[11] as FloatArray
    private val info = arrays[12] as FloatArray

    val width: Float get() = info[0]
    val height: Float get() = info[1]

    /** How long the engine took to hand this over, in microseconds */
    val buildMicros: Float get() = info[2]

    val glyphCount: Int get() = glyphs.size
    val runCount: Int get() = fontPaths.size

    /** The faces of the runs, opened once each */
    private val fonts: Array<Font?> = Array(fontPaths.size) { index -> fontCache.font(fontPaths[index], runInts[index * 4]) }

    /** Where the glyphs of each run begin */
    private val runStarts = IntArray(fontPaths.size).also { starts ->
        var start = 0
        for (index in starts.indices) {
            starts[index] = start
            start += runInts[index * 4 + 3]
        }
    }

    /** The views set in the text: each one's name and where it goes */
    fun forEachView(action: (id: String, rect: RectF) -> Unit) {
        for (index in attachmentIds.indices) {
            if (attachmentKinds[index] == 1) action(attachmentIds[index], rect(attachmentRects, index))
        }
    }

    //--------------------------------------------------------------//
    // Drawing
    //--------------------------------------------------------------//

    private val fillPaint = Paint().apply { style = Paint.Style.FILL }
    private val glyphPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val markPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val markPath = Path()
    private val scratch = RectF()
    private val glyphClip = RectF()

    /**
     * Draws what falls in [clip], in dp: the boxes, the colours under the
     * characters, [underGlyphs] (a link being pressed), the glyphs, the
     * images, and the lines and marks over the characters
     */
    fun draw(
        canvas: Canvas,
        clip: RectF,
        imageProvider: ((String) -> Drawable?)?,
        decoration: StoneGlyphDecoration = StoneGlyphDecoration.none,
        underGlyphs: (Canvas) -> Unit,
    ) {
        drawFills(canvas, clip, layer = 0)
        drawFills(canvas, clip, layer = 1)
        underGlyphs(canvas)

        // Every border goes down before any of the fills, so that a border
        // never lands over the glyph beside its own. A glyph reaches as far as
        // its border outside the bounds it was laid out in, so the part being
        // drawn is widened by that much to decide what falls in it
        val hasBorder = decoration.hasBorder
        if (hasBorder) {
            glyphClip.set(clip)
            glyphClip.inset(-decoration.borderWidth, -decoration.borderWidth)
            drawGlyphs(canvas, glyphClip, decoration.border())
        }

        // The glyphs themselves, casting the shadow where no border did: a
        // bordered text throws one shadow rather than two
        drawGlyphs(canvas, clip, decoration.fill(castsShadow = !hasBorder))
        drawImages(canvas, clip, imageProvider)
        drawFills(canvas, clip, layer = 2)
        drawMarks(canvas, clip)
    }

    private fun drawFills(canvas: Canvas, clip: RectF, layer: Int) {
        for (index in 0 until fillInfo.size / 2) {
            if (fillInfo[index * 2] != layer) continue
            val rect = rect(fillRects, index, scratch)
            if (!RectF.intersects(rect, clip)) continue
            fillPaint.color = fillInfo[index * 2 + 1]
            canvas.drawRect(rect, fillPaint)
        }
    }

    private fun drawGlyphs(canvas: Canvas, clip: RectF, pass: StoneGlyphPass) {
        for (run in fontPaths.indices) {
            val font = fonts[run] ?: continue
            val bounds = rect(runFloats, run, scratch, offset = 2, stride = 6)
            if (!RectF.intersects(bounds, clip)) continue

            val flags = runInts[run * 4 + 1]
            val count = runInts[run * 4 + 3]
            val start = runStarts[run]
            val boldWidth = runFloats[run * 6 + 1]

            // A glyph drawn from a colour bitmap (flag 2) has no outline to
            // stroke, and drawn again here would only come out as itself over
            // its own shadow
            if (pass.isBorder && flags and 2 != 0) continue

            glyphPaint.reset()
            glyphPaint.isAntiAlias = true
            glyphPaint.color = if (pass.isBorder) pass.borderColor else runInts[run * 4 + 2]
            glyphPaint.textSize = runFloats[run * 6]
            pass.shadow?.let { glyphPaint.setShadowLayer(it.radius, it.offsetX, it.offsetY, it.color) }
            if (pass.isBorder) {
                // A stroke sits on the outline, half of it either side, so it
                // is drawn at twice the width and the fill covers the inner
                // half. The outline of a bold glyph reaches as much further
                glyphPaint.style = Paint.Style.STROKE
                glyphPaint.strokeWidth = pass.borderWidth * 2 + boldWidth
                glyphPaint.strokeJoin = Paint.Join.ROUND
                glyphPaint.strokeCap = Paint.Cap.ROUND
            } else if (boldWidth > 0) {
                // A bold the face has no weight for: an outline of the same colour round each glyph
                glyphPaint.style = Paint.Style.FILL_AND_STROKE
                glyphPaint.strokeWidth = boldWidth
                glyphPaint.strokeJoin = Paint.Join.ROUND
            } else {
                glyphPaint.style = Paint.Style.FILL
            }

            if (flags and 1 != 0) {
                // Laid on its side, each about its own origin
                for (glyph in start until start + count) {
                    val x = positions[glyph * 2]
                    val y = positions[glyph * 2 + 1]
                    canvas.save()
                    canvas.rotate(90f, x, y)
                    canvas.drawGlyphs(glyphs, glyph, positions, glyph * 2, 1, font, glyphPaint)
                    canvas.restore()
                }
            } else {
                // Android draws a colour bitmap the right way up, where
                // CoreText has it turned over (flag 2): nothing to undo here
                canvas.drawGlyphs(glyphs, start, positions, start * 2, count, font, glyphPaint)
            }
        }
    }

    private fun drawImages(canvas: Canvas, clip: RectF, imageProvider: ((String) -> Drawable?)?) {
        if (imageProvider == null) return
        for (index in attachmentIds.indices) {
            if (attachmentKinds[index] != 0) continue
            val rect = rect(attachmentRects, index, scratch)
            if (!RectF.intersects(rect, clip)) continue
            val drawable = imageProvider(attachmentIds[index]) ?: continue
            // A drawable is bounded in whole units: drawn at 100 times the
            // size and scaled back, so that it lands where it was set to
            canvas.save()
            canvas.translate(rect.left, rect.top)
            canvas.scale(0.01f, 0.01f)
            drawable.setBounds(0, 0, (rect.width() * 100).toInt(), (rect.height() * 100).toInt())
            drawable.draw(canvas)
            canvas.restore()
        }
    }

    private fun drawMarks(canvas: Canvas, clip: RectF) {
        for (index in 0 until markInfo.size / 2) {
            val rect = rect(markRects, index, scratch)
            if (!RectF.intersects(rect, clip)) continue
            markPaint.color = markInfo[index * 2 + 1]
            drawMark(canvas, StoneEmphasisMark.entries[markInfo[index * 2]], rect)
        }
    }

    /** As STDecorations+CoreGraphics draws them */
    private fun drawMark(canvas: Canvas, mark: StoneEmphasisMark, rect: RectF) {
        when (mark) {
            StoneEmphasisMark.DOT -> {
                markPaint.style = Paint.Style.FILL
                canvas.drawCircle(rect.centerX(), rect.centerY(), rect.width() * 0.3f, markPaint)
            }
            StoneEmphasisMark.CIRCLE -> {
                val lineWidth = rect.width() * 0.12f
                markPaint.style = Paint.Style.STROKE
                markPaint.strokeWidth = lineWidth
                canvas.drawCircle(rect.centerX(), rect.centerY(), (rect.width() * 0.75f - lineWidth) * 0.5f, markPaint)
            }
            StoneEmphasisMark.SESAME -> {
                // A drop, round at the bottom and drawn out to a point at the top right
                val r = rect.width() * 0.28f
                val cx = rect.centerX() - r * 0.2f
                val cy = rect.centerY() + r * 0.35f
                val tipX = rect.centerX() + r * 0.9f
                val tipY = rect.centerY() - r * 1.4f
                markPath.reset()
                markPath.moveTo(tipX, tipY)
                markPath.quadTo(cx - r * 0.9f, cy - r * 1.2f, cx - r, cy)
                // From the left, round through the bottom to the right
                markPath.arcTo(cx - r, cy - r, cx + r, cy + r, 180f, -180f, false)
                markPath.quadTo(cx + r * 0.9f, cy - r * 0.6f, tipX, tipY)
                markPath.close()
                markPaint.style = Paint.Style.FILL
                canvas.drawPath(markPath, markPaint)
            }
        }
    }

    private fun rect(values: FloatArray, index: Int, into: RectF = RectF(), offset: Int = 0, stride: Int = 4): RectF {
        val base = index * stride + offset
        into.set(values[base], values[base + 1], values[base] + values[base + 2], values[base + 1] + values[base + 3])
        return into
    }

    companion object {
        /** The faces opened so far, shared by every label */
        private val fontCache = FontCache()
    }
}

/** Android's Font of each face the engine names, opened once */
private class FontCache {
    private val fonts = HashMap<String, Font?>()

    @Synchronized
    fun font(path: String, index: Int): Font? {
        if (path.isEmpty()) return null
        val key = "$path#$index"
        return fonts.getOrPut(key) {
            try {
                Font.Builder(File(path)).setTtcIndex(index).build()
            } catch (e: IOException) {
                Log.e("StoneEngine", "no font at $path", e)
                null
            }
        }
    }
}
