// The softest map of a page around things that cover it, as Manifold.soft in KoReader's apps/kos/ui/manifold.lua.
// The page is an elastic sheet; it takes the shape of least energy, integral of stiff (|grad u|^2 + |grad v|^2), so its stress has no
// divergence. Below a shape it is `stiff` times stiffer, by default as often as the screen has pixels: less than a pixel's worth of page stays there. The edges of the screen slide along themselves.
// shapes: { x, y, w, h } or { cx, cy, r }.
// stop = 0: nothing is solved, the sheet is still flat (or as in `from`, the u and v of an earlier one), and map.sweep(n) lets its stress go, frame by frame.
const sg = t => t > 40 ? 1 : t < -40 ? 0 : 1 / (1 + Math.exp(-t))

function relax(u, E, S, fix, nx, ny, stop) { // conjugate gradients
  const n = nx * ny, r = new Float64Array(n), p = new Float64Array(n), A = new Float64Array(n), D = new Float64Array(n)
  const mul = (x, o) => {
    o.fill(0)
    for (let j = 0, a = 0; j < ny; j++) for (let i = 0; i < nx; i++, a++) {
      if (i < nx - 1) { const f = E[a] * (x[a] - x[a + 1]); o[a] += f; o[a + 1] -= f }
      if (j < ny - 1) { const f = S[a] * (x[a] - x[a + nx]); o[a] += f; o[a + nx] -= f }
    }
    for (let a = 0; a < n; a++) if (fix[a]) o[a] = 0
  }
  for (let j = 0, a = 0; j < ny; j++) for (let i = 0; i < nx; i++, a++) {
    if (i < nx - 1) { D[a] += E[a]; D[a + 1] += E[a] }
    if (j < ny - 1) { D[a] += S[a]; D[a + nx] += S[a] }
  }
  mul(u, r)
  let z = 0, k = 0
  for (let a = 0; a < n; a++) { r[a] = -r[a]; p[a] = r[a] / D[a]; z += r[a] * p[a] }
  const first = z
  while (z > stop * first && z > 1e-18 && k++ < 3000) {
    mul(p, A)
    let q = 0, m = 0
    for (let a = 0; a < n; a++) q += p[a] * A[a]
    const t = z / q
    for (let a = 0; a < n; a++) { u[a] += t * p[a]; r[a] -= t * A[a]; m += r[a] * r[a] / D[a] }
    for (let a = 0; a < n; a++) p[a] = r[a] / D[a] + m / z * p[a]
    z = m
  }
}

