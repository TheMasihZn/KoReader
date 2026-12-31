-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/letterstest.lua
package.path = "frontend/?.lua;" .. package.path
local L = require("apps/kos/letters")
local f = assert(io.open("plugins/animator.koplugin/motto.txt"))
local motto = f:read("*a")
f:close()
local function names(doc, set)
    local out = {}
    for i, l in ipairs(doc) do if set[i] then out[#out + 1] = l.name end end
    return table.concat(out)
end
local function near(a, b) return math.abs(a - b) < 0.02 end
local doc = assert(L.read(motto))
assert(names(doc, L.group(doc, 1, "letter")) == "l")
local all = {}
for i = 1, #doc do all[i] = true end
assert(names(doc, all) == "limt=tt→∞∴t=∞∴∞=t=0∴∞=0", names(doc, all))
-- groups: the row in its size, the index is another size, everything of a size, what stands below each other
assert(names(doc, L.group(doc, 1, "row")) == "limt=t")
assert(names(doc, L.group(doc, 7, "row")) == "t→∞" and names(doc, L.group(doc, 7, "size")) == "t→∞")
assert(names(doc, L.group(doc, 1, "size")) == "limt=tt=∞∞=t=0∞=0")
assert(names(doc, L.group(doc, 10, "size")) == "∴∴∴" and names(doc, L.group(doc, 10, "column")):find("∴.*∴.*∴"))
-- a finger beside a letter finds it, far from all nothing
local x0, y0, x1, y1 = L.box(doc, { [1] = true })
assert(L.at(doc, x0 - 5, (y0 + y1) / 2, 20) == 1 and L.at(doc, x0 - 500, 0, 20) == nil)
-- the lasso: around l, i, m; a letter with less than half of its line inside doesn't count, empty ground neither
local a, b, c, d = L.box(doc, { [1] = true, [2] = true, [3] = true })
assert(names(doc, L.lasso(doc, { a - 40, b - 9, c + 9, b - 9, c + 9, d + 9, a - 40, d + 9 })) == "lim")
assert(names(doc, L.lasso(doc, { a, b, c, b, c, b + 5, a, b + 5 })) == "")
assert(names(doc, L.lasso(doc, { a, b })) == "")
-- stretching: the point stays, the box grows, the others don't move, the group keeps its one size
local row = L.group(doc, 1, "row")
local ox0, oy0, ox1 = L.box(doc, { [10] = true })
local px, py, qx, qy = L.box(doc, row)
local pen = doc[1][1].pen
L.stretch(doc, row, px, py, 2, 0.5)
local rx, ry, sx, sy = L.box(doc, row)
assert(math.abs((sx - rx) - 2 * (qx - px)) < 4 * pen and math.abs((sy - ry) - (qy - py) / 2) < 4 * pen)
assert(near(doc[1][1].pen, pen) and near(doc[1].size, pen)) -- 2 · ½ = 1
local nx0, ny0, nx1 = L.box(doc, { [10] = true })
assert(nx0 == ox0 and ny0 == oy0 and nx1 == ox1)
L.stretch(doc, L.group(doc, 7, "row"), 0, 0, 1.5, 1.5)
assert(names(doc, L.group(doc, 7, "size")) == "t→∞" and near(doc[7].size, 3.84 * 1.5))
-- there and back; the letters stay apart by their numbers, also two of one name side by side
doc.outline = 4
local text = L.write(doc)
local again = assert(L.read(text))
assert(L.write(again) == text and again.outline == 4 and #again == #doc)
local two = assert(L.read("t\t0\t1\tM 0 0 L 9 0 L 9 9 Z\t1\t100\nt\t0\t1\tM 20 0 L 29 0 L 29 9 Z\t2\t100\n"))
assert(#two == 2 and two[1].size == 100)
-- damaged files
for _, bad in ipairs{ "", "x", "t\t6\t1\tM 0", "t\t6\t1\tC 0 0 0 0 0 0", "t\t6\t1\tM 0 0 Q 1 1", "t\t6\t1\tM 0 0 L 1 nan", motto:sub(1, 2000), "outline\t3\t0\t", "t\ta\t1\tM 0 0 L 1 1" } do
    local ok, got = pcall(L.read, bad)
    assert(ok and (got == nil or bad == motto:sub(1, 2000)), bad)
end
-- typed text: every letter a box of 50 by 70
local function glyph(word) return { wide = 60, { 5, -70, 55, -70, 55, 0, 5, 0 }, word = word } end
local function plain(s) return (s:gsub("\\to%s*", "→"):gsub("\\", "")) end
local t = L.set("\\lim_{t \\to 0} x^2\nab  c", glyph, plain)
all = {}
for i = 1, #t do all[i] = true end
assert(names(t, all) == "limt→0x2abc", names(t, all))
assert(names(t, L.group(t, 1, "row")) == "limx" and names(t, L.group(t, 4, "size")) == "t→02")
local _, ly0, _, ly1 = L.box(t, { [1] = true })
local ix0, iy0, ix1 = L.box(t, { [4] = true, [5] = true, [6] = true })
local mx0, _, mx1 = L.box(t, { [1] = true, [2] = true, [3] = true })
assert(iy0 > ly1 and math.abs((ix0 + ix1) - (mx0 + mx1)) < 1) -- under it, in the middle
local tx0, _, tx1 = L.box(t, { [9] = true, [10] = true, [11] = true })
assert(near(tx0 + tx1, 0))
assert(L.set("  \n ", glyph, plain) == nil)
-- right to left: the first word stands on the right, two foreign words keep their order
t = L.set("زمان is zero نیست", glyph, plain)
all = {}
for i = 1, #t do all[i] = true end
assert(names(t, all) == "نیستiszeroزمان", names(t, all))
local svg = L.svg(doc, 300, 200, { x = 150, y = 10, scale = 0.2 }, 3, L.group(doc, 1, "letter"))
assert(select(2, svg:gsub("<path", "")) == 1 and svg:find('stroke%-width="7.28"'))
print("letterstest: ok")
