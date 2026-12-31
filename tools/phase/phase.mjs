// A manifold as a phase: one formula to build a surface and to show it (masih, 2026-12-31).
//
//   phase(x, y) = 2 pi (x + s z(x, y)) / q        a grid line lies where the phase is congruent to 0 modulo 2 pi
//
// z is what the lines are bent by; s is the slope from which they are seen. Turning a surface by the angle a puts its point at
// x' = cos a (x + tan a z): so s = tan a, and the picture of the lines from the side and the depth hold the same information.
//   show    depth -> phase -> lines                                  lines(), turn()
//   build   lines -> Fourier -> phase -> depth                       build()
// The screen's grid is the same thing with s = 1 and z = u - x, where u is the source coordinate of manifold.lua.
//
// Lines never cross inside their family while 1 + s dz/dx > 0. A picture can only carry a phase that changes by less than pi a pixel.
// Known only up to whole lines: z is found modulo q / s, one point whose depth is known (anchor) settles it.
// Pure, no dependencies. Arrays are Float64Array or Float32Array of w * h, row by row; w and h powers of 2 for build().
const TAU = 2 * Math.PI

function fft(re, im, n, from, step, back) { // in place, on n values that lie step apart
  for (let i = 1, j = 0; i < n; i++) {
    let b = n >> 1
    for (; j & b; b >>= 1) j ^= b
    j ^= b
    if (i < j) { const a = from + i * step, c = from + j * step; let t = re[a]; re[a] = re[c]; re[c] = t; t = im[a]; im[a] = im[c]; im[c] = t }
  }
  for (let m = 2; m <= n; m *= 2) {
    const a = (back ? TAU : -TAU) / m
    for (let k = 0; k < m / 2; k++) {
      const c = Math.cos(a * k), s = Math.sin(a * k)
      for (let i = k; i < n; i += m) {
        const p = from + i * step, r = p + m / 2 * step, x = re[r] * c - im[r] * s, y = re[r] * s + im[r] * c
        re[r] = re[p] - x; im[r] = im[p] - y; re[p] += x; im[p] += y
      }
    }
  }
}
function fft2(re, im, w, h, back) {
  for (let y = 0; y < h; y++) fft(re, im, w, y * w, 1, back)
  for (let x = 0; x < w; x++) fft(re, im, h, x, w, back)
  if (back) for (let i = 0; i < w * h; i++) { re[i] /= w * h; im[i] /= w * h }
}

/** The picture of the lines on a surface: 0 .. 1, brightest on a line. shade (optional) is the colour of the surface itself. */
export function lines(z, w, h, q, s, shade) {
  const o = new Float64Array(w * h)
  for (let y = 0, i = 0; y < h; y++) for (let x = 0; x < w; x++, i++) o[i] = (shade ? shade[i] : 1) * (0.5 + 0.5 * Math.cos(TAU * (x + s * z[i]) / q))
  return o
}

/** The depth from a picture of lines. anchor = [x, y, z] of one known point. Returns { z, sure }; sure = strength of the lines there. */
export function build(I, w, h, q, s, anchor) {
  if (w & (w - 1) || h & (h - 1)) throw Error('w and h have to be powers of 2')
  const re = Float64Array.from(I), im = new Float64Array(w * h)
  fft2(re, im, w, h)
  // keep only the lines: one side of the spectrum, around their own frequency 1 / q; the light on the surface lies around 0
  for (let y = 0, i = 0; y < h; y++) for (let x = 0; x < w; x++, i++) {
    const fx = (x < w / 2 ? x : x - w) / w * q, fy = (y < h / 2 ? y : y - h) / h * q, d = Math.hypot(fx - 1, fy)
    const g = d < 0.5 ? 1 : d < 0.9 ? 0.5 + 0.5 * Math.cos(Math.PI * (d - 0.5) / 0.4) : 0
    re[i] *= g; im[i] *= g
  }
  fft2(re, im, w, h, true)
  const n = w * h, p = new Float64Array(n), sure = new Float64Array(n)
  for (let y = 0, i = 0; y < h; y++) for (let x = 0; x < w; x++, i++) {
    const c = Math.cos(TAU * x / q), d = -Math.sin(TAU * x / q)
    p[i] = Math.atan2(re[i] * d + im[i] * c, re[i] * c - im[i] * d); sure[i] = 2 * Math.hypot(re[i], im[i])
  }
  unwrap(p, sure, w, h)
  const z = p.map(a => a * q / (TAU * s))
  if (anchor) {
    const i = anchor[1] * w + anchor[0], k = Math.round((anchor[2] - z[i]) * s / q) * q / s
    for (let j = 0; j < n; j++) z[j] += k
  }
  return { z, sure }
}