export function soft(shapes, W, H, mesh = 90, stop = 1e-12, stiffer = Math.max(W, H) * (globalThis.devicePixelRatio || 1), from) {
  const nx = mesh + 1, hx = W / mesh, ny = Math.round(H / hx) + 1, hy = H / (ny - 1), e = hx / 2, n = nx * ny, C = Math.log(stiffer)
  const box = shapes.map(k => k.r ? k : { a: k.x < 1 ? -W : k.x, b: k.x + k.w > W - 1 ? 2 * W : k.x + k.w, c: k.y < 1 ? -H : k.y, d: k.y + k.h > H - 1 ? 2 * H : k.y + k.h })
  const part = (i, x, y) => { const k = box[i]; return k.r ? sg((k.r - Math.hypot(x - k.cx, y - k.cy)) / e) : sg((x - k.a) / e) * sg((k.b - x) / e) * sg((y - k.c) / e) * sg((k.d - y) / e) }
  const stiff = (x, y) => { let s = 0; for (let i = 0; i < box.length; i++) s = Math.max(s, part(i, x, y)); return Math.exp(C * s) }
  const U = new Float64Array(n), V = new Float64Array(n), E = new Float64Array(n), S = new Float64Array(n), fu = new Uint8Array(n), fv = new Uint8Array(n), n0 = n
  for (let j = 0, a = 0; j < ny; j++) for (let i = 0; i < nx; i++, a++) {
    const x = i * hx, y = j * hy
    U[a] = x; V[a] = y; fu[a] = +(i === 0 || i === nx - 1); fv[a] = +(j === 0 || j === ny - 1)
    E[a] = stiff(x + hx / 2, y) * hy / hx * (fv[a] ? .5 : 1); S[a] = stiff(x, y + hy / 2) * hx / hy * (fu[a] ? .5 : 1)
  }
  if (from) { U.set(from.u); V.set(from.v) }
  if (shapes.length && stop) { relax(U, E, S, fu, nx, ny, stop); relax(V, E, S, fv, nx, ny, stop) }
  let N = null, heavy, frame = 0, left = Math.max(W, H)
  /** n frames: in each, every place goes to the mean of its four neighbours, weighted with the stiffness between them (every second place, then the
   *  others); a heavy shape that is held nowhere goes as one body to where the pulls on it balance. Never ends by itself. Stress has to walk through the screen, so the number of frames grows with the square of its size. */
  function sweep(n) {
    if (!N) { N = new Float64Array(4 * n0); for (let a = 0; a < n0; a++) { const i = a % nx, j = a / nx | 0, k = [i ? E[a - 1] : 0, i < nx - 1 ? E[a] : 0, j ? S[a - nx] : 0, j < ny - 1 ? S[a] : 0], d = k[0] + k[1] + k[2] + k[3]; for (let q = 0; q < 4; q++) N[4 * a + q] = k[q] / d }
      heavy = shapes.flatMap((_, i) => { // the places of the shape, and the links that hold it to the rest
        const on = new Uint8Array(n0), A = []; for (let a = 0; a < n0; a++) if (part(i, a % nx * hx, (a / nx | 0) * hy) * C > .2) { on[a] = 1; A.push(a) }
        const links = []; let K = 0
        for (const a of A) { const i = a % nx, j = a / nx | 0; for (const [b, k] of [[i && a - 1, i ? E[a - 1] : 0], [a + 1, i < nx - 1 ? E[a] : 0], [a - nx, j ? S[a - nx] : 0], [a + nx, j < ny - 1 ? S[a] : 0]]) if (k && !on[b]) { links.push([a, b, k]); K += k } }
        return [[U, fu], [V, fv]].filter(([, f]) => links.length && !A.some(a => f[a])).map(([X]) => () => { let F = 0; for (const [a, b, k] of links) F += k * (X[b] - X[a]); F /= K; for (const a of A) X[a] += F; return Math.abs(F) })
      }) }
    let most = 0
    for (let f = 0; f < n; f++) { most = 0
      for (let odd = 0; odd < 2; odd++) for (let j = 0; j < ny; j++) for (let i = j + odd & 1, a = j * nx + i; i < nx; i += 2, a += 2) {
        const l = i ? a - 1 : a, r = i < nx - 1 ? a + 1 : a, t = j ? a - nx : a, b = j < ny - 1 ? a + nx : a, q = 4 * a, A = N[q], B = N[q + 1], C = N[q + 2], D = N[q + 3]
        if (!fu[a]) { const x = A * U[l] + B * U[r] + C * U[t] + D * U[b], d = Math.abs(x - U[a]); if (d > most) most = d; U[a] = x }
        if (!fv[a]) { const x = A * V[l] + B * V[r] + C * V[t] + D * V[b], d = Math.abs(x - V[a]); if (d > most) most = d; V[a] = x }
      }
      for (const go of heavy) most = Math.max(most, go()) }
    // At most this is still to go, in pixels: the slowest wave, a quarter of it as long as the screen, loses this part of itself in a frame.
    left = Math.min(left, most / (1 - Math.cos(Math.PI / 2 / Math.max(nx, ny)) ** 2)); frame += n
    return map
  }
  const w = t => { const s = 1 - t; return [s ** 3 / 6, (3 * t ** 3 - 6 * t * t + 4) / 6, (3 * s ** 3 - 6 * s * s + 4) / 6, t ** 3 / 6, -s * s / 2, (3 * t * t - 4 * t) / 2, (4 * s - 3 * s * s) / 2, t * t / 2] }
  /** source place of x, y and its derivatives: [u, v, ux, uy, vx, vy]; cubic splines, so slope and second derivative are continuous */
  function at(x, y) {
    const i = Math.max(0, Math.min(nx - 2, Math.floor(x / hx))), j = Math.max(0, Math.min(ny - 2, Math.floor(y / hy))), X = w(x / hx - i), Y = w(y / hy - j), o = [0, 0, 0, 0, 0, 0]
    for (let l = 0; l < 4; l++) for (let k = 0; k < 4; k++) {
      const m = j + l - 1, q = i + k - 1, a = (m < 0 ? -m : m >= ny ? 2 * ny - 2 - m : m) * nx + (q < 0 ? -q : q >= nx ? 2 * nx - 2 - q : q)
      const uu = q < 0 ? -U[a] : q >= nx ? 2 * W - U[a] : U[a], vv = m < 0 ? -V[a] : m >= ny ? 2 * H - V[a] : V[a]
      const c = X[k] * Y[l], cx = X[k + 4] * Y[l] / hx, cy = X[k] * Y[l + 4] / hy
      o[0] += c * uu; o[1] += c * vv; o[2] += cx * uu; o[3] += cy * uu; o[4] += cx * vv; o[5] += cy * vv
    }
    return o
  }
  /** screen place of u, v; near = a place close to it, if one is known */
  function back(u, v, near) {
    let x, y
    if (near) [x, y] = near
    else { let best = Infinity; for (let a = 0; a < n; a++) { const d = (U[a] - u) ** 2 + (V[a] - v) ** 2; if (d < best) { best = d; x = a % nx * hx; y = (a / nx | 0) * hy } } }
    let p = at(x, y), off = (p[0] - u) ** 2 + (p[1] - v) ** 2
    for (let k = 0; k < 40 && off > 1e-6; k++) {
      const det = p[2] * p[5] - p[3] * p[4], dx = (p[5] * (p[0] - u) - p[3] * (p[1] - v)) / det, dy = (p[2] * (p[1] - v) - p[4] * (p[0] - u)) / det
      let s = 1, ok = false
      for (let m = 0; m < 20; m++, s /= 2) {
        const X = Math.max(0, Math.min(W, x - s * dx)), Y = Math.max(0, Math.min(H, y - s * dy)), P = at(X, Y), o = (P[0] - u) ** 2 + (P[1] - v) ** 2
        if (o < off) { x = X; y = Y; p = P; off = o; ok = true; break }
      }
      if (!ok) break
    }
    return off > 1 && near ? back(u, v) : [x, y]
  }
  /** size of an icon at u, v against its normal one, at most 1: the smallest stretch of its cell in four directions; icons are never deformed */
  function scale(u, v, size) {
    const r = size / 2, d = r * Math.SQRT1_2, here = back(u, v)
    return Math.min(1, ...[[r, 0], [d, d], [0, r], [-d, d]].map(([a, b]) => { const p = back(u - a, v - b, here), q = back(u + a, v + b, here); return Math.hypot(p[0] - q[0], p[1] - q[1]) / size }))
  }
  const map = { at, back, scale, W, H, u: U, v: V, sweep, get frame() { return frame }, /** pixels still to go */ get left() { return left }, /** the same in sigma, against the size of the screen */ get sigma() { return sigmas(left / Math.max(W, H)) } }
  return map
}

