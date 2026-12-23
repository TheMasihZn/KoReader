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
  const ray = (x, y) => {
    const dx = x - cx, dy = y - cy, ox = dx < 0 ? cx - o.x : o.x + o.w - cx, oy = dy < 0 ? cy - o.y : o.y + o.h - cy;
    const X = bx && ox > 0 ? Math.abs(dx) / ox : 0, Y = by && oy > 0 ? Math.abs(dy) / oy : 0, rho = Math.max(X, Y);
    if (rho < 1e-9) return { rho: 0, dx, dy };
    const a = rho / Math.max(X / ax, Y / ay);
    return { rho, k: a * a / ((1 - a) * (1 - a)), dx, dy };
  };
  const at = (f, dx, dy) => [cx + (bx ? dx * f : dx), cy + (by ? dy * f : dy)];
  return {
    kind: 'hole', shape: k, bounds: o, source: o, ax, ay, bx, by, cx, cy,
    toSource(x, y) {
      if (!inside(x, y) || on(x, y)) return null;
      const r = ray(x, y);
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
      return at(2 * r.k / (2 * r.k - s + Math.sqrt(s * s + 4 * r.k * (1 - s))) / s, r.dx, r.dy);
    },
  };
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
