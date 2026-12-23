/*
text-view.js

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import { StoneDocument } from './document.js'
import { UndoStack } from './undo.js'

const isMac = /Mac|iPhone|iPad/.test(navigator.platform)
const isWebKit = /AppleWebKit/.test(navigator.userAgent) && !/Chrome|Chromium|Edg/.test(navigator.userAgent)

// WebKit does not tell the input method that a text runs down, so its window
// is horizontal and would open over the line. It is given a place right of
// the line instead. macOS lines up the candidates' text with that place, and
// the window's edge is about 17 points left of it
const CANDIDATE_INSET = 17
const CANDIDATE_GAP = 8

/// A text edited in a page: what StoneTextView is on Android.
///
/// The canvas is as large as the view, and draws the lines in it. An element
/// as long as the text lies over it, to be scrolled by the browser and take
/// the pointer. The keys and the input method go to a textarea over the
/// caret, unseen, which holds nothing but what is being composed.
///
/// Events: `change` when the text has changed, `select` when the selection
/// has, `render` when the lines have been drawn, for what goes round them.
export class StoneTextView extends EventTarget {
  constructor(container, engine) {
    super()
    this.engine = engine
    this.document = new StoneDocument(engine)
    this.undoStack = new UndoStack()
    this.style = {
      vertical: true, fontSize: 17, lineHeightScale: 1.625, justify: true, fixedWidth: false, readOnly: false,
      color: '#141428', selectedColor: '#f9f9fa', selectionColor: '#5f6269', caretColor: '#141428',
    }
    this.width = 0
    this.height = 0
    this.lineLength = 0

    // The end that stays, and the end that moves. `upstream` where the caret
    // is at the end of a line rather than the start of the next
    this.anchor = 0
    this.head = 0
    this.upstream = false
    this.goal = null
    this.composition = null
    this.clause = null
    this.frame = 0

    const make = (name, style) => {
      const element = document.createElement(name)
      Object.assign(element.style, style)
      return element
    }
    this.root = make('div', { position: 'absolute' })
    this.canvas = make('canvas', { position: 'absolute', pointerEvents: 'none' })
    this.ctx = this.canvas.getContext('2d')
    this.caretElement = make('div', { position: 'absolute', pointerEvents: 'none', display: 'none' })
    this.caretElement.className = 'stone-caret'
    this.scroller = make('div', { position: 'absolute', inset: '0', scrollbarWidth: 'none', cursor: 'text', outline: 'none' })
    this.spacer = make('div', {})
    this.scroller.append(this.spacer)
    this.textarea = make('textarea', {
      position: 'absolute', margin: '0', padding: '0', border: 'none', outline: 'none', resize: 'none', overflow: 'hidden',
      background: 'transparent', color: 'transparent', caretColor: 'transparent', opacity: '0', whiteSpace: 'pre', pointerEvents: 'none',
    })
    this.textarea.setAttribute('aria-label', '本文')
    for (const name of ['autocomplete', 'autocorrect', 'autocapitalize']) this.textarea.setAttribute(name, 'off')
    this.textarea.spellcheck = false
    this.root.append(this.canvas, this.caretElement, this.textarea, this.scroller)
    container.append(this.root)

    this.#listenToInput()
    this.#listenToPointer()
    this.scroller.addEventListener('scroll', () => this.#scrolled())
    this.root.addEventListener('wheel', (e) => this.wheel(e), { passive: false })
  }

  destroy() {
    cancelAnimationFrame(this.frame)
    clearTimeout(this.snapTimer)
    document.removeEventListener('selectionchange', this.onSelectionChange)
    this.root.remove()
    this.document.destroy()
  }

  //--------------------------------------------------------------//
  // The text and the selection
  //--------------------------------------------------------------//

  get text() { return this.document.text }
  get selection() { return { start: Math.min(this.anchor, this.head), end: Math.max(this.anchor, this.head) } }
  get selectedText() { return this.text.slice(this.selection.start, this.selection.end) }
  get isFocused() { return document.activeElement === this.textarea }

  /// A text of its own, with nothing to take back
  setText(text) {
    this.#endComposition()
    this.document.setText(text)
    this.undoStack.clear()
    this.anchor = this.head = 0
    this.upstream = false
    this.goal = null
    this.#layout()
    this.scrollTo(0)
    this.#changed()
  }

  select(anchor, head = anchor, { upstream = false, keepsGoal = false, reveals = true } = {}) {
    const limit = (offset) => Math.max(0, Math.min(offset, this.text.length))
    this.anchor = limit(anchor)
    this.head = limit(head)
    this.upstream = upstream
    if (!keepsGoal) this.goal = null
    this.undoStack.close()
    if (reveals) this.reveal()
    this.setNeedsRender()
    this.dispatchEvent(new Event('select'))
  }

  selectAll() { this.select(0, this.text.length, { reveals: false }) }

  /// Changes the text, to be taken back as one
  replace(start, end, text, { kind = null, selection = null } = {}) {
    if (this.style.readOnly) return
    const before = { anchor: this.anchor, head: this.head }
    const removed = this.text.slice(start, end)
    if (!removed && !text) return
    this.document.replace(start, end, text)
    this.anchor = selection?.anchor ?? start + text.length
    this.head = selection?.head ?? start + text.length
    this.upstream = false
    this.goal = null
    this.undoStack.push({ start, removed, inserted: text, before, after: { anchor: this.anchor, head: this.head } }, kind)
    this.#layout()
    this.reveal()
    this.#changed()
  }

  replaceSelection(text, options) {
    const { start, end } = this.selection
    this.replace(start, end, text, options)
  }

  undo() { this.#apply(this.undoStack.undo()) }
  redo() { this.#apply(this.undoStack.redo()) }

  #apply(change) {
    if (!change || this.style.readOnly) return
    this.#endComposition()
    this.document.replace(change.start, change.end, change.text)
    this.anchor = change.selection.anchor
    this.head = change.selection.head
    this.upstream = false
    this.goal = null
    this.#layout()
    this.reveal()
    this.#changed()
  }

  #changed() {
    this.setNeedsRender()
    this.dispatchEvent(new Event('change'))
    this.dispatchEvent(new Event('select'))
  }

  focus() { this.textarea.focus({ preventScroll: true }) }

  //--------------------------------------------------------------//
  // Layout
  //--------------------------------------------------------------//

  /// How the text is set, and in what colours. `fonts` are the PostScript
  /// names of the faces registered: { japanese, latin }
  setStyle(style) {
    Object.assign(this.style, style)
    const { vertical, fontSize, lineHeightScale, justify, fixedWidth, fonts } = this.style
    if (style.fonts) this.document.setFonts(fonts.japanese, fonts.latin)
    this.document.setProperties({ vertical, fontSize, lineHeightScale, justify, fixedWidth })
    this.#place()
  }

  /// Where the text goes in the container, and how long a line is
  setFrame({ left, top, width, height, lineLength }) {
    Object.assign(this.root.style, { left: `${left}px`, top: `${top}px`, width: `${width}px`, height: `${height}px` })
    this.width = width
    this.height = height
    this.lineLength = lineLength
    this.#place()
  }

  #place() {
    if (!this.width || !this.height) return
    const line = this.firstVisibleLine
    this.#layout()

    // Room for what hangs past the ends of the lines, and over the first
    const { vertical, fontSize } = this.style
    const along = Math.ceil(fontSize)
    const across = Math.ceil((this.document.pitch - fontSize) / 2)
    this.bleed = { x: vertical ? across : along, y: vertical ? along : across }
    const width = this.width + this.bleed.x * 2
    const height = this.height + this.bleed.y * 2
    this.ratio = window.devicePixelRatio || 1
    this.canvas.width = Math.round(width * this.ratio)
    this.canvas.height = Math.round(height * this.ratio)
    Object.assign(this.canvas.style, { left: `${-this.bleed.x}px`, top: `${-this.bleed.y}px`, width: `${width}px`, height: `${height}px` })

    // The browser scrolls a right to left box from its right
    Object.assign(this.scroller.style, {
      direction: vertical ? 'rtl' : 'ltr',
      overflowX: vertical ? 'auto' : 'hidden',
      overflowY: vertical ? 'hidden' : 'auto',
    })
    this.scrollTo(line)
    this.render()
  }

  #layout() {
    this.document.layout(this.lineLength)
    const length = `${this.document.lineCount * this.document.pitch}px`
    Object.assign(this.spacer.style, this.style.vertical ? { width: length, height: '1px' } : { width: '1px', height: length })
  }

  /// How far the text has been scrolled, across the lines
  get scroll() { return this.style.vertical ? -this.scroller.scrollLeft : this.scroller.scrollTop }
  set scroll(value) {
    if (this.style.vertical) this.scroller.scrollLeft = -value
    else this.scroller.scrollTop = value
  }

  get blockLength() { return this.style.vertical ? this.width : this.height }
  get visibleLineCount() { return Math.max(1, Math.floor(this.blockLength / this.document.pitch + 0.01)) }
  get firstVisibleLine() { return this.document.pitch ? Math.round(this.scroll / this.document.pitch) : 0 }

  scrollTo(line) {
    this.scroll = line * this.document.pitch
    this.setNeedsRender()
  }

  /// Takes a wheel turned over the view or, from the page, round it. A wheel
  /// that only turns up and down also moves a vertical text
  wheel(e) {
    if (e.ctrlKey || !this.document.pitch) return
    const { vertical } = this.style
    let delta = vertical ? (Math.abs(e.deltaX) >= Math.abs(e.deltaY) ? -e.deltaX : e.deltaY) : e.deltaY
    if (e.deltaMode === WheelEvent.DOM_DELTA_LINE) delta *= this.document.pitch
    if (e.deltaMode === WheelEvent.DOM_DELTA_PAGE) delta *= this.blockLength
    e.preventDefault()
    this.scroll += delta
  }

  /// Scrolls no further than it takes to see the caret
  reveal() {
    if (!this.document.pitch || !this.width) return
    const { line } = this.caret
    const first = this.firstVisibleLine
    if (line < first) this.scrollTo(line)
    else if (line >= first + this.visibleLineCount) this.scrollTo(line - this.visibleLineCount + 1)
  }

  #scrolled() {
    this.setNeedsRender()
    // Come to rest with a line at the edge
    clearTimeout(this.snapTimer)
    this.snapTimer = setTimeout(() => {
      const target = this.firstVisibleLine * this.document.pitch
      if (!this.drag && Math.abs(target - this.scroll) > 0.6) this.scroll = target
    }, 140)
  }

  //--------------------------------------------------------------//
  // Places
  //--------------------------------------------------------------//

  get caret() { return this.document.caret(this.head, this.upstream) }

  /// The em boxes of a line, where they are in the view
  lineRect(line, start = 0, end = this.lineLength) {
    const block = line * this.document.pitch - this.scroll
    return this.style.vertical
      ? { x: this.width - block - this.style.fontSize, y: start, width: this.style.fontSize, height: end - start }
      : { x: start, y: block, width: end - start, height: this.style.fontSize }
  }

  /// The place in the text nearest a point of the view
  placeAt(x, y) {
    const { vertical, fontSize } = this.style
    const block = (vertical ? this.width - x : y) + this.scroll
    const line = Math.max(0, Math.min(Math.round((block - fontSize / 2) / this.document.pitch), this.document.lineCount - 1))
    return this.document.closest(line, vertical ? x - this.width - this.scroll : x, vertical ? y : y + this.scroll)
  }

  //--------------------------------------------------------------//
  // Drawing
  //--------------------------------------------------------------//

  setNeedsRender() {
    if (this.frame) return
    this.frame = requestAnimationFrame(() => this.render())
  }

  render() {
    cancelAnimationFrame(this.frame)
    this.frame = 0
    if (!this.width) return
    const { ctx, style, ratio, document: text } = this
    const { vertical, fontSize } = style
    const first = Math.max(0, Math.floor(this.scroll / text.pitch) - 1)
    const last = Math.min(text.lineCount, Math.ceil((this.scroll + this.blockLength) / text.pitch) + 1)

    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, this.canvas.width, this.canvas.height)
    ctx.setTransform(ratio, 0, 0, ratio, this.bleed.x * ratio, this.bleed.y * ratio)
    // A line's glyphs reach a little over its em box. The lines are cut in the
    // gap between them, for the next not to show when the last ends the view
    const gap = text.pitch - fontSize
    const from = -gap / 2
    const length = this.blockLength - gap / 4 - from
    ctx.beginPath()
    if (vertical) ctx.rect(this.width - from - length, -this.bleed.y, length, this.height + this.bleed.y * 2)
    else ctx.rect(-this.bleed.x, from, this.width + this.bleed.x * 2, length)
    ctx.save()
    ctx.clip()
    const draw = (color) => {
      ctx.save()
      if (vertical) ctx.translate(this.width + this.scroll, 0)
      else ctx.translate(0, -this.scroll)
      text.draw(ctx, first, last, color)
      ctx.restore()
    }

    // The selection, and the text in it in a colour of its own
    const { start, end } = this.selection
    const selected = start === end || this.composition ? [] : text.ranges(start, end, first, last)
    const path = new Path2D()
    for (const range of selected) {
      const rect = this.lineRect(range.line, range.start, range.end)
      path.rect(rect.x, rect.y, rect.width, rect.height)
    }
    draw(style.color)
    if (selected.length) {
      ctx.fillStyle = this.isFocused ? style.selectionColor : style.inactiveSelectionColor ?? style.selectionColor
      ctx.fill(path)
      ctx.save()
      ctx.clip(path)
      draw(style.selectedColor)
      ctx.restore()
    }

    // What is being composed, and the clause of it being converted
    const underline = (from, to, thickness) => {
      ctx.fillStyle = style.color
      for (const range of text.ranges(from, to, first, last)) {
        const rect = this.lineRect(range.line, range.start + 1, range.end - 1)
        if (vertical) ctx.fillRect(rect.x + fontSize + 1, rect.y, thickness, rect.height)
        else ctx.fillRect(rect.x, rect.y + fontSize + 1, rect.width, thickness)
      }
    }
    if (this.composition?.length) {
      const from = this.composition.start
      underline(from, from + this.composition.length, 1)
      if (this.clause) underline(this.clause.start, this.clause.end, 2)
    }

    ctx.restore()

    this.#placeCaret()
    this.dispatchEvent(new Event('render'))
  }

  #placeCaret() {
    const { vertical, fontSize } = this.style
    const { line, inline } = this.caret
    const rect = this.lineRect(line, inline, inline)
    const block = vertical ? this.width - rect.x - fontSize : rect.y
    const isShown = this.isFocused && this.anchor === this.head && !this.style.readOnly && block > -fontSize && block < this.blockLength
    Object.assign(this.caretElement.style, vertical
      ? { left: `${rect.x}px`, top: `${rect.y - 1}px`, width: `${fontSize}px`, height: '2px' }
      : { left: `${rect.x - 1}px`, top: `${rect.y}px`, width: '2px', height: `${fontSize}px` })
    this.caretElement.style.background = this.style.caretColor
    this.caretElement.style.display = isShown ? '' : 'none'

    // Begin the blink again wherever it has moved
    const place = `${this.head},${this.upstream},${this.text.length}`
    if (isShown && place !== this.caretPlace) {
      this.caretPlace = place
      this.caretElement.getAnimations().forEach((animation) => animation.cancel())
      this.caretElement.animate([{ opacity: 1 }, { opacity: 1, offset: 0.5 }, { opacity: 0, offset: 0.5001 }, { opacity: 0 }], { duration: 1100, iterations: Infinity })
    }
    this.#placeTextarea(rect)
  }

  /// Puts the textarea where the input method is to find the text
  #placeTextarea(caretRect) {
    const { vertical, fontSize, lineHeightScale } = this.style
    const style = this.textarea.style
    const from = this.composition ? this.clause?.start ?? this.composition.start : null
    const rectAt = (offset) => {
      const { line, inline } = this.document.caret(offset)
      return this.lineRect(line, inline, inline)
    }
    if (vertical && isWebKit) {
      const rect = from === null ? caretRect : rectAt(from)
      Object.assign(style, {
        writingMode: 'horizontal-tb', fontSize: '1px', lineHeight: '1px', width: '200px', height: '1px',
        left: `${rect.x + fontSize + CANDIDATE_INSET + CANDIDATE_GAP}px`, top: `${rect.y}px`,
      })
      return
    }
    // The composition where the canvas draws it, for as long as it stays on
    // its line
    const rect = this.composition ? rectAt(this.composition.start) : caretRect
    const size = fontSize * lineHeightScale
    Object.assign(style, { writingMode: vertical ? 'vertical-rl' : 'horizontal-tb', fontSize: `${fontSize}px`, lineHeight: `${lineHeightScale}` })
    if (vertical) {
      Object.assign(style, { left: `${rect.x + fontSize / 2 - size / 2}px`, top: `${rect.y}px`, width: `${size}px`, height: `${Math.max(fontSize, this.height - rect.y)}px` })
    } else {
      Object.assign(style, { left: `${rect.x}px`, top: `${rect.y + fontSize / 2 - size / 2}px`, width: `${Math.max(fontSize, this.width - rect.x)}px`, height: `${size}px` })
    }
  }

  //--------------------------------------------------------------//
  // Input
  //--------------------------------------------------------------//

  #listenToInput() {
    const { textarea } = this
    textarea.addEventListener('compositionstart', () => {
      if (this.style.readOnly) return
      const { start, end } = this.selection
      this.composition = {
        start, length: 0, removed: this.text.slice(start, end), before: { anchor: this.anchor, head: this.head },
      }
      this.clause = null
      if (start !== end) this.#compose('', end - start)
    })
    textarea.addEventListener('compositionupdate', (e) => { if (this.composition) this.#compose(e.data ?? '') })
    textarea.addEventListener('compositionend', (e) => {
      if (!this.composition) return
      this.#compose(e.data ?? '')
      this.#finishComposition()
      // The textarea let go of once the browser is done with it
      setTimeout(() => { if (!this.composition) textarea.value = '' })
    })
    textarea.addEventListener('input', (e) => {
      if (this.composition) { this.#updateClause(); return }
      if (e.isComposing || e.inputType?.includes('Composition')) return
      const text = textarea.value
      textarea.value = ''
      if (text) this.#insert(text)
    })
    // The clause being converted is the textarea's selection. Browsers differ
    // in where they say it has changed
    this.onSelectionChange = () => this.#updateClause()
    textarea.addEventListener('selectionchange', this.onSelectionChange)
    document.addEventListener('selectionchange', this.onSelectionChange)

    textarea.addEventListener('keydown', (e) => this.#keyDown(e))
    textarea.addEventListener('focus', () => this.setNeedsRender())
    textarea.addEventListener('blur', () => this.setNeedsRender())
    textarea.addEventListener('copy', (e) => this.#copy(e))
    textarea.addEventListener('cut', (e) => { if (this.#copy(e)) this.replaceSelection('') })
    textarea.addEventListener('paste', (e) => {
      e.preventDefault()
      this.#insert(e.clipboardData.getData('text/plain'))
    })
  }

  #insert(text) {
    const plain = text.replace(/\r\n?/g, '\n')
    this.replaceSelection(plain, { kind: plain.length && !plain.includes('\n') ? 'type' : null })
  }

  #copy(e) {
    if (this.composition || !this.selectedText) return false
    e.clipboardData.setData('text/plain', this.selectedText)
    e.preventDefault()
    return true
  }

  /// The composition as it now stands, in place of what it was
  #compose(text, replacing = this.composition.length) {
    const { start } = this.composition
    this.document.replace(start, start + replacing, text)
    this.composition.length = text.length
    this.anchor = this.head = start + text.length
    this.upstream = false
    this.clause = null
    this.#layout()
    this.reveal()
    this.#changed()
  }

  /// Keeps it as one change
  #finishComposition() {
    const { start, length, removed, before } = this.composition
    this.composition = null
    this.clause = null
    const inserted = this.text.slice(start, start + length)
    if (removed || inserted) {
      this.undoStack.push({ start, removed, inserted, before, after: { anchor: this.anchor, head: this.head } })
    }
    this.#changed()
  }

  /// Settles what is being composed as it stands
  #endComposition() {
    if (!this.composition) return
    const hadFocus = this.isFocused
    this.textarea.blur()
    if (this.composition) this.#finishComposition()
    this.textarea.value = ''
    if (hadFocus) this.focus()
  }

  #updateClause() {
    if (!this.composition || !this.isFocused) return
    const { start, length } = this.composition
    const from = Math.min(this.textarea.selectionStart, length)
    const to = Math.min(this.textarea.selectionEnd, length)
    const clause = to > from ? { start: start + from, end: start + to } : null
    if (clause?.start === this.clause?.start && clause?.end === this.clause?.end) return
    this.clause = clause
    this.setNeedsRender()
  }

  //--------------------------------------------------------------//
  // Keys
  //--------------------------------------------------------------//

  #keyDown(e) {
    if (e.isComposing || e.keyCode === 229) return
    if (this.#command(e)) {
      e.preventDefault()
      e.stopPropagation()
    }
  }

  /// Does what a key asks, and says whether it asked for anything
  #command(e) {
    const main = isMac ? e.metaKey : e.ctrlKey
    const key = e.key.length === 1 ? e.key.toLowerCase() : e.key

    if (main && !e.altKey) {
      if (key === 'a') { this.selectAll(); return true }
      if (key === 'z') { e.shiftKey ? this.redo() : this.undo(); return true }
      if (key === 'y' && !isMac) { this.redo(); return true }
      // Safari has no copy event for a textarea with nothing selected in it
      if ((key === 'c' || key === 'x') && !e.shiftKey) {
        if (this.selectedText) {
          navigator.clipboard.writeText(this.selectedText)
          if (key === 'x') this.replaceSelection('')
        }
        return true
      }
    }

    switch (key) {
      case 'Enter':
        if (main) return false
        this.replaceSelection('\n')
        return true
      case 'Tab':
        if (main || e.altKey || e.shiftKey) return false
        this.replaceSelection('\t')
        return true
      case 'Backspace':
      case 'Delete':
        this.#delete(key === 'Delete' ? 1 : -1, isMac ? e.altKey : e.ctrlKey, isMac && e.metaKey)
        return true
    }

    const move = this.#moveFor(e, key)
    if (!move) return false
    this.#move(move, e.shiftKey)
    return true
  }

  /// The move a key asks for: { by, direction }
  #moveFor(e, key) {
    const { vertical } = this.style
    // Along the lines and across them, as the page has them
    const arrows = vertical
      ? { ArrowDown: ['along', 1], ArrowUp: ['along', -1], ArrowLeft: ['across', 1], ArrowRight: ['across', -1] }
      : { ArrowRight: ['along', 1], ArrowLeft: ['along', -1], ArrowDown: ['across', 1], ArrowUp: ['across', -1] }
    if (arrows[key]) {
      const [axis, direction] = arrows[key]
      if (isMac && e.metaKey) return { by: axis === 'along' ? 'lineEdge' : 'document', direction }
      if (isMac ? e.altKey : e.ctrlKey) return { by: axis === 'along' ? 'word' : 'paragraph', direction }
      return { by: axis === 'along' ? 'character' : 'line', direction }
    }
    if (key === 'Home' || key === 'End') {
      return { by: isMac || e.ctrlKey ? 'document' : 'lineEdge', direction: key === 'End' ? 1 : -1 }
    }
    if (key === 'PageUp' || key === 'PageDown') return { by: 'page', direction: key === 'PageDown' ? 1 : -1 }
    if (isMac && e.ctrlKey && !e.metaKey && !e.altKey) {
      const found = {
        f: ['character', 1], b: ['character', -1], n: ['line', 1], p: ['line', -1], a: ['paragraphEdge', -1], e: ['paragraphEdge', 1],
      }[key]
      if (found) return { by: found[0], direction: found[1] }
    }
    return null
  }

  #move({ by, direction }, extends_) {
    const { start, end } = this.selection
    if (by === 'line' || by === 'page') {
      const caret = this.caret
      this.goal ??= caret.inline
      const line = caret.line + direction * (by === 'page' ? this.visibleLineCount : 1)
      let place
      if (line < 0) place = { offset: 0, upstream: false }
      else if (line >= this.document.lineCount) place = { offset: this.text.length, upstream: false }
      else place = this.#closest(line, this.goal)
      if (by === 'page') this.scrollTo(Math.max(0, this.firstVisibleLine + direction * this.visibleLineCount))
      this.select(extends_ ? this.anchor : place.offset, place.offset, { upstream: place.upstream, keepsGoal: true })
      return
    }
    let offset
    let upstream = false
    if (by === 'character' && start !== end && !extends_) offset = direction > 0 ? end : start
    else if (by === 'lineEdge') {
      const { line } = this.caret
      offset = direction > 0 ? this.document.lineEnd(line) : this.document.lineStart(line)
      upstream = direction > 0 && this.document.caret(offset).line !== line
    } else offset = this.#target(by, direction)
    this.select(extends_ ? this.anchor : offset, offset, { upstream })
  }

  #closest(line, inline) {
    const { vertical, fontSize } = this.style
    const block = line * this.document.pitch + fontSize / 2
    return this.document.closest(line, vertical ? -block : inline, vertical ? inline : block)
  }

  #target(by, direction) {
    const { text } = this
    const from = this.head
    const paragraphStart = text.lastIndexOf('\n', from - 1) + 1
    const newline = text.indexOf('\n', from)
    const paragraphEnd = newline < 0 ? text.length : newline
    switch (by) {
      case 'document': return direction > 0 ? text.length : 0
      case 'paragraphEdge': return direction > 0 ? paragraphEnd : paragraphStart
      case 'paragraph':
        if (direction > 0) return from === paragraphEnd ? Math.min(text.length, from + 1) : paragraphEnd
        return from === paragraphStart ? Math.max(0, from - 1) : paragraphStart
      case 'word': {
        if (direction > 0 && from === paragraphEnd || direction < 0 && from === paragraphStart) return this.document.step(from, direction)
        const words = this.#words(paragraphStart, paragraphEnd)
        if (direction > 0) return words.find((word) => word.isWord && word.end > from)?.end ?? paragraphEnd
        return words.findLast((word) => word.isWord && word.start < from)?.start ?? paragraphStart
      }
      default: return this.document.step(from, direction)
    }
  }

  #words(start, end) {
    this.segmenter ??= new Intl.Segmenter('ja', { granularity: 'word' })
    return Array.from(this.segmenter.segment(this.text.slice(start, end)), ({ index, segment, isWordLike }) => (
      { start: start + index, end: start + index + segment.length, isWord: isWordLike }
    ))
  }

  #delete(direction, byWord, toEdge) {
    const { start, end } = this.selection
    if (start !== end) { this.replaceSelection(''); return }
    let to
    if (toEdge) {
      const { line } = this.caret
      to = direction > 0 ? this.document.lineEnd(line) : this.document.lineStart(line)
      if (to === start) to = this.document.step(start, direction)
    } else to = this.#target(byWord ? 'word' : 'character', direction)
    this.replace(Math.min(start, to), Math.max(start, to), '', { kind: 'delete' })
  }

  //--------------------------------------------------------------//
  // The pointer
  //--------------------------------------------------------------//

  #listenToPointer() {
    const { scroller } = this
    const placeOf = (e) => {
      const box = this.root.getBoundingClientRect()
      return this.placeAt(e.clientX - box.left, e.clientY - box.top)
    }
    // Down here, for the focus to stay with the textarea
    scroller.addEventListener('mousedown', (e) => e.preventDefault())
    scroller.addEventListener('pointerdown', (e) => {
      if (e.button !== 0) return
      this.#endComposition()
      this.focus()
      const place = placeOf(e)
      const now = performance.now()
      const isRepeat = this.lastDown && now - this.lastDown.time < 400 && Math.hypot(e.clientX - this.lastDown.x, e.clientY - this.lastDown.y) < 5
      const count = isRepeat ? this.lastDown.count % 3 + 1 : 1
      this.lastDown = { time: now, x: e.clientX, y: e.clientY, count }

      const unit = this.#unitAt(place.offset, count)
      if (e.shiftKey) this.select(this.anchor, place.offset, { upstream: place.upstream, reveals: false })
      else this.select(unit.start, unit.end, { upstream: count === 1 && place.upstream, reveals: false })
      this.drag = { unit: e.shiftKey ? { start: this.anchor, end: this.anchor } : unit, count, event: e }
      scroller.setPointerCapture(e.pointerId)
    })
    scroller.addEventListener('pointermove', (e) => {
      if (!this.drag) return
      this.drag.event = e
      this.#dragTo(placeOf(e))
      this.#scrollWhileDragging(placeOf)
    })
    const end = () => {
      if (!this.drag) return
      this.drag = null
      clearInterval(this.dragTimer)
      this.dragTimer = null
      this.#scrolled()
    }
    scroller.addEventListener('pointerup', end)
    scroller.addEventListener('pointercancel', end)
  }

  /// What a click takes: a place, the word there, or the paragraph
  #unitAt(offset, count) {
    if (count === 1) return { start: offset, end: offset }
    const start = this.text.lastIndexOf('\n', offset - 1) + 1
    const newline = this.text.indexOf('\n', offset)
    if (count === 3) return { start, end: newline < 0 ? this.text.length : newline + 1 }
    const words = this.#words(start, newline < 0 ? this.text.length : newline)
    return words.find((word) => word.end > offset) ?? words.at(-1) ?? { start: offset, end: offset }
  }

  #dragTo(place) {
    const { unit, count } = this.drag
    const to = this.#unitAt(place.offset, count)
    if (to.start < unit.start) this.select(unit.end, to.start, { reveals: false })
    else this.select(unit.start, Math.max(unit.end, to.end), { upstream: count === 1 && place.upstream, reveals: false })
  }

  /// Goes on scrolling while the pointer is held outside
  #scrollWhileDragging(placeOf) {
    const outside = () => {
      const box = this.root.getBoundingClientRect()
      const { clientX, clientY } = this.drag.event
      const block = this.style.vertical ? box.right - clientX : clientY - box.top
      return block < 0 ? -1 : block > this.blockLength ? 1 : 0
    }
    if (!outside()) {
      clearInterval(this.dragTimer)
      this.dragTimer = null
      return
    }
    this.dragTimer ??= setInterval(() => {
      const direction = this.drag ? outside() : 0
      if (!direction) return
      this.scrollTo(this.firstVisibleLine + direction)
      this.#dragTo(placeOf(this.drag.event))
    }, 60)
  }
}
