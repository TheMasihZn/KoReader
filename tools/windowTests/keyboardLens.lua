-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What the split or floating keyboard covers is shown bent beside it, and touches there reach the window under it.
dofile(DIR .. "/pre.lua")
local UIManager, Event, Geom = require("ui/uimanager"), require("ui/event"), require("ui/geometry")
local Screen, time = require("device").screen, require("ui/time")
local KbdPlace, LensView = require("apps/kos/kbdplace"), require("apps/kos/lensview")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function gesture(kind, pos, more)
    local ges = { ges = kind, pos = Geom:new{ x = pos[1], y = pos[2], w = 0, h = 0 }, time = time.now() }
    for k, v in pairs(more or {}) do ges[k] = v end
    UIManager:sendEvent(Event:new("Gesture", ges))
end
local function grab(r)
    local bb = require("ffi/blitbuffer").new(r.w, r.h, Screen.bb:getType())
    bb:setInverse(Screen.bb:getInverse())
    bb:blitFrom(Screen.bb, 0, 0, r.x, r.y, r.w, r.h)
    return bb
end
local function different(bb, r) -- how many of the pixels of r on the screen are no longer those of bb
    local ffi, count = require("ffi"), 0
    local a = ffi.cast("uint32_t*", bb.data)
    local s = ffi.cast("uint32_t*", Screen.bb.data)
    local st = tonumber(Screen.bb.stride) / 4
    for y = 0, r.h - 1 do for x = 0, r.w - 1 do
        if bit.band(a[y * r.w + x], 0xFFFFFF) ~= bit.band(s[(r.y + y) * st + r.x + x], 0xFFFFFF) then count = count + 1 end
    end end
    return count