/** How many sigma: the share p of a bell curve lies further out than this. 5 sigma: p = 5.7e-7, on a screen of 2400 pixels 0.0014 pixels */
export function sigmas(p) {
  const out = z => { const t = 1 / (1 + z / 2 / Math.SQRT2), x = z / Math.SQRT2; return t * Math.exp(-x * x - 1.26551223 + t * (1.00002368 + t * (.37409196 + t * (.09678418 + t * (-.18628806 + t * (.27886807 + t * (-1.13520398 + t * (1.48851587 + t * (-.82215223 + t * .17087277))))))))) }
  let a = 0, b = 38; if (p >= 1) return 0
  for (let i = 0; i < 50; i++) { const m = (a + b) / 2; if (out(m) > p) a = m; else b = m }
  return a
}

/** The circle on which a thumb turned, from its places [[x, y], ...]; null when they are no arc. from .. to: the directions it reached. */
export function arc(P) {
  const n = P.length
  if (n < 5) return null
  const mean = f => P.reduce((s, p) => s + f(p), 0) / n, mx = mean(p => p[0]), my = mean(p => p[1]), Q = P.map(p => [p[0] - mx, p[1] - my]), m2 = f => Q.reduce((s, [x, y]) => s + f(x, y, x * x + y * y), 0) / n
  const xx = m2(x => x * x), xy = m2((x, y) => x * y), yy = m2((x, y) => y * y), xz = m2((x, y, z) => x * z), yz = m2((x, y, z) => y * z), zz = xx + yy, det = xx * yy - xy * xy
  if (det < 1e-4 * zz * zz) return null
  let a = (yy * xz - xy * yz) / det / 2, b = (xx * yz - xy * xz) / det / 2, r = Math.sqrt(a * a + b * b + zz)
  for (let k = 0; k < 20; k++) {
    let sx = 0, sy = 0, sr = 0
    for (const [x, y] of Q) { const d = Math.hypot(x - a, y - b); sx += (x - a) / d / n; sy += (y - b) / d / n; sr += d / n }
    a = -sr * sx; b = -sr * sy; r = sr
  }
  const mid = Math.atan2(-b, -a), T = 2 * Math.PI, t = Q.map(([x, y]) => ((Math.atan2(y - b, x - a) - mid + Math.PI) % T + T) % T - Math.PI)
  return { cx: mx + a, cy: my + b, r, from: mid + Math.min(...t), to: mid + Math.max(...t) }
}

