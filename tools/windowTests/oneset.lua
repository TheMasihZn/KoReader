-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The controls that open beside Back (apps/kos/focusring.lua) lie beside the keyboard in every shape of it and for every
-- hand, never over its keys, and Home leaves out its own while they are there. DOCK=1: strips as on Android.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_blur", false) -- below, the keyboard is painted once more over itself: glass would show its own keys
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager, Device = require("ui/uimanager"), require("device")
Device.hasKeys = function() return true end
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Focus, Ring, Rest, KbdPlace = require("apps/kos/ui/focus"), require("apps/kos/focusring"), require("apps/kos/restkeyboard"), require("apps/kos/kbdplace")
if os.getenv("DOCK") then
    local Dock, Taskbar, is = require("ui/dock"), require("apps/kos/wintaskbar"), Device.isAndroid
    Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
    require("apps/kos/scaling").install(Device)
    Dock.install()
    Taskbar.hosted = true
    Dock.setReserve(Taskbar.height())
end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint(); (Screen.full_bb or Screen.bb):writePNG(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function home() for _, e in ipairs(UIManager._window_stack) do if e.widget.name == "kos_desktop" then return e.widget end end end
local function own() local c = 0 for _, h in ipairs(home().hits) do if h.control then c = c + 1 end end return c end
local function meets(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end
local steps = { function() UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end, function() end }
local function add(f) steps[#steps + 1] = f end
local function look(what, on_home)
    add(function()
        UIManager:forceRePaint()
        check(Rest.isUp(), what .. ": the keyboard is open")
        if on_home then
            check(own() >= 3, what .. ": Home has its controls")
            local c = 0
            for _, h in ipairs(home().hits) do if h.control == "settings" or h.app and h.app.id == "settings" then c = c + 1 end end
            check(c == 1, what .. ": Settings is there once: " .. c)
        end
        Ring.open(Screen:getWidth() * (Focus.hand() == "left" and 0.2 or 0.8), Screen:getHeight())
    end)
    add(function()
        UIManager:forceRePaint()
        local w = Ring.window
        check(w, what .. ": open") if not w then return end
        local place = KbdPlace.get()
        local keys = place.mode == "apart" and { place.halves.left, place.halves.right } or { place.rect }
        for _, k in ipairs(keys) do check(not meets(w.region, k), what .. ": not over the keys: " .. tostring(w.region) .. " " .. k.x .. "," .. k.y .. " " .. k.w .. "x" .. k.h) end
        local stick = KbdPlace.keyboard.stick_rect or KbdPlace.keyboard.stick and KbdPlace.keyboard.stick.dimen
        if stick then check(not meets(w.region, stick), what .. ": not over the nipple") end
        local c, whole = 0, Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
        for _, h in ipairs(w.hits) do if h.control then c = c + 1 check(whole:contains(Geom:new(h)), what .. ": on the screen") end end
        local settings for _, h in ipairs(w.hits) do settings = settings or h.control == "settings" end
        check(settings, what .. ": Settings is among them")
        check(c >= 4, what .. ": " .. c .. " controls")
        if on_home then check(own() == 0, what .. ": one set on the screen, Home still shows " .. own()) end
        shot(what:gsub(" ", "-"))
        -- the keys are really on the screen, as when they are painted now
        local bb, seen, other = Screen.full_bb or Screen.bb, {}, 0
        local function each(f) for _, k in ipairs(keys) do for y = k.y, math.min(bb:getHeight(), k.y + k.h) - 1, 3 do for x = k.x, math.min(bb:getWidth(), k.x + k.w) - 1, 3 do f(y * bb:getWidth() + x, bb:getPixel(x, y):getColor8().a) end end end end
        each(function(i, v) seen[i] = v end)
        for _, e in ipairs(UIManager._window_stack) do if e.widget == KbdPlace.keyboard then e.widget:paintTo(Screen.bb, e.x, e.y) end end
        each(function(i, v) if math.abs(v - seen[i]) > 8 then other = other + 1 end end)
        check(other < 400, what .. ": the keys are painted, " .. other .. " places differ")
        Ring.close()
    end)
    add(function()
        UIManager:forceRePaint()
        check(not Ring.window and Rest.isUp(), what .. ": closed, the keyboard is still there")
        if on_home then check(own() >= 3, what .. ": Home has its controls again") end
    end)
end
for _, hand in ipairs{ "right", "left", "both" } do
    for _, mode in ipairs{ "docked", "split", "apart", "floating", "reach" } do
        add(function() Focus.setHand(hand) KbdPlace.setMode(mode) end)
        add(function() end)
        look(hand .. " " .. mode, true)
    end
end
add(function() Focus.setHand("right") KbdPlace.setMode("split") UIManager:broadcastEvent(Event:new("KosOpenApp", "settings")) end)
add(function() end)
look("program", false)
local i = 0
local function step() i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, err) end
    UIManager:scheduleIn(0.15, step) end
step()
