// Subtitles as a layer of their own: no window, no background, only the words. The line being spoken stands in the middle,
// the word being spoken is marked, and the layer is dragged by its handle or by its text. Tapping a word jumps there.
const Subtitles = {};
{
const clock = s => { const p = s.replace(',', '.').split(':').map(Number); return p.reduce((a, b) => a * 60 + b, 0); };
const plain = s => s.replace(/<[^>]*>|\{\\[^}]*\}/g, '').replace(/\s+/g, ' ').trim();

// Words with their times. Files that hold a time for each word (<00:01.20>word) are followed exactly;
// otherwise a word gets a share of the line's time by its letters, plus one for the pause after it.
const words = (raw, t0, t1) => {
  const marks = [...raw.matchAll(/<(\d+(?::\d+)+(?:[.,]\d+)?)>/g)];
  if (marks.length) {
    const parts = [[t0, raw.slice(0, marks[0].index)], ...marks.map((m, i) => [clock(m[1]), raw.slice(m.index + m[0].length, marks[i + 1]?.index)])].map(([t, s]) => [t, plain(s)]).filter(p => p[1]);
    return parts.flatMap(([t, s], i) => words(s, t, parts[i + 1]?.[0] ?? t1));
  }
  const list = plain(raw).split(' ').filter(Boolean), all = list.reduce((a, w) => a + [...w].length + 1, 0);
  let at = t0;
  return list.map(text => { const from = at; at += (t1 - t0) * ([...text].length + 1) / all; return { t0: from, t1: at, text }; });
};

