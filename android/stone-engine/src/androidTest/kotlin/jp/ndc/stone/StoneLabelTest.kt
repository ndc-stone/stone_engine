/*
StoneLabelTest.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.util.TypedValue
import android.view.View
import android.view.View.MeasureSpec
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.ceil
import kotlin.math.roundToInt

/**
 * The label in an app's process, on a device: where the system's font
 * matcher answers, as it does not in the engine's own tests, which run in
 * adb shell (scripts/test-android.sh), and where the engine is reached
 * through the JNI.
 *
 * ./gradlew :stone-engine:connectedDebugAndroidTest, which fetches Android's
 * test platform the first time; or, with what the build has already:
 *
 *     ./gradlew :stone-engine:assembleDebugAndroidTest
 *     adb install -r -t stone-engine/build/outputs/apk/androidTest/debug/stone-engine-debug-androidTest.apk
 *     adb shell am instrument -w jp.ndc.stone.test/androidx.test.runner.AndroidJUnitRunner
 */
@RunWith(AndroidJUnit4::class)
class StoneLabelTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val density = context.resources.displayMetrics.density

    /** The font size in dp that the size in sp comes to, at the device's font scale */
    private fun dp(sp: Float) =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, context.resources.displayMetrics) / density

    private fun <T> withHandle(body: (Long) -> T): T {
        val handle = StoneNative.create()
        try {
            return body(handle)
        } finally {
            StoneNative.destroy(handle)
        }
    }

    private val horizontal = StoneLabelStyle(direction = StoneDirection.HORIZONTAL, fontSize = 16f, lineHeightScale = 1f)

    //--------------------------------------------------------------//
    // Faces
    //--------------------------------------------------------------//

    /** The matcher finds the faces the engine sets each script in by default */
    @Test
    fun setsEachScriptInTheSystemsFace() = withHandle { handle ->
        StoneNative.setProperties(handle, horizontal.ints(), horizontal.floats(16f))
        StoneNative.setText(handle, "Aあ漢😀🇯🇵")
        StoneNative.layout(handle, 1000f, 1000f)
        val list = StoneDisplayList(StoneNative.displayList(handle))
        val files = list.fontPaths.map { it.substringAfterLast('/') }.toSet()

        assertTrue("$files", files.any { it.startsWith("Roboto") })
        // Noto's on AOSP, a maker's own on some devices: Samsung's SECCJK
        assertTrue("$files", files.any { it.contains("CJK") })
        assertTrue("$files", files.any { it.contains("ColorEmoji") })
        // Nothing fell to glyph 0, and the flag is joined into one
        assertEquals(5, list.glyphCount)
    }

    /** Full-width characters fill their em, whatever the face: as the snapshots have them */
    @Test
    fun setsFullWidthCharactersOnTheirEm() = withHandle { handle ->
        StoneNative.setProperties(handle, horizontal.ints(), horizontal.floats(16f))
        StoneNative.setText(handle, "あいうえおかきくけこさしすせそ")
        val size = StoneNative.layout(handle, 96f, 400f)
        assertEquals(96f, size[0], 0.01f)
        assertEquals(48f, size[1], 0.01f)
    }

    //--------------------------------------------------------------//
    // Links
    //--------------------------------------------------------------//

    @Test
    fun findsTheLinkUnderATouch() = withHandle { handle ->
        StoneNative.setProperties(handle, horizontal.ints(), horizontal.floats(16f))
        val document = stoneDocument {
            paragraph {
                text("あ")
                link("https://example.com/") { text("いう") }
                text("え")
            }
        }
        assertTrue(StoneNative.setDocument(handle, document.toJson()))
        StoneNative.layout(handle, 1000f, 1000f)

        assertEquals(0, StoneNative.linkAt(handle, 32f, 8f, 0f))
        assertEquals(-1, StoneNative.linkAt(handle, 8f, 8f, 0f))
        assertEquals(-1, StoneNative.linkAt(handle, 56f, 8f, 0f))
        assertEquals("https://example.com/", StoneNative.linkValue(handle, 0))

        val rects = checkNotNull(StoneNative.linkRects(handle, 0))
        assertEquals(16f, rects[0], 0.01f)
        assertEquals(32f, rects[2], 0.01f)
    }

    //--------------------------------------------------------------//
    // View
    //--------------------------------------------------------------//

    /** A vertical label left to its width is as wide as its lines in the height it is given */
    @Test
    fun measuresVerticalTextToItsLines() = instrumentation.runOnMainSync {
        val view = StoneLabelView(context)
        view.style = StoneLabelStyle(direction = StoneDirection.VERTICAL, fontSize = 16f, lineHeightScale = 1f)
        view.text = "あいうえおかきくけこさしすせそ"

        val em = dp(16f)
        val height = ceil(em * 6 * density).toInt()
        view.measure(
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
            MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
        )
        assertEquals(ceil(em * 3 * density).toDouble(), view.measuredWidth.toDouble(), 1.0)
        assertEquals(height, view.measuredHeight)
    }

    /** A label measures to its text, not to where its alignment puts it */
    @Test
    fun measuresToTheTextHoweverItIsSetInTheRoomOffered() = instrumentation.runOnMainSync {
        val text = "あいうえお"
        val em = dp(16f)

        // Far more room across than the text takes, so a text set anywhere
        // but at the head of it has room in front of it
        val room = ceil(em * 20 * density).toInt()
        val widths = StoneTextAlign.entries.map { textAlign ->
            val view = StoneLabelView(context)
            view.style = StoneLabelStyle(
                direction = StoneDirection.HORIZONTAL,
                fontSize = 16f,
                lineHeightScale = 1f,
                textAlign = textAlign,
            )
            view.text = text
            view.measure(
                MeasureSpec.makeMeasureSpec(room, MeasureSpec.AT_MOST),
                MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
            )
            view.measuredWidth
        }

        // Five characters on their em, whichever way the text is set
        val wanted = ceil(em * 5 * density).toDouble()
        for ((textAlign, width) in StoneTextAlign.entries.zip(widths)) {
            assertEquals("$textAlign", wanted, width.toDouble(), 1.0)
        }
    }

    /** A view set in the text is laid where the engine set it, at its size */
    @Test
    fun placesAttachmentViews() = instrumentation.runOnMainSync {
        val view = StoneLabelView(context)
        view.style = horizontal
        val placed = View(context)
        view.attachmentViewProvider = { id -> if (id == "box") placed else null }
        view.document = stoneDocument {
            paragraph {
                text("あ")
                attachment(StoneAttachment.view("box", 20f, 20f))
                text("い")
            }
        }
        val width = (200 * density).roundToInt()
        view.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
        )
        view.layout(0, 0, view.measuredWidth, view.measuredHeight)

        assertEquals(1, view.childCount)
        assertEquals(placed, view.getChildAt(0))
        assertEquals((20 * density).toDouble(), placed.width.toDouble(), 1.0)
        assertEquals((20 * density).toDouble(), placed.height.toDouble(), 1.0)
        // After the "あ", which fills its em
        assertEquals((dp(16f) * density).toDouble(), placed.left.toDouble(), 1.0)

        // Gone when the document no longer has it
        view.document = stoneDocument { text("あい") }
        view.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
        )
        view.layout(0, 0, view.measuredWidth, view.measuredHeight)
        assertEquals(0, view.childCount)
    }

    /** Read out as the text it sets: a ruby's base, not its reading */
    @Test
    fun readsOutThePlainText() = instrumentation.runOnMainSync {
        val view = StoneLabelView(context)
        view.document = stoneDocument {
            paragraph {
                ruby("漢字", "かんじ")
                text("です")
            }
        }
        val info = view.createAccessibilityNodeInfo()
        assertEquals("漢字です", info.text.toString())
    }
}
