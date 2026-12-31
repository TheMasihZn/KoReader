// Programs on a wall that is closed in both directions, seen from inside. The observer stands still; the wall turns.
// One direction (the other works in the same way, on its own):
// s = length along the wall from the place straight ahead, -S .. S (S = half the way round, so S and -S are one place, behind the observer).
// masih, 2026-12-31: the plane is flat, only a narrow band at the edge is squeezed. With F = W / 2 - band:
//     dx/ds = 1                                  |s| <= F         full size
//             1 - (1 - m) h((|s| - F) / band)    F .. W / 2       h(u) = u^4 (35 - 84 u + 70 u^2 - 20 u^3)
//             m = band / (2 S - W + band)        W / 2 .. S       all the rest of the round, evenly; so x(S) = W / 2
// Never above 1, never below m > 0: nothing is ever hidden, and each touch has one way back. x is four times continuously differentiable, also
// at the place behind. x(s + 2 S) = x(s) + W: the picture goes on for ever.
export function lens(S, W, band) {
  const F = W / 2 - band, m = band / (2 * S - W + band)
  const x = s => {
    const k = Math.round(s / 2 / S); s -= 2 * S * k
    let z = Math.abs(s)
    if (z > F) { const u = Math.min(1, (z - F) / band); z -= (1 - m) * (band * u ** 5 * (7 - 14 * u + 10 * u * u - 2.5 * u ** 3) + Math.max(0, z - W / 2)) }
    return k * W + Math.sign(s) * z
  }
  const slope = s => {
    const u = Math.max(0, Math.min(1, (Math.abs(s - 2 * S * Math.round(s / 2 / S)) - F) / band))
    return 1 - (1 - m) * u ** 4 * (35 - 84 * u + 70 * u * u - 20 * u ** 3)
  }
  const mid = x(W / 2)
  const s = X => {
    const k = Math.round(X / W); X -= k * W
    const z = Math.abs(X)
    let t = z
    if (z >= mid) t = Math.min(S, W / 2 + (z - mid) / m)
    else if (z > F) for (let i = 0, lo = F, hi = W / 2; i < 60; i++) { // Newton between two places on both sides of the answer
      const o = x(t) - z; if (Math.abs(o) < 1e-10) break
      if (o < 0) lo = t; else hi = t
      t -= o / slope(t); if (t <= lo || t >= hi) t = (lo + hi) / 2
    }
    return 2 * S * k + (X < 0 ? -t : t)
  }
  return { x, s, slope, S, m, F }
}

export const wrap = (t, C) => t - C * Math.round(t / C)

/** The wall, closed in both directions: whoever goes on for ever comes back to where they began, along it and up and down.
 * count programs in cells of cw x ch, in columns filled from the lower end up; pages (pw x ph) stand in columns of their own beside the
 * column of their program, at its height; a second one in the same column on the other side of the round. */
export function wall(count, cw, ch, pw, ph, W, H, pages) { // pages: [{ id, i }], i = number of its program
  const rows = Math.max(Math.ceil(1.5 * H / ch), Math.ceil(2 * ph / ch), Math.floor(Math.sqrt(count * cw * H / ch / W))), cols = Math.max(Math.ceil(count / rows), Math.ceil(1.5 * W / cw)), seg = [], pg = []
  const T = rows * ch, cell = i => ({ col: Math.floor(i / rows), row: rows - 1 - i % rows })
  let s = 0
  for (let c = 0; c < cols; c++) {
    seg.push({ col: c, s, w: cw }); s += cw
    const own = pages.filter(p => cell(p.i).col === c)
    for (let k = 0; k < own.length; k += 2) {
      const y = (cell(own[k].i).row + .5) * ch
      seg.push({ after: c, s, w: pw }); own.slice(k, k + 2).forEach((p, j) => pg.push({ id: p.id, s: s + pw / 2, t: (y + j * T / 2) % T, w: pw, h: ph })); s += pw
    }
  }
  const S = s, mod = (a, n) => ((a % n) + n) % n
  const place = i => { const c = cell(i), g = seg.find(g => g.col === c.col); return { s: g.s + cw / 2, t: (c.row + .5) * ch } } // the middle of a program's cell
  /** what stands at a place of the wall: { page, a, b } with a, b in 0 .. 1, or { i }, or {} */
  const at = (x, y) => {
    for (const p of pg) { const a = wrap(x - p.s, S) / p.w + .5, b = wrap(y - p.t, T) / p.h + .5; if (a >= 0 && a <= 1 && b >= 0 && b <= 1) return { page: p, a, b } }
    const u = mod(x, S), g = seg.find(g => u < g.s + g.w) || seg[0]; if (g.col === undefined) return {}
    const i = g.col * rows + rows - 1 - Math.floor(mod(y, T) / ch); return i < count ? { i } : {}
  }
  return { cw, seg, pages: pg, S, T, cols, rows, place, at }
}

