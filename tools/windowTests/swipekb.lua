-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- With the keyboard open, a swipe on the page turns the page; only one that begins on a letter writes a word.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager = require("ui/uimanager")
local Device = require("device")
Device.hasKeys = function() return true end
local Screen, Dock = Device.screen, require("ui/dock")
local is = Device.isAndroid
Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
G_reader_settings:saveSetting("kos_ui_scale", 170)
require("apps/kos/scaling").install(Device)
Dock.install()
local Taskbar = require("apps/kos/wintaskbar") Taskbar.hosted = true Dock.setReserve(Taskbar.height())
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local Event, Geom = require("ui/event"), require("ui/geometry")
local function swipe(x, y, x2, y2) UIManager:sendEvent(Event:new("Gesture", { ges = "swipe", direction = x2 < x and "west" or "east", distance = math.abs(x2 - x),
    pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, end_pos = Geom:new{ x = math.floor(x2), y = math.floor(y2), w = 0, h = 0 }, time = require("ui/time").now() })) end
local function keyboard() for _, w in ipairs(UIManager._window_stack) do if w.widget.is_keyboard then return w.widget end end end
local long, words
local steps = {
    function() require("apps/kos/startpage").go() end,
    function() long = require("apps/kos/appwindow"):open{ title = "Long", build = function(_, w)
        return require("ui/widget/textboxwidget"):new{ text = ("line\n"):rep(120), face = require("ui/font"):getFace("cfont", 18), width = w } end } end,
    function() end,
    function()
        local kb, s = keyboard(), long._scroller
        check(kb and kb.resting, "the keyboard is open without a field") check(s ~= nil, "the window is longer than its place")
        if kb and s then
            kb._wordModel = function() words = (words or 0) + 1 end -- asked only for a word
            local d = s.dimen
            swipe(d.x + d.w * 0.8, d.y + d.h / 2, d.x + d.w * 0.2, d.y + d.h / 2)
            check(s._scroll_offset_y > 0, "a swipe on the page turns it: " .. tostring(s._scroll_offset_y)) check(words == nil, "and writes nothing")
            local at, keys = s._scroll_offset_y, kb:_letterKeys()
            swipe(keys.t.x, keys.t.y, keys.e.x, keys.e.y)
            check(words == 1, "a swipe from letter to letter is a word")
            -- a word with corners, drawn quickly: the finger's own events, named by the detector itself
            local told, D = nil, Device.input.gesture_detector
            local model = kb._wordModel
            kb._wordModel = function() told = true end
            local stamp, points = require("ui/time").now(), { "h", "e", "l", "o" }
            local tev = { slot = 0 } -- the detector keeps this one table
            local function finger(x, y, id)
                stamp = stamp + require("ui/time").ms(20)
                tev.id, tev.x, tev.y, tev.timev = id, math.floor(x), math.floor(y), stamp
                for _, g in ipairs(D:feedEvent({ tev })) do UIManager:sendEvent(Event:new("Gesture", g)) end
            end
            for i = 1, #points - 1 do
                local a, b = keys[points[i]], keys[points[i + 1]]
                for j = 0, 7 do finger(a.x + (b.x - a.x) * j / 7, a.y + (b.y - a.y) * j / 7, 1) end
            end
            finger(keys.o.x, keys.o.y, -1)
            check(told, "a quick stroke with corners is a word too")
            kb._wordModel = model check(s._scroll_offset_y == at, "and the page stays")
        end
        local held
        for _, row in ipairs(kb.layout) do for _, k in ipairs(row) do if k.key == "e" then held = k end end end
        kb.activateInlineAlternates = nil -- the window with the other forms of a letter, as where the keys can't show them
        local ok, err = pcall(held.hold_callback)
        check(ok, "held, a letter shows its other forms: " .. tostring(err))
        if ok then
            local page, pop = Screen.full_bb or Screen.bb, UIManager:getTopmostVisibleWidget()
            local function light() local sum, d = 0, pop.dimen for i = 1, 99 do for j = 1, 99 do sum = sum + page:getPixel(d.x + math.floor(d.w * i / 100), math.min(page:getHeight() - 1, d.y + math.floor(d.h * j / 100))):getColorRGB32().g end end return sum end
            local before = light()
            UIManager:forceRePaint()
            local d, k = pop.dimen, held.dimen
            check(d.y + d.h <= page:getHeight() and d.y >= 0 and d.x >= 0 and d.x + d.w <= page:getWidth(), "the window lies on the screen: " .. d.x .. " " .. d.y .. " " .. d.w .. " " .. d.h)
            check(d.x <= k.x + k.w / 2 and d.x + d.w >= k.x + k.w / 2 and d.y <= k.y + k.h / 2 and d.y + d.h >= k.y + k.h / 2, "over its letter: " .. k.x .. " " .. k.y)
            check(light() ~= before, "and is seen")
            if os.getenv("SHOT") then local bb = Screen.bb Screen.bb = page Screen:shot(os.getenv("SHOT")) Screen.bb = bb end
            UIManager:close(pop)
        end
    end,
}
local KbdPlace = require("apps/kos/kbdplace")
for _, mode in ipairs{ "floating", "split", "reach", "docked" } do
    steps[#steps + 1] = function() KbdPlace.setMode(mode) end
    steps[#steps + 1] = function()
        local kb = keyboard()
        check(kb and KbdPlace.mode() == mode, "the keyboard goes to: " .. mode)
        if not kb then return end
        kb._wordModel = function() words = (words or 0) + 1 end
        local was, keys = words or 0, kb:_letterKeys()
        check(keys.t and keys.e, mode .. " has its letters")
        if keys.t and keys.e then swipe(keys.t.x, keys.t.y, keys.e.x, keys.e.y) end
        check((words or 0) > was, "a stroke is taken for a word, keyboard " .. mode)
        local page = Screen.full_bb or Screen.bb
        for l, k in pairs(keys) do if k.x < 0 or k.y < 0 or k.x > page:getWidth() or k.y > page:getHeight() then check(false, mode .. ": outside the screen: " .. l) end end
    end
end
steps[#steps + 1] = function() log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end
local i = 0
local function step() i = i + 1 local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1.5, step) end end
step()
