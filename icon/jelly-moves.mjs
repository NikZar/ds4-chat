// Records how the Jelly icons move, by running their own code, and writes it for the app.
//
//   git clone https://github.com/minwookshin/madeofjelly
//   node icon/jelly-moves.mjs madeofjelly/source/icons
//
// Writes Sources/DwarfshellMac/JellyMoves.swift, and the moments that the tests compare.
// Icons by Minwook Shin, under the MIT License: see licenses/Jelly.txt.
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'

// The coin seen from its edge disappears for a hundredth of a second.
const STEPS = name => name === 'coin' ? 480 : 96
const root = path.resolve(import.meta.dirname, '..'), source = process.argv[2]
if (!source) { console.error('usage: node icon/jelly-moves.mjs <madeofjelly/source/icons>'); process.exit(1) }

// Only what the icons use of a page.
class Element {
  constructor(name) { this.localName = name; this.namespaceURI = 'svg'; this.map = new Map(); this.children = []; this.parent = null; this.on = {} }
  getAttribute(k) { return this.map.has(k) ? this.map.get(k) : null }
  setAttribute(k, v) { this.map.set(k, String(v)) }
  removeAttribute(k) { this.map.delete(k) }
  hasAttribute(k) { return this.map.has(k) }
  getAttributeNames() { return [...this.map.keys()] }
  get firstElementChild() { return this.children[0] ?? null }
  append(...all) { for (const e of all) { if (e.parent) e.parent.children = e.parent.children.filter(c => c !== e); e.parent = this; this.children.push(e) } }
  insertBefore(e, next) { this.append(e); this.children.pop(); this.children.splice(this.children.indexOf(next), 0, e) }
  get lastElementChild() { return this.children.at(-1) ?? null }
  get below() { return this.children.flatMap(c => [c, ...c.below]) }
  querySelectorAll(q) {
    if (q !== '[fill],[stroke]') throw Error('unknown selector ' + q)
    return this.below.filter(e => e.hasAttribute('fill') || e.hasAttribute('stroke'))
  }
  get svg() { return `<${this.localName}${[...this.map].map(([k, v]) => ` ${k}="${v}"`).join('')}${this.children.length ? `>${this.children.map(c => c.svg).join('')}</${this.localName}>` : '/>'}` }
  querySelector(name) { return this.below.find(e => e.localName === name) ?? null }
  closest() { return null }
  addEventListener(k, f) { (this.on[k] ??= []).push(f) }
  removeEventListener() {}
  fire(k, e = {}) { for (const f of this.on[k] ?? []) f({ button: 0, pointerId: 1, isPrimary: true, ...e }) }
}

function parse(svg) {
  const top = new Element('span'), open = [top]
  for (const [, end, name, attributes, empty] of svg.matchAll(/<(\/?)([a-zA-Z]+)([^>]*?)(\/?)>/g)) {
    if (end) { open.pop(); continue }
    const e = new Element(name)
    for (const [, k, v] of attributes.matchAll(/([\w-]+)="([^"]*)"/g)) if (k !== 'xmlns') e.setAttribute(k, v)
    open.at(-1).append(e)
    if (!empty) open.push(e)
  }
  return top
}

function matrix(text) {
  let m = [1, 0, 0, 1, 0, 0]
  for (const [, kind, list] of (text ?? '').matchAll(/(\w+)\(([^)]*)\)/g)) {
    const v = list.trim().split(/[\s,]+/).map(Number), r = v[0] * Math.PI / 180
    if (v.some(Number.isNaN)) throw Error('unknown transform ' + text)
    const [x, y] = [v[1] ?? 0, v[2] ?? 0], n = { translate: [1, 0, 0, 1, v[0], v[1] ?? 0], scale: [v[0], 0, 0, v[1] ?? v[0], 0, 0], rotate: [Math.cos(r), Math.sin(r), -Math.sin(r), Math.cos(r), x - x * Math.cos(r) + y * Math.sin(r), y - x * Math.sin(r) - y * Math.cos(r)] }[kind]
    if (!n) throw Error('unknown transform ' + text)
    m = [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3], m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]]
  }
  return m
}

