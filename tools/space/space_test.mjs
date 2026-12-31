import { readFileSync } from 'node:fs'
import { soft, space, expand } from './space.mjs'
const doc = new URL('../../functions/bendSpace.function/bendSpace.', import.meta.url), got = readFileSync(new URL(doc + 'input'), 'utf8').trim().split('\n').map(l => { const [[, W, H, R, P, Q, X]] = JSON.parse(l), A = space(W, H), S = A.pull(P, Q, R); return JSON.stringify([X.map(p => A.to(S, ...p).map(v => Math.round(100 * v)))]) }).join('\n')
if (process.argv[2] === '--print') { console.log(got); process.exit() }
let bad = 0; const ok = (c, n, ...v) => { if (!c) bad++; console.log(c ? 'ok ' : 'BAD', n, ...v) }
ok(got === readFileSync(new URL(doc + 'output'), 'utf8').trim(), 'examples of the function')
const W = 400, H = 740, A = space(W, H), far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
const area = S => { let m = 1e9; for (let x = 2; x < W; x += 6) for (let y = 2; y < H; y += 6) { const h = 1e-3, a = A.to(S, x - h, y), b = A.to(S, x + h, y), c = A.to(S, x, y - h), d = A.to(S, x, y + h); m = Math.min(m, ((b[0] - a[0]) * (d[1] - c[1]) - (b[1] - a[1]) * (d[0] - c[0])) / 4 / h / h) } return m }
for (const [n, P, Q, R] of [['short', [[200, 600]], [[230, 560]], 80], ['across the screen', [[60, 700]], [[380, 40]], 60], ['narrow, far', [[200, 600]], [[200, 100]], 24], ['wide', [[100, 300]], [[330, 700]], 400], ['into the corner', [[200, 400]], [[-50, 900]], 90], ['away from the edge', [[3, 500]], [[200, 500]], 120], ['two fingers apart', [[180, 500], [220, 500]], [[60, 420], [350, 640]], 90], ['two fingers together', [[60, 420], [350, 640]], [[190, 500], [215, 505]], 90]]) {
  const S = A.pull(P, Q, R), lim = p => [Math.max(1, Math.min(W - 1, p[0])), Math.max(1, Math.min(H - 1, p[1]))], held = Math.max(...P.map((p, i) => far(A.to(S, ...lim(p)), lim(Q[i])))), m = area(S), e = [A.to(S, 0, 300), A.to(S, W, 300), A.to(S, 100, 0), A.to(S, 100, H)]
  let back = 0; for (let x = 5; x < W; x += 65) for (let y = 5; y < H; y += 73) back = Math.max(back, far(A.back(S, ...A.to(S, x, y)), [x, y]))
  ok(m > 0 && held < .5 && Math.abs(e[0][0]) + Math.abs(e[1][0] - W) + Math.abs(e[2][1]) + Math.abs(e[3][1] - H) < 1e-6, n, 'steps', S.length, 'held to px', held.toFixed(3), 'smallest area', m.toExponential(1), 'way back px', back.toExponential(1))
}
{ let S = []; let p = [200, 600], r = 7; for (let i = 0; i < 60; i++) { r = (r * 16807) % 2147483647; const q = [r % W, (r >> 9) % H]; S = S.concat(A.pull([p], [q], 70)); r = (r * 16807) % 2147483647; p = [r % W, (r >> 9) % H] } let m = 9 // each step on its own: its area factor where the places are when it comes
  for (let x = 3; x < W; x += 40) for (let y = 3; y < H; y += 41) { let a = x, b = y; for (const s of S) { const h = 1e-4, l = A.go(s, a - h, b), r = A.go(s, a + h, b), u = A.go(s, a, b - h), d = A.go(s, a, b + h); m = Math.min(m, ((r[0] - l[0]) * (d[1] - u[1]) - (r[1] - l[1]) * (d[0] - u[0])) / 4 / h / h); [a, b] = A.go(s, a, b) } }
  ok(m > .3, '60 random pulls across the screen, steps', S.length, 'smallest area factor of a step', m.toFixed(2)) }
const L = { x: 0, y: 600, w: 165, h: 140 }, Rr = { x: 235, y: 600, w: 165, h: 140 }, e = expand([L, Rr], W, H, 50), f = expand([L, Rr], W, H, 1e9)
ok(e[0].w === 200 && e[1].x === 200 && e[0].y === 550 && f[0].y === 0 && f[0].h === H && f[1].w === 200, 'stretch: meets the other half, then the edges of the screen', JSON.stringify(f))
for (const d of [0, 100, 300, 560]) { const t = performance.now(), m = soft(expand([{ x: 0, y: 600, w: W, h: 140 }], W, H, d), W, H, 80, 1e-11, 1600); console.log('time ms', d, (performance.now() - t).toFixed(0), 'page line 10 px above the keyboard is v', m.at(200, 590 - d)[1].toFixed(1), 'at its upper edge', m.at(200, 600 - d)[1].toFixed(1)) }
console.log(bad ? 'BAD ' + bad : 'all ok')