/** Places for up to n controls on the last line, step apart, around the middle of the thumb's way */
export function along(A, step, n) {
  const a = 2 * Math.asin(Math.min(1, step / 2 / A.r)), k = Math.min(n, Math.floor((A.to - A.from) / a + 1e-9) + 1), mid = (A.from + A.to) / 2
  return Array.from({ length: k }, (_, i) => { const t = mid + (i - (k - 1) / 2) * a; return [A.cx + A.r * Math.cos(t), A.cy + A.r * Math.sin(t)] })
}

/** A shape takes the empty room around it: its edge becomes the nearest lines of the grid. at(s, t) spreads keys evenly in that room. */
export function fill(map, k, q) {
  const { W, H } = map, mid = (a, w, L) => a <= 1 && a + w >= L - 1 ? null : a <= 1 ? 0 : a + w >= L - 1 ? L : a + w / 2
  const mx = mid(k.x, k.w, W), my = mid(k.y, k.h, H), [u, v] = map.at(mx ?? k.x + k.w / 2, my ?? k.y + k.h / 2), N = 64
  // a line that passes below the shape itself is no edge
  const between = (c, L, all) => all ? [0, L] : [Math.max(0, q * Math.ceil(c / q - 1.25)), Math.min(L, q * Math.floor(c / q + 1.25))]
  const [u0, u1] = between(u, W, mx === null), [v0, v1] = between(v, H, my === null)
  const side = (a, b, c, d) => { let p; return Array.from({ length: N + 1 }, (_, i) => p = map.back(a + (c - a) * i / N, b + (d - b) * i / N, p)) }
  const on = (P, i, c) => { // the other coordinate of a line where coordinate i is c, or at its nearer end
    if (c <= P[0][i]) return P[0][1 - i]
    for (let j = 1; j <= N; j++) if (c <= P[j][i]) return P[j - 1][1 - i] + (P[j][1 - i] - P[j - 1][1 - i]) * (c - P[j - 1][i]) / (P[j][i] - P[j - 1][i])
    return P[N][1 - i]
  }
  const T = side(u0, v0, u1, v0), B = side(u0, v1, u1, v1), L = side(u0, v0, u0, v1), R = side(u1, v0, u1, v1)
  const at = (s, t) => {
    let x = k.x + s * k.w, y = k.y + t * k.h
    for (let i = 0; i < 8; i++) { let a = on(L, 1, y); x = a + s * (on(R, 1, y) - a); a = on(T, 0, x); y = a + t * (on(B, 0, x) - a) }
    return [x, y]
  }
  const edge = [...T, ...R, ...[...B].reverse(), ...[...L].reverse()]
  const inside = (x, y) => { let c = false; edge.forEach((a, i) => { const b = edge[(i + 1) % edge.length]; if (a[1] > y !== b[1] > y && x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0]) c = !c }); return c }
  /** key i of cols, j of rows (from 0), w * h its normal size, pw * ph the normal distance of two keys: [x, y, scale]; scale at most 1 */
  const key = (i, j, cols, rows, w, h, pw, ph) => {
    const s = (i + .5) / cols, t = (j + .5) / rows, a = .5 / cols, b = .5 / rows, [x, y] = at(s, t), far = (p, q) => Math.hypot(p[0] - q[0], p[1] - q[1])
    let k = Math.min(1, far(at(s - a, t), at(s + a, t)) / pw, far(at(s, t - b), at(s, t + b)) / ph)
    // the largest key that fits: it may first move towards the middle of the room, as far as its row leaves free
    const way = Math.sign(.5 - t)
    for (let n = 0; n < 60; n++, k *= .95) for (let m = 0; m <= 4; m++) {
      const Y = y + way * Math.max(0, ph - k * h) * .9 * m / 4
      if ([[-1, -1], [1, -1], [-1, 1], [1, 1]].every(([c, d]) => inside(x + c * k * w / 2, Y + d * k * h / 2))) return [x, Y, k]
    }
    return [x, y, k]
  }
  return { at, key, edge, lines: [u0, u1, v0, v1] }
}

