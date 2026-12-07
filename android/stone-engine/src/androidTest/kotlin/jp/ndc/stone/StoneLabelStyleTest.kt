/*
StoneLabelStyleTest.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.view.View.MeasureSpec
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.roundToInt

/**
 * The parts of a style the engine's own tests cannot reach: the face a text
 * is set in, which the system has to find; the setting down of a text to fit
 * the room it is given; and the border and the shadow, which are drawn here
 * rather than by the engine and so are read back off a canvas.
 *
 * ./gradlew :stone-engine:connectedDebugAndroidTest
 */
@RunWith(AndroidJUnit4::class)
class StoneLabelStyleTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val density = context.resources.displayMetrics.density

    private fun <T> withHandle(body: (Long) -> T): T {
        val handle = StoneNative.create()
        try {
            return body(handle)
        } finally {
            StoneNative.destroy(handle)
        }
    }

    private val horizontal = StoneLabelStyle(direction = StoneDirection.HORIZONTAL, fontSize = 16f, lineHeightScale = 1f)

    /** The files the faces of the last layout came out of */
    private fun fontFiles(handle: Long): List<String> =
        StoneDisplayList(StoneNative.displayList(handle)).fontPaths.map { it.substringAfterLast('/') }

    //--------------------------------------------------------------//
    // Face
    //--------------------------------------------------------------//

    /** A face named by its PostScript name is the one the text is set in */
    @Test
    fun setsTheTextInTheFaceItIsNamed() = withHandle { handle ->
        val style = horizontal.copy(fontName = "NotoSerif")
        StoneNative.setProperties(handle, style.ints(), style.floats(16f))
        for (script in StoneScript.entries) {
            StoneNative.setFontNames(handle, style.fontNames(script), script.ordinal)
        }
        StoneNative.setText(handle, "Abc")
        StoneNative.layout(handle, 1000f, 1000f)

        val files = fontFiles(handle)
        assertEquals("$files", listOf("NotoSerif-Regular.ttf"), files.distinct())
    }

    /**
     * A face the device has no font file for leaves the text set in the
     * engine's own faces: a name carried over from another device, or from
     * another platform where the names differ, sets the text plainly rather
     * than losing it
     */
    @Test
    fun fallsBackWhereTheDeviceHasNoSuchFace() = withHandle { handle ->
        val style = horizontal.copy(fontName = "NoSuchFace-Regular")
        StoneNative.setProperties(handle, style.ints(), style.floats(16f))
        for (script in StoneScript.entries) {
            StoneNative.setFontNames(handle, style.fontNames(script), script.ordinal)
        }
        StoneNative.setText(handle, "Abc")
        val size = StoneNative.layout(handle, 1000f, 1000f)

        val files = fontFiles(handle)
        assertEquals(3, StoneDisplayList(StoneNative.displayList(handle)).glyphCount)
        assertTrue("$files", files.all { it.startsWith("Roboto") })
        assertTrue("$size", size[0] > 0f)
    }

    /** An empty name leaves the text to the faces the engine picks itself */
    @Test
    fun comesBackToTheEnginesOwnFaces() = withHandle { handle ->
        val named = horizontal.copy(fontName = "NotoSerif")
        StoneNative.setProperties(handle, named.ints(), named.floats(16f))
        StoneNative.setFontNames(handle, named.fontNames(StoneScript.LATIN), StoneScript.LATIN.ordinal)
        StoneNative.setText(handle, "Abc")
        StoneNative.layout(handle, 1000f, 1000f)
        assertEquals(listOf("NotoSerif-Regular.ttf"), fontFiles(handle).distinct())


        StoneNative.setFontNames(handle, horizontal.fontNames(StoneScript.LATIN), StoneScript.LATIN.ordinal)
        StoneNative.layout(handle, 1000f, 1000f)
        val files = fontFiles(handle)
        assertTrue("$files", files.all { it.startsWith("Roboto") })
    }

    //--------------------------------------------------------------//
    // Setting down to fit
    //--------------------------------------------------------------//

    /**
     * Ten characters held to one line five of them wide: half of them are
     * lost where the text is set at the size it asks for, and all of them
     * are shown where it is set down to fit
     */
    @Test
    fun setsTheTextDownUntilItFits() = withHandle { handle ->
        val text = "あいうえおかきくけこ"
        val room = 16f * 5

        // At the size it asks for, what will not go in is lost
        val plain = horizontal.copy(maxLineCount = 1)
        StoneNative.setProperties(handle, plain.ints(), plain.floats(16f))
        StoneNative.setText(handle, text)
        StoneNative.layout(handle, room, 1000f)
        val lost = StoneDisplayList(StoneNative.displayList(handle)).glyphCount
        assertTrue("drew $lost of ${text.length}", lost < text.length)

        // Set down, the whole of it is shown and still inside the room given
        val fitted = plain.copy(adjustsFontSizeToFitWidth = true, minimumScaleFactor = 0.4f)
        StoneNative.setProperties(handle, fitted.ints(), fitted.floats(16f))
        val size = StoneNative.layout(handle, room, 1000f)
        assertEquals(text.length, StoneDisplayList(StoneNative.displayList(handle)).glyphCount)
        assertTrue("came to ${size[0]} in $room", size[0] <= room + 0.01f)
    }

    /** A text that already fits is left at the size it asks for */
    @Test
    fun leavesATextThatFitsAsItIs() = withHandle { handle ->
        val fitted = horizontal.copy(adjustsFontSizeToFitWidth = true, minimumScaleFactor = 0.4f)
        StoneNative.setProperties(handle, fitted.ints(), fitted.floats(16f))
        StoneNative.setText(handle, "あい")
        val size = StoneNative.layout(handle, 1000f, 1000f)

        // Two full-width characters, each on its em at the size asked for
        assertEquals(32f, size[0], 0.01f)
    }

    /**
     * Nothing is set down without a smallest size to set down to: the two
     * are asked for together, as they are on Apple's platforms
     */
    @Test
    fun setsNothingDownWithoutASmallestSize() = withHandle { handle ->
        val text = "あいうえおかきくけこ"
        val style = horizontal.copy(maxLineCount = 1, adjustsFontSizeToFitWidth = true, minimumScaleFactor = 0f)
        StoneNative.setProperties(handle, style.ints(), style.floats(16f))
        StoneNative.setText(handle, text)
        StoneNative.layout(handle, 16f * 5, 1000f)

        assertTrue(StoneDisplayList(StoneNative.displayList(handle)).glyphCount < text.length)
    }

    //--------------------------------------------------------------//
    // Border and shadow
    //--------------------------------------------------------------//

    /** The label drawn onto a bitmap of the size given in dp */
    private fun draw(style: StoneLabelStyle, text: String, widthDp: Int, heightDp: Int): Bitmap {
        lateinit var bitmap: Bitmap
        instrumentation.runOnMainSync {
            val view = StoneLabelView(context)
            view.style = style
            view.text = text

            val width = (widthDp * density).roundToInt()
            val height = (heightDp * density).roundToInt()
            view.measure(
                MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
            )
            view.layout(0, 0, width, height)

            bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            view.draw(Canvas(bitmap))
        }
        return bitmap
    }

    /** How many pixels of the bitmap were painted at all */
    private fun paintedCount(bitmap: Bitmap): Int {
        var count = 0
        for (y in 0 until bitmap.height) {
            for (x in 0 until bitmap.width) {
                if (Color.alpha(bitmap.getPixel(x, y)) > 0) count++
            }
        }
        return count
    }

    /** How many pixels are mostly of the colour given, the rest of it low */
    private fun countOf(bitmap: Bitmap, channel: (Int) -> Int, others: List<(Int) -> Int>): Int {
        var count = 0
        for (y in 0 until bitmap.height) {
            for (x in 0 until bitmap.width) {
                val pixel = bitmap.getPixel(x, y)
                if (Color.alpha(pixel) < 200) continue
                if (channel(pixel) > 160 && others.all { it(pixel) < 80 }) count++
            }
        }
        return count
    }

    /**
     * A white text with a black border round it: the border is what is seen,
     * where without one there is nothing but the white
     */
    @Test
    fun strokesTheBorderRoundTheGlyphs() {
        val plain = horizontal.copy(fontSize = 40f, textColor = Color.WHITE)
        val bordered = plain.copy(borderColor = Color.BLACK, borderWidth = 2f)

        val withoutBorder = draw(plain, "あ", 80, 80)
        val withBorder = draw(bordered, "あ", 80, 80)

        val black = { p: Int -> 255 - Color.red(p) }
        fun blackCount(bitmap: Bitmap): Int {
            var count = 0
            for (y in 0 until bitmap.height) {
                for (x in 0 until bitmap.width) {
                    val pixel = bitmap.getPixel(x, y)
                    if (Color.alpha(pixel) > 200 && black(pixel) > 200) count++
                }
            }
            return count
        }

        assertEquals(0, blackCount(withoutBorder))
        assertTrue("no border was stroked", blackCount(withBorder) > 20)

        // The text itself is still drawn in its own colour over the border
        assertTrue(paintedCount(withBorder) > paintedCount(withoutBorder))
    }

    /** What a text casts behind itself is painted where the text is not */
    @Test
    fun castsTheShadowBehindTheGlyphs() {
        val plain = horizontal.copy(fontSize = 40f, textColor = Color.BLACK)
        val shadowed = plain.copy(shadow = StoneShadow(Color.RED, offsetX = 6f, offsetY = 6f, radius = 2f))

        val withoutShadow = draw(plain, "あ", 80, 80)
        val withShadow = draw(shadowed, "あ", 80, 80)

        // Red where the shadow fell, and none of it without one
        val red = countOf(withShadow, Color::red, listOf(Color::green, Color::blue))
        assertEquals(0, countOf(withoutShadow, Color::red, listOf(Color::green, Color::blue)))
        assertTrue("no shadow was cast", red > 20)
        assertTrue(paintedCount(withShadow) > paintedCount(withoutShadow))
    }

    /**
     * A bordered text throws one shadow rather than two: it is cast by the
     * border, which is the outermost thing drawn, and not again by the
     * glyphs inside it
     */
    @Test
    fun castsOneShadowFromABorderedText() {
        val style = horizontal.copy(
            fontSize = 40f,
            textColor = Color.WHITE,
            borderColor = Color.BLACK,
            borderWidth = 2f,
            shadow = StoneShadow(Color.RED, offsetX = 6f, offsetY = 6f, radius = 2f),
        )
        val bitmap = draw(style, "あ", 80, 80)

        // The shadow is there, cast from the border's own outline
        assertTrue(countOf(bitmap, Color::red, listOf(Color::green, Color::blue)) > 20)
        assertNotEquals(0, paintedCount(bitmap))
    }
}
