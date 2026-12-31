-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- magicCharset (Lua) against the Python reference: same forms, same algebra, same alphabet file.
local MC = dofile("frontend/apps/kos/magiccharset.lua")
local fx = dofile("tests/kos/magic/fixture.lua")
for _, c in ipairs(fx.cases) do
  local f = MC.toForm(MC.normalize(c.raw))
  assert(f == c.form, c.kind .. " differs from Python:\n" .. f .. "\n" .. c.form)
end
local z, o = assert(MC.fromForm(fx.ops.zig)), assert(MC.fromForm(fx.ops.o))
for _, op in ipairs({ "reverse", "mirror", "flip", "turn" }) do assert(MC.toForm(MC[op](z)) == fx.ops[op], op) end
assert(MC.toForm(MC.join(z, o)) == fx.ops.join, "join")
assert(MC.toForm(MC.blend(z, o)) == fx.ops.blend, "blend")
assert(math.abs(MC.distance(z, o) - fx.ops.distance) < 1e-12, "distance")
-- the alphabet written by Python opens here
local A = MC.Alphabet.new("tests/kos/magic/alphabet.jsonl")
local ids = {}
for _, r in ipairs(A:list()) do ids[#ids + 1] = r.id end
assert(table.concat(ids, ",") == "0,1,2,3,4,5", table.concat(ids, ","))
assert(A.chars[2].meaning[1] == "cmd:open gemma" and A.chars[5].meaning[1] == "v")
-- programs: postfix, output = a row of characters, fed back in
local out = assert(A:run({ 2, 0, 3 }))
assert(#out == 1 and out[1].id == 4, "zigzag o join = the character named 4 in Python")
local again = assert(A:run({ out[1], 1 }))
assert(again[1].expr == "reverse(join(2,0))" and again[1].id == nil, again[1].expr)
assert(A:apply("reverse", again[1]).id == 4, "reverse twice snaps back")
assert(table.concat(A:actions(A:run({ 2, 0, 3 })), "|") == "cmd:open gemma|o")
-- a new alphabet here: enrol by drawing three times, recognise, offline ids, records Python can read
local path = os.tmpname()
local B = MC.Alphabet.new(path, { device = "fold" })
local function circle(j, s, dx)
  local p = {}
  for i = 0, 39 do local a = 2 * math.pi * i / 39; p[#p + 1] = { dx + s * (50 + 40 * math.cos(a)) + j * math.sin(i * 7), s * (50 + 40 * math.sin(a)) + j * math.cos(i * 5) } end
  return p
end
local r = assert(B:enroll({ circle(1, 1, 0), circle(2, 1.5, 10), circle(1.5, 2, -20) }, "o"))
assert(r.id == 0 and r.meaning[1] == "o")
assert(B:recognize(MC.normalize(circle(2.5, 3, 40))).id == 0)
local ok, why = B:enroll({ circle(1, 1, 0), circle(1, 1, 0), circle(1, 1, 0) }, "again"); assert(not ok and why:find("too close"))
local C = MC.Alphabet.new(nil, { primary = false, online = false })
assert(C:enroll({ circle(1, 1, 0), circle(2, 1, 0), circle(1, 2, 0) }, "o").id == MC.U32)
local B2 = MC.Alphabet.new(path)
assert(B2.chars[0] and B2.chars[0].meaning[1] == "o", "reopened from the file")
local line = io.open(path):read("*l")
assert(line:find('"form": "s1:', 1, true) and line:find('"meaning": ["o"]', 1, true))
-- JSON: escapes and non-ASCII survive
local rec = MC.decodeRecord(MC.encodeRecord({ id = 7, form = "s1:x", meaning = { 'say "سلام"\n', "π" }, tolerance = 0.1 }))
assert(rec.meaning[1] == 'say "سلام"\n' and rec.meaning[2] == "π" and rec.tolerance == 0.1)
assert(MC.decodeRecord('{"m": ["\\u00e9\\ud83d\\ude00"]}').m[1] == "é😀")
os.remove(path)
print(path)
print("magic charset ok (Lua = Python)")
