/*
StoneLabelView.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.util.AttributeSet
import android.util.TypedValue
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.ceil
import kotlin.math.min

/**
 * A text set by stone, vertically or across: the engine lays it out and says
 * which glyph goes where, and this draws them with Canvas.drawGlyphs.
 *
 * Given a plain [text] or a rich [document], and set as [style] says. The
 * images a document sets among its characters are drawn from
 * [imageProvider], and the views it sets there are asked of
 * [attachmentViewProvider] and put where they were set. Links answer to
 * [onLinkClick], and to nothing while it is not set.
 *
 * Measures to its text where it is left to (wrap_content): a vertical text
 * as wide as its lines come to in the height it is given, a horizontal one
 * as tall
 */
open class StoneLabelView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : ViewGroup(context, attrs) {

    /** The engine's label, let go when this is */
    private class Native {
        val handle = StoneNative.create()
        protected fun finalize() = StoneNative.destroy(handle)
    }
    private val native = Native()
    internal val handle get() = native.handle

    //--------------------------------------------------------------//
    // Content
    //--------------------------------------------------------------//

    /** A plain text, its readings written as [StoneLabelStyle.rubyNotation] says */
    open var text: String? = null
        set(value) {
            field = value
            documentField = null
            markdownField = null
            StoneNative.setText(handle, value ?: "")
            contentChanged()
        }

    private var documentField: StoneDocument? = null

    /** A rich text, set in place of [text] */
    open var document: StoneDocument?
        get() = documentField
        set(value) {
            documentField = value
            markdownField = null
            if (value == null) {
                StoneNative.setText(handle, text ?: "")
            } else {
                check(StoneNative.setDocument(handle, value.toJson())) { "the engine could not read the document" }
            }
            contentChanged()
        }

    private var markdownField: String? = null

    /**
     * A text in Markdown, set in place of [text]: emphasis with sesame dots,
     * strong emphasis in bold, lists, quotations and code in boxes, tables.
     * Readings are read out of it as [StoneLabelStyle.rubyNotation] says
     */
    open var markdown: String?
        get() = markdownField
        set(value) {
            documentField = null
            if (value == null) {
                markdownField = null
                StoneNative.setText(handle, text ?: "")
            } else {
                markdownField = value
                StoneNative.setMarkdown(handle, value)
            }
            contentChanged()
        }

    var style: StoneLabelStyle = StoneLabelStyle()
        set(value) {
            if (field == value) return
            field = value
            applyStyle()
            contentChanged()
        }

    /** The images set in a document, by the names they were set with */
    var imageProvider: ((String) -> Drawable?)? = null
        set(value) {
            field = value
            invalidate()
        }

    /** The views set in a document, by the names they were set with: asked once for each */
    var attachmentViewProvider: ((String) -> View?)? = null
        set(value) {
            field = value
            for (view in attachmentViews.values) removeView(view)
            attachmentViews.clear()
            requestLayout()
        }

    /** What is done with a link that is tapped, given where it leads */
    var onLinkClick: ((String) -> Unit)? = null
        set(value) {
            field = value
            if (value == null) finishTrackingLink(follow = false)
        }

    /** The colour laid under a link while it is being pressed */
    var linkHighlightColor: Int = 0x4D8E8E93

    /** How far off a link a touch may land and still reach it, in dp */
    var linkHitTolerance: Float = 8f

    internal val density get() = resources.displayMetrics.density

    init {
        setWillNotDraw(false)
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        applyStyle()
    }

