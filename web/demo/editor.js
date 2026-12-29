/*
editor.js

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import { setUpCanvas } from './stone.js'

// A text edited on a canvas. The page keeps the text and the selection, in
// UTF-16 as the browser counts, and reaches the input method in one of two
// ways:
//
//  - EditContext (Chromium): the canvas itself takes the input, and the page
//    tells the input method where each character is drawn
//  - a textarea, hidden over the caret, holding only what is being composed:
//    every browser has one, and a textarea set vertically has the browser
//    tell the input method the text runs down, so that its window opens
//    beside the line rather than over it
//
// The engine counts places in characters (graphemes); the table it hands
// over (characterStarts) turns one count into the other, as StoneTextView
// does on Android

export class StoneEditor {
  constructor(canvas, label, { width, height, fontSize, lineHeightScale, vertical = true, text = '', input = 'editcontext' }) {
    this.canvas = canvas
    this.label = label
    this.width = width
    this.height = height
    this.fontSize = fontSize
    this.lineHeightScale = lineHeightScale
    this.vertical = vertical
    this.text = text
    this.selectionStart = text.length
    this.selectionEnd = text.length
    this.formats = []
    this.ctx = setUpCanvas(canvas, width, height)
    this.label.setProperties({ vertical, fontSize, lineHeightScale })
    this.onRender = null

    this.input = input === 'textarea' ? new TextareaInput(this) : new EditContextInput(this)

    canvas.addEventListener('pointerdown', (e) => {
      const box = canvas.getBoundingClientRect()
      const place = this.label.closestIndex(e.clientX - box.left, e.clientY - box.top)
      this.select(this.offset(place))
      this.input.focus()
      e.preventDefault()
    })
    this.render()
  }

  get isFocused() { return this.input.isFocused }

  //--------------------------------------------------------------//
  // Places and offsets
  //--------------------------------------------------------------//

  /// The character a UTF-16 offset falls before
  place(offset) {
    const starts = this.starts
    let low = 0
    let high = starts.length - 1
    while (low < high) {
      const middle = (low + high) >> 1
      if (starts[middle] < offset) low = middle + 1
      else high = middle
    }
    return low
  }

  offset(place) {
    return this.starts[Math.max(0, Math.min(place, this.starts.length - 1))]
  }

  /// A rectangle of the label's, where it is on the page
  clientRect([x, y, w, h]) {
    const box = this.canvas.getBoundingClientRect()
    return new DOMRect(box.left + x, box.top + y, w, h)
  }

  //--------------------------------------------------------------//
  // Editing
  //--------------------------------------------------------------//

  /// Changes the text where the page edits it (not the input method): the
  /// input method is told
  replace(start, end, text) {
    this.text = this.text.slice(0, start) + text + this.text.slice(end)
    this.input.textChanged(start, end, text)
    this.select(start + text.length)
  }

  replaceSelection(text) {
    this.replace(Math.min(this.selectionStart, this.selectionEnd), Math.max(this.selectionStart, this.selectionEnd), text)
  }

  select(start, end = start) {
    this.selectionStart = start
    this.selectionEnd = end
    this.input.selectionChanged(start, end)
    this.render()
  }

  /// The keys an input method leaves to the page. `handlesDeletion` where
  /// nothing else deletes: a textarea holding no more than a composition
  keyDown(e, { handlesDeletion = false } = {}) {
    if (e.isComposing || e.keyCode === 229) return
    const place = this.place(this.selectionEnd)
    const pitch = this.fontSize * this.lineHeightScale
    const caret = this.label.cursorFrame(place)
    const across = (lines) => this.vertical
      ? this.label.closestIndex(caret[0] + caret[2] / 2 - lines * pitch, caret[1] + caret[3] / 2)
      : this.label.closestIndex(caret[0], caret[1] + caret[3] / 2 + lines * pitch)
    const start = Math.min(this.selectionStart, this.selectionEnd)
    const end = Math.max(this.selectionStart, this.selectionEnd)

    let to = null
    switch (e.key) {
      case 'Enter':
        this.replaceSelection('\n')
        e.preventDefault()
        return
      case 'Backspace':
      case 'Delete':
        if (!handlesDeletion) return
        if (start !== end) this.replace(start, end, '')
        else if (e.key === 'Backspace' && place > 0) this.replace(this.offset(place - 1), start, '')
        else if (e.key === 'Delete' && end < this.text.length) this.replace(start, this.offset(place + 1), '')
        e.preventDefault()
        return
      // In vertical text the characters run down, and the lines leftwards
      case 'ArrowDown': to = this.vertical ? place + 1 : across(1); break
      case 'ArrowUp': to = this.vertical ? place - 1 : across(-1); break
      case 'ArrowLeft': to = this.vertical ? across(1) : place - 1; break
      case 'ArrowRight': to = this.vertical ? across(-1) : place + 1; break
      default: return
    }
    const offset = this.offset(Math.max(0, to))
    this.select(e.shiftKey ? this.selectionStart : offset, offset)
    e.preventDefault()
  }

  //--------------------------------------------------------------//
  // Drawing
  //--------------------------------------------------------------//

  render() {
    const started = performance.now()
    const ctx = this.ctx
    this.label.setText(this.text)
    this.label.layout(this.width, this.height)
    this.starts = this.label.characterStarts()
    const list = this.label.displayList()
    const laidOut = performance.now()

    ctx.clearRect(0, 0, this.width, this.height)
    const focused = this.isFocused

    // The selection, under the text
    const start = Math.min(this.selectionStart, this.selectionEnd)
    const end = Math.max(this.selectionStart, this.selectionEnd)
    if (start !== end) {
      ctx.fillStyle = focused ? 'rgba(0, 110, 255, 0.25)' : 'rgba(0, 0, 0, 0.1)'
      for (const [x, y, w, h] of this.label.rangeRects(this.place(start), this.place(end))) ctx.fillRect(x, y, w, h)
    }

    this.label.draw(ctx, list)

    // What is being composed: a line along it, beside the characters in
    // vertical text, the converted part thicker
    for (const format of this.formats) {
      ctx.fillStyle = '#333'
      const thickness = format.thickness === 'thick' ? 2 : 1
      for (const [x, y, w, h] of this.label.rangeRects(this.place(format.start), this.place(format.end))) {
        if (this.vertical) ctx.fillRect(x + w + 1, y + 1, thickness, h - 2)
        else ctx.fillRect(x + 1, y + h + 1, w - 2, thickness)
      }
    }

    // The caret
    const caret = this.label.cursorFrame(this.place(this.selectionEnd))
    if (focused && start === end) {
      ctx.fillStyle = '#0a5cff'
      ctx.fillRect(...caret)
    }

    this.input.rendered(caret)
    this.onRender?.({ layoutMillis: laidOut - started, totalMillis: performance.now() - started })
  }
}

//--------------------------------------------------------------//
// EditContext
//--------------------------------------------------------------//

class EditContextInput {
  constructor(editor) {
    this.editor = editor
    const canvas = editor.canvas
    canvas.tabIndex = 0
    this.context = new EditContext({ text: editor.text, selectionStart: editor.selectionStart, selectionEnd: editor.selectionEnd })
    canvas.editContext = this.context

    this.context.addEventListener('textupdate', (e) => {
      editor.text = editor.text.slice(0, e.updateRangeStart) + e.text + editor.text.slice(e.updateRangeEnd)
      editor.selectionStart = e.selectionStart
      editor.selectionEnd = e.selectionEnd
      editor.render()
    })
    this.context.addEventListener('textformatupdate', (e) => {
      editor.formats = e.getTextFormats().map((f) => ({ start: f.rangeStart, end: f.rangeEnd, thickness: f.underlineThickness }))
      editor.render()
    })
    this.context.addEventListener('compositionend', () => {
      editor.formats = []
      editor.render()
    })
    this.context.addEventListener('characterboundsupdate', (e) => {
      const rects = []
      for (let offset = e.rangeStart; offset < e.rangeEnd; offset++) {
        const place = editor.place(offset)
        const [rect] = editor.label.characterRects(place, place + 1)
        rects.push(editor.clientRect(rect ?? editor.label.cursorFrame(place)))
      }
      this.context.updateCharacterBounds(e.rangeStart, rects)
    })
    canvas.addEventListener('keydown', (e) => editor.keyDown(e))
    canvas.addEventListener('focus', () => editor.render())
    canvas.addEventListener('blur', () => editor.render())
  }

  get isFocused() { return document.activeElement === this.editor.canvas }
  focus() { this.editor.canvas.focus() }
  textChanged(start, end, text) { this.context.updateText(start, end, text) }
  selectionChanged(start, end) { this.context.updateSelection(start, end) }

  rendered(caret) {
    this.context.updateControlBounds(this.editor.canvas.getBoundingClientRect())
    this.context.updateSelectionBounds(this.editor.clientRect(caret))
  }
}

//--------------------------------------------------------------//
// A textarea
//--------------------------------------------------------------//

/// A textarea over the caret, unseen, set in the text's direction at its
/// size, holding nothing but what is being composed: so the input method
/// finds the composition where the canvas draws it, and the browser tells
/// it which way the text runs. What is typed outright is taken out at once
class TextareaInput {
  constructor(editor) {
    this.editor = editor
    this.composition = null

    // The canvas in a box the textarea is placed in
    const box = document.createElement('div')
    box.style.position = 'relative'
    box.style.width = `${editor.width}px`
    editor.canvas.replaceWith(box)
    box.appendChild(editor.canvas)

    const textarea = document.createElement('textarea')
    this.textarea = textarea
    Object.assign(textarea.style, {
      position: 'absolute', margin: '0', padding: '0', border: 'none', outline: 'none', resize: 'none',
      overflow: 'hidden', background: 'transparent', color: 'transparent', caretColor: 'transparent',
      opacity: '0', whiteSpace: 'pre', zIndex: '-1',
      writingMode: editor.vertical ? 'vertical-rl' : 'horizontal-tb',
      fontSize: `${editor.fontSize}px`, lineHeight: `${editor.lineHeightScale}`,
      fontFamily: '"Noto Sans JP", "Hiragino Sans", sans-serif',
    })
    textarea.autocomplete = 'off'
    textarea.spellcheck = false
    textarea.setAttribute('autocorrect', 'off')
    textarea.setAttribute('autocapitalize', 'off')
    box.appendChild(textarea)

    textarea.addEventListener('compositionstart', () => {
      const start = Math.min(editor.selectionStart, editor.selectionEnd)
      const end = Math.max(editor.selectionStart, editor.selectionEnd)
      if (start !== end) {
        editor.text = editor.text.slice(0, start) + editor.text.slice(end)
      }
      this.composition = { start, length: 0 }
    })
    textarea.addEventListener('compositionupdate', (e) => this.compose(e.data ?? ''))
    textarea.addEventListener('compositionend', (e) => {
      this.compose(e.data ?? '')
      this.composition = null
      editor.formats = []
      // The textarea let go of once the browser is done with it
      setTimeout(() => { if (!this.composition) textarea.value = '' })
      editor.render()
    })
    textarea.addEventListener('input', (e) => {
      if (this.composition || e.isComposing || e.inputType?.includes('Composition')) return
      const text = textarea.value
      textarea.value = ''
      if (text) editor.replaceSelection(text)
    })
    textarea.addEventListener('keydown', (e) => editor.keyDown(e, { handlesDeletion: true }))
    textarea.addEventListener('focus', () => editor.render())
    textarea.addEventListener('blur', () => editor.render())
  }

  /// The composition as it now stands, in place of what it was
  compose(text) {
    const editor = this.editor
    const { start, length } = this.composition
    editor.text = editor.text.slice(0, start) + text + editor.text.slice(start + length)
    this.composition.length = text.length
    editor.selectionStart = editor.selectionEnd = start + text.length
    editor.formats = text ? [{ start, end: start + text.length, thickness: 'thin' }] : []
    editor.render()
  }

  get isFocused() { return document.activeElement === this.textarea }
  focus() { this.textarea.focus({ preventScroll: true }) }
  textChanged() {}
  selectionChanged() {}

  /// Over the composition's start, or the caret: the first line of the
  /// textarea where the canvas draws it
  rendered(caret) {
    const editor = this.editor
    const at = this.composition
      ? editor.label.cursorFrame(editor.place(this.composition.start))
      : caret
    const size = editor.fontSize * editor.lineHeightScale
    const style = this.textarea.style
    if (editor.vertical) {
      // Its first line at its right, across the caret's
      style.left = `${at[0] + at[2] / 2 - size / 2}px`
      style.top = `${at[1]}px`
      style.width = `${size}px`
      style.height = `${Math.max(editor.fontSize, editor.height - at[1])}px`
    } else {
      style.left = `${at[0]}px`
      style.top = `${at[1] + at[3] / 2 - size / 2}px`
      style.width = `${Math.max(editor.fontSize, editor.width - at[0])}px`
      style.height = `${size}px`
    }
  }
}
