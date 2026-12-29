// A label's settings: where its lines stand, the faces it is set in, and what
// is left for the page to draw
import test from 'node:test'
import assert from 'node:assert/strict'
import { load } from './engine.mjs'

const engine = await load()
const { x } = engine

function set(text, { vertical = false, size = 40, scale = 1, align, faces, width = 300, height = 300 } = {}) {
  const label = x.stone_create()
  try {
    x.stone_set_properties(label, vertical ? 1 : 0, size, scale, 2)
    if (align !== undefined) x.stone_set_align(label, align)
    for (const [script, names] of Object.entries(faces ?? {})) {
      engine.withString(names.join('\n'), (p, l) => x.stone_set_font_names(label, Number(script), p, l))
    }
    engine.withString(text, (p, l) => x.stone_set_text(label, p, l))
    x.stone_layout(label, width, height)
    return engine.json(x.stone_display_list(label))
  } finally { x.stone_destroy(label) }
}
const firstX = (list) => list.runs[0][7][0]
const firstY = (list) => list.runs[0][7][1]

test('a line stands at its start, in the middle or at its end', () => {
  const [start, middle, end] = [0, 1, 2].map((align) => firstX(set('りんご', { align })))
  assert.equal(start, 0)
  assert.equal(middle, 90)
  assert.equal(end, 180)
})

test('and so down the page', () => {
  const [start, middle, end] = [0, 1, 2].map((align) => firstY(set('りんご', { align, vertical: true })))
  assert.equal(middle - start, 90)
  assert.equal(end - start, 180)
})

test('the letters are set in the face asked for', () => {
  // Android's Noto and the one Linux packages spell its name differently; the
  // one not handed over is passed over
  const files = (faces) => set('Aあ', { faces }).runs.map((run) => run[0])
  assert.deepEqual(files(), ['Roboto-Regular.ttf', 'NotoSansCJK-Regular.ttc'])
  assert.deepEqual([...new Set(files({ 0: ['NotoSansCJKJP-Regular', 'NotoSansCJKjp-Regular'] }))], ['NotoSansCJK-Regular.ttc'])
})

test('a face nobody handed over is passed over', () => {
  assert.deepEqual(set('Aあ', { faces: { 0: ['Nowhere'], 1: ['Nowhere'] } }).runs.map((run) => run[0]),
    ['Roboto-Regular.ttf', 'NotoSansCJK-Regular.ttc'])
})

test('what no face has is given its room and left to the page', () => {
  const { foreign } = set('あ👨‍👩‍👧"', {})
  assert.equal(foreign.length, 1)
  const [character, , , wide, high] = foreign[0]
  assert.equal(character, '👨‍👩‍👧')
  assert.ok(wide > 0 && high > 0)
})