    /** The font size in dp: the size in sp, as the user has asked text to be, in the dp the engine measures in */
    internal val fontSizeDp: Float
        get() = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, style.fontSize, resources.displayMetrics) / density

    /** The style as the engine is given it: a subclass may hold some of it fixed */
    internal open fun engineStyle(style: StoneLabelStyle) = style

    private fun applyStyle() {
        val style = engineStyle(style)
        setProperties(style)
        for (script in StoneScript.entries) {
            StoneNative.setFontNames(handle, style.fontNames(script), script.ordinal)
        }
    }

    private fun setProperties(style: StoneLabelStyle) {
        StoneNative.setProperties(handle, style.ints(), style.floats(fontSizeDp))
    }

    /**
     * The style a measuring layout is made with: the text set at the head of
     * the room it is offered, however it is to be set in the end.
     *
     * The engine lays a text out where the style says in the room it is told
     * about, and what it hands back reaches from the edge of that room to the
     * far side of the text. A text set in the middle of a room wider than it
     * needs would therefore measure as half the room over, and the view would
     * be given that much. Measured at the head of the room there is nothing in
     * front of the text, so what comes back is the text itself; it is laid out
     * again, as it is to be set, in the size this view then comes to
     */
    private val StoneLabelStyle.measuring: StoneLabelStyle
        get() = copy(textAlign = StoneTextAlign.LEADING, directionAlign = StoneDirectionAlign.START)

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration?) {
        super.onConfigurationChanged(newConfig)
        // The size text is asked to be may have changed
        applyStyle()
        contentChanged()
    }

    //--------------------------------------------------------------//
    // Layout
    //--------------------------------------------------------------//

    /** Counts the changes to what is set, so that a layout knows it is out of date */
    private var contentVersion = 0
    private var displayList: StoneDisplayList? = null
    private var displayListKey: Triple<Int, Float, Float>? = null

    internal fun contentChanged() {
        contentVersion++
        finishTrackingLink(follow = false)
        requestLayout()
        invalidate()
    }

    /** Lays out in the size given in pixels, the padding inside it; what it comes to, in dp */
    private fun layoutText(widthPx: Int, heightPx: Int): FloatArray {
        val width = (widthPx - paddingLeft - paddingRight).coerceAtLeast(0) / density
        val height = (heightPx - paddingTop - paddingBottom).coerceAtLeast(0) / density
        return StoneNative.layout(handle, width, height)
    }

    /** At least how big the text is to be measured, in dp: an empty text being edited has room for the caret */
    internal open fun minimumTextSize(width: Float, height: Float): FloatArray = floatArrayOf(0f, 0f)

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        // Nothing to go by is as good as no end: a size no text reaches
        val unbounded = 1_000_000
        fun available(spec: Int) =
            if (MeasureSpec.getMode(spec) == MeasureSpec.UNSPECIFIED) unbounded else MeasureSpec.getSize(spec)

        val style = engineStyle(style)
        val measuring = style.measuring
        val isAligned = measuring != style
        if (isAligned) setProperties(measuring)
        val rendered = layoutText(available(widthMeasureSpec), available(heightMeasureSpec))
        if (isAligned) setProperties(style)

        val minimum = minimumTextSize(rendered[0], rendered[1])
        rendered[0] = maxOf(rendered[0], minimum[0])
        rendered[1] = maxOf(rendered[1], minimum[1])
        fun measured(spec: Int, renderedDp: Float, padding: Int, minimum: Int): Int {
            val wanted = maxOf(ceil(renderedDp * density).toInt() + padding, minimum)
            return when (MeasureSpec.getMode(spec)) {
                MeasureSpec.EXACTLY -> MeasureSpec.getSize(spec)
                MeasureSpec.AT_MOST -> min(wanted, MeasureSpec.getSize(spec))
                else -> wanted
            }
        }
        setMeasuredDimension(
            measured(widthMeasureSpec, rendered[0], paddingLeft + paddingRight, suggestedMinimumWidth),
            measured(heightMeasureSpec, rendered[1], paddingTop + paddingBottom, suggestedMinimumHeight),
        )
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        // Laid out again in the size it came to: a vertical text measured in
        // a wider size starts its lines at the right of that
        layoutText(r - l, b - t)
        val width = (r - l - paddingLeft - paddingRight) / density
        val height = (b - t - paddingTop - paddingBottom) / density
        val key = Triple(contentVersion, width, height)
        if (displayListKey != key || displayList == null) {
            displayList = StoneDisplayList(StoneNative.displayList(handle))
            displayListKey = key
            invalidate()
        }
        layoutAttachmentViews()
    }

    /** The views being shown, by the names they were asked for with */
    private val attachmentViews = HashMap<String, View>()

    private fun layoutAttachmentViews() {
        val list = displayList ?: return
        val provider = attachmentViewProvider
        val shown = HashSet<String>()
        if (provider != null) {
            list.forEachView { id, rect ->
                if (!shown.add(id)) return@forEachView
                val view = attachmentViews[id] ?: provider(id)?.also { view ->
                    attachmentViews[id] = view
                    if (view.parent !== this) addViewInLayout(view, -1, generateDefaultLayoutParams(), true)
                } ?: return@forEachView
                val left = paddingLeft + (rect.left * density).toInt()
                val top = paddingTop + (rect.top * density).toInt()
                val right = paddingLeft + (rect.right * density).toInt()
                val bottom = paddingTop + (rect.bottom * density).toInt()
                view.measure(
                    MeasureSpec.makeMeasureSpec(right - left, MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(bottom - top, MeasureSpec.EXACTLY),
                )
                view.layout(left, top, right, bottom)
            }
        }
        val gone = attachmentViews.keys.filter { it !in shown }
        for (id in gone) {
            removeViewInLayout(attachmentViews.remove(id))
        }
    }

    override fun generateDefaultLayoutParams(): LayoutParams =
        LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)

    //--------------------------------------------------------------//
    // Drawing
    //--------------------------------------------------------------//

    private val clipBounds = Rect()
    private val clipDp = RectF()
    private val highlightPaint = Paint(Paint.ANTI_ALIAS_FLAG)

    /** How long the last draw took, in microseconds */
    var lastDrawMicros: Float = 0f
        private set

    /** How long the engine took to hand over what the last layout draws, in microseconds */
    val lastDisplayListMicros: Float get() = displayList?.buildMicros ?: 0f

    override fun onDraw(canvas: Canvas) {
        val list = displayList ?: return
        val start = System.nanoTime()

        canvas.save()
        canvas.translate(paddingLeft.toFloat(), paddingTop.toFloat())
        canvas.scale(density, density)

        // Only what falls in the part being drawn: in a long text in a
        // scroll view, the part on the screen
        canvas.getClipBounds(clipBounds)
        clipDp.set(clipBounds)
        clipDp.inset(-1f, -1f)

        list.draw(canvas, clipDp, imageProvider, style.decoration) {
            drawUnderText(it)
            drawPressedLink(it)
        }
        drawOverText(canvas)
        canvas.restore()

        lastDrawMicros = (System.nanoTime() - start) / 1000f
    }

    /** Drawn under the glyphs, in dp: a selection */
    internal open fun drawUnderText(canvas: Canvas) {}

    /** Drawn over the text, in dp: a caret, the handles of a selection */
    internal open fun drawOverText(canvas: Canvas) {}

    //--------------------------------------------------------------//
    // Links
    //--------------------------------------------------------------//

    /** The link a touch began on, and the one being pressed: that link while the finger stays on it */
    private var trackingLink = -1
    private var pressedLink = -1
    private var trackingRects: FloatArray? = null

    private fun drawPressedLink(canvas: Canvas) {
        val rects = trackingRects ?: return
        if (pressedLink < 0) return
        highlightPaint.color = linkHighlightColor
        for (index in 0 until rects.size / 4) {
            val x = rects[index * 4]
            val y = rects[index * 4 + 1]
            val w = rects[index * 4 + 2]
            val h = rects[index * 4 + 3]
            val radius = minOf(4f, w * 0.25f, h * 0.25f)
            canvas.drawRoundRect(x, y, x + w, y + h, radius, radius, highlightPaint)
        }
    }

    private fun isOnTrackingLink(x: Float, y: Float): Boolean {
        val rects = trackingRects ?: return false
        val tolerance = linkHitTolerance * 2
        for (index in 0 until rects.size / 4) {
            val left = rects[index * 4] - tolerance
            val top = rects[index * 4 + 1] - tolerance
            val right = rects[index * 4] + rects[index * 4 + 2] + tolerance
            val bottom = rects[index * 4 + 1] + rects[index * 4 + 3] + tolerance
            if (x in left..right && y in top..bottom) return true
        }
        return false
    }

    private fun finishTrackingLink(follow: Boolean) {
        val link = pressedLink
        trackingLink = -1
        pressedLink = -1
        trackingRects = null
        invalidate()
        if (follow && link >= 0) {
            val value = StoneNative.linkValue(handle, link) ?: return
            onLinkClick?.invoke(value)
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (onLinkClick == null) return super.onTouchEvent(event)
        val x = (event.x - paddingLeft) / density
        val y = (event.y - paddingTop) / density

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val link = StoneNative.linkAt(handle, x, y, linkHitTolerance)
                if (link < 0) return super.onTouchEvent(event)
                trackingLink = link
                pressedLink = link
                trackingRects = StoneNative.linkRects(handle, link)
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (trackingLink < 0) return super.onTouchEvent(event)
                val pressed = if (isOnTrackingLink(x, y)) trackingLink else -1
                if (pressed != pressedLink) {
                    pressedLink = pressed
                    invalidate()
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                if (trackingLink < 0) return super.onTouchEvent(event)
                val follow = pressedLink >= 0
                if (follow) performClick()
                finishTrackingLink(follow)
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                if (trackingLink < 0) return super.onTouchEvent(event)
                finishTrackingLink(follow = false)
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    override fun performClick(): Boolean = super.performClick()

    //--------------------------------------------------------------//
    // Accessibility
    //--------------------------------------------------------------//

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        // Read out as the text it sets, a reading given in place of nothing
        info.text = StoneNative.plainText(handle)
        info.className = "android.widget.TextView"
    }

    //--------------------------------------------------------------//
    // Measurements
    //--------------------------------------------------------------//

    /** How many glyphs and runs of them the last layout draws */
    val glyphCount: Int get() = displayList?.glyphCount ?: 0
    val glyphRunCount: Int get() = displayList?.runCount ?: 0
}
