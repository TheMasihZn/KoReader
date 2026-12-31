import * as P from './phase.mjs'
let bad = 0, n = 0
const ok = (c, s) => { n++; if (!c) { bad++; console.log('FAILED ' + s) } }
export function face(w, h) { // a made-up face: no person; depth in pixels
  const z = new Float64Array(w * h), G = (x, y, a, b, s, t) => Math.exp(-(((x - a) / s) ** 2 + ((y - b) / t) ** 2) / 2)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const x = (i - w / 2) / w * 2, y = (j - h / 2) / h * 2, r = (x / .62) ** 2 + (y / .82) ** 2
    z[j * w + i] = w * (.30 / (1 + r * r) + .10 * G(x, y, 0, .08, .07, .16) + .05 * G(x, y, 0, .2, .1, .06) - .035 * (G(x, y, -.24, -.14, .11, .07) + G(x, y, .24, -.14, .11, .07))
      + .02 * (G(x, y, -.24, -.14, .06, .05) + G(x, y, .24, -.14, .06, .05)) + .025 * G(x, y, 0, .42, .15, .035) + .025 * G(x, y, 0, .5, .13, .035) + .03 * G(x, y, 0, .68, .13, .08))
  }
  return z
}
export function error(a, b, w, h, edge) { let s = 0, k = 0, m = 0; for (let y = edge; y < h - edge; y++) for (let x = edge; x < w - edge; x++) { const d = a[y * w + x] - b[y * w + x]; s += d * d; k++; m = Math.max(m, Math.abs(d)) } return [Math.sqrt(s / k), m] }
export function light(z, w, h) { return z.map((_, i) => { const x = i % w, y = (i - x) / w, a = z[i + (x < w - 1 ? 1 : 0)] - z[i - (x ? 1 : 0)], b = z[i + (y < h - 1 ? w : 0)] - z[i - (y ? w : 0)]; return .35 + .65 / Math.hypot(1, a / 2, b / 2) }) }
if (import.meta.url === 'file://' + process.argv[1]) {
  const w = 256, h = 256, z = face(w, h), top = Math.max(...z), a = [128, 128, z[128 * w + 128]]
  for (const [q, s] of [[4, .15], [6, .2], [8, .2], [8, .4]]) {
    const [e, m] = error(P.build(P.lines(z, w, h, q, s), w, h, q, s, a).z, z, w, h, 12)
    const [e2] = error(P.build(P.lines(z, w, h, q, s, light(z, w, h)), w, h, q, s, a).z, z, w, h, 12)
    console.log(`q ${q} s ${s}: rms ${e.toFixed(3)} px, worst ${m.toFixed(2)}, with light on it ${e2.toFixed(3)}, depth ${top.toFixed(0)} px`)
    if (s < .3) ok(e < .01 * top && e2 < .02 * top, 'depth comes back')
  }
  for (const k of [16, 32, 48, 64]) {
    const W = P.waves(z, w, h, k, k), back = z.map((_, i) => P.at(W, i % w, Math.floor(i / w))[0]), [e] = error(back, z, w, h, 0)
    console.log(`${k} x ${k} waves = ${(100 * k * k / w / h).toFixed(1)} % of the numbers: rms ${e.toFixed(3)} px`)
    if (k === 48) {
      const d = 1e-4, f = (x, y) => P.at(W, x, y), c = f(140.3, 150.7)
      ok(Math.abs((f(140.3 + d, 150.7)[0] - f(140.3 - d, 150.7)[0]) / 2 / d - c[1]) < 1e-5, 'zx'); ok(Math.abs((f(140.3, 150.7 + d)[1] - f(140.3, 150.7 - d)[1]) / 2 / d - c[4]) < 1e-5, 'zxy')
      ok(e < .1, 'waves')
    }
  }
  { // as a camera gives it: 256 steps of grey and noise of 2 % of white
    let r = 7; const rnd = () => (r = (r * 16807) % 2147483647) / 2147483647, L = P.lines(z, w, h, 6, .2, light(z, w, h)).map(v => Math.round(255 * Math.min(1, Math.max(0, v + .04 * (rnd() + rnd() + rnd() - 1.5)))) / 255)
    const [e] = error(P.build(L, w, h, 6, .2, a).z, z, w, h, 12); console.log(`grey steps and noise: rms ${e.toFixed(3)} px`); ok(e < .02 * top, 'noise') }
  const R = 80, S = P.metric([0, 0, 0, -1 / R, 0, -1 / R]); ok(Math.abs(S.K - 1 / R / R) < 1e-12 && S.area === 1, 'a ball has K = 1 / R^2')
  { // turning is the same formula: x' = cos a (x + tan a z)
    const t = .3, x = 100, i = 100 * w + 100; ok(Math.abs(Math.cos(t) * (x + Math.tan(t) * z[i]) - (x * Math.cos(t) + z[i] * Math.sin(t))) < 1e-9, 'turn') }
  { // a step (hair against a wall) is no smooth surface: errors stay near it
    const c = z.map((v, i) => { const x = (i % w - 128) / 80, y = (Math.floor(i / w) - 128) / 105; return x * x + y * y < 1 ? v + 40 : 0 }), b = P.build(P.lines(c, w, h, 6, .2), w, h, 6, .2, [128, 128, c[128 * w + 128]]).z
    let inside = 0, k = 0, out = 0, l = 0
    c.forEach((v, i) => { const x = (i % w - 128) / 80, y = (Math.floor(i / w) - 128) / 105, r = Math.hypot(x, y); if (r < .85) { inside += (b[i] - v) ** 2; k++ } else if (r > 1.15 && i % w > 12 && i % w < 243) { out += (b[i] - v) ** 2; l++ } })
    console.log(`with a cut edge of 40 px and more: inside rms ${Math.sqrt(inside / k).toFixed(2)}, wall ${Math.sqrt(out / l).toFixed(2)}`)
  }
  console.log(`${n - bad}/${n} ok`); process.exit(bad ? 1 : 0)
}
