// The document lays a text out a paragraph at a time. What comes of it is to
// be what the engine sets the whole text as
import test from 'node:test'
import assert from 'node:assert/strict'
import { load, Document } from './engine.mjs'

const engine = await load()
const { x } = engine

const TEXTS = {
  prose: '吾輩は猫である。名前はまだ無い。\n「どこで生れたか、とんと見当がつかぬ。」\n　何でも薄暗いじめじめした所で（ニャーニャー）泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪な種族であったそうだ。\n',
  mixed: '2026年12月23日、Web版stoneの組版をWebAssemblyで試す。\n第3回（10%）——The quick brown fox jumps over the lazy dog, again and again.\n\n\n「『括弧』」、、。。！？\nおわり',
  blank: '\n\n　\n',
  latinFirst: 'Hello, world.\n\nHello「世界」\nABC\n123\n12345',
  empty: '',
}
const SETTINGS = []
for (const vertical of [true, false]) {
  for (const align of [0, 1]) {
    for (const fixed of [0, 1]) {
      for (const size of [9, 15, 36]) {
        for (const length of [120, 480]) SETTINGS.push({ vertical, align, fixed, size, length })
      }
    }
  }
}

/// Whether a glyph has nothing to draw: a space, or the one a Latin face has
/// for a newline, which the whole text gives and the document leaves out
const blanks = new Map()
function isBlank(path, index, glyph) {
  const key = path + '#' + index + '#' + glyph
  if (!blanks.has(key)) {
    const data = engine.withString(path, (p, l) => engine.text(x.stone_glyph_path(p, l, index, glyph)))
    blanks.set(key, !data.includes('M'))
  }
  return blanks.get(key)
}

/// The glyphs the engine draws for the whole text, in no order
function whole(text, { vertical, align, fixed, size, length }) {
  const handle = x.stone_create()
  engine.withString(text, (p, l) => x.stone_set_text(handle, p, l))
  x.stone_set_properties(handle, vertical ? 1 : 0, size, 1.625, 0)
  x.stone_set_options(handle, align, fixed)
  x.stone_layout(handle, vertical ? 1e4 : length, vertical ? length : 1e4)
  const glyphs = []
  for (const [path, index, flags, , , , ids, positions] of engine.json(x.stone_display_list(handle)).runs) {
    ids.forEach((id, i) => isBlank(path, index, id) || glyphs.push([id, positions[i * 2], positions[i * 2 + 1], flags & 1]))
  }
  x.stone_destroy(handle)
  return glyphs
}

function glyphs(document) {
  const list = document.display()
  const result = []
  let clockwise = 0
  let font = ['', 0]
  for (let i = 0; i < list.length; i += 3) {
    if (list[i] === -1) {
      clockwise = list[i + 2]
      font = engine.text(x.stone_doc_font(document.handle, list[i + 1])).split('#')
    }
    else if (list[i] === -2) i += 3
    else if (!isBlank(font[0], Number(font[1]), list[i])) result.push([list[i], list[i + 1], list[i + 2], clockwise])
  }
  return result
}

/// The two, less where the first glyph is: the whole text is put against the
/// ink of its first line, and the document is not
function compare(actual, expected, message) {
  assert.equal(actual.length, expected.length, message + ': glyphs')
  if (!actual.length) return
  const placed = (list) => {
    const x0 = Math.max(...list.map((g) => g[1]))
    const y0 = Math.min(...list.map((g) => g[2]))
    return list.map((g) => [g[0], g[1] - x0, g[2] - y0, g[3]])
      .sort((a, b) => a[0] - b[0] || a[3] - b[3] || (Math.abs(a[1] - b[1]) > 0.1 ? a[1] - b[1] : a[2] - b[2]))
  }
  const [a, e] = [placed(actual), placed(expected)]
  for (let i = 0; i < a.length; i++) {
    const near = a[i][0] === e[i][0] && a[i][3] === e[i][3] && Math.abs(a[i][1] - e[i][1]) < 0.05 && Math.abs(a[i][2] - e[i][2]) < 0.05
    assert.ok(near, message + ': glyph ' + i + ' is ' + a[i] + ', not ' + e[i])
  }
}

for (const [name, text] of Object.entries(TEXTS)) {
  test(name + ': set as the whole text is', () => {
    for (const setting of SETTINGS) {
      const document = new Document(engine, setting).set(text)
      compare(glyphs(document), whole(text, setting), JSON.stringify(setting))
      document.destroy()
    }
  })
}

