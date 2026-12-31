import { frame, frames, page, sizes, windows } from './frame.mjs'
import { readFileSync } from 'node:fs'
let bad = 0; const ok = (c, name, ...v) => { if (!c) bad++; console.log(c ? 'ok  ' : 'BAD ', name, ...v.map(x => typeof x === 'number' ? +x.toPrecision(5) : x)) }
const rms = (A, B) => Math.sqrt(A.reduce((s, a, i) => s + (a - B[i]) ** 2, 0) / A.length)
{ // 1 finger: a spring to the finger, 2 fling: only friction
  const w = { n: 1, d: 1, edges: [], mu: 4, gamma: 1 }, f = frames(w, [0], 200, [-30])
  ok(Math.abs(f[200][0] - 30 * 4 / 1) < 1e-6, 'fling comes to rest after v mu / gamma', f[200][0])
}
{ // snap to whole quanta
  const q = 80, A = 50, k = 2 * Math.PI / q, w = { n: 1, d: 1, edges: [], gamma: 1, pull: (Y, i) => [A * k * Math.sin(k * Y[0]), A * k * k] }
  const e = [-30, 39, 41, 130, 205].map(x => frames(w, [x], 300)[300][0])
  ok(rms(e, [0, 0, 80, 160, 240]) < 1e-6, 'snap to the nearest quantum', e.map(x => Math.round(x)).join(' '))
}
{ // thumb: a stiff joint keeps its distance
  const c = [300, 900], R = 400, K = 50, pull = Y => { const a = Y[0] - c[0], b = Y[1] - c[1], r = Math.hypot(a, b), f = K * (r - R) / r; return [f * a, f * b, K] }
  const v = 1, f = frames({ n: 1, d: 2, edges: [], mu: 1, pull }, [300, 500], 600, [300 - v, 500])
  const off = Math.max(...f.map(p => Math.abs(Math.hypot(p[0] - c[0], p[1] - c[1]) - R))), turn = Math.atan2(f[600][0] - c[0], c[1] - f[600][1]) * R / 600
  ok(off < .1, 'thumb stays on its circle, largest distance px', off); console.log('     speed along it per frame', turn)
}
{ // light: V = -n^2 / 2, n = N^2 = e^(2 M / r); b = 200 M; Newton's own V = -M/r gives half
  const M = 1, b = 200, bend = (pull, v0, h) => {
    let X = [-6000, b], B = [-6000 - v0 * h, b], w = { n: 1, d: 2, edges: [], mu: 1 / h / h, pull }
    const P = [...X]; let n = Math.round(12000 / v0 / h), last
    // leaves the slow drift of the implicit step to its size h, taken to 0 below
    for (let k = 0; k < n; k++) { const Y = frame(w, X, B, 1e-26); B = X; X = Y }
    return -(X[1] - B[1]) / (X[0] - B[0])
  }
  const light = Y => { const r = Math.hypot(Y[0], Y[1]), s = 2 * M / r ** 3 * Math.exp(4 * M / r); return [s * Y[0], s * Y[1], 1e-6] }
  const newton = Y => { const r = Math.hypot(Y[0], Y[1]), s = M / r ** 3; return [s * Y[0], s * Y[1], 1e-6] }
  const [l1, l2, n1, n2] = [bend(light, 1, 8), bend(light, 1, 4), bend(newton, 1, 8), bend(newton, 1, 4)], L = 2 * l2 - l1, Nn = 2 * n2 - n1
  ok(Math.abs(L * b / M - 4) < .1, 'light bends by 4 M / b, times b / M:', L * b / M); ok(Math.abs(Nn * b / M - 2) < .06, "Newton's own force: half", Nn * b / M)
}
{ // blur
  const n = 201, X = new Float64Array(n); X[100] = 1
  const edges = [...Array(n - 1)].map((_, i) => [i, i + 1, [.5]]), f = frames({ n, d: 1, edges, gamma: 1 }, X, 40)
  const va = F => F.reduce((s, v, i) => s + v * (i - 100) ** 2, 0), sum = f[40].reduce((a, v) => a + v)
  ok(Math.abs(va(f[40]) - 2 * .5 * 40) < 1e-6 && Math.abs(sum - 1) < 1e-9, 'blur: variance 2 sigma F / gamma', va(f[40]), 'light kept', sum)
  const S = F => -F.reduce((s, v) => s + (v > 0 ? v * Math.log2(v) : 0), 0); let up = true; for (let k = 1; k <= 40; k++) if (S(f[k]) <= S(f[k - 1])) up = false
  ok(up, 'its entropy grows with every frame, bits after 1, 10, 40', S(f[1]), S(f[10]), S(f[40]))
}
{ // the page around two keyboards, 
  const W = 720, H = 1040, k = [{ x: 0, y: 700, w: 230, h: 340 }, { x: 490, y: 700, w: 230, h: 340 }], p = page(W, H, 36, 52, k), r = frame(p.w, p.X) // against soft(): /mnt/project-files/one-formula/test.mjs
  // the keyboards open: from rest without them to rest with them
  p.w.gamma = 3; const energy = Y => p.w.edges.reduce((s, [a, b, g]) => s + .5 * (g[0] * (Y[2 * b] - Y[2 * a]) ** 2 + g[1] * (Y[2 * b + 1] - Y[2 * a + 1]) ** 2), 0)
  const f = frames(p.w, p.X, 60); let down = true; for (let i = 1; i < f.length; i++) if (energy(f[i]) > energy(f[i - 1]) + 1e-6) down = false
  const F = [1, 5, 20, 60].map(i => rms(f[i], r)); ok(down, 'opening: energy falls in every frame; px left to rest after 1, 5, 20, 60', ...F)
  // kept frame, one keyboard moved by 20 px
  const k2 = [{ ...k[0], w: 250 }, k[1]], p2 = page(W, H, 36, 52, k2), A = frame(p2.w, p2.X), B = frame(p2.w, r); ok(rms(A, B) < 1e-3, 'changed frame: same answer from the kept one, px', rms(A, B), 'steps from nothing', A.work, 'from the kept frame', B.work)
}
{ // endless plane as rest, alone and with a pin, one solve
  const W = 720, H = 1040, P = [2880, 4160], p = page(W, H, 72, 104, [], P), r = frame(p.w, p.X), e = []
  for (let a = 0; a < p.w.n; a++) e.push(r[2 * a] - p.X[2 * a], r[2 * a + 1] - p.X[2 * a + 1])
  ok(Math.max(...e.map(Math.abs)) < 6, 'closed plane at rest = arctan formula; largest difference in px of a world of 2880', Math.max(...e.map(Math.abs)))
  const pin = { cx: 40, cy: 300, r: 36 }, q = page(W, H, 72, 104, [pin], P), s = frame(q.w, q.X); let least = 1e9
  const val = (i, j, c) => { const I = (i + 72) % 72, J = (j + 104) % 104; return s[2 * (J * 72 + I) + c] + (c ? (j < 0 ? -P[1] : j >= 104 ? P[1] : 0) : (i < 0 ? -P[0] : i >= 72 ? P[0] : 0)) }
  for (let j = 0; j < 104; j++) for (let i = 0; i < 72; i++) least = Math.min(least, (val(i + 1, j, 0) - val(i, j, 0)) * (val(i, j + 1, 1) - val(i, j, 1)) - (val(i, j + 1, 0) - val(i, j, 0)) * (val(i + 1, j, 1) - val(i, j, 1)))
  ok(least > 0, 'pin near the seam: nothing folds, smallest cell px^2', least)
  // the bend (second derivative) on both sides of the seam, on two meshes: if it is the same on both sides, the difference goes to 0 with the mesh
  const jump = m => {
    const nx = 36 * m, ny = 52 * m, h = W / nx, q = page(W, H, nx, ny, [{ cx: 120, cy: 300, r: 60 }], P), s = frame(q.w, q.X), v = (i, j) => s[2 * (j * nx + (i + nx) % nx)] + (i < 0 ? -P[0] : 0); let z = 0
    for (let j = 0; j < ny; j++) { const d = i => (v(i + 1, j) - 2 * v(i, j) + v(i - 1, j)) / h / h; z = Math.max(z, Math.abs(d(1) - d(-1)) / 2) }
    return z
  }
  const j = [1, 2, 4].map(jump); ok(j[1] < .7 * j[0] && j[2] < .7 * j[1], 'pin near the seam: second derivative joins there, difference on 3 meshes', ...j)
}
{ // seen again and again: w = 1 / (F - 1) against gamma = 1 is the mean, Kalman's K = w / (w + gamma) = 1 / F
  let X = [0], seen = [3, 5, 4, 8, 10], F = 0
  for (const s of seen) { F++; const k = F === 1 ? 1e12 : 1 / (F - 1); X = frame({ n: 1, d: 1, edges: [], gamma: 1, pull: Y => [k * (Y[0] - s), k] }, X) }
  ok(Math.abs(X[0] - 6) < 1e-6, 'seen 5 times: the mean', X[0])
}
{ // wave: a pulse travels sqrt(sigma / mu) per frame
  const n = 401, X = Float64Array.from({ length: n }, (_, i) => Math.exp(-(((i - 100) / 12) ** 2))), B = Float64Array.from({ length: n }, (_, i) => Math.exp(-(((i - 100 + .1) / 12) ** 2)))
  const f = frames({ n, d: 1, edges: [...Array(n - 1)].map((_, i) => [i, i + 1, [1]]), mu: 100 }, X, 1500, B)[1500], m = f.indexOf(Math.max(...f))
  ok(Math.abs(m - 250) <= 3, 'wave: 0.1 places a frame, after 1500 frames at', m, 'height left', Math.max(...f))
}
{ // sizes: one icon in its cell is masih's rule; keys pushed together never touch
  const one = [1.4, 1, .62, .2, .03].map(room => frame(...Object.values(sizes([{ x: 0, y: 0, w: 40, h: 40, room }])))[0])
  ok(rms(one, [1, 1, .62, .2, .03]) < 1e-5, 'icon in its cell: size = its quantum, at most 1', ...one)
  let r = 11; const rnd = m => (r = r * 16807 % 2147483647) % m; let worst = 0, sum = 0, old = 0, turns = 0
  for (let k = 0; k < 200; k++) {
    const T = Array.from({ length: 30 }, () => ({ x: rnd(400), y: rnd(300), w: 30, h: 33 })), { w, X } = sizes(T), S = frame(w, X), Q = T.map(() => 1); turns += S.work
    const deep = Z => { let m = 0; for (let i = 0; i < 30; i++) for (let j = i + 1; j < 30; j++) m = Math.max(m, Math.min((Z[i] + Z[j]) * 15 - Math.abs(T[i].x - T[j].x), (Z[i] + Z[j]) * 16.5 - Math.abs(T[i].y - T[j].y))); return m }
    for (let n = 0; n < 400 && deep(Q) > 0; n++) for (let i = 0; i < 30; i++) for (let j = i + 1; j < 30; j++) if ((Q[i] + Q[j]) * 15 > Math.abs(T[i].x - T[j].x) && (Q[i] + Q[j]) * 16.5 > Math.abs(T[i].y - T[j].y)) { Q[i] *= .95; Q[j] *= .95 }
    worst = Math.max(worst, deep(S)); sum += S.reduce((a, b) => a + b); old += Q.reduce((a, b) => a + b); if (Math.min(...S) < -1e-6 || Math.max(...S) > 1.001) ok(false, 'size out of bounds', Math.min(...S), Math.max(...S))
  }
  ok(worst < .01, '200 heaps of 30 keys: deepest overlap in px', worst, 'mean size', sum / 6000, 'by shrinking step by step it was', old / 6000)
}
{ // windows
  const W = 1000, H = 800, win = [{ x: 0, y: 0, w: 500, h: 400, z: 1, p: 0 }, { x: 300, y: 200, w: 500, h: 400, z: 2, p: 0 }, { x: 600, y: 500, w: 300, h: 250, z: 3, p: 0 }, { x: 0, y: 600, w: 200, h: 200, z: 9, p: 0 }], z = Y => [2, 5, 8, 11].map(i => Math.round(1e4 * Y[i]) / 1e4)
  const rest = X => { const a = windows(win, W, H); return frames(a.w, X || a.X, 20)[20] }, A = rest(); ok(z(A).join() === '1,2,3,1', 'windows settle: the lone one lies on the page', z(A).join(' '))
  const B = Float64Array.from(A); B[2] = 4; const D = rest(B); ok(z(D).join() === '2,1,2,1', 'touching the first lifts it above the second', z(D).join(' '))
  win[0].p = win[1].p = 1; const a = windows(win, W, H), F = frames(a.w, a.X, 20)[20], gap = [F[3] - F[0] - 500, F[4] - F[1] - 400]
  ok(Math.max(...gap) > -.01 && F[0] >= -.01 && F[4] + 400 <= H + .01, 'two of priority 1 make room for each other, on the screen', ...[...F.slice(0, 2), ...F.slice(3, 5)].map(v => Math.round(v)))
  let r = 5; const rnd = m => (r = r * 16807 % 2147483647) % m; let bad2 = 0
  for (let k = 0; k < 200; k++) {
    const V = Array.from({ length: 10 }, (_, i) => ({ x: rnd(600), y: rnd(500), w: 100 + rnd(300), h: 100 + rnd(300), z: i + 1, p: 0 })), a = windows(V, W, H), Z = frames(a.w, a.X, 25)[25]
    for (let i = 0; i < 10; i++) for (let j = i + 1; j < 10; j++) if (V[i].x < V[j].x + V[j].w - 1 && V[j].x < V[i].x + V[i].w - 1 && V[i].y < V[j].y + V[j].h - 1 && V[j].y < V[i].y + V[i].h - 1 && Z[3 * j + 2] - Z[3 * i + 2] < .99) bad2++
  }
  ok(bad2 === 0, '200 piles of 10 windows keep their order', bad2)
}
{ // noise: a random push of each frame, the same for the same number of the frame; rest = a cloud of known width
  const rnd = k => { let s = 0; for (let i = 0; i < 12; i++) { let t = Math.imul(k * 12 + i + 1, 2654435761) >>> 0; t = Math.imul(t ^ t >>> 15, 2246822519) >>> 0; t = Math.imul(t ^ t >>> 13, 3266489917) >>> 0; s += (t ^ t >>> 16) >>> 0 } return s / 4294967296 - 6 }
  const go = () => frames(k => ({ n: 1, d: 1, edges: [], gamma: 1, pull: Y => [.1 * Y[0] - rnd(k), .1] }), [0], 20000), f = go(), v = f.slice(100).reduce((a, x) => a + x[0] ** 2, 0) / 19900, want = 1 / (1.1 ** 2 - 1)
  ok(Math.abs(v / want - 1) < .08 && go()[777][0] === f[777][0], 'noise: width by numbers and by formula', v, want, 'same number, same frame')
}
{ // the examples of functions/frameFormula.function; --print writes the answers
  const V = { hold: (p, k) => (Y, i) => [...p[i].map((q, c) => k * (Y[i * p[i].length + c] - q)), k], quantum: (A, q) => { const k = 2 * Math.PI / q; return Y => [A * k * Math.sin(k * Y[0]), A * k * k] } }
  const f = new URL('../../functions/frameFormula.function/frameFormula.', import.meta.url), got = readFileSync(new URL(f + 'input'), 'utf8').trim().split('\n').map(l => JSON.stringify(JSON.parse(l).map(([mu, gamma, sigma, v, X, B, count]) => {
    const w = { n: X.length, d: 1, mu, gamma, edges: sigma ? X.slice(1).map((_, i) => [i, i + 1, [sigma]]) : [], pull: v && V[v[0]](...v.slice(1)) }; return Array.from(frames(w, X, count, B)[count], x => Math.round(1000 * x)) })))
  if (process.argv[2] === '--print') { console.log(got.join('\n')); process.exit() }
  ok(got.join('\n') === readFileSync(new URL(f + 'output'), 'utf8').trim(), 'examples of the function')
}
console.log(bad ? bad + ' BAD' : 'all ok')