/** Shapes that stretch: every side goes d further out until it meets something, another shape (half way) or the edge of the screen. d has no limit. */
export function expand(shapes, W, H, d) {
  const meet = (a, b, c, e) => a < e && c < b
  return shapes.map(k => {
    let l = 0, r = W, t = 0, b = H
    for (const o of shapes) if (o !== k) {
      if (meet(k.y - d, k.y + k.h + d, o.y - d, o.y + o.h + d)) { if (o.x + o.w <= k.x) l = Math.max(l, (o.x + o.w + k.x) / 2); if (o.x >= k.x + k.w) r = Math.min(r, (k.x + k.w + o.x) / 2) }
      if (meet(k.x, k.x + k.w, o.x, o.x + o.w)) { if (o.y + o.h <= k.y) t = Math.max(t, (o.y + o.h + k.y) / 2); if (o.y >= k.y + k.h) b = Math.min(b, (k.y + k.h + o.y) / 2) }
    }
    const x = Math.max(l, k.x - d), y = Math.max(t, k.y - d)
    return { x, y, w: Math.min(r, k.x + k.w + d) - x, h: Math.min(b, k.y + k.h + d) - y }
  })
}

/** Space bent by hand. A finger holds a place and takes it along; everything else moves as little as it can and stays smooth (reach R, a Gaussian).
 *  Made of small steps, each of which can be undone, so however far one pulls no line breaks, folds or crosses: there is no limit in it. The edges of
 *  the screen are mirrors: what lies on them slides along them, nothing leaves the screen. A step = [R, x, y, ax, ay, (x, y, ax, ay of a second finger)].
 *  A lens is made of steps [R, x, y, a]: around x, y everything goes away from it (a > 0) or towards it by a times its distance, less with the bell curve. */
