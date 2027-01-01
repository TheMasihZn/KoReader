-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A picture of a simulation paints its own window and no other one (functions/ownUpdates.function).
dofile(DIR .. "/pre.lua")
require("apps/kos/scaling").install(require("device"))
local UIManager, Screen = require("ui/uimanager"), require("device").screen
local Registry, Windows = require("apps/kos/appregistry"), require("apps/kos/windows")
local Geom, BB, ffi = require("ui/geometry"), require("ffi/blitbuffer"), require("ffi")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local time = require("ui/time")
local function run(seconds) -- the loop of UniOS, without a finger
    local till = time.now() + time.s(seconds)
    while time.now() < till do
        local wait = UIManager:_checkTasks()
        UIManager:_repaint()
        local gap = wait and wait - time.now() or time.ms(5)
        if gap > 0 then require("ffi/util").usleep(math.min(gap, 5000)) end
    end
end
rawset(Screen, "_render", function() end) -- this computer's screen; the picture in memory is looked at
local SimWindow = require("apps/kos/simwindow")
local frames, open_, sim = 0, SimWindow.open, nil
SimWindow.open = function(o)
    local advance = o.advance
    o.advance = function(...) frames = frames + 1 return advance(...) end
    sim = open_(o)
    return sim
end
local function pane(id) for _i, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id then return w.moved_to or w end end end
local function pixels() return ffi.string(Screen.bb.data, tonumber(Screen.bb.stride) * Screen.bb.h) end
local function places(a, b)
    local pa, pb, d, first = ffi.cast("uint8_t *", a), ffi.cast("uint8_t *", b), 0, nil
    for i = 0, #a - 1 do if pa[i] ~= pb[i] then d = d + 1 first = first or i end end
    local stride = tonumber(Screen.bb.stride)
    return d, first and ("%d,%d"):format(first % stride / 4, first / stride) or ""
end
local counts, hooked = {}, {}
local function hook(w, name)
    if hooked[w] then return end
    hooked[w] = true
    local paint = w.paintTo
    w.paintTo = function(...) counts[name] = (counts[name] or 0) + 1 return paint(...) end
end
local function look(w, text, depth)
    if type(w) ~= "table" or depth > 14 then return end
    if w.text == text and w.callback then return w end
    for i = 1, #w do local hit = look(w[i], text, depth + 1) if hit then return hit end end