// .srt, .vtt, .ass, .ssa and .lrc (with or without times for each word) -> [{ t0, t1, words }], seconds, in order
Subtitles.parse = text => {
  text = text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  const out = [];
  if (/^Dialogue:/m.test(text)) {
    for (const [, row] of text.matchAll(/^Dialogue:(.*)$/gm)) {
      const f = row.split(','), raw = f.slice(9).join(',');
      if (f.length > 9 && !/\\p[1-9]/.test(raw)) out.push([clock(f[1]), clock(f[2]), raw.replace(/\{[^}]*\}/g, '').replace(/\\[Nnh]/g, ' ')]);
    }
  } else if (/-->/.test(text)) {
    for (const block of text.split(/\n[ \t]*\n/)) {
      const m = block.match(/(\d+(?::\d+)+(?:[.,]\d+)?)[ \t]*-->[ \t]*(\d+(?::\d+)+(?:[.,]\d+)?)[^\n]*\n?([\s\S]*)/);
      if (m) out.push([clock(m[1]), clock(m[2]), m[3]]);
    }
  } else {
    for (const row of text.split('\n')) {
      const m = row.match(/^((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)$/);
      if (m) for (const t of m[1].matchAll(/\[(\d+:\d+(?:\.\d+)?)/g)) out.push([clock(t[1]), null, m[2]]);
    }
  }
  out.sort((a, b) => a[0] - b[0]);
  return out.map(([t0, t1, raw], i) => { t1 ??= Math.min(out[i + 1]?.[0] ?? t0 + 5, t0 + 10); return { t0, t1, words: words(raw, t0, t1) }; }).filter(l => l.words.length && l.t1 > l.t0);
};

// Which line and which word are spoken at time t: the last ones that have begun; -1 before the first.
// shown: the layer fades out 2 seconds after a line when the next one is far, and is back 2 seconds before the next one.
const last = (list, t) => { let lo = 0, hi = list.length; while (lo < hi) { const m = (lo + hi) >> 1; if (list[m].t0 <= t) lo = m + 1; else hi = m; } return lo - 1; };
Subtitles.at = (lines, t) => { const line = last(lines, t); return { line, word: line < 0 ? -1 : last(lines[line].words, t), over: line >= 0 && t >= lines[line].t1,
  shown: Math.max(0, Math.min(1, Math.max(line < 0 ? 0 : 1 - (t - lines[line].t1 - 2) / .5, lines[line + 1] ? 1 - (lines[line + 1].t0 - 2 - t) / .5 : 0))) }; };

// The layer on `stage` (a positioned element). glide: one step of a critically damped spring, [place, speed] = glide(place, speed, to, dt).
Subtitles.mount = (stage, { glide, seek, x = .5, y = .5 }) => {
  const el = document.createElement('div'); el.className = 'subs';
  el.innerHTML = '<div class="subs-lines"></div><button type="button" class="subs-grip" aria-label="جابه‌جا کردن زیرنویس" title="جابه‌جا کردن زیرنویس">⠿</button>';
  stage.append(el);
  const box = el.firstChild, place = { x, y };             // the middle of the line being spoken, as shares of the stage
  let lines = [], shown = [], now = -2, off = 0, speed = 0, held = null;
  const middle = r => r.offsetTop + r.offsetHeight / 2;
  const put = () => {                                      // never out of the stage
    const w = stage.clientWidth, h = stage.clientHeight, a = Math.min(.5, el.offsetWidth / 2 / w), b = Math.min(.5, el.offsetHeight / 2 / h);
    place.x = Math.max(a, Math.min(1 - a, place.x)); place.y = Math.max(b, Math.min(1 - b, place.y));
    el.style.left = place.x * 100 + '%'; el.style.top = place.y * 100 + '%';
  };
  const build = i => {                                     // the line, two before it and two after it
    const old = shown.find(r => r.i === i), was = old ? middle(old.el) + off : null;
    box.textContent = '';
    shown = [];
    for (let k = i - 2; k <= i + 2; k++) if (lines[k]) {
      const p = document.createElement('p'); p.dir = 'auto';
      for (const [j, w] of lines[k].words.entries()) { const s = document.createElement('span'); s.textContent = w.text; s.dataset.t = w.t0; p.append(j ? ' ' : '', s); }
      box.append(p); shown.push({ i: k, el: p });
    }
    const cur = shown.find(r => r.i === i);
    if (was !== null && cur) off = was - middle(cur.el); else { off = 0; speed = 0; }
    now = i;
  };
  el.addEventListener('pointerdown', e => {
    const r = stage.getBoundingClientRect(); e.preventDefault(); e.stopPropagation(); el.setPointerCapture(e.pointerId);
    held = { id: e.pointerId, x: e.clientX, y: e.clientY, dx: place.x - e.clientX / r.width, dy: place.y - e.clientY / r.height, word: e.target.dataset.t, far: false };
  });
  el.addEventListener('pointermove', e => {
    if (held?.id !== e.pointerId) return;
    if (Math.hypot(e.clientX - held.x, e.clientY - held.y) > 6) held.far = true;
    if (held.far) { const r = stage.getBoundingClientRect(); place.x = held.dx + e.clientX / r.width; place.y = held.dy + e.clientY / r.height; put(); }
  });
  el.addEventListener('pointerup', () => { if (held && !held.far && held.word !== undefined) seek?.(+held.word); held = null; });
  el.addEventListener('pointercancel', () => { held = null; });
  el.lastChild.addEventListener('keydown', e => {
    const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]; if (!d) return;
    e.preventDefault(); place.x += d[0] * .02; place.y += d[1] * .02; put();
  });
  return {
    el, place, put,
    set(list) { lines = list; now = -2; shown = []; box.textContent = ''; },
    draw(t, dt, on = true) {
      el.hidden = !on || !lines.length; if (el.hidden) return;
      const { line, word, over, shown: strength } = Subtitles.at(lines, t), i = Math.max(0, line);
      if (i !== now) { build(i); put(); }
      [off, speed] = glide(off, speed, 0, dt);
      const cur = shown.find(r => r.i === i), mid = middle(cur.el);
      el.style.visibility = strength || held ? '' : 'hidden';
      box.style.transform = `translateY(${el.clientHeight / 2 - mid + off}px)`;
      for (const r of shown) {
        const d = Math.abs(middle(r.el) - mid + off) / ((cur.el.offsetHeight + r.el.offsetHeight) / 2 || 1); // distance from the middle, in lines
        r.el.style.opacity = (Math.max(0, 1 - .4 * d) * strength).toFixed(3);
        for (const [j, s] of [...r.el.children].entries()) s.className = r.i !== line ? r.i < line ? 'said' : '' : j === word && !over ? 'now' : j <= word ? 'said' : '';
      }
    },
  };
};
}
if (typeof module !== 'undefined') module.exports = Subtitles;
