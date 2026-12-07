/*
StoneLabelStyle.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.graphics.Color
import androidx.annotation.ColorInt

/** Which way the lines go: across and down, or down and to the left */
enum class StoneDirection { HORIZONTAL, VERTICAL }

/** How punctuation is set: a whole em, half an em, or as stone sets it */
enum class StonePunctuationMode { WHOLE, HALF, STONE }

/** In the order of the engine's STTextAlign */
enum class StoneTextAlign { LEADING, CENTER, TRAILING, JUSTIFY }

/** Where the lines go across the label: from its start, its middle, its end */
enum class StoneDirectionAlign { START, MIDDLE, END }

/** How a reading is written in a plain text: not at all, 青空文庫's ｜漢字《かんじ》, or {漢字|かんじ} */
enum class StoneRubyNotation { NONE, AOZORA, BRACES }

/**
 * How a label sets its text. Sizes in sp for the text and dp otherwise, as
 * Android measures them
 */
data class StoneLabelStyle(
    val direction: StoneDirection = StoneDirection.VERTICAL,
    /** In sp, so that it follows the size the user has asked text to be */
    val fontSize: Float = 17f,
    val lineHeightScale: Float = 1.75f,
    @ColorInt val textColor: Int = Color.BLACK,
    /** 0 for the engine's own */
    @ColorInt val linkColor: Int = 0,
    val punctuationMode: StonePunctuationMode = StonePunctuationMode.STONE,
    val textAlign: StoneTextAlign = StoneTextAlign.LEADING,
    val directionAlign: StoneDirectionAlign = StoneDirectionAlign.START,
    val isKinsokuAvailable: Boolean = true,
    val isFixedWidth: Boolean = false,
    val isSingleLine: Boolean = false,
    val isTateChuYokoAllowed: Boolean = true,
    val rubyNotation: StoneRubyNotation = StoneRubyNotation.NONE,
    val rubyFontScale: Float = 0.5f,
    /** 0 for as many as there are */
    val maxLineCount: Int = 0,
    val showsEllipsis: Boolean = false,
    /**
     * Whether the text is set down until the whole of it fits the room it is
     * given, rather than losing what will not go in.
     *
     * It is set down no further than [minimumScaleFactor], and where even
     * that will not hold it, it is set there and shows as much as it can
     */
    val adjustsFontSizeToFitWidth: Boolean = false,
    /**
     * The smallest the text may be set down to, as a part of [fontSize].
     * Nothing is set down at nought, whatever [adjustsFontSizeToFitWidth]
     * says: half is as small as a reader will follow for most text
     */
    val minimumScaleFactor: Float = 0f,
) {
    /** As StoneNative.swift reads them, the font size in dp */
    internal fun ints(): IntArray = intArrayOf(
        direction.ordinal,
        punctuationMode.ordinal,
        textAlign.ordinal,
        directionAlign.ordinal,
        if (isKinsokuAvailable) 1 else 0,
        if (isFixedWidth) 1 else 0,
        if (isSingleLine) 1 else 0,
        if (isTateChuYokoAllowed) 1 else 0,
        rubyNotation.ordinal,
        maxLineCount,
        if (showsEllipsis) 1 else 0,
        textColor,
        linkColor,
        if (adjustsFontSizeToFitWidth) 1 else 0,
    )

    internal fun floats(fontSizeDp: Float): FloatArray =
        floatArrayOf(fontSizeDp, lineHeightScale, rubyFontScale, minimumScaleFactor)
}
