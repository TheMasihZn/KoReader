-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The full screen with a blueprint (apps/kos/blueprint.lua): windows of every kind, zoom by fingers and by the bar.
dofile(DIR .. "/pre.lua")
local U = require("ui/uimanager")
local Reg = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local WS = require("apps/kos/workspace")
local B = require("apps/kos/blueprint")
local N = require("apps/kos/nativewindow")
local Geom, Event, time = require("ui/geometry"), require("ui/event"), require("ui/time")
require("apps/kos/wintitlebar").atBottom = function() return true end
local Dev = require("device")
local Screen = Dev.screen
local SW, SH = Screen:getWidth(), Screen:getHeight()
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(c, m) n = n + 1 if not c then f = f + 1 L("FAIL", m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end
local function P(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
local function g(kind, x, y, sx, sy, ex, ey)
    U:sendEvent(Event:new("Gesture", { ges = kind, pos = P(x, y), start_pos = sx and P(sx, sy), end_pos = ex and P(ex, ey),
        time = time.now(), relative = { x = 0, y = 0 }, distance = 0, direction = "east" }))
end
-- Real touches, before the gesture detector.
local function touch(...)
    local tevs = {}
    for i, q in ipairs{ ... } do tevs[i] = { slot = i - 1, id = q[1] and i or -1, x = q[1], y = q[2], timev = time.now() } end
    return Dev.input.gesture_detector:feedEvent(tevs)
end
local function app(id) for _, a in ipairs(Reg:getApps()) do if a.id == id then return a end end end
local function open(id, place) Reg:launch(app(id), { split = place and { place = place }, force = true }) return W.list[#W.list] end
local function ws() return WS.instance end
local function same(a, b) return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h end
local function place(p) return p.blueprint.place end

local tapped = {}
local AppWindow = require("apps/kos/appwindow")
local function probe(id, h) -- a program that says where it was touched
    local I = require("ui/widget/container/inputcontainer")
    W.launching_app = { id = id, title = id }
    local win = AppWindow:open{ title = id, edge = true, build = function(_, w, height)
        local Blitbuffer = require("ffi/blitbuffer")
        local C = I:extend{}
        local c = C:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h or height } }
        function c:getSize() return self.dimen end
        function c:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            self.painted = (self.painted or 0) + 1
            tapped.painted = self.painted
            bb:paintRect(x, y, 100, 100, Blitbuffer.COLOR_BLACK)
            bb:paintRect(x + w - 100, y + self.dimen.h - 100, 100, 100, Blitbuffer.COLOR_BLACK)
        end
        function c:handleEvent(e)
            local ges = e.handler == "onGesture" and e.args[1]
            if not ges then return false end
            tapped[#tapped + 1] = { ges.ges, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y }
            return ges.ges ~= "hold_pan"
        end
        return c
    end }
    W.launching_app = nil
    return win
end

local steps = {}
local function add(x) steps[#steps + 1] = x end
local A, rect, d
-- a floating program
add(function()
    A = open("studio", "float")
    rect = A.rect:copy()
    check(A.title_bar.on_full and not A.title_bar.full, "every window has the button")
    A.title_bar.on_full()
end)
add(function()
    check(ws().maximized == A and A.blueprint, "full screen")
    check(A.rect.w == SW and A.rect.h == SH, "all of the screen, no taskbar " .. A.rect.w .. "x" .. A.rect.h)
    check(A.title_bar.full and A.title_bar.on_zoomin and not A.title_bar.on_float, "its bar: zoom and the way back")
    check(A.title_bar.subtitle == "100%", "says 100%")
    shot("full")
    A.title_bar.on_zoomout()
end)
add(function()
    check(math.abs(place(A).z - 1 / 1.5) < 1e-9 and A.title_bar.subtitle == "67%", "smaller " .. tostring(A.title_bar.subtitle))
    local Sky = require("apps/kos/ui/sky")
    for i = 1, 2 do -- the board is blue in both looks
        U:setDirty("all", "full") U:forceRePaint()
        local seen = Sky.present(Screen.bb)
        local c = seen:getPixel(A.rect.x + 40, A.rect.y + 40):getColorRGB32()
        check(c.b > 60 and c.b > c.r + 40, ("the board is blue, night %s: %d %d %d"):format(tostring(Screen.night_mode), c.r, c.g, c.b))
        seen:free()
        shot(i == 1 and "small" or "smallOtherLook")
        Screen:toggleNightMode()
    end
    U:setDirty("all", "full")
    A.title_bar.on_zoomfit() A.title_bar.on_zoomin() A.title_bar.on_zoomin()
end)
add(function()
    check(A.title_bar.subtitle == "225%", "larger " .. A.title_bar.subtitle)
    shot("large")
    U:sendEvent(Event:new("Close"))
end)
add(function()
    if ws().maximized then ws():onClose() end -- (a device without keys)
    check(not A.blueprint and not ws().maximized and A.place == "float" and same(A.rect, rect), "Back: as it was")
    check(A.title_bar.on_float and not A.title_bar.full and A.title_bar.subtitle ~= "225%", "its usual bar")
    A:close(true)
end)
-- fingers, and where touches arrive
add(function() A = probe("probe") if A.moved_to then A = A.moved_to end A = W.fullView(A) end)
add(function()
    d = A.blueprint_view.dimen
    check(A.blueprint_view:plain(), "in its place at first")
    g("tap", d.x + 50, d.y + 60)
    local t = tapped[#tapped] check(t and t[2] == 50 and t[3] == 60, "a tap at 100%")
    g("pan", d.x + 90, d.y + 60, d.x + 50, d.y + 60)
    check(tapped[#tapped][1] == "pan" and A.blueprint_view:plain(), "in its place a drag is the program's")
    local mx, my = d.x + 200, d.y + 300
    touch({ mx - 50, my }, { mx + 50, my })
    for i = 1, 5 do touch({ mx - 50 - 10 * i, my }, { mx + 50 + 10 * i, my }) end
end)
add(function()
    check(math.abs(place(A).z - 2) < 1e-6, "two fingers: twice as large " .. place(A).z)
    local painted = tapped.painted
    touch({ d.x + 110, d.y + 310 }, { d.x + 310, d.y + 310 })
    A._painted = painted
end)
add(function()
    check(tapped.painted == A._painted, "while it moves the program isn't painted again")
    check(math.abs(place(A).x - (210 - 400)) < 1e-6 and math.abs(place(A).y - (310 - 600)) < 1e-6, "and it goes with them " .. place(A).x .. "," .. place(A).y)
    touch({}, { d.x + 310, d.y + 310 }) touch({}, {})
    check(#touch({}, {}) == 0, "all up")
    shot("fingers")
    tapped[#tapped + 1] = { "none" }
    g("tap", d.x + 210, d.y + 310)
    local t = tapped[#tapped] check(t[1] == "tap" and math.abs(t[2] - 200) <= 1 and math.abs(t[3] - 300) <= 1, "a tap lands where one sees it " .. tostring(t[2]) .. "," .. tostring(t[3]))
    local x = place(A).x
    g("pan", d.x + 240, d.y + 310, d.x + 200, d.y + 310) g("pan_release", d.x + 240, d.y + 310)
    check(math.abs(place(A).x - x - 40) < 1e-6 and tapped[#tapped][1] == "tap", "one finger moves the sheet")
    g("hold", d.x + 200, d.y + 310) g("hold_pan", d.x + 220, d.y + 310, d.x + 200, d.y + 310) g("hold_release", d.x + 220, d.y + 310)
    check(tapped[#tapped - 1][1] == "pan" and tapped[#tapped][1] == "hold_release", "held first: the drag is the program's")
    check(math.abs(place(A).x - x - 40) < 1e-6, "and the sheet stays")
    local r = A.blueprint_view:getCropRegion():intersect(Geom:new{ x = d.x + 200, y = d.y + 300, w = 10, h = 10 })
    check(r.w == 20 and math.abs(r.x - d.x - (place(A).x + 400)) <= 1, "a button flashes where one sees it")
    -- a dialog on top: two fingers are not for the board
    local box = require("ui/widget/infomessage"):new{ text = "over it" } U:show(box)
    check(not B.fingers{ [0] = { x = d.x + 10, y = d.y + 10 }, [1] = { x = d.x + 90, y = d.y + 10 } }, "not under a dialog")
    U:close(box)
    -- a third finger
    touch({ d.x + 100, d.y + 300 }, { d.x + 200, d.y + 300 }) touch({ d.x + 100, d.y + 300 }, { d.x + 200, d.y + 300 }, { d.x + 150, d.y + 400 })
    check(ws().sizing and ws().sizing.three, "three fingers still resize") touch({}, {}, {})
    check(not ws():_dragging(), "and end")
    -- another window comes: the blueprint is over
    A = ws().maximized
    rect = open("studio", "float")
end)
add(function()
    local p for _, w in ipairs(W.list) do if w.kos_app and w.kos_app.id == "probe" then p = w end end
    W.raise(rect)
    check(not p.blueprint and not p.blueprint_view and not ws().maximized, "another window: the sheet is put away")
    for _, w in ipairs({ unpack(W.list) }) do w:close(true) end
end)
-- content longer than the window
add(function() A = probe("long", 3 * SH) A = W.fullView(A) end)
add(function()
    d = A.blueprint_view.dimen
    check(A.blueprint_view.sheet.h == 3 * SH and not A._scroller, "long content lies on the sheet whole " .. A.blueprint_view.sheet.h)
    g("pan", d.x + 100, d.y + 100, d.x + 100, d.y + 400) g("pan_release", d.x + 100, d.y + 100)
    check(place(A).y == -300, "one finger goes down it")
    A.title_bar.on_zoomout() A.title_bar.on_zoomout() A.title_bar.on_zoomout()
end)
add(function() shot("long") A.title_bar.on_full() end)
add(function()
    check(not A.blueprint and A._scroller, "and has pages again afterwards")
    A:close(true)
    -- how long one picture takes
    A = W.fullView(open("settings") )
end)
add(function()
    A.title_bar.on_zoomin()
    U:forceRePaint()
    local t0, k = time.now(), 10
    for i = 1, k do
        A.blueprint_view:moveBy(place(A), i % 2 == 0 and 9 or -9, 0)
        A.blueprint_view.moving = true
        A:paintTo(Screen.bb, A.rect.x, A.rect.y)
    end
    L("one picture while moving:", string.format("%.1f ms", time.to_ms(time.now() - t0) / k))
    shot("settings")
    A:close(true)
end)
-- a program with windows of its own drawing: the Android screens
add(function()
    N.attach(function(name, text)
        if name == "nativeState" then return tapped.old and "1 moved" or "1 moved zoom"
        elseif name == "nativePlace" then tapped.plan = text
        elseif name == "nativeTake" then local s = tapped.say tapped.say = nil return s end
    end)
    A = open("intellij", "float")
end)
add(function() A.title_bar.on_full() end)
add(function()
    check(tapped.plan:match(";tfz;100;") and not A.blueprint_view, "the launcher zooms its own screens " .. tapped.plan)
    local width = tonumber(tapped.plan:match("^[^;]*;%d+,%d+,(%d+),"))
    check(width == A.rect.w - 2 * A[1].bordersize, "from edge to edge, no margin that cuts it off: " .. tostring(width))
    A.title_bar.on_zoomin() check(tapped.plan:match(";tfz1:1%.500;"), "an order " .. tapped.plan)
    A.title_bar.on_zoomin() check(tapped.plan:match(";tfz2:1%.500;"), "the next one")
    A.title_bar.on_zoomfit() check(tapped.plan:match(";tfz3:0%.000;"), "100 %")
    tapped.say = N.idOf(A) .. "\tzoom\t2.25" N.wake()
end)
add(function() check(A.title_bar.subtitle == "225%", "it says how large") tapped.say = N.idOf(A) .. "\tzoom\t" N.wake() end)
add(function()
    check(not A.blueprint and tapped.plan:match(";tf;"), "Back leaves it " .. tapped.plan)
    tapped.old = true N.attach(function(name) if name == "nativeState" then return "1 moved" elseif name == "nativePlace" then return end end)
    A.title_bar.on_full()
end)
add(function() check(ws().maximized == A and A.title_bar.full and not A.title_bar.on_zoomin, "an older launcher: full screen without zoom") A:close(true) end)
-- the open book
add(function()
    local path = OUT .. "/book-" .. TAG .. ".html"
    local h = io.open(path, "w") h:write("<html><body><h1>A book</h1>" .. ("<p>Some words to read, and to zoom into.</p>"):rep(80) .. "</body></html>") h:close()
    require("apps/reader/readerui"):showReader(path)
end)
for _ = 1, 6 do add(function() end) end
add(function()
    local G = require("apps/kos/guestwindow")
    check(G.book(), "a book is open")
    A = W.fullViewInFront()
    check(A and A.blueprint, "the action works for a book too")
end)
add(function() A.title_bar.on_zoomin() end)
add(function()
    shot("book") check(A.title_bar.subtitle == "150%", "a book is zoomed") A.title_bar.on_full()
end)
add(function() end)
add(function() end)
add(function()
    local book = require("apps/kos/guestwindow").book()
    check(book and W.isActive(book), "the book has the whole screen again") shot("bookback")
end)

local i = 0
local function nxt()
    i = i + 1
    local s = steps[i]
    if not s then L(n .. " checks, " .. f .. " failed") U:quit(0) return end
    local ok, e = xpcall(s, debug.traceback)
    if not ok then f = f + 1 L("ERROR step " .. i, e) end
    U:scheduleIn(0.35, nxt)
end
nxt()