/// The icon alive in a page of its own, with a clock that moves by hand.
function play(name) {
  const text = fs.readFileSync(path.join(source, `Jelly${name[0].toUpperCase()}${name.slice(1)}.jsx`), 'utf8')
  const artwork = JSON.parse(text.match(/^const artwork = (".*");$/m)[1])
  const code = text.slice(text.indexOf('function animate('), text.indexOf('\nfunction punch('))
  const hook = 'play: trigger,', find = r => { const m = code.match(r); if (!m) throw Error(`${name}: no ${r}`); return Number(m[1]) }
  const info = `material: typeof material === 'undefined' ? null : material, weight: typeof weight === 'undefined' ? null : weight, fade: typeof fade === 'undefined' ? null : fade`
  if (code.split(hook).length !== 2) throw Error(name + ': the code has changed')
  const slot = parse(artwork), clock = { now: 0, next: null }
  const page = vm.createContext({
    matchMedia: () => ({ matches: false }), performance: { now: () => clock.now },
    requestAnimationFrame: f => { clock.next = f; return 1 }, cancelAnimationFrame: () => { clock.next = null },
    document: { createElementNS: (_, n) => new Element(n) },
  })
  const drawing = slot.firstElementChild.firstElementChild, before = [drawing, ...drawing.below].length
  const api = vm.runInContext(`(${code.replace(hook, `__at(t, a) { paint(t, 0); tint(a) }, __info: { ${info} }, ` + hook)})`, page)(slot, 1, 'hover', slot)
  // Some icons add parts of their own, invisible at rest.
  const nodes = [drawing, ...drawing.below], { material, weight, fade } = api.__info
  const film = { ms: api.toggle ? find(/clamp\(accent \+ 1e3 \* dt \* speed \/ (\d+)\)/) : find(/speed \* rate \/ (\d+)/) }
  film.fade = round(fade ?? find(/ease\(\(t - ([\d.]+)\) \/ 510\)/))
  if (material) film.material = [...material]; else film.weight = weight ?? find(/const p = ([\d.]+) \* pressure;/)
  if (api.toggle) film.stiffness = find(/const k = (\d+) \* \(on/)
  if (nodes.length > before) film.drawing = drawing.svg
  return { artwork, film, slot, nodes, wrap: drawing.parent, api, clock }
}

const round = (x, k = 1e4) => Math.round(x * k) / k || 0
const hex = c => c == null || c === 'none' ? c : c === 'white' || c === '#fff' ? 'FFFFFF' : c.slice(1).toUpperCase()
const same = list => list.every(x => x === list[0])
const short = list => same(list) ? [list[0]] : list
// What VectorIcon can draw.
const SHAPE = ['d', 'x', 'y', 'width', 'height', 'rx', 'cx', 'cy', 'r', 'stroke-width'], NUMBER = /-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?/g

function record(name) {
  const { artwork, film, nodes, api } = play(name), count = STEPS(name), steps = [...Array(count + 1).keys()].map(i => i / count)
  // An icon that stays on moves with springs, not along a line: JellySwitch draws it.
  if (api.toggle) return { ...film, parts: [], paints: [] }
  const rest = film.drawing ? parse(film.drawing).firstElementChild : parse(artwork).firstElementChild.firstElementChild, before = [rest, ...rest.below]
  const look = amount => steps.map(t => { api.__at(t, amount); return nodes.map(n => Object.fromEntries(n.map)) })
  const calm = look(0), tinted = look(1), parts = [], paints = new Map()
  nodes.forEach((_, n) => {
    const part = { node: n }
    for (const k of new Set(calm.flatMap(f => Object.keys(f[n])))) {
      if (['transform', 'opacity', 'fill', 'stroke'].includes(k) || same([before[n].getAttribute(k), ...calm.map(f => f[n][k])])) continue
      if (!SHAPE.includes(k)) throw Error(`${name}: ${k} moves too`)
      const values = calm.map(f => f[n][k] ?? '0'), texts = values.map(v => v.replace(NUMBER, '~'))
      // Between "1-2" and "1 2" there must be a space.
      if (!same(texts)) throw Error(`${name}: ${k} changes its commands`)
      const numbers = values.map(v => v.match(NUMBER).map(x => round(x, 1e3)))
      ;(part.shape ??= {})[k] = { text: texts[0], values: numbers[0].map((_, i) => short(numbers.map(v => v[i]))) }
    }
    const m = calm.map(f => matrix(f[n].transform).map(x => round(x, 1e3)))
    if (!same([matrix(before[n].getAttribute('transform')).map(x => round(x, 1e3)).join(), ...m.map(String)])) part.move = [0, 1, 2, 3, 4, 5].map(i => short(m.map(v => v[i])))
    const o = calm.map(f => round(Number(f[n].opacity ?? 1), 1e3))
    if (!same([Number(before[n].getAttribute('opacity') ?? 1), ...o])) part.opacity = o
    if (Object.keys(part).length > 1) parts.push(part)
    for (const k of ['fill', 'stroke']) {
      const a = calm.map(f => hex(f[n][k])), b = tinted.map(f => hex(f[n][k]))
      if (a[0] == null || a[0] === 'none' || same([hex(before[n].getAttribute(k)), ...a, ...b])) continue
      const from = short(a).join(' '), to = short(b).join(' '), key = from + '|' + to
      if (!paints.has(key)) paints.set(key, { from, to })
      ;(paints.get(key)[k] ??= []).push(n)
    }
  })
  return { ...film, parts, paints: [...paints.values()] }
}

/// What the untouched code shows at some moments: the pointer comes, leaves, comes back, presses twice and leaves.
const EVENTS = [[0, 'pointerenter'], [300, 'pointerleave'], [500, 'pointerenter'], [900, 'pointerdown'], [930, 'pointerup'], [2600, 'pointerdown'], [3000, 'pointerup'], [3400, 'pointerleave']]
function watch(name) {
  const { slot, nodes, wrap, clock, artwork } = play(name), events = [...EVENTS], frames = []
  for (let i = 0; i <= 300; i++) {
    clock.now = i * 1000 / 60
    const f = clock.next
    if (f) { clock.next = null; f(clock.now) }
    while (events.length && events[0][0] <= clock.now) slot.fire(events.shift()[1])
    if (i % 11 === 0) frames.push({ frame: i, moving: clock.next != null, contact: matrix(wrap.getAttribute('transform')).map(x => round(x)), all: nodes.map(n => Object.fromEntries(n.map)) })
  }
  // Only what moves, sooner or later.
  const alive = nodes.map((_, n) => [...new Set(frames.flatMap(f => Object.keys(f.all[n])))].filter(k => !same(frames.map(f => f.all[n][k]))))
  return frames.map(({ all, ...f }) => ({ ...f, nodes: Object.fromEntries(all.flatMap((a, n) => alive[n].length ? [[n, Object.fromEntries(alive[n].map(k => [k, tidy(k, a[k])]))]] : [])) }))
}
function tidy(k, v) {
  if (k === 'transform') return matrix(v).map(x => round(x, 1e3)).join(' ')
  if (k === 'fill' || k === 'stroke') return hex(v)
  return (v ?? '1').replace(NUMBER, x => ` ${round(x, 1e3)}`)
}

// The app must draw the same shapes that were recorded.
const drawings = fs.readFileSync(path.join(root, 'Sources/DS4Link/JellyIcons.swift'), 'utf8')
const ICONS = [...drawings.matchAll(/^    case (\w+) = /gm)].map(m => m[1])
const shapes = s => s.replace(/ xmlns="[^"]*"|\n/g, '')
let swift = `// Made by icon/jelly-moves.mjs: do not change by hand. The movements of the Jelly icons, by
// Minwook Shin, https://madeofjelly.com, under the MIT License: see licenses/Jelly.txt.
import DS4Link

extension Jelly {
    /// How it moves when the pointer arrives. See JellyFilm.
    var moves: String {
        switch self {
`
for (const name of ICONS) {
  const ours = drawings.match(new RegExp(`case ${name} = ##"(.*)"##`))[1], theirs = shapes(play(name).artwork).replace(/^<svg[^>]*>|<\/svg>$/g, '')
  if (ours !== theirs) throw Error(name + ' is drawn differently in the app')
  swift += `        case .${name}: ##"${JSON.stringify(record(name))}"##\n`
}
swift += `        }\n    }\n}\n`
fs.writeFileSync(path.join(root, 'Sources/DwarfshellMac/JellyMoves.swift'), swift)
fs.writeFileSync(path.join(root, 'Tests/DwarfshellCoreTests/JellyMoments.json'), JSON.stringify(Object.fromEntries(ICONS.map(n => [n, watch(n)]))))
console.log(`${ICONS.length} icons, ${Math.round(swift.length / 1024)} kB`)
