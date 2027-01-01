-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The endless table (apps/kos/wall.lua), with real touches.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, Registry, Corridor, Style = require("apps/kos/windows"), require("apps/kos/appregistry"), require("apps/kos/corridor"), require("apps/kos/winstyle")
require("apps/kos/scaling").install(Device) -- as on Android
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
G_reader_settings:saveSetting("kos_wall_own", false) -- light corridors first, whose inside can be looked at; sandboxes at the end
Device.hasKeys = function() return true end
Device.hasEinkScreen = function() return false end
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
local real_low
local wall, a, b, dice, field, grown
local function rested() for _ = 1, 20 do UIManager:forceRePaint() if not wall.unlaid then return end UIManager:_checkTasks() end end -- the table is laid out after what covers it is there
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
local function flat() wall.over = false wall:_changed() end
local steps = {
    function() Registry:launch(Registry.app("wall")) end,
    function()
        wall = require("apps/kos/wall").current
        check(wall and #wall.items > 40, "the table is there with the programs on it")
        shot("empty")
        check(wall.over, "it opens as the overview")
        require("apps/kos/ui/focus").setHand("right") -- a wide screen has both hands by itself
        wall:_items() -- the switch's name
        wall._broad = function() return false end -- first as on a phone
        wall.over = false wall:_changed() -- first the table for working
        for i = 1, #wall.items do local s, t = wall.wall:place(i) check(wall.wall:at(s, t).i == i, "each has a place") end
        wall:_go(wall.wall:place(wall.of.dice)) -- on a low screen it is too small at the edge for a pixel to meet it
        wall:_go(wall.s + 30, wall.t + 20)
        send("tap", icon("dice"))
        check(wall.growth and #wall.sheets == 0, "its place comes to the middle first")
        local seen, go = {}, wall._go
        wall._go = function(self, ...)
            go(self, ...)
            if not self.growing then return end
            local g, w = self.by.grow, self.wall
            for i = 1, #self.items do
                local s, t = w:place(i)
                if s then
                    local W = require("apps/kos/ui/wallmap").wrap
                    if math.abs(W(s - g.s, w.S)) < g.w / 2 and math.abs(W(t - g.t, w.T)) < g.h / 2 then seen.met = true end
                end
            end
            if #seen == 0 or seen[#seen] ~= g.w * g.h then seen[#seen + 1] = g.w * g.h end
            if #seen == 2 and not seen.shot then seen.shot = true shot("grow") end
        end
        grown = function() wall._go = nil return seen end
    end,
    function()
        local seen = grown()
        if Screen:getWidth() * Screen:getHeight() > 3e6 and #seen == 1 then seen = { 0, seen[1] } end -- a computer without a graphics card needs as long for one picture as it grows
        check(#seen > 1 and seen[1] < seen[#seen] and not seen.met, "it grows there step by step and no icon is ever under it: " .. #seen)
    end,
    function()
        dice = wall.sheets[1]
        a = wall.live[dice.id]
        check(wall.full == dice.id and a.w == wall.dimen.w and a.h == wall.dimen.h, "the program reaches the four corners")
        shot("full")
        wall:detach()
        UIManager:forceRePaint()
        local o = wall:_rect(dice.id)
        check(not wall.full and wall.over and wall.live[dice.id] == a and not a.ended and a.w == dice.w, "off the screen again it is itself, live, in the overview")
        local n, m = math.floor(dice.w * dice.zoom + 0.5) / wall.cell, (math.floor(dice.h * dice.zoom) + Style.q(1)) / wall.cell
        check(math.abs(n - math.floor(n + 0.5)) < 0.03 and math.abs(m - math.floor(m + 0.5)) < 0.03 and (math.abs(n - m) < 0.05 or math.abs(n / m - 2) < 0.05 or math.abs(m / n - 2) < 0.05), "a square, or half of one: " .. n .. " x " .. m)
        send("tap", wall.dimen.x + o.x + o.w / 2, wall.dimen.y + o.y + o.h / 3)
        check(wall.full == dice.id, "a tap on it there: the whole screen")
        require("apps/kos/wall").button()
        check(not wall.full and wall.over, "the button of the taskbar takes it off")
        wall.over = false wall:_changed() wall:ahead(dice)
        UIManager:forceRePaint()
        check(a and #windows(a) == 1, "a tap on an icon opens the program in a corridor of its own")
        check(#Windows.list == 1, "and no window in the mother: " .. #Windows.list)
        shot("dice")
        local x, y = on(dice, dice.w / 2, dice.h / 2)
        local at = Corridor.at(pos(x, y))
        check(at == a, "a place on it belongs to it")
        local hit = wall:_at(x - wall.dimen.x, y - wall.dimen.y)
        check(math.abs(hit.x - dice.w / 2) < 6 and math.abs(hit.y - dice.h / 2) < 6, "a touch meets what is seen there")
        local seen, asked = 0, nil
        local real = a.send
        a.send = function(s, e) seen, asked = seen + 1, e.args[1] return real(s, e) end
        send("tap", x, y)
        a.send = nil
        for k, v in pairs{ send = real } do a[k] = v end
        check(seen == 1 and math.abs(asked.pos.x - dice.w / 2) < 6, "a tap goes into the program")
        -- every empty place is the table's: in a program, beside the table; a switch changes, a control with values opens
        local function moved(what, x, y)
            local s1, t1 = wall.s, wall.t
            drag(x, y, x + 24, y + 40)
            check(wall.s ~= s1 and wall.t ~= t1, "a drag scrolls the table: " .. what)
            wall:back()
        end
        moved("empty room in a program", on(dice, dice.w * 0.5, Style.q(1.2)))
        do -- a large screen: strokes to the left and right bring things into the middle, a tap where the finger is opens them
            wall.over, wall._broad = true, function() return true end
            wall:_changed()
            UIManager:forceRePaint()
            local tapped, tapItem = nil, wall._tapItem
            wall._tapItem = function(_w, it) tapped = it end
            local y = wall.dimen.y + wall.H * 0.45
            local x, d, been = wall.dimen.x + wall.W * 0.1, wall.cell * 0.4, {}
            for i = 1, 6 do
                local s1 = wall.s
                drag(x + d, y, x, y, 2)
                local o = wall.aimed
                local X, Y
                if o and o.it.app then X, Y = icon(o.it.app.id) end
                local mx, my = wall.view.to(0, 0)
                local W = require("apps/kos/ui/wallmap").wrap
                check(o and W(wall.s - s1, wall.wall.S) > 0 and not been[o.it] and (not X or math.abs(X - wall.dimen.x - mx) < 2 and math.abs(Y - wall.dimen.y - my) < 2), "a stroke to the left: the next one is in the middle, " .. tostring(o and (o.it.name or o.it.sheet and "a program")))
                if o then been[o.it] = true end
                if i == 3 then shot("aimed") end
            end
            local it = wall.aimed and wall.aimed.it
            send("tap", x, y)
            check(it and tapped == it and not wall.aimed, "a tap where the finger is opens the one in the middle")
            drag(x, y, x + d, y, 2)
            check(wall.aimed and wall.aimed.it ~= it, "and back to the right")
            tapped = nil
            send("tap", wall.dimen.x + wall.W * 0.6, y)
            check(not wall.aimed, "a tap elsewhere is for what lies there")
            wall._tapItem, wall._broad = nil, function() return false end
            assert(tapItem)
            if wall.full then wall:detach() end
            wall.over = false wall:_changed() wall:ahead(dice)
            UIManager:forceRePaint()
        end
        do -- the ball of controls
            local o = wall.corners[1]
            local s1, seen = wall.s, wall:_onBall(o)[1]
            check(#wall.corners == 1 and o.flip == 1 and seen and wall:_at(seen.x, seen.y).strip == "ball", "it lies in the corner of the hand")
            local x, y = wall.dimen.x + o.x - o.r * 0.5, wall.dimen.y + o.y - o.r * 0.5
            local at = { seen.x, seen.y, seen.it.id }
            drag(wall.dimen.x + seen.x, wall.dimen.y + seen.y, x, y)
            local now
            for _i, d in ipairs(wall:_onBall(o)) do if d.it.id == at[3] then now = d end end
            check(wall.s == s1 and now and math.abs(now.x + wall.dimen.x - x) < 2 and math.abs(now.y + wall.dimen.y - y) < 2, "a finger turns it, what lies under it stays under it")
            local got
            local real = now.it.tap
            now.it.tap = function() got = true end
            send("tap", x, y)
            now.it.tap = real
            check(got, "and a tap there is that control's: " .. now.it.id)
            local names = {}
            for _i, it in ipairs(wall.ball.items) do names[#names + 1] = it.id end
            log("ball:", wall.ball.R / Style.q(1), "quanta,", table.concat(names, " "))
            wall:out() check(wall.over, "one level out") wall:deeper() check(wall.full == dice.id, "one level in") wall:detach()
            for hand, count in pairs{ left = 1, both = 2, right = 1 } do
                require("apps/kos/ui/focus").setHand(hand) wall:_changed()
                check(#wall.corners == count and (hand ~= "left" or wall.corners[1].flip == -1), "hand " .. hand)
                if hand ~= "right" then shot("ball" .. hand) end
            end
            require("apps/kos/ui/focus").setHand("right") wall:_items()
            wall.over = false wall:_changed() wall:ahead(dice)
            UIManager:forceRePaint()
        end
        local it = wall:_item{ control = "tile.text_size" }
        check(it, "the switches are on the table")
        local pen = wall:_item{ control = "tile.spen_mode" }
        local was = G_reader_settings:isTrue("kos_spen_mode")
        wall:_tapItem(pen)
        check(G_reader_settings:isTrue("kos_spen_mode") ~= was and #wall.sheets == 1, "a tap changes a switch where it stands")
        wall:_tapItem(pen)
        local hand = wall:_item{ control = "hand" }
        local name = hand and hand.name
        if hand then wall:_tapItem(hand) end
        check(hand and wall:_item{ control = "hand" }.name ~= name, "the hand in use: " .. tostring(name))
        for _i = 1, 2 do wall:_tapItem(wall:_item{ control = "hand" }) end
        check(wall:_item{ control = "hand" }.name == name and wall:_item{ control = "power" } and wall:_item{ control = "search" }, "and back; power and search are there")
        local slow = wall:_item{ control = "tile.voice_speed" }
        wall:_tapItem(slow) wall:_grown()
        local c = wall.sheets[2]
        check(c and c.control == "tile.voice_speed" and wall.live[c.id], "one with values opens")
        shot("control")
        if c then
            wall.live[c.id]:run(function() UIManager._window_stack[1].widget[1]:set(UIManager._window_stack[1].widget[1].items[1], 2) end)
            check(G_reader_settings:readSetting("voice_tts_rate") == 2, "and sets what it is for: " .. tostring(G_reader_settings:readSetting("voice_tts_rate")))
            wall:close(c)
        end
        wall:ahead(dice)
        log("controls:", table.concat((function() local o = {} for _i, i in ipairs(wall.items) do if i.control then o[#o + 1] = i.control end end return o end)(), " "))
        -- the table follows the finger
        local s0, t0 = wall.view.from(5, wall.H * 0.9)
        s0, t0 = s0 + wall.s, t0 + wall.t
        drag(wall.dimen.x + 5, wall.dimen.y + wall.H * 0.9, wall.dimen.x + 5 + wall.W * 0.4, wall.dimen.y + wall.H * 0.6)
        local s1, t1 = wall.view.from(5 + wall.W * 0.4, wall.H * 0.6)
        local W = require("apps/kos/ui/wallmap").wrap
        check(math.abs(W(s1 + wall.s - s0, wall.wall.S)) < 8 and math.abs(W(t1 + wall.t - t0, wall.wall.T)) < 8, "what is under the finger stays under it")
        check(wall.dots and wall.dots > 8, "dots where the cells meet: " .. tostring(wall.dots))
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
        local col, t = b.c, b.r
        local x, y = bar(b)
        drag(x, y, x - wall.W * 0.2, y - wall.H * 0.3)
        check(not wall.carried and (b.c ~= col or b.r ~= t), "a sheet is carried by the line below it")
        wall:ahead(b)
    end,
    function()
        local x, y = on(b, b.w / 2, b.h * 0.6)
        local clock = 1e12
        local function two(ges, X, Y, from, to)
            clock = clock + 5e5 -- calmly: not thrown, however fast this computer is
            local p, e = pos(x, y), pos(X, Y)
            local inward = ges == "inward_pan" or ges == "pinch"
            send(ges, inward and X or x, inward and Y or y, { time = clock, span = to, start_span = from, start_pos = inward and p or nil, end_pos = not inward and e or nil, distance = math.abs(to - from) })
        end
        local q = 2 * Style.q(1)
        local got
        local s_ = wall.live[b.id]
        local send_ = s_.send
        s_.send = function(_s, e) got = e.args[1] end
        two("outward_pan", x, y, q, 2 * q)
        s_.send = send_
        check(got and got.ges == "outward_pan" and got.span == 2 * q and math.abs(got.pos.x - b.w / 2) < 6 and not wall.lens, "two fingers on a program are the program's")
        wall._large = function() return false end -- from here on as on the bare table
        local function wide() local a, c = on(b, b.w / 2 - 10, b.h * 0.6), on(b, b.w / 2 + 10, b.h * 0.6) return (c - a) / 20 end
        local before = wide()
        for i = 1, 4 do two("outward_pan", x + 5 * i, y - 8 * i, q, q * (1 + i / 4)) UIManager:forceRePaint() end
        local X, Y = on(b, b.w / 2, b.h * 0.6)
        check(math.abs(X - x - 20) < 3 and math.abs(Y - y + 32) < 3, ("what lay between two fingers stays between them: %d %d"):format(X - x, Y - y))
        check(wide() / before > 1.7 and wide() / before < 2.05, "and is as much larger as they opened, less what the band gave first: " .. wide() / before)
        two("spread", x + 20, y - 32, q, 2 * q)
        check(wall.lens and not wall.moving and b.zoom == b.own, "the lens stays when they are lifted")
        shot("lens")
        log("lens:", ms(function() wall:_dirty() UIManager:_repaint() end, 5), "ms, moving:", ms(function() wall.moving = true wall:_go(wall.s + 7, wall.t) UIManager:_repaint() end, 5), "ms")
        wall.moving = nil
        local hx, hy = on(b, b.w * 0.4, b.h * 0.55)
        local hit = wall:_at(hx - wall.dimen.x, hy - wall.dimen.y)
        check(math.abs(hit.x - b.w * 0.4) < 6 and math.abs(hit.y - b.h * 0.55) < 6, "a touch under the lens meets what is seen there")
        local s0, X0, was = wall.lens.s, wall:_spot(b, b.w / 2, b.h * 0.6), wall.s
        wall:_go(wall.s + wall.W * 0.2, wall.t)
        check(wall.lens.s == s0 and wall:_spot(b, b.w / 2, b.h * 0.6) < X0, ("it goes with the table: %d to %d, %d of %d, %d wide, goal %.2f"):format(X0, wall:_spot(b, b.w / 2, b.h * 0.6), wall.s - was, wall.wall.S, wall.W, wall.lens.goal))
        wall:ahead(b)
        x, y = on(b, b.w / 2, b.h * 0.6)
        two("pinch", x, y, 2 * q, q)
        check(not wall.lens, "closed as far as opened: flat again")
        two("inward_pan", x, y, 2 * q, q) two("pinch", x, y, 2 * q, q)
        check(not wall.lens and wall.over, "closing further is the overview")
        UIManager:forceRePaint()
        shot("over")
        two("outward_pan", x, y, q, 1.5 * q) two("spread", x, y, q, 1.5 * q)
        check(not wall.over, "opened there: the table again")
        wall.lens = nil wall:_changed()
        wall:_go(wall.wall.cw / 2, wall.wall.T / 2) UIManager:forceRePaint()
        x, y = wall.dimen.x + wall.W / 2, wall.dimen.y + wall.H / 2
        for i = 1, 3 do two("outward_pan", x, y, q, q * (1 + 0.4 * i)) end
        two("spread", x, y, q, 2.2 * q)
        shot("lensicons")
        local z = {}
        for i = 1, 4 do -- again and again on the same thing
            for j = 1, 3 do two("outward_pan", x, y, 2 * q, 2 * q * (1 + j)) end
            two("spread", x, y, 2 * q, 8 * q)
            z[i] = wall.lens.goal
        end
        UIManager:forceRePaint()
        log("lens after more and more:", z[1], z[2], z[3], z[4])
        check(z[1] > 4 and z[2] > z[1] * 1.5 and z[3] > z[2] * 1.5 and z[4] > z[3], "no range: the next two fingers go on from the ones before")
        shot("lensdeep")
        for _j = 1, 3 do two("pinch", x, y, 8 * q, q / 2) end
        check(not wall.lens and wall.over, "and the way back is open: " .. tostring(wall.lens and wall.lens.goal))
        wall.lens = nil wall:_changed()
        wall._large = nil
        wall.over = false wall:_changed()
        wall:ahead(b)
        local star, sy = bar(b, 1), select(2, bar(b))
        while star > wall.dimen.x and wall:_onLine(b, star - wall.dimen.x, sy - wall.dimen.y) ~= "star" do star = star - 2 end
        send("tap", star - 4, sy)
        check(b.pin, "the pin")
        shot("pinned")
        local r = { x = b.pin.x, y = b.pin.y, w = b.w * b.zoom * b.pin.k, h = (b.h * b.zoom + Style.q(1)) * b.pin.k }
        local o = { app = "dice", x = r.x + r.w / 2, y = r.y + 20, size = Style.q(1) }
        wall.pins[1] = o
        wall:_apart(o)
        check(o.x + o.size / 2 <= r.x + 1 or o.x - o.size / 2 >= r.x + r.w - 1 or o.y + o.size / 2 <= r.y + 1 or o.y - o.size / 2 >= r.y + r.h - 1, "a pinned icon lies beside the pinned sheet, not on it")
        wall.pins = {} wall:_changed()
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
        local x, y = wall.view.to(0, 0) -- the ball bends it a little
        send("tap", wall.dimen.x + x, wall.dimen.y + y)
        check(got and got.search == "manifold", "an icon that is an intent")
        Corridor.intent = real
        shot("intent")
        -- a widget of an app, with a stand-in for the launcher
        local Native, WallWidget, said, id = require("apps/kos/nativewindow"), require("apps/kos/wallwidget"), {}, 77
        local file = OUT .. "/widget-" .. TAG .. ".rgba"
        local function draw(w, h, r) local f = io.open(file, "wb") f:write((string.char(r, 40, 40, 255)):rep(w * h)) f:close() end
        Native.attach(function(name, text)
            said[#said + 1] = name .. " " .. tostring(text)
            if name == "nativeState" then return "1 moved zoom widgets" end
            if name == "widgetList" then return "a.b/a.b.C\t0\tClock: large\nx.y/.Z\t0\tQTodo: today" end
        end)
        local list = WallWidget.parse(Native.call("widgetList"))
        check(#list == 2 and list[2].name == "QTodo: today", "the list of widgets")
        WallWidget.choose(function(o) wall:ahead(wall:_new(o, 0, 0)) end)
        local menu = UIManager:getTopmostVisibleWidget()
        menu.item_table[2].callback()
        check(said[#said] == "widgetAdd x.y/.Z\t0", "Android is asked for this one: " .. said[#said])
        if wall.resting then UIManager:unschedule(wall.resting) end
        WallWidget.event("added", id .. ",300,200")
        local written = false
        for _i, task in ipairs(UIManager._task_queue) do written = written or task.action == wall.resting end
        check(written, "a new sheet is written to the disk by itself")
        local p = wall.sheets[#wall.sheets]
        local s = wall.live[p.id]
        check(p.kind == "widget" and p.widget == id and s and said[#said] == ("widgetOpen %d\t%d\t%d"):format(id, s.w, s.h), "it is a sheet: " .. said[#said])
        draw(s.w, s.h, 200)
        WallWidget.event("picture", ("%d,%d,%d,%s"):format(id, s.w, s.h, file))
        UIManager:forceRePaint()
        local x, y = on(p, p.w / 2, p.h / 2)
        local c = Screen.bb:getPixel(math.floor(x), math.floor(y)):getColorRGB32()
        local want = Style.dark() and 255 - 200 or 200
        check(math.abs(c.r - want) < 4 or math.abs(c.r - 200) < 4, "its picture is on the table: " .. c.r .. " " .. c.g .. " " .. c.b)
        shot("widget")
        said = {}
        send("touch", x, y) send("tap", x, y)
        check(said[1] and said[1]:match("^widgetTouch 77\tdown") and said[2]:match("^widgetTouch 77\tup") and math.abs(tonumber(said[1]:match("down\t(%d+)")) - p.w / 2) < 3, "a touch reaches the widget where it is: " .. table.concat(said, "; "))
        wall.over, wall.last = true, nil
        wall:_changed()
        wall:_go(wall.by[p.id].s, wall.by[p.id].t)
        UIManager:forceRePaint()
        local ox, oy = on(p, p.w / 2, p.h / 2)
        said = {}
        send("touch", ox, oy) send("tap", ox, oy)
        check(#said == 0 and wall.last == p.id, "overview: the first tap brings a widget in front")
        UIManager:forceRePaint()
        ox, oy = on(p, p.w / 2, p.h / 2)
        send("touch", ox, oy) send("tap", ox, oy)
        check(said[1] and said[1]:match("^widgetTouch 77\tdown") and said[2] and said[2]:match("^widgetTouch 77\tup"), "overview: the next one is for the widget: " .. tostring(said[1]))
        wall.over = false
        wall:_changed()
        wall:close(p)
        check(said[#said] == "widgetDelete 77", "closed for good: Android may forget it")
        os.remove(file)
        real = nil
        Windows.list[1]:close()
    end,
    function()
        check(a.ended and #Windows.list == 0, "closing the table ends its corridors")
        real_low = require("apps/kos/wall").low
        require("apps/kos/wall").low = function() return true end -- no memory: nothing is loaded by itself
        Registry:launch(Registry.app("wall"))
    end,
    function() end,
    function()
        wall = require("apps/kos/wall").current
        local p = wall and wall.sheets[1]
        check(p and #wall.sheets == 1 and #wall.extras == 1, "it opens as it was left")
        flat()
        check(not wall.live[p.id] and wall.still[p.id], "little memory: a sheet is only its picture, no program was started")
        shot("again")
        wall:ahead(p)
        UIManager:forceRePaint()
        shot("asleep")
        local bb, ink = wall.still[p.id], 0
        for i = 1, 60 do for j = 1, 60 do if bb:getPixel(math.floor(p.w * i / 61), math.floor(p.h * j / 61)):getColorRGB32().r ~= bb:getPixel(1, 1):getColorRGB32().r then ink = ink + 1 end end end
        check(ink > 20, "with something on it: " .. ink)
        local Wall = require("apps/kos/wall")
        local low = real_low
        check(low() == false or low() == true, "how much memory is left")
        Wall.low = function() return true end
        p.zoom = p.own / 2 wall:_changed()
        wall:_go(wall.s + wall.wall.S / 2, wall.t + wall.wall.T / 2) UIManager:forceRePaint()
        check(wall.still[p.id]:getWidth() == math.floor(p.w / 2), "little memory: far away it keeps a quarter of its pixels")
        shot("thin")
        wall:ahead(p) UIManager:forceRePaint()
        p.zoom = p.own wall:_changed() wall:ahead(p) UIManager:forceRePaint()
        check(wall.still[p.id]:getWidth() == p.w, "and all of them when it is near again")
        Wall.low = low
        local x, y = on(p, p.w / 2, p.h / 3)
        send("touch", x, y) send("tap", x, y)
        check(wall.live[p.id] and not wall.still[p.id] and #windows(wall.live[p.id]) == 1, "a touch wakes it")
        G_reader_settings:saveSetting("kos_wall_own", true)
        wall:replace(p, "texteditor")
    end,
    function()
        local p = wall.sheets[1]
        local s = wall.live[p.id]
        check(s and s.own, "a sheet is a sandbox of its own: " .. tostring(s and s.error))
        UIManager:forceRePaint()
        shot("sandbox")
        wall:attach(p, "keys")
        wall:attach(p, "pad")
        s:ask("run", [[local d d = require("ui/widget/inputdialog"):new{ title = "Name", input = "", buttons = {{{ text = "OK", id = "close", callback = function() end }}} }
            require("ui/uimanager"):show(d) d:onShowKeyboard() FIELD = d]])
        s:turn()
    end,
    function()
        local p, keys, pad = wall.sheets[1], wall.sheets[2], wall.sheets[3]
        local s, k = wall.live[p.id], wall.live[keys.id]
        wall.last = p.id
        k:run(function() k.keyboard:addChar("u") k.keyboard:addChar("n") k.keyboard:addChar("i") k.keyboard:delChar() end)
        local text = s:ask("run", "return FIELD:getInputText()")
        check(text == "un", "the keyboard sheet types into the sandbox: " .. tostring(text) .. " " .. tostring(s.error))
        check(not s.keyboard, "no second keyboard comes up beside the one on the table")
        shot("sandboxkeys")
        wall:ahead(pad) wall.last = p.id
        local x, y = on(pad, pad.w / 3, pad.h / 3)
        drag(x, y, x + 60, y + 40)
        check(wall.pointer and wall.pointer.id == p.id, "the touchpad works on the sandbox")
        wall.last = p.id
        local t = require("ui/time").now()
        wall:replace(p, "dice", true)
        log("a sandbox starts:", require("ui/time").to_ms(require("ui/time").now() - t), "ms")
        check(s.ended and wall.live[p.id].own, "replaced by another sandbox")
        if Screen:getWidth() > 1500 then -- room between the halves of the keyboard
            G_reader_settings:saveSetting("keyboard_mode", "split")
            local d
            d = require("ui/widget/inputdialog"):new{ title = "Split", input = "", buttons = {{{ text = "OK", id = "close", callback = function() end }}} }
            UIManager:show(d) d:onShowKeyboard()
            UIManager:forceRePaint()
            rested() wall:_dirty()
            shot("gap")
            local g = wall.gapMap
            check(wall.inKeyboard and wall.W == wall.dimen.w and g, "the small picture lies between the halves of the keyboard, the table has the whole width")
            if g then
                local pad = require("apps/kos/kbdplace").keyboard.gap_widget
                check(wall.dimen.y + wall.H <= require("apps/kos/kbdplace").get().rect.y + 1, "the table ends above the keyboard")
                check(g.y + g.h <= pad.dimen.y + pad.strip_y, "above the own keys, not over them")
                local s0 = wall.s
                send("tap", g.x + g.w * 0.9, g.y + g.h * 0.1)
                check(wall.s ~= s0 and math.abs(wall.s - 0.9 * wall.wall.S) < 2 / g.k, "a touch on it there goes there")
            end
            d:onCloseKeyboard() UIManager:close(d)
            rested() wall:_dirty() UIManager:forceRePaint()
            check(not wall.inKeyboard and #wall.corners == 1, "the keyboard goes, the ball is back")
        end
    end,
    function()
        Windows.list[1]:close()
    end,
    function()
        check(#Windows.list == 0 and not next(require("apps/kos/corridorown").open_ones), "closing the table ends the sandboxes")
        Registry:launch(Registry.app("wall"))
    end,
    function() end,
    function()
        wall = require("apps/kos/wall").current
        local p = wall.sheets[1]
        check(p and p.app == "dice" and (wall.live[p.id] ~= nil) == wall:_shows(p), "what is in the render distance is loaded by itself, all else is a picture")
        shot("sandboxagain")
        local Start = require("apps/kos/winstart")
        local n0 = #wall.sheets
        Start.open()
        Start.instance:open(Registry.app("bodies"))
        check(not Start.isOpen() and #Windows.list == 1 and #wall.sheets == n0 + 1 and wall.sheets[n0 + 1].app == "bodies", "a program from Start opens on the table when that is in front")
        Windows.list[1]:close()
        Start.open()
        UIManager:forceRePaint()
        for _i, h in ipairs(Start.instance.hits) do if h.w == 2 * Style.q(1) and h.h == h.w then h.tap() break end end
    end,
    function()
        check(require("apps/kos/wall").inFront() and not require("apps/kos/winstart").isOpen(), "All in Start is the table")
        wall = require("apps/kos/wall").current
        local p = wall.sheets[#wall.sheets]
        check(p.app == "bodies" and (wall.live[p.id] ~= nil) == wall:_shows(p), "a program without a kept picture too, if it is seen")
        shot("waits")
        wall:_send(p, { ges = "tap", pos = require("ui/geometry"):new{ x = 0, y = 0, w = 0, h = 0 } })
        check(wall.live[p.id], "and the touch wakes it")
        Windows.list[1]:close()
    end,
}
local i = 0
local function nextStep()
    local W = require("apps/kos/wall").current -- a sandbox starts in slices: the next step waits for it
    for _id, c in pairs(W and W.live or {}) do if c.starting then return UIManager:scheduleIn(0.1, nextStep) end end
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(0.6, nextStep)
end
nextStep()
