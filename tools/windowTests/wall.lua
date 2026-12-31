-- The endless table (apps/kos/wall.lua), with real touches.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, Registry, Corridor, Style = require("apps/kos/windows"), require("apps/kos/appregistry"), require("apps/kos/corridor"), require("apps/kos/winstyle")
require("apps/kos/scaling").install(Device) -- as on Android
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
Device.hasKeys = function() return true end
require("document/credocument").getEPubCFIFromXPointer = function() end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function pos(x, y) return Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 } end
local function send(ges, x, y, more)
    local g = { ges = ges, pos = pos(x, y), time = require("ui/time").now() }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local function drag(x, y, X, Y, steps)
    send("touch", x, y)
    for i = 1, steps or 5 do send("pan", x + (X - x) * i / (steps or 5), y + (Y - y) * i / (steps or 5), { start_pos = pos(x, y), relative = { x = X - x, y = Y - y } }) UIManager:forceRePaint() end
    send("pan_release", X, Y, { start_pos = pos(x, y) })
end
local wall, a, b, dice, field
local function on(p, x, y) local X, Y = wall:_spot(p, x * p.zoom, y * p.zoom) return X + wall.dimen.x, Y + wall.dimen.y end
local function bar(p, fromRight) -- a place on the line below a sheet
    local w = math.floor(p.w * p.zoom)
    local X, Y = wall:_spot(p, fromRight and w or 0, math.floor(p.h * p.zoom) + Style.q(0.5))
    return X + wall.dimen.x + (fromRight and -(fromRight - 0.5) * Style.q(1) * (p.pin and p.pin.k or 1) or 1.5 * Style.q(1)), Y + wall.dimen.y
end
local function icon(id)
    local i = wall.of[id]
    local s, t = wall.wall:place(i)
    local W = require("apps/kos/ui/wallmap").wrap
    local x, y = wall.view.to(W(s - wall.s, wall.wall.S), W(t - wall.t, wall.wall.T))
    return x + wall.dimen.x, y + wall.dimen.y
