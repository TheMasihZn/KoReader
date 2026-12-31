-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Programs open in their smallest window, make room for each other, and come back as they were closed.
dofile(DIR .. "/pre.lua")
do local C = require("document/credocument") function C:getEPubCFIFromXPointer() end end -- newer than the release under test
G_reader_settings:saveSetting("kos_make_room", true)
local U = require("ui/uimanager")
local Reg = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local WS = require("apps/kos/workspace")
local FM = require("apps/filemanager/filemanager")
local Event = require("ui/event")
local G = require("apps/kos/guestwindow")
local D = require("apps/kos/docklayout")
local Screen = require("device").screen
local SW, SH = Screen:getWidth(), Screen:getHeight()
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(c, m) n = n + 1 if not c then f = f + 1 L("FAIL", m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end
local function sz(r) return r and ("%d,%d %dx%d"):format(r.x, r.y, r.w, r.h) or "nil" end
local function overlap(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end
local function app(id) for _, a in ipairs(Reg:getApps()) do if a.id == id then return a end end end
local function open(id) Reg:launch(app(id), { force = true }) return W.list[#W.list] end
local function ws() return WS.instance end
local function apartAll(what)
    local v = ws() and ws():allPanes() or {}
    for i, a in ipairs(v) do for j = i + 1, #v do
        check(not overlap(a.rect, v[j].rect), what .. ": " .. a.title .. " " .. sz(a.rect) .. " over " .. v[j].title .. " " .. sz(v[j].rect))
    end end
    return v
end
local steps = {}
local function add(x) steps[#steps + 1] = x end
local A, B, C, first, last
os.execute("mkdir -p /tmp/windowTests/books; seq 1 4000 > /tmp/windowTests/books/numbers.txt")

add(function() A = open("studio") end) add(function() end)
add(function()
    local w, h = W.smallest(A.kos_app)
    check(A.workspace and A.place == "float" and A.rect.w == math.min(w, SW) and A.rect.h <= h and A.rect.h >= math.min(h, SH * 0.8), "first the smallest window " .. sz(A.rect) .. " wanted " .. w .. "x" .. h)
    local b = A.title_bar
    check(not b.on_minimize and not b.on_maximize and b.on_float and b.on_close, "no minimize, no maximize; float and close")
    shot("first") first = A.rect:copy() B = open("formulas")
end) add(function() end)
add(function() apartAll("two") shot("two") C = open("alphabet") end) add(function() end)
add(function() apartAll("three") shot("three") C:close(true) B:close(true) end) add(function() end)
add(function() check(A.rect.x == first.x and A.rect.w == first.w and A.rect.h == first.h, "back when alone " .. sz(first) .. " / " .. sz(A.rect))
    local r = A.rect W.place(A, "float", { want = { x = r.x - 20, y = r.y - 30, w = r.w * 0.9, h = r.h * 0.8 } }) end) add(function() end)
add(function() last = A.rect:copy() A:close(true) end) add(function() end)
add(function() A = open("studio") end) add(function() end)
add(function() local r = A.rect
    check(math.abs(r.x - last.x) + math.abs(r.y - last.y) + math.abs(r.w - last.w) + math.abs(r.h - last.h) <= 4, "as it was closed " .. sz(last) .. " / " .. sz(r))
    A.title_bar.on_float() end) add(function() end)
add(function() check(A.place == "left" or A.place == "right", "the button docks it: " .. A.place) A.title_bar.on_float() end) add(function() end)
add(function() check(A.place == "float", "and floats it again") A:close(true) end) add(function() end)
-- a full-screen window makes room as well
add(function() G_reader_settings:saveSetting("kos_place_alphabet", { place = "full" }) C = open("alphabet") check(not C.workspace, "closed full, opens full") end) add(function() end)
add(function() B = open("formulas") end) add(function() end)
add(function() local v = apartAll("beside a full window") check(#v == 2, "both are pieces now: " .. #v) shot("beside-full")
    check(G_reader_settings:readSetting("kos_place_alphabet").place == "full", "still remembered as full")
    for _, p in ipairs(v) do p:close(true) end end) add(function() end)
-- and the open book
add(function() check(G_reader_settings:readSetting("kos_place_alphabet").place == "full", "after closing too")
    FM.instance:openFile("/tmp/windowTests/books/numbers.txt") end) add(function() end) add(function() end)
add(function() check(G.book(), "book on the whole screen") B = open("formulas") end) add(function() end) add(function() end)
add(function() local v = apartAll("beside the book") check(#v == 2 and G.bookPane(), "the book made room") shot("beside-book") B:close(true) end)
add(function() end) add(function() end)
add(function() check(G.book() and not G.bookPane(), "the book has the screen again")
    require("apps/reader/readerui").instance:handleEvent(Event:new("Home")) end) add(function() end)

local i = 0
local function step()
    i = i + 1
    if not steps[i] then L(n .. " checks, " .. f .. " failed") U:quit(0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then f = f + 1 L("ERROR step " .. i, err) end
    U:scheduleIn(0.4, step)
end
step()