end
os.execute("mkdir -p " .. OUT .. "/books; for i in $(seq 1 400); do echo \"Line $i of a long book, with enough words that it wraps at the edge of the page and shows its width.\"; done > " .. OUT .. "/books/lens.txt")
G_reader_settings:saveSetting("keyboard_mode", "split")
G_reader_settings:saveSetting("keyboard_lens", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- this computer has real keys

local whole, before, dialog, keyboard, got, home
local steps = {
    function() require("apps/filemanager/filemanager").instance:openFile(OUT .. "/books/lens.txt") end,
    function() end, function() end,
    function()
        whole = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
        before = grab(whole)
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() end,
    function()
        keyboard = KbdPlace.keyboard
        local map = LensView.active()
        check(map and map.kind == "strip", "split: straight and small in the gap, joined to the page")
        if not map then
            local bb = Screen.bb
            log("DBG", tostring(LensView.installed), tostring(LensView.key), tostring(LensView.full_key), bb:getRotation(), bb:getInverse(), tostring(bb:getType()), tostring(keyboard and keyboard.visible), KbdPlace.mode(), tostring(keyboard and keyboard.placement_rect and keyboard.placement_rect.y))
        end
        if not map then return end
        shot("split")
        -- the untouched picture is what the screen showed before, except where the dialog lies
        local s = map.source
        local d = dialog.dialog_frame.dimen
        if d.y + d.h <= s.y then
            local same = true
            for _, x in ipairs{ 10, math.floor(s.w / 3), s.w - 20 } do for y = 5, s.h - 5, 40 do
                local a, b = LensView.clean:getPixel(x, y), before:getPixel(s.x + x, s.y + y)
                if a:getR() ~= b:getR() then same = false end
            end end
            check(same, "the picture under the keyboard is kept untouched")
        end
        -- touches in the gap
        got = nil
        local handle = dialog.handleEvent
        dialog.handleEvent = function(self, event)
            if event.handler == "onGesture" then got = event.args[1] return true end
            return handle(self, event)
        end
        local b = map.bounds
        local m = KbdPlace.get().gap
        local x, y = m.x + 3, m.y + math.floor(m.h / 2)
        gesture("tap", { x, y })
        local sx, sy = map:toSource(x, y)
        check(got and got.pos.x == math.floor(sx) and got.pos.y == math.floor(sy), "a touch in the gap reaches the window under it at the real place")
        check(got and got.pos.x < s.x + math.max(40, 4 * s.w / m.w), "the left edge of the gap is the left edge of the screen")
        gesture("pan", { x + 30, y - 20 }, { start_pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, relative = { x = 30, y = -20 }, distance = 36, direction = "northeast" })
        check(got.relative.x >= math.floor(30 / m.w * s.w) - 2 and got.relative.y <= -18, "a drag there has the real length: " .. got.relative.x)
        got = nil
        dialog.handleEvent = nil
        -- a pointer that goes straight down from the page into the gap
        local px, py, longest
        local ox, oy = LensView.toScreen(s.x + 30, s.y - 1)
        check(ox == s.x + 30 and oy == s.y - 1, "above the keyboard nothing has moved")
        for at = s.y, s.y + s.h - 1, 0.1 do
            local ax, ay = LensView.toScreen(s.x + math.floor(s.w / 9), at)
            if px then longest = math.max(longest or 0, math.sqrt((ax - px) ^ 2 + (ay - py) ^ 2)) end
            px, py = ax, ay
        end
        check(px > m.x and py < m.y + m.h, "the pointer ends in the gap")
        check(longest < 6, "it moves on there evenly: " .. longest)
        -- only the keyboard is painted again: the bent picture stays as it is
        local held = grab(b)
        UIManager:setDirty(keyboard, "ui")
        UIManager:forceRePaint()
        check(different(held, b) == 0, "painting only the keyboard leaves the bent picture alone")
        -- something under it changes
        UIManager:setDirty("all", "ui")
        UIManager:forceRePaint()
        check(different(held, b) == 0, "painting everything gives the same bent picture")
        -- one window under it changes: only the small picture follows
        local painted = 0
        local paint = keyboard.paintTo
        keyboard.paintTo = function(...) painted = painted + 1 return paint(...) end
        local seam = math.ceil(map.n) -- there the picture narrows
        local half = Geom:new{ x = 0, y = m.y + seam, w = m.x, h = m.h - seam }
        local keys = grab(half)
        check(LensView.takes(Geom:new{ x = 0, y = s.y + 10, w = 50, h = 50 }), "what changes under the keyboard can be shown by itself")
        check(not LensView.takes(Geom:new{ x = 0, y = 0, w = 50, h = 50 }), "what changes above it needs no lens")
        local was = LensView.clean:copy()
        local seen = LensView.take(function(clean) clean:invertRect(0, 0, clean:getWidth(), clean:getHeight()) end)
        check(different(held, b) > m.w * m.h / 2, "the small picture follows")
        check(painted == (keyboard.glass and 1 or 0), "only the keyboard is painted for it, no other window")
        check(seen.x <= m.x and seen.y <= m.y and seen.x + seen.w >= m.x + m.w, "the whole small picture is refreshed")
        LensView.take(function(clean) clean:blitFrom(was, 0, 0, 0, 0, was:getWidth(), was:getHeight()) end)
        check(different(held, b) == 0, "and back")
        was:free() keys:free() keyboard.paintTo = nil
        held:free()
        -- the keyboard gives up its uppermost rows: the page and the small picture are joined there
        local a = LensView.toScreen(s.x + 30, s.y)
        check(math.abs(a - s.x - 30) < 4, "the page's last row meets the picture's first: " .. a)
        local low = s.y + math.floor(map.n) - 2
        check(keyboard.glass or Screen.bb:getPixel(s.x + 3, low):getR() == Screen.bb:getPixel(s.x + 40, low):getR(), "beside the narrowing picture: the keyboard's ground")
        KbdPlace.setMode("apart")
    end,
    function() end,
    function()
        local map, h = LensView.active(), KbdPlace.get().halves
        check(map and map.kind == "strip", "apart, not moved yet: straight and small between them")
        local L, R = Geom:new(h.left), Geom:new(h.right) -- the right half goes up, as if dragged
        R.y = math.max(0, R.y - math.floor(R.h * 0.8))
        KbdPlace.saveApart(L, R, Screen:getWidth(), Screen:getHeight())
        KbdPlace.setMode("split")
        KbdPlace.setMode("apart")
    end,
    function() end,
    function()
        local place, map = KbdPlace.get(), LensView.active()
        check(place.mode == "apart" and place.halves ~= nil, "the halves stand apart")
        check(map and map.kind == "gap", "apart: straight beside both halves")
        if map then
            for i, k in ipairs{ place.halves.left, place.halves.right } do
                local x, y = LensView.toScreen(k.x + math.floor(k.w / 3), k.y + math.floor(k.h / 3))
                check(x < k.x or y < k.y or x >= k.x + k.w or y >= k.y + k.h, "what half " .. i .. " covers is seen beside it")
                check(math.abs(y - k.y - math.floor(k.h / 3)) < 1.01, "in the same row")
            end
        end
        shot("apart")
        KbdPlace.setMode("floating")
    end,
    function() end,
    function()
        keyboard = KbdPlace.keyboard
        local map = LensView.active()
        check(map and map.kind == "gap" and map.shape, "floating: straight beside the keyboard")
        if not map then return end
        do
            local k = map.shape
            local x, y = LensView.toScreen(k.x + math.floor(k.w / 3), k.y + math.floor(k.h / 3))
            check((x < k.x or x >= k.x + k.w) and math.abs(y - k.y - math.floor(k.h / 3)) < 1.01, "what it covers is seen beside it, in the same row")
            check(LensView.toScreen(k.x + 5, k.y - 5) == k.x + 5, "above it nothing changes")
            LensView.setBends(true)
            UIManager:forceRePaint()
            check(LensView.active().kind == "hole", "the setting for the bent form")
            shot("floatingBent")
            LensView.setBends(false)
            UIManager:forceRePaint()
            map = LensView.active()
            check(map.kind == "gap", "and straight again")
        end
        shot("floating")
        check(map.shape.y >= 0 and map.shape.y + map.shape.h <= Screen:getHeight(), "the keyboard is on the screen")
        -- drag the keyboard over the screen, as its handle does
        local spent, count = 0, 0
        for i = 1, 12 do
            local t = time.now()
            keyboard:_dragTo{ relative = { x = -i * 8, y = -i * 20 } }
            UIManager:forceRePaint()
            spent, count = spent + time.to_ms(time.now() - t), count + 1
        end
        log(string.format("dragging: %.0f ms per picture, everything included", spent / count))
        local moved = LensView.active()
        check(moved.shape.y == keyboard.placement_rect.y, "the picture follows the keyboard")
        shot("dragging")
        keyboard:_dragEnd()
    end,
    function() end,
    function()
        shot("dropped")
        local d, map = dialog.dialog_frame.dimen, LensView.active()
        local O = require("apps/kos/overlap")
        local room = math.max(map.shape.y, Screen:getHeight() - map.shape.y - map.shape.h) >= d.h
        check(not room or not O.touch(d, map.shape), "the keyboard pushes the dialog aside")
        check(not room or not O.touch(d, map.bounds), "the dialog stays straight")
        local t = time.now()
        for _ = 1, 10 do UIManager:setDirty("all", "ui") UIManager:forceRePaint() end
        log(string.format("floating, still: %.0f ms per picture, everything included", time.to_ms(time.now() - t) / 10))
        LensView.setEnabled(false)
        for _ = 1, 2 do UIManager:setDirty("all", "ui") UIManager:forceRePaint() end
        t = time.now()
        for _ = 1, 10 do UIManager:setDirty("all", "ui") UIManager:forceRePaint() end
        log(string.format("the same without bending: %.0f ms", time.to_ms(time.now() - t) / 10))
        check(LensView.active() == nil, "switched off: nothing bent")
        LensView.setEnabled(true)
        KbdPlace.setMode("reach")
    end,
    function() end,
    function() check(LensView.active(), "reach: shown too") shot("reach") KbdPlace.setMode("docked") end,
    function() end,
    function() check(LensView.active() == nil, "docked: nothing bent") KbdPlace.setMode("split") end,
    function() end,
    function() check(LensView.active(), "split again") UIManager:close(dialog) end,
    function() end, function() end,
    function()
        check(LensView.clean == nil and not LensView.bent, "closed: everything given back")
        local left = different(before, whole)
        check(left < whole.w * whole.h * 0.002, "the page looks as before: " .. left .. " pixels differ")
        shot("closed")
        -- on Home every program keeps its place, so what the keyboard covers there is shown beside it
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end,
    function() end, function() end,
    function()
        KbdPlace.setMode("floating")
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() end,
    function()
        shot("desktop")
        check(KbdPlace.get().visible and LensView.active(), "Home keeps its places, so what the keys cover is shown beside them")
        local k = KbdPlace.get().rect
        local d = dialog.dialog_frame.dimen
        check(math.max(k.y, Screen:getHeight() - k.y - k.h) < d.h or not require("apps/kos/overlap").touch(d, k), "a dialog that opens is not covered")
        for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "kos_desktop" then home = w.widget end end
        home.flows_around = true -- as a page that makes room for the keys by itself
        UIManager:setDirty("all", "ui")
    end,
    function() end,
    function()
        check(KbdPlace.get().visible and not LensView.active() and not LensView.bent, "a page that flows around the keys is not bent")
        home.flows_around = nil
        UIManager:setDirty("all", "ui")
    end,
    function() end,
    function() check(LensView.active(), "and is bent again when it no longer does") end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step " .. i, err) end
    UIManager:scheduleIn(0.4, step)
end
step()
