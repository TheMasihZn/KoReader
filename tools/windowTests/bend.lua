-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Space of the keyboard bent by hand (apps/kos/bendkeys.lua), in every kind of keyboard, driven by touches like a finger's.
dofile(DIR .. "/pre.lua")
local UIManager, Event, Geom = require("ui/uimanager"), require("ui/event"), require("ui/geometry")
local Device, time = require("device"), require("ui/time")
local Screen, det = Device.screen, Device.input.gesture_detector
local KbdPlace, BendKeys = require("apps/kos/kbdplace"), require("apps/kos/bendkeys")
local n, failed = 0, 0
local function log(...) local t = { ... } for i = 1, #t do t[i] = tostring(t[i]) end io.stderr:write("DRIVE ", table.concat(t, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local W, H, dp = Screen:getWidth(), Screen:getHeight(), Screen:getDPI() / 160
local slots = {}
local function touch(list) -- { slot, x, y, up }, …
    local tevs = {}
    for i, t in ipairs(list) do
        slots[t[1]] = slots[t[1]] or { slot = t[1] }
        tevs[i] = slots[t[1]]
        for k, v in pairs{ slot = t[1], id = t[4] and -1 or t[1] + 1, x = math.floor(t[2] + 0.5), y = math.floor(t[3] + 0.5), timev = time.now() } do tevs[i][k] = v end
    end
    for _, g in ipairs(det:feedEvent(tevs)) do UIManager:sendEvent(Event:new("Gesture", det:adjustGesCoordinate(g))) end
end
local function ms() return time.to_us(time.monotonic()) / 1000 end
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
G_reader_settings:saveSetting("keyboard_bend", nil)
local kb, dialog
local function key(c) for _, row in ipairs(kb.layout) do for _, k in ipairs(row) do if k.key == c or k.label == c then return k end end end end
local function middle(k) local d = k.dimen return d.x + d.w / 2, d.y + d.h / 2 end
local function tap(x, y) touch{ { 0, x, y } } touch{ { 0, x, y, true } } end
local function gesture(kind, x, y) UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = time.now() })) end
-- pulls one or two fingers in ten moves; stay: they are not lifted
local function pull(from, to, stay)
    local down, t, most = {}, nil, 0
    for i, f in ipairs(from) do down[i] = { i - 1, f[1], f[2] } end
    touch(down)
    for s = 1, 10 do
        local at = {}
        for i, f in ipairs(from) do at[i] = { i - 1, f[1] + (to[i][1] - f[1]) * s / 10, f[2] + (to[i][2] - f[2]) * s / 10 } end
        touch(at)
        t = ms()
        BendKeys.frame()
        local counted = ms() - t
        UIManager:forceRePaint()
        if s > 1 then most = math.max(most, ms() - t) end
        if s == 9 then log(("a frame: %.1f ms to count, %.1f with painting"):format(counted, ms() - t)) end
    end
    if stay then return end
    local up = {}
    for i, f in ipairs(to) do up[i] = { i - 1, f[1], f[2], true } end
    touch(up)