export function space(W, H) {
  const G = (z, R) => z > 6 * R || z < -6 * R ? 0 : Math.exp(-z * z / 2 / R / R)
  const mir = (x, p, L, R, s) => { let k = 0; const N = Math.ceil(3 * R / L) + 1; for (let n = -N; n <= N; n++) k += G(x - p - 2 * n * L, R) + s * G(x + p - 2 * n * L, R); return k }
  const kx = (x, y, p, q, R) => mir(x, p, W, R, -1) * mir(y, q, H, R, 1), ky = (x, y, p, q, R) => mir(x, p, W, R, 1) * mir(y, q, H, R, -1)
  const lin = (x, p, L, R) => { let k = 0; const N = Math.ceil(3 * R / L) + 1; for (let n = -N; n <= N; n++) { const a = x - p - 2 * n * L, b = x + p - 2 * n * L; k += a * G(a, R) + b * G(b, R) } return k }
  const go = (s, x, y) => { const R = s[0]; if (s.length === 4) return [x + s[3] * lin(x, s[1], W, R) * mir(y, s[2], H, R, 1), y + s[3] * lin(y, s[2], H, R) * mir(x, s[1], W, R, 1)]
    let a = x, b = y; for (let i = 1; i < s.length; i += 4) { if (s[i + 2]) a += s[i + 2] * kx(x, y, s[i], s[i + 1], R); if (s[i + 3]) b += s[i + 3] * ky(x, y, s[i], s[i + 1], R) } return [a, b] }
  const undo = (s, X, Y) => { let x = X, y = Y; for (let i = 0; i < 60; i++) { const [a, b] = go(s, x, y), e = a - X, f = b - Y; x -= e; y -= f; if (e * e + f * f < 1e-18) break } return [x, y] }
  /** the steps that take the places held, P = [[x, y], ...] (1 or 2), to Q */
  function pull(P, Q, R) {
    const out = [], lim = (x, L) => Math.max(1, Math.min(L - 1, x)), n0 = P.map(p => [lim(p[0], W), lim(p[1], H)]), n1 = Q.map(p => [lim(p[0], W), lim(p[1], H)])
    const solve = (k, d, at) => { // strengths so that every finger keeps its place exactly
      if (at.length < 2) return [d[0] / k(...at[0], ...at[0], R)]
      const [A, B] = at, a = k(...A, ...A, R), b = k(...A, ...B, R), c = k(...B, ...A, R), e = k(...B, ...B, R), D = a * e - b * c
      return D < 1e-6 * a * e ? [d[0] / a / 2, d[1] / e / 2] : [(d[0] * e - b * d[1]) / D, (a * d[1] - c * d[0]) / D]
    }
    let f = 0, now = n0
    for (let g = 0; g < 400 && f < 1; g++) {
      const d = now.map((p, i) => [n1[i][0] - p[0], n1[i][1] - p[1]]), ax = solve(kx, d.map(v => v[0]), now), ay = solve(ky, d.map(v => v[1]), now)
      let part = 1 // so small that the step can be undone
      now.forEach((p, i) => { const e = R / 6 / now.length; part = Math.min(part, Math.min(e, Math.min(p[0], W - p[0]) / 4) / Math.abs(ax[i] * kx(...p, ...p, R) || 1e-9), Math.min(e, Math.min(p[1], H - p[1]) / 4) / Math.abs(ay[i] * ky(...p, ...p, R) || 1e-9)) })
      const s = [R]; now.forEach((p, i) => s.push(p[0], p[1], part * ax[i], part * ay[i]))
      out.push(s.map(v => +v.toFixed(4))); now = now.map(p => go(out[out.length - 1], ...p)); if (part === 1) f = 1
    }
    return out
  }
  /** The lens of two fingers that go from P to Q: its centre is the middle between them (and goes with it), its width their distance, its dioptre how
   *  far they open (a magnifying glass) or close (the opposite): what lies in the middle gets as much larger as the distance of the fingers. */
  function lens(P, Q) {
    const mid = A => [(A[0][0] + A[1][0]) / 2, (A[0][1] + A[1][1]) / 2], half = A => Math.max(1, Math.hypot(A[0][0] - A[1][0], A[0][1] - A[1][1]) / 2)
    const c = mid(Q), r = half(P), end = half(Q) / r, out = pull([mid(P)], [c], r), h = .5
    // three places in the middle tell how much larger it is by now; the edges of the screen, which stay, work against the lens and push its middle
    let T = [c, [c[0] + h, c[1]], [c[0], c[1] + h]]; const put = s => { out.push(s); T = T.map(p => go(s, ...p)) }
    for (let n = 0; n < 60; n++) {
      const z = Math.sqrt(Math.max(1e-9, (T[1][0] - T[0][0]) * (T[2][1] - T[0][1]))) / h, a = Math.max(-.2, Math.min(.2, end / z - 1)); if (Math.abs(a) < 1e-3) break
      put([r * z, c[0], c[1], a].map(v => +v.toFixed(5))); for (const s of pull([T[0]], [c], r * z)) put(s)
    }
    return out
  }
  /** how much larger a lens step makes a small thing at x, y: the smaller one of along and across */
  const grow = (s, x, y) => { if (s.length !== 4) return 1; const z = ((x - s[1]) ** 2 + (y - s[2]) ** 2) / s[0] ** 2, g = s[3] * Math.exp(-z / 2); return Math.min(1 + g, 1 + g * (1 - z)) }
  return { go, undo, pull, lens, grow, to: (S, x, y) => { for (const s of S) [x, y] = go(s, x, y); return [x, y] }, back: (S, x, y) => { for (let i = S.length - 1; i >= 0; i--) [x, y] = undo(S[i], x, y); return [x, y] } }
}

