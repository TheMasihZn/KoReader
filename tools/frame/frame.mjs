// One formula for every frame. No time: the variable is the number of the frame, F (phi).
//
//   X[F+1] = the X with the least   1/2 mu |X - 2 X[F] + X[F-1]|^2 + 1/2 gamma |X - X[F]|^2 + 1/2 sum over neighbours sigma |X_b + off - X_a|^2 + V(X)
//
// Where it is least its slope is zero, and that is Newton's law, counted in frames:
//   mu (X[F+1] - 2 X[F] + X[F-1])  =  div(sigma grad X) - dV/dX - gamma (X[F+1] - X[F])          m a = F
//
// X = anything with n points of d numbers: a page, a scroll position, a thumb, a ray of light, the brightness of a picture.
// w = { n, d, edges: [a, b, [sigma per number], [off per number]], pull(X, i) -> [slope of V ..., bound of its curvature], fix: Set of numbers that stay, mu, gamma }
// mu = gamma = 0: the frame at rest. A frame may take as long as it needs; the same w and the same past always give the same frame, so it can be kept.
export function frame(w, X, before = X, stop = 1e-22, turns = 400) {
  const { n, d, edges, pull, fix = new Set(), mu = 0, gamma = 0 } = w, N = n * d, Y = Float64Array.from(X), g = new Float64Array(N), D = new Float64Array(N)
  let work = 0
  const lap = (v, o, off) => { for (const [a, b, s, f] of edges) for (let c = 0; c < d; c++) { const t = s[c] * (v[b * d + c] - v[a * d + c] + (off && f ? f[c] : 0)); o[b * d + c] += t; o[a * d + c] -= t } }
  for (let k = 0; k < turns; k++) { // V is replaced by the parabola that touches it from above: each turn lowers the sum, never raises it
    g.fill(0); D.fill(mu + gamma); lap(Y, g, true)
    for (let i = 0; i < N; i++) g[i] += mu * (Y[i] - 2 * X[i] + before[i]) + gamma * (Y[i] - X[i])
    const H = new Float64Array(n)
    if (pull) for (let i = 0; i < n; i++) { const p = pull(Y, i); if (p) { for (let c = 0; c < d; c++) g[i * d + c] += p[c]; H[i] = p[d] } }
    const base = i => mu + gamma + H[i / d | 0]
    for (let i = 0; i < N; i++) D[i] = base(i)
    for (const [a, b, s] of edges) for (let c = 0; c < d; c++) { D[a * d + c] += s[c]; D[b * d + c] += s[c] }
    for (const i of fix) g[i] = 0
    // conjugate gradients for the step
    const x = new Float64Array(N), r = g.map(v => -v), p = new Float64Array(N), A = new Float64Array(N)
    let z = 0; for (let i = 0; i < N; i++) { p[i] = r[i] / (D[i] || 1); z += r[i] * p[i] }
    const first = z; let size = 0
    for (let j = 0; j < 20 * N && z > 1e-24 * first && z > 1e-300; j++) {
      A.fill(0); lap(p, A); for (let i = 0; i < N; i++) A[i] += base(i) * p[i]
      for (const i of fix) A[i] = 0
      let q = 0, m = 0; for (let i = 0; i < N; i++) q += p[i] * A[i]
      const t = z / q; for (let i = 0; i < N; i++) { x[i] += t * p[i]; r[i] -= t * A[i]; m += r[i] * r[i] / (D[i] || 1) }
      for (let i = 0; i < N; i++) p[i] = r[i] / (D[i] || 1) + m / z * p[i]
      z = m; work++
    }
    let all = 0; for (let i = 0; i < N; i++) { Y[i] += x[i]; size += x[i] * x[i]; all += Y[i] * Y[i] }
    if (!pull || size <= stop * (1 + all)) break
  }
  Y.work = work
  return Y
}

/** count frames, X[0] first; w may be a function of the frame's number (something was changed) */
export function frames(w, X, count, before = X) {
  const out = [Float64Array.from(X)]
  let b = before
  for (let k = 0; k < count; k++) { const now = out[k], next = frame(typeof w === 'function' ? w(k) : w, now, b); b = now; out.push(next) }
  return out
}

const sg = t => t > 40 ? 1 : t < -40 ? 0 : 1 / (1 + Math.exp(-t))
/** A page of nx x ny quanta on a screen of W x H: X = the place of the page that is seen at each point of the screen. Its stiffness: STIFF times
 *  more below a shape { x, y, w, h } or { cx, cy, r }, so the page leaves it. world = [Pu, Pv]: the page goes round after Pu, Pv (>= W, H) and is
 *  closed like two circles, softer towards the far side; without it the edges of the screen slide along themselves. */
export function page(W, H, nx, ny, shapes = [], world, STIFF = Math.max(W, H)) {
  const hx = W / nx, hy = H / ny, e = Math.min(hx, hy) / 2, edges = [], fix = new Set(), loop = !!world
  const mx = loop ? nx : nx + 1, my = loop ? ny : ny + 1, n = mx * my, X = new Float64Array(2 * n), at = (i, j) => (j % my) * mx + i % mx
  const stiff = (x, y) => {
    let s = 0
    for (const k of shapes) for (const a of loop ? [-W, 0, W] : [0]) for (const b of loop ? [-H, 0, H] : [0]) {
      const p = x + a, q = y + b
      s = Math.max(s, k.r ? sg((k.r - Math.hypot(p - k.cx, q - k.cy)) / e) : sg((p - k.x) / e) * sg((k.x + k.w - p) / e) * sg((q - k.y) / e) * sg((k.y + k.h - q) / e))
    }
    return STIFF ** s
  }
  const soft = (x, L, P) => { const t = Math.PI * (x - L / 2) / L; return Math.cos(t) ** 2 + (Math.sin(t) * L / P) ** 2 }
  const go = (x, L, P) => { const k = Math.round(x / L - .5); return loop ? P / Math.PI * Math.atan(Math.tan(Math.PI * (x - k * L - L / 2) / L) * L / P) + k * P : x }
  for (let j = 0; j < my; j++) for (let i = 0; i < mx; i++) {
    const x = i * hx, y = j * hy, a = at(i, j)
    X[2 * a] = loop ? go(x + 1e-9, W, world[0]) : x; X[2 * a + 1] = loop ? go(y + 1e-9, H, world[1]) : y
    for (const [p, q, r, wx, wy] of [[i + 1, j, hy / hx, x + hx / 2, y], [i, j + 1, hx / hy, x, y + hy / 2]]) {
      if (!loop && (p > nx || q > ny)) continue
      const edge = !loop && ((p > i && (j === 0 || j === ny)) || (q > j && (i === 0 || i === nx))) ? .5 : 1, s = stiff(wx, wy) * r * edge
      edges.push([a, at(p, q), loop ? [s * soft(wx, W, world[0]), s * soft(wy, H, world[1])] : [s, s], loop ? [p === mx ? world[0] : 0, q === my ? world[1] : 0] : null])
    }
  }
  // what is held: the page under the hand (here the middle); or, without a loop, u at the left and right edge and v at the upper and lower one
  if (loop) { const a = at(nx / 2 | 0, ny / 2 | 0); fix.add(2 * a).add(2 * a + 1) }
  else for (let a = 0; a < n; a++) { const i = a % mx, j = a / mx | 0; if (i === 0 || i === nx) fix.add(2 * a); if (j === 0 || j === ny) fix.add(2 * a + 1) }
  return { w: { n, d: 2, edges, fix }, X, mx, my, hx, hy }
}