end
local function overlaps()
    local all, count = {}, 0
    for _, k in ipairs(kb.bent.rects) do if k.w > 2 then all[#all + 1] = k end end
    for i = 1, #all do for j = i + 1, #all do
        local a, b = all[i], all[j]
        if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then count = count + 1 end
    end end
    return count
end
-- pixels of letters nearer to a dot than the padding; seen on the plain paper of a docked keyboard
local function crowded()
    local Grid = require("apps/kos/ui/grid")
    local size, clear, dots, count = Grid.size(), Grid.inset() - 3, {}, 0
    BendKeys.mark(kb, { paintRect = function(_, x, y) dots[#dots + 1] = { x, y } end }, kb.dimen.x, kb.dimen.y)
    for _, p in ipairs(dots) do
        local g = Screen.bb:getPixel(p[1] - 2, p[2] - 2):getColorRGB32()
        for v = -clear, clear do for u = -clear, clear do
            local x, y = p[1] + u, p[2] + v
            if u * u + v * v <= clear * clear and not (u >= 0 and v >= 0 and u < size and v < size) and x >= 0 and x < W and y < H then
                local c = Screen.bb:getPixel(x, y):getColorRGB32()
                if c.r ~= g.r or c.g ~= g.g or c.b ~= g.b then count = count + 1 end
            end
        end end
    end
    return count, #dots
end
local function text() return dialog:getInputText() end

local steps = {}
local function add(fn) steps[#steps + 1] = fn end
for _, mode in ipairs{ "docked", "split", "apart", "floating", "reach" } do
    local x0, y0, before, picture, typed
    local X, Y = 60 * dp, 90 * dp -- the pull; the keys of two halves put anywhere are small already
    if mode == "apart" then X, Y = X / 3, Y / 3 end
    add(function()
        G_reader_settings:saveSetting("keyboard_mode", mode) BendKeys.REST = 0.25
        dialog = require("ui/widget/inputdialog"):new{ title = mode, input = "", buttons = { { { text = "OK", id = "close", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end)
    add(function()
        check(KbdPlace.mode() == mode, "the keyboard is " .. mode) check(not kb.bent, mode .. ": flat and as it was as long as nobody bends it")
        UIManager:forceRePaint()
        shot(mode .. "-1-flat")
        before = {}
        for i, row in ipairs(kb.layout) do for j, k in ipairs(row) do local d = k.dimen before[i .. ":" .. j] = { d.x, d.y, d.w, d.h } end end
        x0, y0 = middle(key("g"))
        tap(x0 + 3 * dp, y0) check(text() == "g", mode .. ": a finger that hardly moves types: " .. text())
        -- one finger that moves at once writes a word
        kb._wordModel = function() end
        touch{ { 0, x0, y0 } } for s = 1, 10 do touch{ { 0, x0 + s * 8 * dp, y0 } } end
        check(not kb.bent, mode .. ": a quick stroke bends nothing") check(not kb:_swipeOn() or kb._sw_path, mode .. ": it is a word")
        touch{ { 0, x0 + 80 * dp, y0, true } }
        typed = text() -- where words are not known the key's own stroke types one
        BendKeys.REST = 0
        -- the first moment of a pull: the same picture
        touch{ { 0, x0, y0 } } touch{ { 0, x0 + 9 * dp, y0 } }
        check(kb.bent and kb.bent.pulling, mode .. ": after a rest a pull bends")
        touch{ { 0, x0, y0 } } BendKeys.frame() UIManager:forceRePaint()
        local other, first = 0, nil
        for i, row in ipairs(kb.layout) do for j, k in ipairs(row) do
            local d, o = k.dimen, before[i .. ":" .. j]
            if not (d.x == o[1] and d.y == o[2] and d.w == o[3] and d.h == o[4]) then other = other + 1 first = first or (tostring(k.label) .. " " .. table.concat(o, ",") .. " -> " .. table.concat({ d.x, d.y, d.w, d.h }, ",")) end
        end end
        check(other == 0, mode .. ": as it begins every key still stands where it was: " .. other .. " " .. tostring(first))
        touch{ { 0, x0, y0, true } }
    end)
    add(function()
        pull({ { x0, y0 } }, { { x0 - X, y0 - Y } }, true)
        local x, y = middle(key("g"))
        check(math.abs(x - x0 + X) <= 1.5 and math.abs(y - y0 + Y) <= 1.5, mode .. ": the key stays under the finger")
        check(overlaps() == 0, mode .. ": no two keys touch while it moves")
        shot(mode .. "-2-pulled")
        -- the finger rests: the stress goes, its key stays; no more frames once it is as soft as it gets
        local reach, frames = kb.bent.reach, 0
        for _ = 1, 400 do
            local R = kb.bent.reach
            BendKeys.rest()
            if kb.bent.reach == R then break end
            frames = frames + 1
        end
        UIManager:forceRePaint()
        x, y = middle(key("g"))
        check(not reach, mode .. ": every pull begins tight") check(frames == 0 or kb.bent.reach > 90 * dp, mode .. ": it reaches further")
        check(math.abs(x - x0 + X) <= 1.5 and math.abs(y - y0 + Y) <= 1.5 and overlaps() == 0, mode .. ": the key is still under the finger")
        log(("%s: %d frames of rest"):format(mode, frames))
        shot(mode .. "-9-relaxed")
        kb.bent.reach = nil -- the rest of this test bends the keyboard as tightly as before
        touch{ { 0, x0, y0 } } BendKeys.frame() UIManager:forceRePaint()
        x, y = middle(key("g")) check(math.abs(x - x0) <= 1 and math.abs(y - y0) <= 1, mode .. ": back at the beginning, space is as it was")
        touch{ { 0, x0 - X, y0 - Y } } touch{ { 0, x0 - X, y0 - Y, true } }
    end)
    add(function()
        UIManager:forceRePaint()
        local x, y = middle(key("g"))
        check(math.abs(x - x0 + X) <= 1.5 and math.abs(y - y0 + Y) <= 1.5, mode .. ": nothing moves when the finger is lifted: " .. x - x0 .. " " .. y - y0)
        check(text() == typed, mode .. ": a pull types nothing: " .. text())
        shot(mode .. "-3-lifted")
        local ax, ay = middle(key("a")) local lx, ly = middle(key("l"))
        pull({ { ax, ay }, { lx, ly } }, { { ax + 30 * dp, ay + 10 * dp }, { lx - 30 * dp, ly + 10 * dp } })
    end)
    add(function()
        UIManager:forceRePaint()
        check(overlaps() == 0, mode .. ": no two keys touch")
        check(#kb.bent.bend.pulls == 3, mode .. ": two pulls")
        picture = {} for i, r in ipairs(kb.bent.rects) do picture[i] = r.x .. "," .. r.y end
        shot(mode .. "-4-two")
        kb:setLayer("Shift") kb:setLayer("Shift")
    end)
    add(function()
        UIManager:forceRePaint()
        shot(mode .. "-5-done")
        local same = kb.bent ~= nil
        for i, r in ipairs(kb.bent and kb.bent.rects or {}) do same = same and picture[i] == r.x .. "," .. r.y end
        check(same, mode .. ": the shape stays, also after Shift")
        local x, y = middle(key("h")) gesture("tap", x, y) check(text() == typed .. "h", mode .. ": typing hits the bent key: " .. text())
        local r = kb.bent.rects for i, k in ipairs(kb.bent.keys) do if k.vk == key("g") then r = r[i] end end
        gesture("tap", r.x - 2, r.y + r.h / 2) check(#text() == #typed + 2, mode .. ": beside a key the nearest one types: " .. text())
        if kb:_swipeOn() then
            local words
            kb._wordModel = function() words = true end
            local keys = kb:_letterKeys()
            local tx, ex = keys.t, keys.o
            check(math.abs(keys.g.x - select(1, middle(key("g")))) < 1, mode .. ": swipe typing knows the bent keys")
            UIManager:sendEvent(Event:new("Gesture", { ges = "swipe", direction = "east", distance = 300, pos = Geom:new{ x = math.floor(tx.x), y = math.floor(tx.y), w = 0, h = 0 },
                end_pos = Geom:new{ x = math.floor(ex.x), y = math.floor(ex.y), w = 0, h = 0 }, time = time.now() }))
            check(words, mode .. ": a swipe from letter to letter is a word")
        end
        UIManager:close(dialog) dialog:onCloseKeyboard()
    end)
    add(function() -- another keyboard, later: the same shape
        dialog = require("ui/widget/inputdialog"):new{ title = mode, input = "", buttons = { { { text = "OK", id = "close", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end)
    add(function()
        kb = KbdPlace.keyboard
        UIManager:forceRePaint()
        local same = kb.bent ~= nil
        for i, r in ipairs(kb.bent and kb.bent.rects or {}) do same = same and picture[i] == r.x .. "," .. r.y end
        check(same, mode .. ": the shape is kept")
        check(BendKeys.shaped(), mode .. ": there is something to undo")
        BendKeys.change(BendKeys.undo) check(kb.bent and #kb.bent.bend.pulls == 2, mode .. ": undone")
        UIManager:forceRePaint()
        -- a lens: what lies between the two fingers gets larger, around their middle
        local hx, hy = middle(key("h")) local wide = key("h").dimen.w
        local half = math.max(wide * 0.45, 18 * dp) -- more than a trembling finger
        pull({ { hx - half, hy }, { hx + half, hy } }, { { hx - half * 5 / 3, hy }, { hx + half * 5 / 3, hy } })
        UIManager:forceRePaint() shot(mode .. "-7-lens")
        local nx, ny = middle(key("h"))
        check(key("h").dimen.w > wide * 1.1 and math.abs(nx - hx) < 3 and math.abs(ny - hy) < 3, mode .. ": under the lens larger, in its place: " .. wide .. " to " .. key("h").dimen.w .. ", " .. nx - hx .. " " .. ny - hy)
        check(overlaps() == 0, mode .. ": under a lens no two keys touch")
        if mode == "docked" then local near, dots = crowded() check(near == 0 and dots > 5, "docked: " .. near .. " pixels of letters too near to one of " .. dots .. " dots") end
        BendKeys.change(BendKeys.undo) UIManager:forceRePaint()
        -- as small as a letter can be read, not smaller
        local ax, ay = middle(key("a")) local gx, gy = middle(key("g"))
        if (ax - gx) ^ 2 + (ay - gy) ^ 2 < (3 * key("a").dimen.w) ^ 2 then -- neighbours on this page: the letter that lies farthest away
            for c in ("bcdefghijklmnopqrstuvwxyz"):gmatch(".") do
                local k = key(c)
                if k then local x, y = middle(k) if (ax - x) ^ 2 + (ay - y) ^ 2 > (ax - gx) ^ 2 + (ay - gy) ^ 2 then gx, gy = x, y end end
            end
        end
        pull({ { ax, ay }, { gx, gy } }, { { (ax + gx) / 2 - 1, (ay + gy) / 2 }, { (ax + gx) / 2 + 1, (ay + gy) / 2 } })
        UIManager:forceRePaint() shot(mode .. "-6-tight")
        local least = 1e9
        for _, r in ipairs(kb.bent.rects) do least = math.min(least, r.w, r.h) end
        local z = kb.bent.size
        check(least / z >= math.floor(9 * dp) - 3 / z and least / z < 20 * dp, mode .. ": the bend stops at the smallest letter: " .. least / z / dp .. " dp")
        check(overlaps() == 0, mode .. ": still no two keys touch")
        check(z < 1, mode .. ": then the whole keyboard gets smaller: " .. z)
        local wide = function() local a, b = 1e9, 0 for _, r in ipairs(kb.bent.rects) do a, b = math.min(a, r.x), math.max(b, r.x + r.w) end return b - a end
        local closed = wide()
        -- nothing is left to paint after the fingers: the picture is that of a screen painted anew
        local function same(a, b) return a.stride * a.h == b.stride * b.h and require("ffi").string(a.data, a.stride * a.h) == require("ffi").string(b.data, b.stride * b.h) end
        local was = Screen.bb:copy()
        UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        check(same(was, Screen.bb), mode .. ": the picture after the fingers left is complete")
        was:free()
        ax, ay = middle(key("f")) gx, gy = middle(key("j"))
        local mx, half = (ax + gx) / 2, math.max(math.abs(gx - ax) / 2, 9 * dp)
        pull({ { mx - half, ay }, { mx + half, ay } }, { { mx - half - 10 * dp, ay }, { mx + half + 10 * dp, ay } })
        UIManager:forceRePaint() shot(mode .. "-8-opened")
        check(wide() > closed and overlaps() == 0, mode .. ": opened it gets larger again: " .. z .. " to " .. kb.bent.size)
        BendKeys.change(BendKeys.undo) check(math.abs(kb.bent.size - z) < 1e-9, mode .. ": undone, as small as before")
        BendKeys.change(BendKeys.flat)
    end)
    add(function()
        check(not kb.bent, mode .. ": and flat again")
        BendKeys.change(BendKeys.undo) check(kb.bent ~= nil, mode .. ": flat can be taken back too") BendKeys.change(BendKeys.flat)
        UIManager:close(dialog) dialog:onCloseKeyboard()
    end)
end
local i = 0
local function step()
    i = i + 1
    kb = KbdPlace.keyboard
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(0.3, step) else log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end
end
step()