/** A plane endless in width and in height, all of it on the screen; in each direction zero = infinity, so it closes like a circle (two circles: a
 *  flat torus). Normal size at the hand's place cx, cy; every derivative exists, at infinity too; closed formulas both ways.
 *  o = [ox, oy]: where in the plane we are; p = [px, py]: after this length one is back at zero (0 = endless). */
export function plane(W, H, cx = W / 2, cy = H / 2, o = [0, 0], p = [0, 0]) {
  const { PI, sin, cos, atan, atan2, max, min } = Math
  const go = (t, c, L, P) => {
    const a = PI * c / L, s = P ? P / PI * sin(PI * t / P) : t, k = P ? cos(PI * t / P) : 1
    const x = atan2(k * sin(a), k * cos(a) - s * PI / (L * sin(a))) * L / PI
    return x < 0 ? x + L : x
  }
  const un = (x, c, L, P) => {
    const a = PI * c / L, b = PI * x / L, s = L * sin(a) * sin(b - a) / PI, k = sin(b)
    return P ? P / PI * atan(s * PI / (P * k)) : s / k
  }
  const lim = (x, L) => max(1, min(L - 1, x))
  return {
    o, p, back: (u, v) => [go(u - o[0], cx, W, p[0]), go(v - o[1], cy, H, p[1])], at: (x, y) => [o[0] + un(x, cx, W, p[0]), o[1] + un(y, cy, H, p[1])],
    /** rolls the plane so that the source place u, v lies under the finger at x, y; null leaves a direction as it is */
    hold(u, v, x, y) { if (x != null) o[0] = u - un(lim(x, W), cx, W, p[0]); if (y != null) o[1] = v - un(lim(y, H), cy, H, p[1]) }
  }
}

/** The grid is not drawn as lines but as one dot where four cells meet. Which dots are seen: none nearer than D to one that is seen already, none
 *  nearer than D to the edge of a thing [x, y, half its size]. P = [[x, y], ...], the more important first (see `rank`). */
export function dots(P, D, things = []) {
  const cell = new Map(), key = (x, y) => Math.floor(x / D) * 65536 + Math.floor(y / D)
  return P.filter(([x, y]) => {
    if (things.some(([a, b, r]) => Math.hypot(Math.max(0, Math.abs(x - a) - r), Math.max(0, Math.abs(y - b) - r)) < D)) return false
    for (let i = -1; i < 2; i++) for (let j = -1; j < 2; j++) if ((cell.get(key(x + i * D, y + j * D)) || []).some(o => Math.hypot(o[0] - x, o[1] - y) < D)) return false
    const k = key(x, y); if (cell.has(k)) cell.get(k).push([x, y]); else cell.set(k, [[x, y]])
    return true
  })
}
/** Crossings i, j counted from the middle: every second one goes before the others, every fourth before those, so where it gets narrow a coarser grid is left. */
export const rank = (i, j) => { let k = 0; while (k < 8 && !(i >> k & 1) && !(j >> k & 1)) k++; return k }
