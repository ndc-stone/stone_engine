/*
document.js

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

/// A text laid out a paragraph at a time (StoneDocument.swift). Places in it
/// are UTF-16 offsets; places on the page are a line and how far along it
export class StoneDocument {
  constructor(engine) {
    this.engine = engine
    this.x = engine.x
    this.handle = this.x.stone_doc_create()
    this.fonts = new Map()
    this.text = ''
    this.lineCount = 1
  }

  destroy() { this.x.stone_doc_destroy(this.handle) }

  #floats(count) {
    // A copy: the next call writes over it, or moves the memory
    return count ? new Float32Array(this.x.memory.buffer, this.x.stone_floats_ptr(), count).slice() : new Float32Array(0)
  }

  setFonts(japanese, latin) {
    this.engine.withString(japanese, (jp, jl) => this.engine.withString(latin, (lp, ll) => {
      this.x.stone_doc_set_fonts(this.handle, jp, jl, lp, ll)
    }))
    this.fonts.clear()
  }

  setProperties({ vertical, fontSize, lineHeightScale, justify, fixedWidth }) {
    this.vertical = vertical
    this.fontSize = fontSize
    this.pitch = fontSize * lineHeightScale
    this.x.stone_doc_set_properties(this.handle, vertical ? 1 : 0, fontSize, lineHeightScale, justify ? 1 : 0, fixedWidth ? 1 : 0)
  }

  setText(text) {
    this.text = text
    this.engine.withString(text, (p, l) => this.x.stone_doc_set_text(this.handle, p, l))
  }

  replace(start, end, text) {
    this.text = this.text.slice(0, start) + text + this.text.slice(end)
    this.engine.withString(text, (p, l) => this.x.stone_doc_replace(this.handle, start, end, p, l))
  }

  layout(lineLength) {
    this.lineCount = this.x.stone_doc_layout(this.handle, lineLength)
  }

  /// The file and the face the engine means by a font number
  font(id) {
    let font = this.fonts.get(id)
    if (!font) {
      const [path, index] = this.engine.result(this.x.stone_doc_font(this.handle, id)).split('#')
      font = { path, index: Number(index) }
      this.fonts.set(id, font)
    }
    return font
  }

  display(firstLine, endLine) { return this.#floats(this.x.stone_doc_display(this.handle, firstLine, endLine)) }

  /// [{ line, start, end }] for the part of each line a range covers
  ranges(start, end, firstLine, endLine) {
    const values = this.#floats(this.x.stone_doc_ranges(this.handle, start, end, firstLine, endLine))
    const result = []
    for (let i = 0; i < values.length; i += 3) result.push({ line: values[i], start: values[i + 1], end: values[i + 2] })
    return result
  }

  caret(offset, upstream = false) {
    const [line, inline] = this.#floats(this.x.stone_doc_caret(this.handle, offset, upstream ? 1 : 0))
    return { line, inline }
  }

  /// The place on a line nearest a point
  closest(line, x, y) {
    const value = this.x.stone_doc_closest(this.handle, line, x, y)
    return { offset: value >> 1, upstream: (value & 1) === 1 }
  }

  lineStart(line) { return this.x.stone_doc_line_start(this.handle, line) }
  lineEnd(line) { return this.x.stone_doc_line_end(this.handle, line) }
  step(offset, count) { return this.x.stone_doc_step(this.handle, offset, count) }

  /// Draws lines, moved to where the context has been. `color` for the
  /// glyphs; what no face has is drawn in a font of the browser's
  draw(ctx, firstLine, endLine, color) {
    const list = this.display(firstLine, endLine)
    ctx.fillStyle = color
    let font = null
    let clockwise = false
    for (let i = 0; i < list.length; i += 3) {
      const code = list[i]
      if (code === -1) {
        font = this.font(list[i + 1])
        clockwise = list[i + 2] === 1
      } else if (code === -2) {
        const string = this.text.substr(list[i + 1], list[i + 2])
        i += 3
        ctx.font = `${this.fontSize * 0.92}px sans-serif`
        ctx.textAlign = 'center'
        ctx.textBaseline = 'middle'
        ctx.fillText(string, list[i], list[i + 1] + this.fontSize * 0.06)
      } else {
        const { path, unitsPerEm } = this.engine.glyphPath(font.path, font.index, code)
        if (!path) continue
        const scale = this.fontSize / unitsPerEm
        ctx.save()
        ctx.translate(list[i + 1], list[i + 2])
        if (clockwise) ctx.rotate(Math.PI / 2)
        ctx.scale(scale, -scale)
        ctx.fill(path)
        ctx.restore()
      }
    }
  }
}
