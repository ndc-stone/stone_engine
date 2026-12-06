/*
StoneTextView.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.icu.text.BreakIterator
import android.os.SystemClock
import android.text.Editable
import android.text.InputType
import android.text.Selection
import android.text.SpanWatcher
import android.text.Spannable
import android.text.Spanned
import android.text.TextWatcher
import android.util.AttributeSet
import android.util.TypedValue
import android.view.ActionMode
import android.view.GestureDetector
import android.view.KeyEvent
import android.view.Menu
import android.view.MenuItem
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.CursorAnchorInfo
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.widget.Magnifier
import java.util.Locale
import kotlin.math.hypot

/**
 * A plain text that is edited where it is set, vertically or across: the
 * engine lays it out as [StoneLabelView] does, and says where the caret and
 * the selection are; this takes the keyboard's input and the touches.
 *
 * The text is held in [editable], in UTF-16 as Android edits text, and
 * handed to the engine whole after each change. The engine counts places
 * in characters (graphemes), which the table it hands back turns UTF-16
 * offsets into. Readings are not read out of the text ([StoneLabelStyle.rubyNotation]
 * is held at none), so that each character of it is one the engine sets.
 *
 * It grows with its text as a label does: put it in a ScrollView, or a
 * HorizontalScrollView for a vertical text, and it keeps the caret in view
 */
open class StoneTextView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : StoneLabelView(context, attrs) {

    //--------------------------------------------------------------//
    // Text
    //--------------------------------------------------------------//

    /** The text being edited, with its selection and what the keyboard is composing */
    val editable: Editable = Editable.Factory.getInstance().newEditable("")

    /** The text as it stands; setting it starts the history of edits over */
    override var text: String?
        get() = editable.toString()
        set(value) {
            history.clear()
            isSettingText = true
            editable.replace(0, editable.length, value ?: "")
            isSettingText = false
            Selection.setSelection(editable, editable.length)
        }

    /** Only a plain text is edited */
    override var document: StoneDocument?
        get() = null
        set(value) {
            throw UnsupportedOperationException("a StoneTextView edits a plain text: set its text")
        }

    override var markdown: String?
        get() = null
        set(value) {
            throw UnsupportedOperationException("a StoneTextView edits a plain text: set its text")
        }

    /** Whether the text can be changed, or only selected and copied */
    var isEditable: Boolean = true
        set(value) {
            field = value
            inputMethodManager.restartInput(this)
        }

    /** Told the text after each change */
    var onTextChanged: ((String) -> Unit)? = null

    /** Told the selection, in UTF-16, after each change */
    var onSelectionChanged: ((start: Int, end: Int) -> Unit)? = null

    /** Where the selection begins and ends, in UTF-16: the same for the caret */
    val selectionStart: Int get() = Selection.getSelectionStart(editable).coerceAtLeast(0)
    val selectionEnd: Int get() = Selection.getSelectionEnd(editable).coerceAtLeast(0)

    fun setSelection(start: Int, end: Int = start) {
        val length = editable.length
        Selection.setSelection(editable, start.coerceIn(0, length), end.coerceIn(0, length))
    }

    //--------------------------------------------------------------//
    // Colours
    //--------------------------------------------------------------//

    /** The theme's accent, which the caret and the handles are drawn in */
    private val accentColor: Int = TypedValue().let { value ->
        if (context.theme.resolveAttribute(android.R.attr.colorAccent, value, true)) value.data else 0xFF1A73E8.toInt()
    }

    var cursorColor: Int = accentColor
    var handleColor: Int = accentColor
    var selectionColor: Int = (accentColor and 0x00FFFFFF) or 0x40000000

    //--------------------------------------------------------------//
    // Init
    //--------------------------------------------------------------//

    private val inputMethodManager = context.getSystemService(InputMethodManager::class.java)

    override fun engineStyle(style: StoneLabelStyle) = style.copy(rubyNotation = StoneRubyNotation.NONE)

    /** Room for the caret on an empty line: a line across the lines */
    override fun minimumTextSize(width: Float, height: Float): FloatArray {
        val line = fontSizeDp * style.lineHeightScale
        return if (style.direction == StoneDirection.VERTICAL) floatArrayOf(line, fontSizeDp) else floatArrayOf(fontSizeDp, line)
    }

