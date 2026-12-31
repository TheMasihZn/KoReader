-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- The font of all icons (apps/kos/iconfont.lua): addresses, outlines, the file.   luajit tools/corridor/iconfont_test.lua
The drawing itself: tools/windowTests/run.sh iconFont. Is the font up to date: tools/iconFont.lua --check. ]]
package.path = "frontend/?.lua;" .. package.path
local F, M = require("apps/kos/iconfont"), require("apps/kos/iconmeanings")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

-- addresses: given once, kept, never given again
local csv, new = F.assign('icon,text,embedding,font\nplay,"FA:پخش,EN:play",,\n', { "play", "kos.app.newOne", "pause" }, F.FIRST)
local a = F.addresses(csv)
check(new == 3 and a.play and a.pause and a["kos.app.newOne"], "three new icons, three addresses")
check(csv:find('play,"FA:پخش,EN:play",,U+10', 1, true), "the words stay")
check(F.assign("play,EN:play,\"FA:a,EN:b\",U+100000\n", {}, F.FIRST):find("\"FA:a,EN:b\",U+100000", 1, true), "commas inside a cell stay inside")
check(csv:find("kos.app.newOne,EN:new one,,U+10", 1, true), "a new icon is called after its file")
local again, none = F.assign(csv, { "play", "kos.app.newOne", "pause" }, F.FIRST)
check(again == csv and none == 0, "a second time changes nothing")
local more = F.addresses((F.assign(csv, { "play", "added" }, F.FIRST)))
check(more.play == a.play and more["kos.app.newOne"] == a["kos.app.newOne"], "addresses stay, also of an icon that is gone")
check(more.added == F.FIRST + 3, "the next free one: " .. tostring(more.added))
check(F.nameOf("kos.menu.play.svg") == "play" and F.nameOf("a/b/home.svg") == "koreader.home" and F.nameOf("kos.app.gemma") == "kos.app.gemma", "names")
check(F.utf8(0x10023F) == "\244\128\136\191" and F.utf8(0x41) == "A", "UTF-8")

-- every icon there is has an address and a glyph
local f = io.open(F.FILE, "rb")
local ttf = f:read("*a")
f:close()
f = io.open(M.FILE, "rb")
local given = F.addresses(f:read("*a"))
f:close()
local p = io.popen('ls "' .. F.BUILT_IN .. '"')
for file in p:lines() do if file:match("%.svg$") then check(given[F.nameOf(file)], file .. " has no address: run tools/iconFont.lua") end end
p:close()
local function u16(s, at) return s:byte(at + 1) * 256 + s:byte(at + 2) end
local function u32(s, at) return u16(s, at) * 65536 + u16(s, at + 2) end
--- The tables of a font file, each with the right checksum.
local function tables(s)
    local out = {}
    for i = 0, u16(s, 4) - 1 do
        local at = 12 + i * 16
        local tag, sum, from, len = s:sub(at + 1, at + 4), u32(s, at + 4), u32(s, at + 8), u32(s, at + 12)
        local t = s:sub(from + 1, from + len)
        local padded, total = t .. ("\0"):rep(-len % 4), 0
        for k = 0, #padded - 4, 4 do if not (tag == "head" and k == 8) then total = (total + u32(padded, k)) % 4294967296 end end
        check(total == sum, tag .. ": checksum")
        out[tag] = t
    end
    return out
end
local t = tables(ttf)
for _, tag in ipairs{ "cmap", "glyf", "head", "hhea", "hmtx", "loca", "maxp", "name", "post" } do check(t[tag], "table " .. tag) end
check(u16(t.maxp, 4) > 900, "all glyphs: " .. u16(t.maxp, 4))

-- an outline: a square with a hole, drawn in ink
local w = 40
local ink = {}
for y = 0, w - 1 do for x = 0, w - 1 do
    local out = x >= 5 and x < 35 and y >= 5 and y < 35
    local hole = x >= 15 and x < 25 and y >= 15 and y < 25
    ink[y * w + x] = out and not hole and 1 or 0
end end
local rings = F.glyph(ink, w, w)
check(rings and #rings == 2, "outline and hole: " .. tostring(rings and #rings))
local function area(r)
    local s, k = 0, #r
    for i = 1, k, 2 do local j = i + 2 > k and 1 or i + 2 s = s + r[i] * r[j + 1] - r[j] * r[i + 1] end
    return s / 2
end
local one, two = area(rings[1]), area(rings[2])
check(one * two < 0, "the hole runs the other way round")
check(math.abs(math.abs(one / two) - 9) < 0.5, "nine times as large: " .. one / two)
tables(F.ttf({ { code = F.FIRST, name = "a", rings = rings } }, "Test", 1))
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
