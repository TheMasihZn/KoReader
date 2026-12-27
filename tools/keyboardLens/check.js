// node tools/keyboardLens/check.js [canvaskit folder] [kotlin class path]
// Compares doc/keyboardLens/lens.js, KeyboardLens.kt and its shader with the Lua answers in functions/keyboardLens.function.
const fs = require('fs'), path = require('path'), { execFileSync } = require('child_process');
const root = path.join(__dirname, '../..'), file = p => path.join(root, p);
const read = part => fs.readFileSync(file(`functions/keyboardLens.function/keyboardLens.${part}`), 'utf8').trim().split('\n').map(JSON.parse);
const { Lens } = require(file('doc/keyboardLens/lens.js'));
const [kit, classes] = process.argv.slice(2);
const box = ([x, y, w, h]) => ({ x, y, w, h });
let n = 0, bad = 0;
const check = (ok, what) => { n++; if (!ok) { bad++; if (bad < 20) console.log('FAIL', what); } };
const same = (got, want, by) => got === null || want === false ? !got === !want : got.every((v, i) => Math.abs(v * 1000 - want[i]) <= by);

const freeRows = (band, covered) => Array.from({ length: band.h }, (_, i) => covered.reduce((free, c) => {
  const y = band.y + i;
  return y < c.y || y >= c.y + c.h ? free : free.flatMap(([a, b]) => [[a, Math.min(b, c.x)], [Math.max(a, c.x + c.w), b]].filter(p => p[1] > p[0]));
}, [[band.x, band.x + band.w]]));

const cases = read('input'), answers = read('output'), text = [], wants = [];
cases.forEach((steps, c) => {
  let map, alone = false;
  steps.forEach((step, s) => {
    const [name, a, b, reach, keep] = step, want = answers[c][s];
    if (name === 'gap' || name === 'hole' || name === 'bridge') {
      map = name === 'bridge' ? Lens.bridge(box(a), box(b), reach) : name === 'gap' ? Lens.gap(box(a), freeRows(box(a), b.map(box))) : keep ? null : Lens.hole(box(a), Lens.reachRect(box(a), box(b), reach));
      if (!keep) check(!map === !want, `js case ${c + 1} step ${s + 1}`);
      // the Kotlin side gets the outer rectangle, because it has no `keep`
      text.push(name === 'bridge' ? ['bridge', ...a, ...b, reach] : name === 'gap' ? ['gap', ...a, ...b.flat()] : ['hole', ...a, ...(want ? want.slice(1) : b)]); wants.push([want, c, s, name]);
    } else if (name === 'strip') { // JavaScript only
      map = Lens.strip(box(a), box(b), step[3], step[4]); alone = true;
      check(!map === !want, `js case ${c + 1} step ${s + 1}`);
    } else if (name === 'rows') { // JavaScript only
      map = Lens.rows(a.map(box), box(b)); alone = true;
      check(!map === !want, `js case ${c + 1} step ${s + 1}`);
    } else if (name === 'pair') { // JavaScript only: on Android use two holes
      map = Lens.pair(box(a), box(b), box(reach), keep); alone = true;
      check(!map === !want, `js case ${c + 1} step ${s + 1}`);
    } else if (name === 'pace' && map) {
      check(Math.abs(Lens.pace(map, ...step.slice(1)) * 1000 - want) <= 1.01, `js case ${c + 1} step ${s + 1}: pace`);
    } else if (name === 'glide') {
      check(same(Lens.glide(...step.slice(1)), want, 1.01), `js case ${c + 1} step ${s + 1}: glide`);
    } else if (name === 'toScreen' || name === 'toSource') {
      if (map) check(same(map[name](a, b), want, 1.01), `js case ${c + 1} step ${s + 1}: ${map[name](a, b)} not ${want}`);
      if (alone) return;
      text.push([name, a, b]); wants.push([want, c, s, name]);
    }
  });
});
console.log(`lens.js: ${n} checks, ${bad} failed`);

(async () => {
  if (!classes) return;
  const out = execFileSync('java', ['-cp', classes, 'org.koreader.kos.CheckKt'], { input: text.map(t => t.join(' ')).join('\n'), encoding: 'utf8' });
  const shaderText = out.slice(0, out.indexOf('=====')), lines = out.slice(out.indexOf('=====') + 6).trim().split('\n').map(JSON.parse);
  n = bad = 0;
  lines.forEach((got, i) => { const [want, c, s, name] = wants[i];
    check(name === 'gap' || name === 'hole' || name === 'bridge' ? !got === !want : same(got, want, 1.01), `kotlin case ${c + 1} step ${s + 1}: ${JSON.stringify(got)} not ${want}`); });
  check(lines.length === wants.length, 'kotlin answers every line');
  console.log(`KeyboardLens.kt: ${n} checks, ${bad} failed`);
  if (!kit) return;
  n = bad = 0;
  const CK = await require(path.join(kit, 'bin/full/canvaskit.js'))({ locateFile: f => path.join(kit, 'bin/full', f) });
  const compile = src => CK.RuntimeEffect.Make(src, e => console.log(e));
  check(compile(shaderText), 'the shader compiles');
  // the same toSource, but it paints the place it found: three bytes for a coordinate, in steps of 1/16 px
  const probe = compile(shaderText.replace(/half4 main[\s\S]*/, `uniform float axis;
    half4 main(float2 p) { float4 q = toSource(p); if (q.z < 0.5) return half4(1.0); float v = floor((axis < 0.5 ? q.x : q.y) * 16.0 + 0.5);
      return half4(floor(v / 65536.0) / 255.0, floor(mod(v, 65536.0) / 256.0) / 255.0, mod(v, 256.0) / 255.0, 1.0); }`));
  const surface = CK.MakeSurface(1, 1), paint = new CK.Paint();
  const image = surface.makeImageSnapshot().makeShaderOptions(CK.TileMode.Clamp, CK.TileMode.Clamp, CK.FilterMode.Nearest, CK.MipmapMode.None);
  let u;
  const at = (x, y, axis) => {
    const list = []; for (let i = 0; i < probe.getUniformCount(); i++) { const name = probe.getUniformName(i); list.push(...(name === 'axis' ? [axis] : u[name])); }
    // pixel 0,0 has its centre at 0.5, 0.5
    const m = CK.Matrix.translated(.5 - x, .5 - y), sh = probe.makeShaderWithChildren(list, [image], m);
    paint.setShader(sh); surface.getCanvas().drawPaint(paint); surface.flush(); sh.delete();
    const [r, g, b] = surface.getCanvas().readPixels(0, 0, { width: 1, height: 1, colorType: CK.ColorType.RGBA_8888, alphaType: CK.AlphaType.Unpremul, colorSpace: CK.ColorSpace.SRGB });
    return r === 255 && g === 255 ? null : (r * 65536 + g * 256 + b) / 16;
  };
  lines.forEach((got, i) => { const [want, c, s, name] = wants[i];
    if (name === 'gap' || name === 'hole' || name === 'bridge') { u = got; return; }
    if (name !== 'toSource' || !u) return;
    const [, x, y] = text[i], q = [at(x, y, 0), at(x, y, 1)];
    // the shader leaves what lies outside the bent part where it is; the functions say "nothing" there
    if (want === false) check(q[0] === null || Math.abs(q[0] - x) + Math.abs(q[1] - y) < .13, `shader case ${c + 1} step ${s + 1}: ${q}`);
    else check(q[0] !== null && same(q, want, 100), `shader case ${c + 1} step ${s + 1}: ${q} not ${want}`); });
  console.log(`shader: ${n} checks, ${bad} failed`);
})();