/** The whole way from the wall (s, t from the place straight ahead) to the screen and back: two scales, one along and one up and down, each with
 * its own lens, laid over each other. bend = soft() around what is pinned, or null; table = its way to the screen. */
export function view(wl, s0, t0, W, H, bend, table) {
  const X = lens(wl.S / 2, W, wl.cw / 4), Y = lens(wl.T / 2, H, wl.cw / 4) // half a quantum on each side
  const to = (s, t) => { const u = W / 2 + X.x(s), v = H / 2 + Y.x(t); return table ? table(u, v) : [u, v] }
  const from = (x, y) => { const [u, v] = bend ? bend.at(x, y) : [x, y]; return [X.s(u - W / 2), Y.s(v - H / 2)] }
  /** masih's rule: an icon is not deformed; it is as much smaller as its quantum is squeezed: the smallest stretch in four directions, at most 1 */
  const scale = (s, t, size) => {
    const r = size / 2, d = r * Math.SQRT1_2; let k = 1
    for (const [a, b] of [[r, 0], [d, d], [0, r], [-d, d]]) { const p = to(s - a, t - b), q = to(s + a, t + b); k = Math.min(k, Math.hypot(p[0] - q[0], p[1] - q[1]) / size) }
    return k
  }
  return { X, Y, to, from, scale }
}

/** back() of a bend on a mesh, so that a frame needs no equations */
export function tabulate(bend, step) {
  const { W, H } = bend, nx = Math.ceil(W / step), ny = Math.ceil(H / step), T = new Float32Array((nx + 1) * (ny + 1) * 2)
  for (let j = 0, k = 0; j <= ny; j++) { let p; for (let i = 0; i <= nx; i++) { p = bend.back(i * W / nx, j * H / ny, p); T[k++] = p[0]; T[k++] = p[1] } }
  return (u, v) => {
    if (u < 0 || u > W || v < 0 || v > H) return [u, v]
    const X = u / W * nx, Y = v / H * ny, i = Math.min(nx - 1, X | 0), j = Math.min(ny - 1, Y | 0), a = X - i, b = Y - j, k = 2 * (j * (nx + 1) + i), l = k + 2 * nx + 2
    const g = o => (T[k + o] * (1 - a) + T[k + 2 + o] * a) * (1 - b) + (T[l + o] * (1 - a) + T[l + 2 + o] * a) * b
    const p = [g(0), g(1)] // beside something pinned one step of the mesh spreads over many pixels: there the exact way
    return Math.abs(T[k + 2] - T[k]) + Math.abs(T[l + 1] - T[k + 1]) + Math.abs(T[l + 3] - T[k + 3]) + Math.abs(T[l + 2] - T[l]) + Math.abs(T[l] - T[k]) + Math.abs(T[k + 3] - T[k + 1]) > 5.5 * step ? bend.back(u, v, p) : p
  }
}
