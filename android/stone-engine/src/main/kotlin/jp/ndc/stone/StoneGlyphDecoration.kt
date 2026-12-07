/*
StoneGlyphDecoration.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.graphics.Color
import androidx.annotation.ColorInt

/**
 * What a text casts behind itself.
 *
 * In dp, as the engine measures. Nothing is cast at a radius of nought:
 * Android spreads a shadow by blurring it, and a blur of no width is no
 * shadow at all
 */
data class StoneShadow(
    @ColorInt val color: Int = Color.BLACK,
    val offsetX: Float = 0f,
    val offsetY: Float = 0f,
    val radius: Float = 0f,
)

/**
 * What is drawn round and behind the glyphs of a text.
 *
 * The engine itself has neither: on Apple's platforms the border is stroked
 * by whatever draws the glyphs, and the shadow is put round the label by the
 * layer beneath it. Glyphs drawn straight onto a canvas have no layer, so
 * both are drawn here — and in the one pass, so that a bordered text throws
 * one shadow rather than two
 */
internal class StoneGlyphDecoration(
    @ColorInt val borderColor: Int,
    val borderWidth: Float,
    val shadow: StoneShadow?,
) {
    val hasBorder: Boolean
        get() = borderWidth > 0f && Color.alpha(borderColor) > 0

    /** The shadow where there is one to cast */
    private val castShadow: StoneShadow?
        get() = shadow?.takeIf { it.radius > 0f }

    fun border() = StoneGlyphPass(
        isBorder = true,
        borderColor = borderColor,
        borderWidth = borderWidth,
        shadow = castShadow,
    )

    fun fill(castsShadow: Boolean) = StoneGlyphPass(
        isBorder = false,
        borderColor = Color.TRANSPARENT,
        borderWidth = 0f,
        shadow = if (castsShadow) castShadow else null,
    )

    companion object {
        /** A plain text: the glyphs and nothing else */
        val none = StoneGlyphDecoration(Color.TRANSPARENT, 0f, null)
    }
}

/** One pass over the glyphs: the border round them, or the glyphs themselves */
internal class StoneGlyphPass(
    val isBorder: Boolean,
    @ColorInt val borderColor: Int,
    val borderWidth: Float,
    val shadow: StoneShadow?,
)