end
local function windows(s) return s:run(function() return { unpack(Windows.list) } end) end
local function ms(fn, times) local clock = require("ui/time") local t = clock.now() for _ = 1, times do fn() end return clock.to_ms(clock.now() - t) / times end
local steps = {
    function() Registry:launch(Registry.app("wall")) end,
    function()
        wall = require("apps/kos/wall").current
        check(wall and #wall.items > 40, "the table is there with the programs on it")
        shot("empty")
        for i = 1, #wall.items do local s, t = wall.wall:place(i) check(wall.wall:at(s, t).i == i, "each has a place") end
        wall:_go(wall.wall:place(wall.of.dice)) -- on a low screen it is too small at the edge for a pixel to meet it
        wall:_go(wall.s + 30, wall.t + 20)
        send("tap", icon("dice"))
    end,
    function() end,
    function()
        dice = wall.sheets[1]
        a = wall.live[dice.id]
        check(a and #windows(a) == 1, "a tap on an icon opens the program in a corridor of its own")
        check(#Windows.list == 1, "and no window in the mother: " .. #Windows.list)
        shot("dice")
        local x, y = on(dice, dice.w / 2, dice.h / 2)
        local at = Corridor.at(pos(x, y))
        check(at == a, "a place on it belongs to it")
        local hit = wall:_at(x - wall.dimen.x, y - wall.dimen.y)
        check(math.abs(hit.x - dice.w / 2) < 3 and math.abs(hit.y - dice.h / 2) < 3, "a touch meets what is seen there")
        local seen, asked = 0, nil
        local real = a.send
        a.send = function(s, e) seen, asked = seen + 1, e.args[1] return real(s, e) end
        send("tap", x, y)
        a.send = nil
        for k, v in pairs{ send = real } do a[k] = v end
        check(seen == 1 and math.abs(asked.pos.x - dice.w / 2) < 3, "a tap goes into the program")
        -- the table follows the finger
        local s0, t0 = wall.view.from(5, wall.H * 0.9)
        s0, t0 = s0 + wall.s, t0 + wall.t
        drag(wall.dimen.x + 5, wall.dimen.y + wall.H * 0.9, wall.dimen.x + 5 + wall.W * 0.4, wall.dimen.y + wall.H * 0.6)
        local s1, t1 = wall.view.from(5 + wall.W * 0.4, wall.H * 0.6)
        local W = require("apps/kos/ui/wallmap").wrap
        check(math.abs(W(s1 + wall.s - s0, wall.wall.S)) < 8 and math.abs(W(t1 + wall.t - t0, wall.wall.T)) < 8, "what is under the finger stays under it")
        shot("rolled")
        wall:show("bodies")
    end,
    function() end,
    function()
        b = wall.sheets[2]
        check(wall.live[b.id] and #windows(wall.live[b.id]) == 1 and #windows(a) == 1, "a second one, live beside it")
        check(wall:target() == wall.live[b.id], "the last one is the one in use")
        shot("two")
        log("one picture:", ms(function() wall:_dirty() UIManager:_repaint() end, 10), "ms, moving:", ms(function() wall.moving = true wall:_go(wall.s + 7, wall.t) UIManager:_repaint() end, 10), "ms")
        wall.moving = nil
        log("a program paints:", ms(function() local s = wall.live[b.id] s:run(function() UIManager:setDirty("all", "ui") end) UIManager:_repaint() end, 10), "ms")
        local was = wall.s
        check(wall:back() and true, "a step back")
        wall:ahead(b)
        -- carry it
        local col, t = b.col, b.t
        local x, y = bar(b)
        drag(x, y, x - wall.W * 0.2, y - wall.H * 0.3)
        check(not wall.carried and (b.col ~= col or b.t ~= t), "a sheet is carried by the line below it")
        wall:ahead(b)
    end,
    function()
        local x, y = on(b, b.w / 2, b.h / 2)
        send("spread", x, y, { distance = wall.W * 0.2 })
        check(b.zoom > 1.2, "two fingers zoom it: " .. b.zoom)
        shot("zoomed")
        wall:zoom(b)
        wall:ahead(b)
        send("tap", bar(b, 2))
        check(b.pin, "the pin")
        shot("pinned")
        x, y = on(b, b.w / 2, b.h / 2)
        drag(wall.dimen.x + wall.W - 5, wall.dimen.y + wall.H - 5, wall.dimen.x + wall.W * 0.5, wall.dimen.y + wall.H - 9)
        local X, Y = on(b, b.w / 2, b.h / 2)
        check(X == x and Y == y, "what is pinned stays")
        shot("bent")
        log("bent:", ms(function() wall:_dirty() UIManager:_repaint() end, 5), "ms, moving:", ms(function() wall.moving = true wall:_go(wall.s + 7, wall.t) UIManager:_repaint() end, 5), "ms")
        wall.moving = nil
        send("tap", bar(b, 2))
        check(not b.pin, "and back on the table")
        wall:replace(b, "texteditor")
    end,
    function() end,
    function()
        local s = wall.live[b.id]
        check(b.app == "texteditor", "another program in the same place")
        s:run(function()
            local d
            d = require("ui/widget/inputdialog"):new{ title = "Name", input = "", buttons = {{{ text = "OK", id = "close", callback = function() UIManager:close(d) end }}} }
            UIManager:show(d) field = d
        end)
        wall:attach(b, "keys")
        wall:attach(b, "pad")
    end,
    function()
        local keys, pad = wall.sheets[3], wall.sheets[4]
        local s = wall.live[keys.id]
        check(s and s.keyboard, "the keyboard is a sheet")
        shot("keys")
        s:run(function() s.keyboard:addChar("u") s.keyboard:addChar("n") s.keyboard:addChar("i") s.keyboard:delChar() end)
        check(field:getInputText() == "un", "it types into the program's field: " .. field:getInputText())
        -- a real touch on a key
        local key
        local function find(w) if type(w) == "table" then if w.key and w.dimen and (w.key == "a" or w.label == "a") then key = w end for i = 1, #w do find(w[i]) end end end
        find(s.keyboard)
        if key then
            wall:ahead(keys) wall.last = b.id
            send("tap", on(keys, key.dimen.x + key.dimen.w / 2, key.dimen.y + key.dimen.h / 2))
        end
        check(field:getInputText() == "una", "a touch on a key: " .. field:getInputText())
        wall:ahead(pad) wall.last = b.id
        local x, y = on(pad, pad.w / 3, pad.h / 3)
        drag(x, y, x + 60, y + 40)
        check(wall.pointer and wall.pointer.id == b.id and wall.pointer.x > wall.live[b.id].w / 2 + 50, "the touchpad moves the pointer over the program")
        shot("pad")
        wall.last = b.id
        wall:close(b)
    end,
    function()
        check(#wall.sheets == 1, "closing a sheet takes what is attached to it along: " .. #wall.sheets)
        wall:add("search", "manifold", "manifold")
        local got
        local real = Corridor.intent
        Corridor.intent = function(o) got = o return true end
        wall:_go(wall.wall:place(#wall.items))
        local i = #wall.items
        local s, t = wall.wall:place(i)
        send("tap", wall.dimen.x + wall.W / 2, wall.dimen.y + wall.H / 2)
        check(got and got.search == "manifold", "an icon that is an intent")
        Corridor.intent = real
        shot("intent")
        real = nil
        Windows.list[1]:close()
    end,
    function()
        check(a.ended and #Windows.list == 0, "closing the table ends its corridors")
        Registry:launch(Registry.app("wall"))
    end,
    function() end,
    function()
        wall = require("apps/kos/wall").current
        check(wall and #wall.sheets == 1 and wall.live[wall.sheets[1].id] and #wall.extras == 1, "it opens as it was left")
        shot("again")
        Windows.list[1]:close()
    end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(0.6, nextStep)
end
nextStep()
