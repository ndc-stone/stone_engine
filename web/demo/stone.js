/*
stone.js

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// The engine in a page: the WebAssembly module (StoneWasm.swift), the fonts
// it sets text in, and the drawing of what it lays out on a canvas, from the
// outlines of the glyphs, as no canvas draws a glyph by its number.

//--------------------------------------------------------------//
// WASI
//--------------------------------------------------------------//

/// What the Swift runtime asks of the system it runs on, and is given in a
/// page: a clock, random numbers, and the console for what it prints.
/// There are no files, arguments or environment
function wasi(memory) {
  const ENOSYS = 52
  const EBADF = 8
  const view = () => new DataView(memory().buffer)
  let line = ''
  const decoder = new TextDecoder()
  return {
    args_sizes_get: (count, size) => { view().setUint32(count, 0, true); view().setUint32(size, 0, true); return 0 },
    args_get: () => 0,
    environ_sizes_get: (count, size) => { view().setUint32(count, 0, true); view().setUint32(size, 0, true); return 0 },
    environ_get: () => 0,
    clock_res_get: (id, out) => { view().setBigUint64(out, 1000n, true); return 0 },
    clock_time_get: (id, precision, out) => {
      const nanos = id === 0
        ? BigInt(Date.now()) * 1000000n
        : BigInt(Math.round(performance.now() * 1e6))
      view().setBigUint64(out, nanos, true)
      return 0
    },
    random_get: (pointer, length) => { crypto.getRandomValues(new Uint8Array(memory().buffer, pointer, length)); return 0 },
    fd_write: (fd, iovs, count, written) => {
      let total = 0
      for (let i = 0; i < count; i++) {
        const base = view().getUint32(iovs + i * 8, true)
        const length = view().getUint32(iovs + i * 8 + 4, true)
        line += decoder.decode(new Uint8Array(memory().buffer, base, length))
        total += length
      }
      const lines = line.split('\n')
      line = lines.pop()
      for (const text of lines) (fd === 2 ? console.error : console.log)('[stone]', text)
      view().setUint32(written, total, true)
      return 0
    },
    fd_fdstat_get: (fd, out) => {
      if (fd > 2) return EBADF
      new Uint8Array(memory().buffer, out, 24).fill(0)
      view().setUint8(out, 2) // a character device
      return 0
    },
    fd_prestat_get: () => EBADF,
    fd_prestat_dir_name: () => EBADF,
    fd_close: () => 0,
    proc_exit: (code) => { throw new Error(`the engine exited (${code})`) },
    poll_oneoff: () => ENOSYS,
  }
}

//--------------------------------------------------------------//
// The engine
//--------------------------------------------------------------//

export class StoneEngine {
  static async load(url) {
    let instance
    const system = wasi(() => instance.exports.memory)
    // Every other call the runtime might make, answered that it cannot
    const imports = new Proxy(system, { get: (target, name) => target[name] ?? (() => 52) })
    const result = await WebAssembly.instantiateStreaming(fetch(url), { wasi_snapshot_preview1: imports })
    instance = result.instance
    instance.exports._initialize()
    return new StoneEngine(instance.exports)
  }

  constructor(exports) {
    this.x = exports
    this.encoder = new TextEncoder()
    this.decoder = new TextDecoder()
    this.paths = new Map()
  }

  /// Bytes copied into the module's memory, for the length of a call
  withBytes(bytes, body) {
    const pointer = this.x.stone_alloc(bytes.length)
    new Uint8Array(this.x.memory.buffer, pointer, bytes.length).set(bytes)
    try { return body(pointer, bytes.length) } finally { this.x.stone_free(pointer) }
  }

  withString(string, body) {
    return this.withBytes(this.encoder.encode(string), body)
  }

  /// What the last call left that is not a number
  result(length) {
    if (length === 0) return ''
    return this.decoder.decode(new Uint8Array(this.x.memory.buffer, this.x.stone_result_ptr(), length))
  }

  json(length) {
    return JSON.parse(this.result(length))
  }

  async registerFont(url, path) {
    const bytes = new Uint8Array(await (await fetch(url)).arrayBuffer())
    const ok = this.withString(path, (p, pl) => this.withBytes(bytes, (b, bl) => this.x.stone_register_font(p, pl, b, bl)))
    if (!ok) throw new Error(`${url} is no font`)
    return bytes.length
  }

  /// The outline of a glyph as a Path2D in font units, y up, and the em,
  /// made once
  glyphPath(path, index, glyph) {
    const key = `${path}#${index}#${glyph}`
    let found = this.paths.get(key)
    if (!found) {
      const data = this.withString(path, (p, pl) => this.result(this.x.stone_glyph_path(p, pl, index, glyph)))
      const space = data.indexOf(' ')
      found = space < 0 ? { path: null, unitsPerEm: 1 } : { path: new Path2D(data.slice(space + 1)), unitsPerEm: Number(data.slice(0, space)) }
      this.paths.set(key, found)
    }
    return found
  }

  createLabel() {
    return new StoneLabel(this)
  }
}

export class StoneLabel {
  constructor(engine) {
    this.engine = engine
    this.handle = engine.x.stone_create()
  }

  get x() { return this.engine.x }

  setText(text) {
    this.text = text
    this.engine.withString(text, (p, l) => this.x.stone_set_text(this.handle, p, l))
  }

  setProperties({ vertical = true, fontSize = 16, lineHeightScale = 1.75, ruby = 'none' } = {}) {
    this.x.stone_set_properties(this.handle, vertical ? 1 : 0, fontSize, lineHeightScale, { none: 0, aozora: 1, braces: 2 }[ruby])
  }

  layout(width, height) {
    return this.engine.json(this.x.stone_layout(this.handle, width, height))
  }

  displayList() {
    return this.engine.json(this.x.stone_display_list(this.handle))
  }

  characterStarts() { return this.engine.json(this.x.stone_character_starts(this.handle)) }
  cursorFrame(index) { return this.engine.json(this.x.stone_cursor_frame(this.handle, index)) }
  closestIndex(x, y) { return this.x.stone_closest_index(this.handle, x, y) }
  characterRects(start, end) { return this.engine.json(this.x.stone_character_rects(this.handle, start, end)) }
  rangeRects(start, end) { return this.engine.json(this.x.stone_range_rects(this.handle, start, end)) }

  /// Draws what the text last laid out draws, in CSS pixels
  draw(ctx, list = this.displayList()) {
    const fills = (layer) => {
      for (const [x, y, w, h, l, color] of list.fills) {
        if (l !== layer) continue
        ctx.fillStyle = color
        ctx.fillRect(x, y, w, h)
      }
    }
    fills(0)
    fills(1)
    let glyphCount = 0
    for (const [path, index, flags, color, size, boldWidth, glyphs, positions] of list.runs) {
      ctx.fillStyle = color
      ctx.strokeStyle = color
      for (let i = 0; i < glyphs.length; i++) {
        const { path: outline, unitsPerEm } = this.engine.glyphPath(path, index, glyphs[i])
        if (!outline) continue
        const scale = size / unitsPerEm
        ctx.save()
        ctx.translate(positions[i * 2], positions[i * 2 + 1])
        if (flags & 1) ctx.rotate(Math.PI / 2) // laid on its side
        ctx.scale(scale, -scale)
        ctx.fill(outline)
        if (boldWidth > 0) {
          ctx.lineWidth = boldWidth / scale
          ctx.lineJoin = 'round'
          ctx.stroke(outline)
        }
        ctx.restore()
        glyphCount++
      }
    }
    fills(2)
    for (const [x, y, w, h, kind, color] of list.marks) {
      ctx.fillStyle = color
      ctx.strokeStyle = color
      ctx.beginPath()
      if (kind === 1) {
        ctx.lineWidth = w * 0.12
        ctx.arc(x + w / 2, y + h / 2, (w * 0.75 - w * 0.12) / 2, 0, Math.PI * 2)
        ctx.stroke()
      } else {
        ctx.arc(x + w / 2, y + h / 2, w * 0.3, 0, Math.PI * 2)
        ctx.fill()
      }
    }
    return glyphCount
  }
}

/// A canvas sharp on the screen it is on, drawn on in CSS pixels
export function setUpCanvas(canvas, width, height) {
  const ratio = window.devicePixelRatio || 1
  canvas.width = Math.round(width * ratio)
  canvas.height = Math.round(height * ratio)
  canvas.style.width = `${width}px`
  canvas.style.height = `${height}px`
  const ctx = canvas.getContext('2d')
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0)
  return ctx
}
