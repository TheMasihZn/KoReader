// JavaScript translation of frontend/apps/kos/lens.lua and flowaround.lua (functions keyboardLens and flowAround).
// Source: the program's own, unbent place. Screen: where it is seen.
const Lens = {};
Lens.gap = (band, rows) => {
  const length = [], above = [0]; let total = 0, y0 = null, y1 = 0, x0 = Infinity, x1 = -Infinity;
  for (let i = 0; i < band.h; i++) {
    let l = 0;
    for (const [a, b] of rows[i] || []) { l += b - a; x0 = Math.min(x0, a); x1 = Math.max(x1, b); }
    if (l > 0) { y0 ??= i; y1 = i + 1; }
    length.push(l); total += l; above.push(total);
  }
  if (total <= 0) return null;
  return {
    kind: 'gap', band, rows, length, above, total, source: band,
    bounds: { x: x0, y: band.y + y0, w: x1 - x0, h: y1 - y0 },
    toSource(x, y) {
      const i = Math.floor(y - band.y);
      if (i < 0 || i >= band.h) return null;
      let acc = 0;
      for (const [a, b] of rows[i] || []) {
        if (x >= a && x < b) return [band.x + band.w * (acc + x - a) / length[i],
          band.y + band.h * (above[i] + (y - band.y - i) * length[i]) / total];
        acc += b - a;
      }
      return null;
    },
    toScreen(sx, sy) {
      if (sx < band.x || sx >= band.x + band.w || sy < band.y || sy >= band.y + band.h) return null;
      const want = (sy - band.y) / band.h * total;
      let lo = 0, hi = band.h - 1;
      while (lo < hi) { const m = Math.floor((lo + hi + 1) / 2); if (above[m] <= want) lo = m; else hi = m - 1; }
      while (length[lo] === 0) lo--;
      const len = length[lo], t = Math.min((want - above[lo]) / len, 1 - 1e-9);
      let left = (sx - band.x) / band.w * len;
      for (let i = 0; i < rows[lo].length; i++) {
        const [a, b] = rows[lo][i], l = b - a;
        if (left < l || i === rows[lo].length - 1) return [a + Math.min(left, l * (1 - 1e-12)), band.y + lo + t];
        left -= l;
      }
    },
  };
};
const ramp = p => p <= 0 ? 0 : p >= 1 ? 1 : (1 - Math.cos(Math.PI * p)) / 2;
// The lens across the free width, W / z wide: two equal masses at sqrt(K) of the way. p, v = -1..1 from its middle.
Lens.DENSITY = 1.8;
const across = (p, z) => {
  const K = Lens.DENSITY, q = Math.abs(p), v = q <= 1 ? q / z + (1 - 1 / z) * q * (K - 1) / (K - q * q) : 1 + (q - 1) * (1 / z + (1 - 1 / z) * (K + 1) / (K - 1));
  return p < 0 ? -v : v;
};
const acrossBack = (v, z) => {
  const K = Lens.DENSITY, want = Math.min(1, Math.abs(v)); let lo = 0, hi = 1, p = want;
  for (let i = 0; i < 40; i++) {
    const d = K - p * p, miss = p / z + (1 - 1 / z) * p * (K - 1) / d - want;
    if (miss > 0) hi = p; else lo = p;
    if (Math.abs(miss) < 1e-13) break;
    p -= miss / (1 / z + (1 - 1 / z) * (K - 1) * (K + p * p) / (d * d));
    if (p <= lo || p >= hi) p = (lo + hi) / 2;
  }
  return v < 0 ? -p : p;
};
Lens.bridge = (band, mouth, room, shape) => {
  const sideL = mouth.x - band.x, sideR = band.x + band.w - mouth.x - mouth.w;
  room = Math.min(room, Math.floor(.7 * Math.max(sideL, sideR)));
  if (room < 24 || mouth.w < 1 || mouth.h < 1 || Math.max(sideL, sideR) < 1) return null;
  const B = band.y, y0 = B - room, y1 = B - room / 2, round = Math.min(.06 * room, mouth.h / 4), y2 = B + round, hinge = round / 2, m = sideL / (sideL + sideR);
  const all = band.y + band.h - y0, seen = mouth.y + mouth.h - y0, q = 1 / seen - 1 / all, E = B - y1, D = y2 - y1, H = y1 - y0;
  // e(x) at the edge of the screen: value, slope, curvature / 2 at NEAR, and the cube that ends at E
  const NEAR = .15, w = NEAR * (1 - NEAR), d0 = E - D * Math.acos(1 - 2 * NEAR) / Math.PI, d1 = -D / (Math.PI * Math.sqrt(w)), d2 = D * (1 - 2 * NEAR) / (4 * Math.PI * w * Math.sqrt(w));
  const near = [d0, d1, d2, (E - d0 + d1 * NEAR - d2 * NEAR * NEAR) / NEAR ** 3];
  const edges = y => shape && y > B ? shape(y) : [mouth.x, mouth.x + mouth.w];
  const sides = t => { const [l, r] = edges(t), xi = ramp((t - y1) / D), R = band.x + band.w; return [band.x + (l - band.x) * xi, R + (r - R) * xi]; };
  const stretch = x => {
    const [size, from] = x < mouth.x ? [sideL, x - band.x] : x > mouth.x + mouth.w ? [sideR, band.x + band.w - x] : [0, 0];
    if (!size) return 0;
    const p = Math.max(0, from / size);
    if (p < NEAR) { const z = NEAR - p; return near[0] - near[1] * z + near[2] * z * z + near[3] * z ** 3; }
    const d = E - D * Math.acos(Math.max(-1, 1 - 2 * p)) / Math.PI;
    return d >= hinge ? d : d <= -hinge ? 0 : (d + hinge) ** 2 / (4 * hinge);
  };
  const bounds = { x: band.x, y: y0, w: band.w, h: seen }, source = { x: band.x, y: y0, w: band.w, h: all };
  return {
    kind: 'bridge', band, mouth, bounds, source, m, y0, y1, y2, hinge, q, sideL, sideR, near, edges,
    toSource(x, y) {
      if (x < band.x || x >= band.x + band.w || y < y0 || y >= y0 + seen) return null;
      if (y >= B) { const [l, r] = edges(y); if (x < l || x >= r) return null; }
      const e = stretch(x); let t = y;
      if (e > 0 && y > y0) {
        if (y >= y1 + e) t = y - e; else {   // like Kepler's equation: p + g c(p) = want
          const g = e / H, want = (y - y0) / H; let lo = 0, hi = 1, p = Math.min(1, want / (1 + g));
          for (let i = 0; i < 12; i++) {
            const miss = p + g * (1 - Math.cos(Math.PI * p)) / 2 - want;
            if (miss > 0) hi = p; else lo = p;
            if (Math.abs(miss) < 1e-12) break;
            p -= miss / (1 + g * Math.PI / 2 * Math.sin(Math.PI * p));
            if (p <= lo || p >= hi) p = (lo + hi) / 2;
          }
          t = y0 + p * H;
        }
      }
      const [l, r] = sides(t), s = t - y0, d = (x - l) / (r - l) - m, side = d < 0 ? m : 1 - m;
      return [band.x + band.w * (m + side * across(side > 0 ? d / side : 0, band.w / (r - l))), y0 + s / (1 - q * s)];
    },
    toScreen(sx, sy) {
      if (sx < band.x || sx >= band.x + band.w || sy < y0 || sy >= y0 + all) return null;
      const s = sy - y0, t = y0 + s / (1 + q * s), [l, r] = sides(t), d = (sx - band.x) / band.w - m, side = d < 0 ? m : 1 - m;
      const x = l + (r - l) * (m + side * acrossBack(side > 0 ? d / side : 0, band.w / (r - l)));
      return [x, t + stretch(x) * ramp((t - y0) / H)];
    },
  };
};
// The share of its speed that a pointer at a source place keeps: never seen much faster than normal.
Lens.pace = (map, x, y, dx, dy) => {
  const way = Math.hypot(dx, dy); if (!way) return 1;
  dx /= 2 * way; dy /= 2 * way;
  const a = map.toScreen(x - dx, y - dy), b = map.toScreen(x + dx, y + dy); if (!a || !b) return 1;
  const t = Math.hypot(b[0] - a[0], b[1] - a[1]) - 1;
  return t <= 0 ? 1 : t >= 1 ? 1 / (1 + t) : 1 - 1.25 * t * t + .75 * t ** 3;
};
// One step of a critically damped spring: place and speed, there without a jump and without swinging past.
Lens.glide = (p, v, to, dt, w = 18) => { const d = p - to, b = v + w * d, fade = Math.exp(-w * dt); return [to + (d + b * dt) * fade, (v - w * b * dt) * fade]; };
Lens.reachRect = (k, s, reach = 0.6) => {
  const dx = Math.floor(k.w * reach), dy = Math.floor(k.h * reach);
  const x = Math.max(s.x, k.x - dx), y = Math.max(s.y, k.y - dy);
  return { x, y, w: Math.min(s.x + s.w, k.x + k.w + dx) - x, h: Math.min(s.y + s.h, k.y + k.h + dy) - y };
};
Lens.hole = (k, o) => {
  const ax = k.w / o.w, ay = k.h / o.h, bx = ax < 0.995, by = ay < 0.995;
  if (!(bx || by) || k.w <= 0 || k.h <= 0) return null;
  const pole = (kl, ks, ol, os) => { const l = kl - ol, r = ol + os - kl - ks; return l + r <= 0 ? kl + ks / 2 : kl + ks * l / (l + r); };
  const cx = pole(k.x, k.w, o.x, o.w), cy = pole(k.y, k.h, o.y, o.h);
  const inside = (x, y) => x >= o.x && x < o.x + o.w && y >= o.y && y < o.y + o.h;
  const on = (x, y) => x >= k.x && x < k.x + k.w && y >= k.y && y < k.y + k.h;
  const norm = (X, Y) => { const big = Math.max(X, Y); return big && big * (1 + (Math.min(X, Y) / big) ** 12) ** (1 / 12); };
  const ray = (x, y) => {
    const dx = x - cx, dy = y - cy, ox = dx < 0 ? cx - o.x : o.x + o.w - cx, oy = dy < 0 ? cy - o.y : o.y + o.h - cy;
    const X = bx && ox > 0 ? Math.abs(dx) / ox : 0, Y = by && oy > 0 ? Math.abs(dy) / oy : 0, rho = norm(X, Y);
    if (rho < 1e-9) return { rho: 0, dx, dy };
    const a = rho / norm(X / ax, Y / ay);
    return { rho, k: a * a / ((1 - a) * (1 - a)), dx, dy };
  };
  const at = (f, dx, dy) => [cx + (bx ? dx * f : dx), cy + (by ? dy * f : dy)];
  return {
    kind: 'hole', shape: k, bounds: o, source: o, ax, ay, bx, by, cx, cy,
    toSource(x, y) {
      if (!inside(x, y) || on(x, y)) return null;
      const r = ray(x, y);
      if (r.rho >= 1) return [x, y];
      return r.rho === 0 ? [cx, cy] : at(Math.max(0, 1 - r.k * (1 - r.rho) ** 2 / (r.rho * r.rho)), r.dx, r.dy);
    },
    toScreen(sx, sy) {
      if (!inside(sx, sy)) return null;
      const r = ray(sx, sy), s = r.rho;
      if (s === 0) { // the pole has no direction: the nearest edge
        let best = Infinity, p = [sx, sy];
        const t = (room, x, y) => { const d = Math.abs(x - sx) + Math.abs(y - sy); if (room > 0 && d < best) { best = d; p = [x, y]; } };
        if (by) { t(k.y - o.y, sx, k.y - 1e-6); t(o.y + o.h - k.y - k.h, sx, k.y + k.h); }
        if (bx) { t(k.x - o.x, k.x - 1e-6, sy); t(o.x + o.w - k.x - k.w, k.x + k.w, sy); }
        return p;
      }
      if (s >= 1) return [sx, sy];
      return at(2 * r.k / (2 * r.k - s + Math.sqrt(s * s + 4 * r.k * (1 - s))) / s, r.dx, r.dy);
    },
  };
};
// Straight into the gap, joined to the page by a strip of n rows: only there the picture narrows. mode: 'fill' (the band fills
// the mouth), 'same' (its own proportions, there may be room left), 'next' (as 'same', and what comes below follows until the mouth is full).
Lens.strip = (band, mouth, n, mode = 'fill') => {
  const a = mouth.w / band.w, r = Math.sqrt(a), fill = mode === 'fill', q = 1 / mouth.h - 1 / band.h;
  if (n < 1 || n >= mouth.h || a <= 0 || a >= 1) return null;
  const down = y => fill ? y / (1 - q * y) : y >= n ? n / r + (y - n) / a : n * 2 / (Math.PI * r) * Math.atan(r * Math.tan(Math.PI * y / n / 2));
  const up = s => fill ? s / (1 + q * s) : s >= n / r ? n + (s - n / r) * a : n * 2 / Math.PI * Math.atan(Math.tan(Math.PI * r * s / n / 2) / r);
  const sides = y => { const c = ramp(y / n); return [band.x + c * (mouth.x - band.x), band.x + band.w + c * (mouth.x + mouth.w - band.x - band.w)]; };
  const all = mode === 'next' ? down(mouth.h) : band.h;
  const bounds = { ...band, h: mode === 'same' ? Math.min(mouth.h, Math.ceil(up(all))) : mouth.h }, source = { ...band, h: all };
  return {
    kind: 'strip', band, mouth, n, a, q, mode, all, bounds, source,
    toSource(x, y) {
      const t = y - band.y; if (t < 0 || t >= bounds.h) return null;
      const [l, r] = sides(t), s = down(t);
      return x < l || x >= r || s >= all ? null : [band.x + band.w * (x - l) / (r - l), band.y + s];
    },
    toScreen(sx, sy) {
      const s = sy - band.y; if (s < 0 || s >= all || sx < band.x || sx >= band.x + band.w) return null;
      const t = up(s), [l, r] = sides(t);
      return [l + (r - l) * (sx - band.x) / band.w, band.y + t];
    },
  };
};
// Shapes anywhere on the screen: each row they cover is made narrower and stands beside them, in the same row; all else stays.
Lens.rows = (shapes, screen) => {
  const y0 = Math.min(...shapes.map(k => k.y)), y1 = Math.max(...shapes.map(k => k.y + k.h)), W = screen.w;
  const row = y => shapes.filter(k => y >= k.y && y < k.y + k.h).sort((a, b) => a.x - b.x);
  const room = y => W - row(y).reduce((a, k) => a + k.w, 0);
  if (shapes.some(k => room(k.y) < W / 10)) return null;
  const inside = (x, y) => x >= screen.x && x < screen.x + W && y >= y0 && y < y1;
  return {
    kind: 'rows', shapes, bounds: { x: screen.x, y: y0, w: W, h: y1 - y0 }, source: { x: screen.x, y: y0, w: W, h: y1 - y0 },
    toSource(x, y) {
      const r = row(y); if (!inside(x, y) || r.some(k => x >= k.x && x < k.x + k.w)) return null;
      return [screen.x + W * (x - screen.x - r.reduce((a, k) => a + (k.x < x ? k.w : 0), 0)) / room(y), y];
    },
    toScreen(sx, sy) {
      if (!inside(sx, sy)) return null;
      let x = screen.x + (sx - screen.x) * room(sy) / W;
      for (const k of row(sy)) if (x >= k.x) x += k.w;
      return [x, sy];
    },
  };
};
// Two halves that stand apart: each has its own lens on its side of the line half way.
Lens.pair = (a, b, screen, reach) => {
  const gx = Math.max(b.x - a.x - a.w, a.x - b.x - b.w), gy = Math.max(b.y - a.y - a.h, a.y - b.y - b.h);
  if (gx < 1 && gy < 1) return null;
  const part = (k, o) => {
    const s = { ...screen }, [x, w, g] = gx >= gy ? ['x', 'w', gx] : ['y', 'h', gy];
    if (k[x] < o[x]) s[w] = k[x] + k[w] + g / 2 - s[x]; else { const line = k[x] - g / 2; s[w] += s[x] - line; s[x] = line; }
    return Lens.hole(k, Lens.reachRect(k, s, reach));
  };
  const parts = [part(a, b), part(b, a)]; if (!parts[0] || !parts[1]) return null;
  const has = (r, x, y) => x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
  const [o, u] = parts.map(p => p.bounds), x = Math.floor(Math.min(o.x, u.x)), y = Math.floor(Math.min(o.y, u.y));
  const bounds = { x, y, w: Math.ceil(Math.max(o.x + o.w, u.x + u.w)) - x, h: Math.ceil(Math.max(o.y + o.h, u.y + u.h)) - y };
  const pick = name => (x, y) => {
    if (!has(bounds, x, y)) return null;
    const p = parts.find(p => has(p.bounds, x, y));
    return p ? p[name](x, y) : [x, y];
  };
  return { kind: 'pair', parts, bounds, source: bounds, toSource: pick('toSource'), toScreen: pick('toScreen') };
};
const FlowAround = {
  pieces(x0, x1, y0, y1, shapes, min = 1) {
    let free = [[x0, x1]];
    for (const s of shapes) if (s.w > 0 && s.h > 0 && s.y < y1 && s.y + s.h > y0) {
      const left = [];
      for (const [a, b] of free) {
        if (s.x > a) left.push([a, Math.min(b, s.x)]);
        if (s.x + s.w < b) left.push([Math.max(a, s.x + s.w), b]);
      }
      free = left;
    }
    return free.filter(([a, b]) => b - a >= min);
  },
  text(area, lineH, shapes, words, { space = 0, min = 1, rtl = false } = {}) {
    const placed = []; let i = 0, y = area.y, waited = false;
    while (i < words.length && y + lineH <= area.y + area.h) {
      let ps = FlowAround.pieces(area.x, area.x + area.w, y, y + lineH, shapes, min);
      if (rtl) ps = ps.reverse();
      const before = i; let ended = false;
      for (const [a, b] of ps) {
        let used = 0;
        while (i < words.length) {
          const w = words[i];
          if (w === '\n') { i++; ended = true; break; }
          const need = used > 0 ? used + space + w : w;
          if (need > b - a) break;
          placed.push([i, rtl ? b - need : a + need - w, y]); used = need; i++;
        }
        if (ended || i >= words.length) break;
      }
      if (i === before && ps.length) {
        const wide = ps.reduce((m, p) => p[1] - p[0] > m[1] - m[0] ? p : m);
        if (wide[1] - wide[0] >= area.w || (waited && y + 2 * lineH > area.y + area.h)) placed.push([i++, wide[0], y]);
        else waited = true;
      }
      y += lineH;
    }
    return placed;
  },
};
if (typeof module !== 'undefined') module.exports = { Lens, FlowAround };