end
--- Plays for a moment and says what was painted; then the picture must be the one that painting everything gives.
local function play(what, extra, behind) -- behind: under the keys of a keyboard, where the keyboard has to be painted again
    for i, e in ipairs(UIManager._window_stack) do hook(e.widget, "stack " .. i .. " " .. tostring(e.widget.name or e.widget.id or e.widget.title or (e.widget.toast and "toast") or "?")) end
    for _i, w in ipairs(Windows.list) do hook(w.moved_to or w, Windows.displayTitle(w)) end
    local button = look(sim, "Play", 0)
    if button then button.callback() end
    run(0.6)
    local Font = require("apps/kos/iconfont")
    for _i = 1, 100 do if Font.running then run(0.2) end end -- the device's own icon font, made once after a new version, paints everything once
    counts, frames = {}, 0
    local clock = os.clock()
    run(1)
    clock = (os.clock() - clock) * 1000 / math.max(1, frames)
    local seen, others = {}, 0
    for name, c in pairs(counts) do seen[#seen + 1] = name .. " " .. c if name ~= Windows.displayTitle(sim) and not name:find("^stack") then others = others + c end end
    table.sort(seen)
    log(what .. ":", frames, ("frames, %.1f ms of work each;"):format(clock), #seen > 0 and table.concat(seen, ", ") or "nothing but the picture")
    check(frames > 15, what .. ": it runs, " .. frames)
    check(behind or others <= 1, what .. ": other windows painted " .. others .. " times") -- once: the full minute
    look(sim, "Pause", 0).callback()
    run(0.1)
    local second = tonumber(os.date("%S"))
    if second > 57 or second < 2 then run(5) end -- the clock may not go on between the two pictures; its timer can be a second late
    local own = pixels()
    UIManager:setDirty("all", "ui") UIManager:forceRePaint()
    local d, where = places(own, pixels())
    check(d == 0, what .. ": " .. d .. " bytes other than after painting everything, from " .. where)
    if extra then extra() end
end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function open(place, a, b)
    for _i, w in ipairs({ unpack(Windows.list) }) do w:close(true) end
    os.remove(require("datastorage"):getSettingsDir() .. "/simulations/pendulums")
    for _i, id in ipairs{ a, b } do Registry:launch(Registry.app(id), { split = { place = place } }) run(0.3) end
end
local list = {
    function() open("tile", "icons", "pendulums") shot("tile") play("side by side") end,
    function() open("float", "icons", "pendulums") shot("float") play("the simulation over Holy Cart") end,
    function() open("float", "pendulums", "icons") shot("under") play("Holy Cart over the simulation") end,
    function()
        open("tile", "icons", "pendulums")
        local r = sim.rect
        local note = require("ui/widget/widget"):new{ name = "note", dimen = Geom:new{ x = r.x + 40, y = r.y + 60, w = 80, h = 80 },
            paintTo = function(_self, bb) bb:paintRect(r.x + 40, r.y + 60, 80, 80, BB.COLOR_BLACK) end }
        UIManager:show(note)
        play("something small on the simulation")
        UIManager:close(note)
    end,
    function() -- a mark and the stick's pointer lie over the simulation and keep what is under them
        open("tile", "icons", "pendulums")
        local Marks, Pointer = require("apps/kos/screenmarks"), require("apps/kos/pointer")
        require("apps/kos/thumbinput").install()
        Pointer.SHOWN = 60
        local r = sim.rect
        local function mark(x, y) Marks.set("test", { x = x, y = y, w = 60, h = 60, paint = function(bb, m) bb:paintRect(m.x, m.y, 60, 60, BB.COLOR_BLACK) end }) end
        local function dark(x, y) local c = Screen.bb:getPixel(x, y):getColor8() return c.a < 8 end
        local x, y = math.floor(r.x + r.w / 2), math.floor(r.y + r.h / 2)
        mark(x, y)
        UIManager:forceRePaint()
        play("a mark on the simulation", function() check(dark(x + 30, y + 30), "the mark is still there") end)
        Pointer.moveTo(x + 20, y + 20) -- over the mark: one keeps a piece of the other
        play("the pointer on the mark", function() check(Pointer.rect() ~= nil, "the pointer is still there") shot("pointer") end)
        look(sim, "Play", 0).callback()
        for j = 1, 12 do Pointer.moveTo(x - 20 * j, y + 6 * j) mark(x - 11 * j, y - 7 * j) run(0.05) end
        play("after both have moved")
        Marks.clear("test") Pointer.hide()
        run(0.1)
        play("after both have gone", function() check(not Pointer.rect(), "the pointer is gone") shot("gone") end)
    end,
    function() -- a menu and a message that lie over the simulation
        open("tile", "icons", "pendulums")
        local r = sim.rect
        local menu = require("ui/widget/buttondialog"):new{ title = "Menu", buttons = { { { text = "One", callback = function() end } }, { { text = "Two", callback = function() end } } } }
        UIManager:show(menu)
        run(0.2)
        local paints, paint = 0, menu.paintTo
        menu.paintTo = function(...) paints = paints + 1 return paint(...) end
        play("an open menu", function() shot("menu") end)
        check(paints <= 6, "the menu was painted " .. paints .. " times")
        log("menu painted", paints, "over", r.w, r.h)
        UIManager:close(menu)
    end,
    function() -- a simulation plays behind the keyboard's glass keys
        local KbdPlace, KeyBlur, Rest = require("apps/kos/kbdplace"), require("apps/kos/keyblur"), require("apps/kos/restkeyboard")
        G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
        for _i, mode in ipairs{ "split", "floating", "reach" } do for _j, blur in ipairs{ "on", "off", "lens" } do
            G_reader_settings:saveSetting("kos_keyboard_open", true)
            G_reader_settings:saveSetting("kos_blur", blur ~= "off")
            require("apps/kos/lensview").setEnabled(blur == "lens")
            KbdPlace.setMode(mode)
            open("tile", "icons", "pendulums")
            Rest.update() run(0.3)
            local what = "behind the keys, " .. mode .. ", blur " .. blur
            local keyboard = KbdPlace.keyboard
            check(keyboard and keyboard.visible and keyboard.glass, what .. ": a glass keyboard is there")
            shot("keys-" .. mode .. "-" .. blur)
            play(what, nil, true)
            shot("keys-" .. mode .. "-" .. blur)
        end end
        G_reader_settings:saveSetting("kos_blur", true)
        require("apps/kos/lensview").setEnabled(false)
        G_reader_settings:saveSetting("kos_keyboard_open", false)
        KbdPlace.setMode("docked")
        Rest.update() run(0.3)
    end,
    function() -- the clock: only the bar
        for _i, w in ipairs({ unpack(Windows.list) }) do w:close(true) end
        Registry:launch(Registry.app("icons"), { split = { place = "float" } })
        run(0.3)
        local Taskbar = require("apps/kos/wintaskbar")
        for i, e in ipairs(UIManager._window_stack) do hook(e.widget, "stack " .. i) end
        for _i, w in ipairs(Windows.list) do hook(w.moved_to or w, "window") end
        Taskbar.repaint() run(0.2)
        counts = {}
        for _j = 1, 3 do Taskbar.repaint() run(0.1) end
        for name, c in pairs(counts) do log("clock:", name, c) end
        check(not next(counts), "the clock paints no window")
    end,
    function() -- the next minute reaches the screen, whatever lies over the bar's page
        local Taskbar, date = require("apps/kos/wintaskbar"), os.date
        for j, c in ipairs{ { "tile", "icons", "pendulums" }, { "float", "icons", "pendulums" }, { "float", "pendulums", "icons" } } do
            open(unpack(c))
            UIManager:setDirty("all", "ui") run(0.2)
            local before = pixels()
            local now = os.time() + 60 * 11
            os.date = function(f, at) return date(f, (not at or math.abs(at - os.time()) < 2) and now or at) end -- only what the clock asks: the dates of files stay, and no real minute ends in between
            Taskbar.repaint() run(0.2)
            local own = pixels()
            UIManager:setDirty("all", "ui") UIManager:forceRePaint()
            local moved, d, where = places(before, own), places(own, pixels())
            if d > 0 then -- both pictures, to be looked at
                Screen:shot(OUT .. "/ownupdate-all.png")
                ffi.copy(Screen.bb.data, own, #own)
                Screen:shot(OUT .. "/ownupdate-own.png")
            end
            os.date = date
            check(moved > 0, "case " .. j .. ": the clock goes on")
            check(d == 0, "case " .. j .. ": the clock is " .. d .. " bytes other than after painting everything, from " .. tostring(where))
        end
    end,
}
local i = 0
local function go()
    i = i + 1
    if not list[i] then
        log(("%d checks, %d failed"):format(n, failed))
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(list[i], debug.traceback)
    check(ok, tostring(err))
    UIManager:scheduleIn(0.3, go)
end
UIManager:scheduleIn(1, go)
UIManager:run()
