-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The user's own hand becomes the font: strokes to Fourier terms, joined forms, dots, stretching, the file.
--   luajit tests/kos/handletterstest.lua [folder]     with a folder, a font in which every letter is written is left there
package.path = "frontend/?.lua;" .. package.path
local H, Slots = require("apps/kos/handletters"), require("apps/kos/handslots")

---- a stroke and its terms
local loop = {}
for i = 0, 80 do local t = i / 80 * 2 * math.pi loop[i + 1] = { 60 + 45 * math.cos(t), -35 + 30 * math.sin(2 * t) } end
local f = H.terms(loop, 0.7)
assert(#f / 2 <= 28, "few terms: " .. #f / 2)
local p = H.points(f)
assert(math.abs(p[1][1] - 105) < 1 and math.abs(p[#p][1] - 105) < 1)
assert(#H.terms({ { 5, 5 }, { 5.2, 5 } }, 1) == 2 and #H.points{ 5, 5 } == 2, "a dot")
assert(#H.terms(loop, 0.35) > #H.terms(loop, 4), "softer = fewer terms")

---- every slot written as the font has it, but by another hand: higher and a little crooked
local file = os.tmpname()
os.remove(file)
local L = H.new(file)
for _, s in ipairs(Slots.slots) do
    local raw = {}
    for i, d in ipairs(s.d) do
        raw[i] = H.curve(d)
        for _, q in ipairs(raw[i]) do q[1], q[2] = q[1] + 30, q[2] * 1.06 + math.sin(q[1] / 9) end
    end
    L:write(s.k, raw)
end
assert(L:count() == #Slots.slots)
local again = H.new(file)
assert(again:mark() == L:mark(), "the file keeps everything")
local all, n = H.glyphs(L.letters), 0
for name, g in pairs(all) do
    n = n + 1
    local x0, x1, ends = 1e9, -1e9, {}
    for _, s in ipairs(g.strokes) do
        for _, q in ipairs(s) do x0, x1 = math.min(x0, q[1]), math.max(x1, q[1]) end
        ends[#ends + 1] = s[1] ends[#ends + 1] = s[#s]
    end
    local function edge(x) for _, q in ipairs(ends) do if math.abs(q[1] - x) < 0.01 and math.abs(q[2] - H.JOIN) < 0.01 then return true end end end
    if name:find("%.init$") or name:find("%.medi$") then assert(edge(0), name .. " does not reach the next letter") end
    if name:find("%.fina$") or name:find("%.medi$") then assert(edge(g.width), name .. " does not reach the letter before") end
    assert(g.width > 0 and (x0 > -4 or name:find("[%.]")) and (x1 < g.width + 4 or name:find("[%.]")), name .. " " .. x0 .. " " .. x1 .. " of " .. g.width)
end
local whole = 0
for _ in pairs(Slots.glyphs) do whole = whole + 1 end
assert(n == whole, "a glyph without its letter")
assert(math.abs(all.uni0030.width - 60) < 0.01 and math.abs(all.uni0038.width - 60) < 0.01, "figures are equally wide")

---- stretched, cleared
local before = all.uni0061.width
L:write("u0061", L:raw("u0061"), { wide = 200 })
assert(H.glyphs(L.letters).uni0061.width > before * 1.5)
L:clear("u0061")
assert(not L:get("u0061") and not H.new(file):get("u0061") and not H.glyphs(L.letters).uni0061, "the font's own again")

---- the file
local function read(style) local h = assert(io.open("resources/icons/UniOSHand-" .. style .. ".ttf", "rb")) local s = h:read("*a") h:close() return s end
assert(H.fontOf(read("Regular"), {}, 8.2) == nil, "nothing written")
local t0 = os.clock()
for style, pen in pairs(H.PENS) do
    local font = H.fontOf(read(style), again.letters, pen)
    if arg[1] then local h = assert(io.open(arg[1] .. "/UniOSHand-" .. style .. ".ttf", "wb")) h:write(font) h:close() end
    if style == "Regular" then print(#font .. " bytes") end
end
print(("%d letters, %d glyphs, both fonts in %.2f s"):format(#Slots.slots, n, os.clock() - t0))
os.remove(file)
print("handletterstest: all right")
