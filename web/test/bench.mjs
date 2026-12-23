// How long a key takes: the text changed in its middle, laid out, and a
// screenful of it given to be drawn
import { load, Document } from './engine.mjs'

const engine = await load()
const base = '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。\n'
const median = (a) => a.sort((p, q) => p - q)[a.length >> 1]
const rows = []
for (const [name, unit] of [['prose', base], ['one paragraph', base.trimEnd()]]) {
  for (const count of [1000, 10000, 30000, 100000]) {
    const text = unit.repeat(Math.ceil(count / unit.length)).slice(0, count)
    let start = performance.now()
    const document = new Document(engine).set(text)
    const open = performance.now() - start
    const keys = []
    for (let i = 0; i < 25; i++) {
      start = performance.now()
      const place = (count >> 1) + i
      document.replace(place, place, 'あ')
      const line = document.caret(place)[0]
      document.display(Math.max(0, line - 25), line + 25)
      keys.push(performance.now() - start)
    }
    rows.push({ text: name, count, 'open ms': +open.toFixed(1), 'key ms': +median(keys).toFixed(2), 'memory MB': Math.round(engine.x.memory.buffer.byteLength / 1e6) })
    document.destroy()
  }
}
console.table(rows)