/** Whole turns are added so that neighbours differ by less than half a turn; from the surest place outwards. */
export function unwrap(p, sure, w, h) {
  const n = w * h, seen = new Uint8Array(n), B = 64, heap = Array.from({ length: B }, () => [])
  let most = 0, start = 0
  for (let i = 0; i < n; i++) if (sure[i] > most) { most = sure[i]; start = i }
  const rank = i => Math.min(B - 1, Math.floor(sure[i] / most * B)) || 0
  seen[start] = 1; heap[B - 1].push(start)
  for (let b = B - 1; b >= 0;) {
    const i = heap[b].pop()
    if (i === undefined) { b--; continue }
    const x = i % w, y = (i - x) / w
    for (const [j, ok] of [[i - 1, x > 0], [i + 1, x < w - 1], [i - w, y > 0], [i + w, y < h - 1]]) if (ok && !seen[j]) {
      seen[j] = 1; p[j] += TAU * Math.round((p[i] - p[j]) / TAU)
      const r = rank(j); heap[r].push(j); if (r > b) b = r
    }
  }
  return p
}

/** The surface as nu * nv cosine waves: differentiable everywhere, and small. */
export function waves(z, w, h, nu, nv) {
  const t = new Float64Array(nu * h), c = new Float64Array(nu * nv)
  for (let k = 0; k < nu; k++) for (let x = 0; x < w; x++) {
    const a = Math.cos(Math.PI * k * (x + 0.5) / w) * (k ? 2 : 1) / w
    for (let y = 0; y < h; y++) t[y * nu + k] += a * z[y * w + x]
  }
  for (let l = 0; l < nv; l++) for (let y = 0; y < h; y++) {
    const a = Math.cos(Math.PI * l * (y + 0.5) / h) * (l ? 2 : 1) / h
    for (let k = 0; k < nu; k++) c[l * nu + k] += a * t[y * nu + k]
  }
  return { c, nu, nv, w, h }
}
/** At any place x, y, also between pixels: [z, zx, zy, zxx, zxy, zyy], exact derivatives of the waves. */
export function at(W, x, y) {
  const { c, nu, nv, w, h } = W, o = [0, 0, 0, 0, 0, 0]
  for (let l = 0; l < nv; l++) {
    const b = Math.PI * l / h, C = Math.cos(b * (y + 0.5)), S = Math.sin(b * (y + 0.5))
    let v = 0, vx = 0, vxx = 0
    for (let k = 0; k < nu; k++) {
      const a = Math.PI * k / w, m = c[l * nu + k], cc = m * Math.cos(a * (x + 0.5))
      v += cc; vx -= m * a * Math.sin(a * (x + 0.5)); vxx -= a * a * cc
    }
    o[0] += v * C; o[1] += vx * C; o[2] -= v * b * S; o[3] += vxx * C; o[4] -= vx * b * S; o[5] -= v * b * b * C
  }
  return o
}
/** The surface as a manifold: metric ds^2 = E dx^2 + 2 F dx dy + G dy^2, area on one pixel, curvature K, unit normal. */
export function metric([, zx, zy, zxx, zxy, zyy]) {
  const D = 1 + zx * zx + zy * zy, r = Math.sqrt(D)
  return { E: 1 + zx * zx, F: zx * zy, G: 1 + zy * zy, area: r, K: (zxx * zyy - zxy * zxy) / (D * D), normal: [-zx / r, -zy / r, 1 / r] }
}

/** Every pixel is a point of the surface: seen from the angle a (radians). paint(i) -> [r, g, b]. more = points along one pixel. */
export function turn(z, w, h, a, paint, W, H, more = 3) {
  const o = new Uint8ClampedArray(W * H * 4), deep = new Float64Array(W * H).fill(-Infinity), c = Math.cos(a), s = Math.sin(a), k = Math.min(W / w, H / h)
  for (let i = 3; i < o.length; i += 4) o[i] = 255
  let mid = 0
  for (const v of z) mid += v / z.length
  for (let y = 0; y < h - 1; y++) for (let x = 0; x < w - 1; x++) for (let m = 0; m < more; m++) for (let l = 0; l < more; l++) {
    const i = y * w + x, f = l / more, g = m / more
    const Z = (z[i] * (1 - f) + z[i + 1] * f) * (1 - g) + (z[i + w] * (1 - f) + z[i + w + 1] * f) * g - mid, X = x + f - w / 2
    const px = Math.round(W / 2 + k * (X * c + Z * s)), py = Math.round(H / 2 + k * (y + g - h / 2)), d = Z * c - X * s, j = py * W + px
    if (px < 0 || py < 0 || px >= W || py >= H || d <= deep[j]) continue
    deep[j] = d; const q = paint(x + f, y + g, i); o[4 * j] = q[0]; o[4 * j + 1] = q[1]; o[4 * j + 2] = q[2]
  }
  return o
}
