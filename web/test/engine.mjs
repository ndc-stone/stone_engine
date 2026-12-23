// The engine's module in Node, for the tests
import fs from 'node:fs'

const demo = new URL('../demo/', import.meta.url)
export const FONTS = ['Roboto-Regular.ttf', 'NotoSansCJK-Regular.ttc']

export async function load() {
  let x
  const view = () => new DataView(x.memory.buffer)
  const zeros = (a, b) => { view().setUint32(a, 0, true); view().setUint32(b, 0, true); return 0 }
  const system = {
    args_sizes_get: zeros, args_get: () => 0, environ_sizes_get: zeros, environ_get: () => 0,
    clock_res_get: (id, out) => { view().setBigUint64(out, 1000n, true); return 0 },
    clock_time_get: (id, precision, out) => { view().setBigUint64(out, BigInt(Math.round(performance.now() * 1e6)), true); return 0 },
    random_get: (p, l) => { crypto.getRandomValues(new Uint8Array(x.memory.buffer, p, l)); return 0 },
    fd_write: (fd, iovs, count, written) => {
      let total = 0
      for (let i = 0; i < count; i++) {
        const p = view().getUint32(iovs + i * 8, true)
        const l = view().getUint32(iovs + i * 8 + 4, true)
        process.stderr.write(Buffer.from(x.memory.buffer, p, l))
        total += l
      }
      view().setUint32(written, total, true)
      return 0
    },
    fd_prestat_get: () => 8, fd_close: () => 0, proc_exit: (code) => { throw new Error('exit ' + code) },
  }
  const imports = new Proxy(system, { get: (target, name) => target[name] ?? (() => 52) })
  const { instance } = await WebAssembly.instantiate(fs.readFileSync(new URL('stone_engine.wasm', demo)), { wasi_snapshot_preview1: imports })
  x = instance.exports
  x._initialize()

  const withBytes = (bytes, body) => {
    const p = x.stone_alloc(bytes.length)
    new Uint8Array(x.memory.buffer, p, bytes.length).set(bytes)
    try { return body(p, bytes.length) } finally { x.stone_free(p) }
  }
  const withString = (string, body) => withBytes(Buffer.from(string), body)
  const text = (length) => Buffer.from(x.memory.buffer, x.stone_result_ptr(), length).toString()
  const json = (length) => JSON.parse(text(length))
  const floats = (count) => count ? Array.from(new Float32Array(x.memory.buffer, x.stone_floats_ptr(), count)) : []
  for (const font of FONTS) {
    const bytes = fs.readFileSync(new URL('fonts/' + font, demo))
    if (!withString(font, (p, l) => withBytes(bytes, (b, bl) => x.stone_register_font(p, l, b, bl)))) throw new Error(font)
  }
  return { x, withString, text, json, floats }
}

/// A document, as the page holds one
export class Document {
  constructor(engine, { vertical = true, size = 15, scale = 1.625, align = 1, fixed = 0, length = 480 } = {}) {
    this.engine = engine
    this.x = engine.x
    this.handle = this.x.stone_doc_create()
    this.length = length
    this.x.stone_doc_set_properties(this.handle, vertical ? 1 : 0, size, scale, align, fixed)
  }
  set(text) {
    this.engine.withString(text, (p, l) => this.x.stone_doc_set_text(this.handle, p, l))
    return this.layout()
  }
  replace(start, end, text) {
    this.engine.withString(text, (p, l) => this.x.stone_doc_replace(this.handle, start, end, p, l))
    return this.layout()
  }
  layout() { this.lines = this.x.stone_doc_layout(this.handle, this.length); return this }
  display(first = 0, end = this.lines) { return this.engine.floats(this.x.stone_doc_display(this.handle, first, end)) }
  ranges(start, end, first = 0, last = this.lines) { return this.engine.floats(this.x.stone_doc_ranges(this.handle, start, end, first, last)) }
  caret(offset, upstream = false) { return this.engine.floats(this.x.stone_doc_caret(this.handle, offset, upstream ? 1 : 0)) }
  closest(line, x, y) { const v = this.x.stone_doc_closest(this.handle, line, x, y); return [v >> 1, v & 1] }
  lineRange(line) { return [this.x.stone_doc_line_start(this.handle, line), this.x.stone_doc_line_end(this.handle, line)] }
  step(offset, count) { return this.x.stone_doc_step(this.handle, offset, count) }
  destroy() { this.x.stone_doc_destroy(this.handle) }
}