test('editing comes to what setting the text anew does', () => {
  // The same numbers every time
  let seed = 7
  const random = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n }
  const pieces = ['', 'あ', '\n', '\n\n', '\r\n', '\r', 'abc 12', '「。」', '😀', '👨‍👩‍👧', 'が', '段落\nもう一つ\n']
  for (const vertical of [true, false]) {
    let text = TEXTS.prose + TEXTS.mixed
    const document = new Document(engine, { vertical, length: 300 }).set(text)
    for (let i = 0; i < 400; i++) {
      const starts = [0]
      for (let o = 0; o < text.length;) { o = document.step(o, 1); starts.push(o) }
      const a = random(starts.length)
      const b = random(3) ? a : Math.min(starts.length - 1, a + random(40))
      const piece = pieces[random(pieces.length)]
      text = text.slice(0, starts[a]) + piece + text.slice(starts[b])
      document.replace(starts[a], starts[b], piece)
      const anew = new Document(engine, { vertical, length: 300 }).set(text)
      assert.equal(document.lines, anew.lines, 'edit ' + i + ': lines')
      assert.deepEqual(document.display(), anew.display(), 'edit ' + i)
      assert.deepEqual(document.ranges(0, text.length), anew.ranges(0, text.length), 'edit ' + i + ': ranges')
      anew.destroy()
      if (text.length < 200) {
        text = TEXTS.mixed + text
        document.set(text)
      }
    }
    document.destroy()
  }
})

test('a key lays out one paragraph', () => {
  const document = new Document(engine).set(TEXTS.prose.repeat(100))
  document.replace(30, 30, 'あ')
  assert.equal(x.stone_doc_laid_out(document.handle), 1)
  document.replace(30, 31, '\n')
  assert.equal(x.stone_doc_laid_out(document.handle), 2)
  document.destroy()
})

test('places: carets, points, lines and steps', () => {
  for (const vertical of [true, false]) {
    const text = 'あいうえおかきくけこ\n\nか😀きく\n'
    const document = new Document(engine, { vertical, size: 20, scale: 1.5, length: 100, align: 0 }).set(text)
    // Five to a line, twice; an empty one; the third; and the one after the
    // last newline
    assert.equal(document.lines, 5)
    assert.deepEqual(document.caret(0), [0, 0])
    assert.deepEqual(document.caret(5), [1, 0])
    assert.deepEqual(document.caret(5, true), [0, 100])
    assert.deepEqual(document.caret(10), [1, 100])
    assert.deepEqual(document.caret(11), [2, 0])
    assert.deepEqual(document.caret(text.length), [4, 0])
    assert.deepEqual(document.lineRange(0), [0, 5])
    assert.deepEqual(document.lineRange(1), [5, 10])
    assert.deepEqual(document.lineRange(2), [11, 11])
    assert.deepEqual(document.lineRange(3), [12, 17])
    assert.deepEqual(document.lineRange(4), [18, 18])

    // The place a caret stands is the place nearest it
    const point = (line, inline) => vertical ? [-line * 30 - 10, inline] : [inline, line * 30 + 10]
    for (let offset = 0; offset < text.length; offset = document.step(offset, 1)) {
      const [line, inline] = document.caret(offset)
      assert.equal(document.closest(line, ...point(line, inline))[0], offset, 'caret ' + offset)
    }
    assert.deepEqual(document.closest(0, ...point(0, 500)), [5, 1])
    assert.deepEqual(document.closest(4, ...point(4, 500)), [18, 0])

    // An emoji is one step, whichever way
    assert.equal(document.step(13, 1), 15)
    assert.equal(document.step(15, -1), 13)
    assert.equal(document.step(10, 1), 11)
    assert.equal(document.step(0, -1), 0)
    assert.equal(document.step(text.length, 1), text.length)

    // A selection over an empty line can be seen
    assert.deepEqual(document.ranges(10, 12), [1, 100, 110, 2, 0, 10])
    document.destroy()
  }
})

test('what no face has is left to the page', () => {
  const document = new Document(engine).set('a😀🇯🇵b')
  const list = document.display()
  const foreign = []
  for (let i = 0; i < list.length; i += 3) {
    if (list[i] === -2) {
      foreign.push([list[i + 1], list[i + 2]])
      i += 3
    }
  }
  assert.deepEqual(foreign, [[1, 2], [3, 4]])
  document.destroy()
})

test('only the lines asked for are given', () => {
  const document = new Document(engine).set(TEXTS.prose.repeat(3))
  const count = (list) => {
    let n = 0
    for (let i = 0; i < list.length; i += 3) if (list[i] >= 0) n++
    return n
  }
  let total = 0
  for (let line = 0; line < document.lines; line++) total += count(document.display(line, line + 1))
  assert.equal(total, count(document.display()))
  document.destroy()
})