    //--------------------------------------------------------------//
    // Places
    //--------------------------------------------------------------//

    /** Where each character begins in UTF-16, and the length after the last */
    private var characterStarts = intArrayOf(0)

    private val characterCount get() = characterStarts.size - 1

    /** The character a UTF-16 offset is in or before */
    private fun characterIndex(offset: Int): Int {
        var low = 0
        var high = characterCount
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (characterStarts[middle] <= offset) low = middle else high = middle - 1
        }
        return low
    }

    private fun offset(characterIndex: Int) = characterStarts[characterIndex.coerceIn(0, characterCount)]

    /** The point in dp a touch in pixels is at, in the text's own space */
    private fun textPoint(x: Float, y: Float) = floatArrayOf((x - paddingLeft) / density, (y - paddingTop) / density)

    private fun closestOffset(x: Float, y: Float): Int {
        val point = textPoint(x, y)
        return offset(StoneNative.closestIndex(handle, point[0], point[1]))
    }

    /** The caret at a UTF-16 offset, in dp */
    private fun caretRect(offset: Int): RectF {
        val frame = StoneNative.cursorFrame(handle, characterIndex(offset))
        return RectF(frame[0], frame[1], frame[0] + frame[2], frame[1] + frame[3])
    }

    /** In pixels in this view, from dp in the text's */
    private fun toView(rect: RectF) = Rect(
        (rect.left * density).toInt() + paddingLeft,
        (rect.top * density).toInt() + paddingTop,
        (rect.right * density).toInt() + paddingLeft,
        (rect.bottom * density).toInt() + paddingTop,
    )

    private val isVertical get() = style.direction == StoneDirection.VERTICAL

    //--------------------------------------------------------------//
    // Changes
    //--------------------------------------------------------------//

    private var isSettingText = false
    private var batchDepth = 0
    private var needsToShowCaret = false
    private var lastSelection = Pair(-1, -1)

    /** Hears the text change, and its selection and composing spans move */
    private inner class Watcher : TextWatcher, SpanWatcher {
        private var removed: CharSequence = ""
        private var selectionBefore = Pair(0, 0)

        override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) {
            removed = s.subSequence(start, start + count).toString()
            selectionBefore = Pair(selectionStart, selectionEnd)
        }

        override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) {
            if (!isSettingText) {
                history.record(start, removed.toString(), s.subSequence(start, start + count).toString(), selectionBefore)
            }
        }

        override fun afterTextChanged(s: Editable) {
            textDidChange()
        }

        override fun onSpanAdded(text: Spannable, what: Any, start: Int, end: Int) = spanDidChange(what)
        override fun onSpanRemoved(text: Spannable, what: Any, start: Int, end: Int) = spanDidChange(what)
        override fun onSpanChanged(text: Spannable, what: Any, ostart: Int, oend: Int, nstart: Int, nend: Int) = spanDidChange(what)
    }

    private fun textDidChange() {
        super.text = editable.toString()
        characterStarts = StoneNative.characterStarts(handle)
        needsToShowCaret = true
        stopActionModeIfTyping()
        onTextChanged?.invoke(editable.toString())
        stateDidChange()
    }

    private var isStateChangePosted = false

    /** A selection or a composition moved, or anything else marked in the text: told once the change is done */
    private fun spanDidChange(what: Any) {
        if (what === watcher || isStateChangePosted) return
        isStateChangePosted = true
        post {
            isStateChangePosted = false
            stateDidChange()
        }
    }

    /** After an edit, or a selection or composition moved: drawn again, and the keyboard told */
    private fun stateDidChange() {
        if (batchDepth > 0) return
        val selection = Pair(selectionStart, selectionEnd)
        if (selection != lastSelection) {
            lastSelection = selection
            needsToShowCaret = true
            onSelectionChanged?.invoke(selection.first, selection.second)
        }
        restartBlink()
        invalidate()
        inputMethodManager.updateSelection(
            this, selectionStart, selectionEnd,
            BaseInputConnection.getComposingSpanStart(editable), BaseInputConnection.getComposingSpanEnd(editable),
        )
        if (cursorUpdateMode and InputConnection.CURSOR_UPDATE_MONITOR != 0) post { sendCursorAnchorInfo() }
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        if (needsToShowCaret && hasFocus()) {
            needsToShowCaret = false
            // Once the parent has laid this out where it now is
            post { requestRectangleOnScreen(toView(caretRect(selectionEnd)).apply { inset(-paddingLeft / 2, -paddingTop / 2) }) }
        }
    }

    //--------------------------------------------------------------//
    // Editing
    //--------------------------------------------------------------//

    /** Puts text in place of the selection, as typing does */
    fun replaceSelection(text: CharSequence) {
        if (!isEditable) return
        val start = minOf(selectionStart, selectionEnd)
        val end = maxOf(selectionStart, selectionEnd)
        BaseInputConnection.removeComposingSpans(editable)
        editable.replace(start, end, text)
        setSelection(start + text.length)
    }

    /** Takes away the selection, or the character before the caret */
    private fun deleteBackward() {
        if (!isEditable) return
        val start = minOf(selectionStart, selectionEnd)
        val end = maxOf(selectionStart, selectionEnd)
        if (start != end) {
            editable.delete(start, end)
        } else if (start > 0) {
            editable.delete(offset(characterIndex(start - 1)), start)
        }
    }

    private fun deleteForward() {
        if (!isEditable) return
        val start = minOf(selectionStart, selectionEnd)
        val end = maxOf(selectionStart, selectionEnd)
        if (start != end) {
            editable.delete(start, end)
        } else if (start < editable.length) {
            editable.delete(start, offset(characterIndex(start) + 1))
        }
    }

    fun selectAll() {
        setSelection(0, editable.length)
        history.breakGroup()
    }

    fun copy(): Boolean {
        val start = minOf(selectionStart, selectionEnd)
        val end = maxOf(selectionStart, selectionEnd)
        if (start == end) return false
        clipboard.setPrimaryClip(ClipData.newPlainText(null, editable.subSequence(start, end).toString()))
        return true
    }

    fun cut() {
        if (isEditable && copy()) deleteBackward()
    }

    fun paste() {
        val clip = clipboard.primaryClip ?: return
        if (clip.itemCount == 0) return
        history.breakGroup()
        replaceSelection(clip.getItemAt(0).coerceToText(context))
        history.breakGroup()
    }

    private val clipboard get() = context.getSystemService(ClipboardManager::class.java)

    //--------------------------------------------------------------//
    // Undo
    //--------------------------------------------------------------//

    /** Takes back the last group of edits: what was typed at a stretch, or one paste */
    fun undo() = history.undo()
    fun redo() = history.redo()
    val canUndo get() = history.canUndo
    val canRedo get() = history.canRedo

    private val history = EditHistory()

    /**
     * The edits, in UTF-16. What is typed at a stretch, and what a keyboard
     * composes and commits, goes back in one; a line break, a move of the
     * caret, or a pause starts another
     */
    private inner class EditHistory {
        private inner class Edit(
            var start: Int,
            var removed: String,
            var inserted: String,
            val selectionBefore: Pair<Int, Int>,
        ) {
            var time = SystemClock.uptimeMillis()
        }

        private val undos = ArrayList<Edit>()
        private val redos = ArrayList<Edit>()
        private var isReplaying = false
        private var isGroupOpen = false

        val canUndo get() = undos.isNotEmpty()
        val canRedo get() = redos.isNotEmpty()

        fun clear() {
            undos.clear()
            redos.clear()
            isGroupOpen = false
        }

        fun breakGroup() {
            isGroupOpen = false
        }

        fun record(start: Int, removed: String, inserted: String, selectionBefore: Pair<Int, Int>) {
            if (isReplaying) return
            redos.clear()
            val now = SystemClock.uptimeMillis()
            val last = undos.lastOrNull()
            if (last != null && isGroupOpen && now - last.time < 1500 && merge(last, start, removed, inserted)) {
                last.time = now
            } else {
                undos.add(Edit(start, removed, inserted, selectionBefore))
                if (undos.size > 200) undos.removeAt(0)
            }
            isGroupOpen = '\n' !in inserted
        }

        /** Whether the edit goes on from the last: within what it put in, or deleting on back from it */
        private fun merge(last: Edit, start: Int, removed: String, inserted: String): Boolean {
            val lastEnd = last.start + last.inserted.length
            if (start >= last.start && start + removed.length <= lastEnd) {
                val offset = start - last.start
                last.inserted = last.inserted.substring(0, offset) + inserted + last.inserted.substring(offset + removed.length)
                return true
            }
            if (inserted.isEmpty() && start + removed.length == last.start && last.inserted.isEmpty()) {
                last.start = start
                last.removed = removed + last.removed
                return true
            }
            return false
        }

        fun undo() {
            val edit = undos.removeLastOrNull() ?: return
            replay(edit.start, edit.inserted.length, edit.removed)
            setSelection(edit.selectionBefore.first, edit.selectionBefore.second)
            redos.add(edit)
        }

        fun redo() {
            val edit = redos.removeLastOrNull() ?: return
            replay(edit.start, edit.removed.length, edit.inserted)
            setSelection(edit.start + edit.inserted.length)
            undos.add(edit)
        }

        private fun replay(start: Int, length: Int, text: String) {
            isReplaying = true
            BaseInputConnection.removeComposingSpans(editable)
            editable.replace(start, start + length, text)
            isReplaying = false
            isGroupOpen = false
        }
    }

    //--------------------------------------------------------------//
    // Keyboard
    //--------------------------------------------------------------//

    override fun onCheckIsTextEditor() = true

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
        outAttrs.inputType = if (isEditable) {
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        } else {
            InputType.TYPE_NULL
        }
        outAttrs.imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_ACTION_NONE
        outAttrs.initialSelStart = selectionStart
        outAttrs.initialSelEnd = selectionEnd
        outAttrs.setInitialSurroundingText(editable)
        return Connection()
    }

    private var cursorUpdateMode = 0

    /** The keyboard's way into the text: Android's own, on [editable] */
    private inner class Connection : BaseInputConnection(this@StoneTextView, true) {
        override fun getEditable(): Editable = this@StoneTextView.editable

        override fun beginBatchEdit(): Boolean {
            batchDepth++
            return true
        }

        override fun endBatchEdit(): Boolean {
            if (batchDepth > 0) batchDepth--
            if (batchDepth == 0) stateDidChange()
            return batchDepth > 0
        }

        override fun commitText(text: CharSequence, newCursorPosition: Int): Boolean {
            if (!isEditable) return false
            return super.commitText(text, newCursorPosition).also { history.breakGroupIfNewline(text) }
        }

        override fun setComposingText(text: CharSequence, newCursorPosition: Int): Boolean {
            if (!isEditable) return false
            return super.setComposingText(text, newCursorPosition)
        }

        override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
            if (!isEditable) return false
            return super.deleteSurroundingText(beforeLength, afterLength)
        }

        override fun performContextMenuAction(id: Int): Boolean {
            when (id) {
                android.R.id.selectAll -> selectAll()
                android.R.id.copy -> copy()
                android.R.id.cut -> cut()
                android.R.id.paste -> paste()
                else -> return false
            }
            return true
        }

        override fun requestCursorUpdates(cursorUpdateMode: Int): Boolean {
            this@StoneTextView.cursorUpdateMode = cursorUpdateMode
            if (cursorUpdateMode and InputConnection.CURSOR_UPDATE_IMMEDIATE != 0) post { sendCursorAnchorInfo() }
            return true
        }

        override fun closeConnection() {
            super.closeConnection()
            batchDepth = 0
        }
    }

    private fun EditHistory.breakGroupIfNewline(text: CharSequence) {
        if ('\n' in text) breakGroup()
    }

    /** Where the caret and what is being composed are on the screen: for a keyboard that sets its candidates by them */
    private fun sendCursorAnchorInfo() {
        if (!isAttachedToWindow) return
        val builder = CursorAnchorInfo.Builder()
        val selection = caretRect(selectionEnd)
        val scale = density
        val matrix = android.graphics.Matrix()
        val location = IntArray(2)
        getLocationOnScreen(location)
        matrix.setScale(scale, scale)
        matrix.postTranslate((location[0] + paddingLeft).toFloat(), (location[1] + paddingTop).toFloat())
        builder.setMatrix(matrix)
        builder.setSelectionRange(selectionStart, selectionEnd)
        builder.setInsertionMarkerLocation(selection.left, selection.top, selection.bottom, selection.bottom, CursorAnchorInfo.FLAG_HAS_VISIBLE_REGION)
        val composingStart = BaseInputConnection.getComposingSpanStart(editable)
        val composingEnd = BaseInputConnection.getComposingSpanEnd(editable)
        if (composingStart in 0 until composingEnd) {
            builder.setComposingText(composingStart, editable.subSequence(composingStart, composingEnd))
            for (offset in composingStart until composingEnd) {
                val box = StoneNative.rangeRects(handle, characterIndex(offset), characterIndex(offset) + 1)
                if (box.size >= 4) {
                    builder.addCharacterBounds(offset, box[0], box[1], box[0] + box[2], box[1] + box[3], CursorAnchorInfo.FLAG_HAS_VISIBLE_REGION)
                }
            }
        }
        inputMethodManager.updateCursorAnchorInfo(this, builder.build())
    }

    /** Where the caret goes for a line up or down: kept across a run of them, so that it comes back over short lines */
    private var lineMoveAnchor: FloatArray? = null

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val shift = event.isShiftPressed
        if (event.isCtrlPressed) {
            when (keyCode) {
                KeyEvent.KEYCODE_A -> selectAll()
                KeyEvent.KEYCODE_C -> copy()
                KeyEvent.KEYCODE_X -> cut()
                KeyEvent.KEYCODE_V -> paste()
                KeyEvent.KEYCODE_Z -> if (shift) redo() else undo()
                KeyEvent.KEYCODE_Y -> redo()
                else -> return super.onKeyDown(keyCode, event)
            }
            return true
        }

        // A vertical text's lines go down, and follow each other to the left
        val (back, forward, lineBack, lineForward) = if (isVertical) {
            listOf(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_DPAD_LEFT)
        } else {
            listOf(KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN)
        }
        when (keyCode) {
            back -> if (hasSelection && !shift) collapse(toStart = true) else moveCaret(shift) { offset(characterIndex(it) - 1) }
            forward -> if (hasSelection && !shift) collapse(toStart = false) else moveCaret(shift) { offset(characterIndex(it) + 1) }
            lineBack -> moveLine(-1, shift)
            lineForward -> moveLine(1, shift)
            KeyEvent.KEYCODE_MOVE_HOME -> moveCaret(shift) { offset(StoneNative.lineRange(handle, characterIndex(it))[0]) }
            KeyEvent.KEYCODE_MOVE_END -> moveCaret(shift) { offset(StoneNative.lineRange(handle, characterIndex(it))[1]) }
            KeyEvent.KEYCODE_DEL -> deleteBackward()
            KeyEvent.KEYCODE_FORWARD_DEL -> deleteForward()
            KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                if (style.isSingleLine) return super.onKeyDown(keyCode, event)
                replaceSelection("\n")
                history.breakGroup()
            }
            else -> {
                val char = event.unicodeChar
                if (char == 0 || !isEditable) return super.onKeyDown(keyCode, event)
                replaceSelection(String(Character.toChars(char)))
            }
        }
        return true
    }

    /** Moves the caret, or with shift the end of the selection, to where [to] says from where it is */
    private fun moveCaret(extend: Boolean, keepsAnchor: Boolean = false, to: (Int) -> Int) {
        if (!keepsAnchor) lineMoveAnchor = null
        history.breakGroup()
        BaseInputConnection.removeComposingSpans(editable)
        if (extend) setSelection(selectionStart, to(selectionEnd)) else setSelection(to(selectionEnd))
    }

    /** An arrow along the line collapses a selection to the end it points to */
    private fun collapse(toStart: Boolean) {
        lineMoveAnchor = null
        history.breakGroup()
        setSelection(if (toStart) minOf(selectionStart, selectionEnd) else maxOf(selectionStart, selectionEnd))
    }

    private fun moveLine(lines: Int, extend: Boolean) {
        val anchor = lineMoveAnchor ?: caretRect(selectionEnd).let { floatArrayOf(it.centerX(), it.centerY()) }
        moveCaret(extend, keepsAnchor = true) {
            offset(StoneNative.indexOnLine(handle, characterIndex(it), lines, anchor[0], anchor[1]))
        }
        lineMoveAnchor = anchor
        // Across the lines from where it was, along the line it is now on
        val caret = caretRect(selectionEnd)
        if (isVertical) anchor[0] = caret.centerX() else anchor[1] = caret.centerY()
    }

    //--------------------------------------------------------------//
    // Touch
    //--------------------------------------------------------------//

    private val gestures = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent) = true

        override fun onSingleTapUp(e: MotionEvent): Boolean {
            val wasCaretAt = if (selectionStart == selectionEnd && hasFocus()) selectionEnd else -1
            focusAndShowKeyboard()
            val target = closestOffset(e.x, e.y)
            moveCaret(extend = false) { target }
            // A tap on the caret offers to paste
            if (target == wasCaretAt) toggleActionMode() else stopActionMode()
            return true
        }

        override fun onDoubleTap(e: MotionEvent): Boolean {
            focusAndShowKeyboard()
            selectWord(closestOffset(e.x, e.y))
            startActionMode()
            return true
        }

        override fun onLongPress(e: MotionEvent) {
            if (draggingHandle != null) return
            performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
            focusAndShowKeyboard()
            selectWord(closestOffset(e.x, e.y))
            startActionMode()
        }
    })

    private fun focusAndShowKeyboard() {
        if (!hasFocus()) requestFocus()
        if (isEditable) inputMethodManager.showSoftInput(this, 0)
    }

    /** The word an offset is in, as ICU breaks Japanese into words; a character where it finds none */
    private fun selectWord(offset: Int) {
        if (editable.isEmpty()) return
        val words = BreakIterator.getWordInstance(Locale.JAPANESE)
        words.setText(editable.toString())
        val at = offset.coerceIn(0, editable.length - 1)
        var end = words.following(at)
        var start = words.previous()
        if (end == BreakIterator.DONE || start == BreakIterator.DONE || start >= end || editable[start] == '\n') {
            val index = characterIndex(at)
            start = offset(index)
            end = offset(index + 1)
        }
        history.breakGroup()
        setSelection(start, end)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (handleTouch(event)) return true
        gestures.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP) performClick()
        return true
    }

    override fun performClick(): Boolean = super.performClick()

    //--------------------------------------------------------------//
    // Handles
    //--------------------------------------------------------------//

    private enum class Handle { START, END }

    private var draggingHandle: Handle? = null
    private var magnifier: Magnifier? = null

    /** Where a handle's knob is, in dp: past the caret at its end, out of the line */
    private fun knobCenter(which: Handle): FloatArray {
        val selectionStartOffset = minOf(selectionStart, selectionEnd)
        val selectionEndOffset = maxOf(selectionStart, selectionEnd)
        val caret = caretRect(if (which == Handle.START) selectionStartOffset else selectionEndOffset)
        val reach = HANDLE_RADIUS
        return if (isVertical) {
            // Across a vertical line: the start to its right, the end to its left
            if (which == Handle.START) floatArrayOf(caret.right + reach, caret.top) else floatArrayOf(caret.left - reach, caret.bottom)
        } else {
            if (which == Handle.START) floatArrayOf(caret.left, caret.top - reach) else floatArrayOf(caret.right, caret.bottom + reach)
        }
    }

    private val hasSelection get() = selectionStart != selectionEnd

    private fun handleTouch(event: MotionEvent): Boolean {
        val point = textPoint(event.x, event.y)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!hasSelection || !hasFocus()) return false
                val reach = HANDLE_RADIUS * 2.5f
                draggingHandle = Handle.entries.firstOrNull {
                    val center = knobCenter(it)
                    hypot(center[0] - point[0], center[1] - point[1]) < reach
                } ?: return false
                parent?.requestDisallowInterceptTouchEvent(true)
                stopActionMode()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val dragged = draggingHandle ?: return false
                // Read at the line the knob hangs from, not under the finger
                val shift = HANDLE_RADIUS
                val (x, y) = if (isVertical) {
                    if (dragged == Handle.START) Pair(point[0] - shift, point[1]) else Pair(point[0] + shift, point[1])
                } else {
                    if (dragged == Handle.START) Pair(point[0], point[1] + shift) else Pair(point[0], point[1] - shift)
                }
                val target = offset(StoneNative.closestIndex(handle, x, y))
                val start = minOf(selectionStart, selectionEnd)
                val end = maxOf(selectionStart, selectionEnd)
                // A handle does not pass the other: the selection keeps a character
                if (dragged == Handle.START) {
                    setSelection(minOf(target, offset(characterIndex(end) - 1)), end)
                } else {
                    setSelection(start, maxOf(target, offset(characterIndex(start) + 1)))
                }
                (magnifier ?: Magnifier.Builder(this).build().also { magnifier = it }).show(event.x, event.y - 48 * density)
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (draggingHandle == null) return false
                draggingHandle = null
                magnifier?.dismiss()
                parent?.requestDisallowInterceptTouchEvent(false)
                startActionMode()
                return true
            }
        }
        return false
    }

    //--------------------------------------------------------------//
    // Drawing
    //--------------------------------------------------------------//

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var isCaretOn = true

    private val blink = object : Runnable {
        override fun run() {
            isCaretOn = !isCaretOn
            invalidate()
            postDelayed(this, 500)
        }
    }

    private fun restartBlink() {
        removeCallbacks(blink)
        isCaretOn = true
        if (hasFocus() && hasWindowFocus() && !hasSelection) postDelayed(blink, 500)
    }

    override fun drawUnderText(canvas: Canvas) {
        if (!hasSelection) return
        val start = characterIndex(minOf(selectionStart, selectionEnd))
        val end = characterIndex(maxOf(selectionStart, selectionEnd))
        val rects = StoneNative.rangeRects(handle, start, end)
        paint.style = Paint.Style.FILL
        paint.color = selectionColor
        for (index in 0 until rects.size / 4) {
            canvas.drawRect(rects[index * 4], rects[index * 4 + 1], rects[index * 4] + rects[index * 4 + 2], rects[index * 4 + 1] + rects[index * 4 + 3], paint)
        }
    }

    override fun drawOverText(canvas: Canvas) {
        drawComposing(canvas)
        if (!hasFocus()) return
        if (!hasSelection) {
            if (!isCaretOn) return
            val caret = caretRect(selectionEnd)
            paint.style = Paint.Style.FILL
            paint.color = cursorColor
            canvas.drawRect(caret, paint)
            return
        }
        paint.color = handleColor
        for (which in Handle.entries) {
            val center = knobCenter(which)
            canvas.drawCircle(center[0], center[1], HANDLE_RADIUS, paint)
        }
        // The carets at the ends, thin, which the knobs hang from
        for (offset in listOf(minOf(selectionStart, selectionEnd), maxOf(selectionStart, selectionEnd))) {
            canvas.drawRect(caretRect(offset), paint)
        }
    }

    /** What the keyboard is composing, underlined: under a horizontal line, to the left of a vertical one */
    private fun drawComposing(canvas: Canvas) {
        val start = BaseInputConnection.getComposingSpanStart(editable)
        val end = BaseInputConnection.getComposingSpanEnd(editable)
        if (start < 0 || end <= start) return
        val rects = StoneNative.rangeRects(handle, characterIndex(start), characterIndex(end))
        paint.style = Paint.Style.FILL
        paint.color = cursorColor
        val width = 2f
        for (index in 0 until rects.size / 4) {
            val x = rects[index * 4]
            val y = rects[index * 4 + 1]
            val w = rects[index * 4 + 2]
            val h = rects[index * 4 + 3]
            if (isVertical) {
                canvas.drawRect(x - width, y + 1, x, y + h - 1, paint)
            } else {
                canvas.drawRect(x + 1, y + h, x + w - 1, y + h + width, paint)
            }
        }
    }

    override fun onFocusChanged(gainFocus: Boolean, direction: Int, previouslyFocusedRect: Rect?) {
        super.onFocusChanged(gainFocus, direction, previouslyFocusedRect)
        if (!gainFocus) {
            stopActionMode()
            BaseInputConnection.removeComposingSpans(editable)
        }
        restartBlink()
        invalidate()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        restartBlink()
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(blink)
        stopActionMode()
        super.onDetachedFromWindow()
    }

    //--------------------------------------------------------------//
    // Menu
    //--------------------------------------------------------------//

    private var actionMode: ActionMode? = null

    private fun toggleActionMode() {
        if (actionMode != null) stopActionMode() else startActionMode()
    }

    private fun startActionMode() {
        actionMode?.invalidate() ?: run {
            actionMode = startActionMode(menuCallback, ActionMode.TYPE_FLOATING)
        }
    }

    private fun stopActionMode() {
        actionMode?.finish()
        actionMode = null
    }

    private fun stopActionModeIfTyping() {
        if (draggingHandle == null) stopActionMode()
    }

    private val menuCallback = object : ActionMode.Callback2() {
        override fun onCreateActionMode(mode: ActionMode, menu: Menu) = true

        override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean {
            menu.clear()
            if (hasSelection && isEditable) menu.add(Menu.NONE, android.R.id.cut, 0, android.R.string.cut)
            if (hasSelection) menu.add(Menu.NONE, android.R.id.copy, 1, android.R.string.copy)
            if (isEditable && clipboard.hasPrimaryClip()) menu.add(Menu.NONE, android.R.id.paste, 2, android.R.string.paste)
            if (editable.isNotEmpty() && !(selectionStart == 0 && selectionEnd == editable.length)) {
                menu.add(Menu.NONE, android.R.id.selectAll, 3, android.R.string.selectAll)
            }
            return true
        }

        override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
            when (item.itemId) {
                android.R.id.cut -> cut()
                android.R.id.copy -> copy()
                android.R.id.paste -> paste()
                android.R.id.selectAll -> {
                    selectAll()
                    mode.invalidate()
                    return true
                }
                else -> return false
            }
            stopActionMode()
            return true
        }

        override fun onDestroyActionMode(mode: ActionMode) {
            if (actionMode === mode) actionMode = null
        }

        override fun onGetContentRect(mode: ActionMode, view: View, outRect: Rect) {
            val start = minOf(selectionStart, selectionEnd)
            val end = maxOf(selectionStart, selectionEnd)
            val area = RectF(caretRect(start))
            area.union(caretRect(end))
            if (start != end) {
                val rects = StoneNative.rangeRects(handle, characterIndex(start), characterIndex(end))
                for (index in 0 until rects.size / 4) {
                    area.union(rects[index * 4], rects[index * 4 + 1], rects[index * 4] + rects[index * 4 + 2], rects[index * 4 + 1] + rects[index * 4 + 3])
                }
            }
            outRect.set(toView(area))
        }
    }

    //--------------------------------------------------------------//
    // Accessibility
    //--------------------------------------------------------------//

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        info.className = "android.widget.EditText"
        info.isEditable = isEditable
        info.text = editable.toString()
        info.setTextSelection(selectionStart, selectionEnd)
    }

    //--------------------------------------------------------------//
    // Init, last: what it sets off reads everything above
    //--------------------------------------------------------------//

    private val watcher = Watcher()

    init {
        isFocusable = true
        isFocusableInTouchMode = true
        // Room round the text for the handles of a selection at its edges
        val room = (HANDLE_RADIUS * 2 * density).toInt()
        setPadding(room, room, room, room)
        editable.setSpan(watcher, 0, 0, Spanned.SPAN_INCLUSIVE_INCLUSIVE or (100 shl Spanned.SPAN_PRIORITY_SHIFT))
        Selection.setSelection(editable, 0)
        super.text = ""
    }

    private companion object {
        /** The knob of a selection's handle, in dp */
        const val HANDLE_RADIUS = 9f
    }
}
