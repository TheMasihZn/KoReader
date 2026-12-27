// The examples of functions/subtitleLayer.function against doc/subtitleLayer/subtitles.js. --print writes the answers.
const fs = require('fs'), path = require('path'), root = path.join(__dirname, '../..');
const Subtitles = require(path.join(root, 'doc/subtitleLayer/subtitles.js'));
const read = end => fs.readFileSync(path.join(root, 'functions/subtitleLayer.function/subtitleLayer.' + end), 'utf8').trim().split('\n');
const ms = t => Math.round(t * 1000);
const answers = read('input').map(row => {
  const [text, times] = JSON.parse(row), lines = Subtitles.parse(text);
  return JSON.stringify([lines.map(l => [ms(l.t0), ms(l.t1), l.words.map(w => [ms(w.t0), w.text])]), times.map(t => { const p = Subtitles.at(lines, t); return [p.line, p.word, p.over, ms(p.shown)]; })]);
});
if (process.argv[2] === '--print') console.log(answers.join('\n'));
else {
  const want = read('output'), failed = answers.filter((a, i) => a !== want[i]).length + Math.abs(answers.length - want.length);
  console.log(`subtitles.js: ${answers.length} cases, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}
