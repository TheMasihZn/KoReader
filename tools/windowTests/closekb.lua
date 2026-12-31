-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- An ordinary window's buttons and its ✕ take touches while its own keyboard is open (UIManager:_windowBeside).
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
local function touch(x, y) UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = require("ui/time").now() })) end
local function shot(name) UIManager:forceRePaint(); (Screen.full_bb or Screen.bb):writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function top() return UIManager._window_stack[#UIManager._window_stack].widget end
local function keyboards() local c = 0 for _, w in ipairs(UIManager._window_stack) do if w.widget.is_keyboard then c = c + 1 end end return c end
-- What lies at the place of `sign` (a button's text) or of the title bar's last button.
local function find(w, sign, d) if type(w) ~= "table" or d > 16 then return end
    if (w.text == sign or w.icon == sign) and w.dimen and w.dimen.w > 0 then return w.dimen end
    for k = 1, #w do local r = find(w[k], sign, d + 1) if r then return r end end end
local function window() for i = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[i].widget if w.focused and w.focused.title == "Terminal" then w = w.focused end
    if w.title == "Terminal" then return w end end end
local function closeButton() local t = window().title_bar.dimen return t.x + t.w - Screen:scaleBySize(23), t.y + t.h / 2 end
local steps = {
    function() require("apps/kos/startpage").go() end,
    function() UIManager:broadcastEvent(Event:new("KosOpenApp", "terminal")) end, function() end,
    function() shot("open") check(window() ~= nil and top().is_keyboard, "Terminal is open, its own keyboard over it")
        local ask = find(window(), "Ask", 0) log("Ask at", ask and ask.x .. "," .. ask.y or "?")
        if ask then touch(ask.x + ask.w / 2, ask.y + ask.h / 2) end end,
    function() shot("ask") local d for _, w in ipairs(UIManager._window_stack) do if w.widget.is_always_active and w.widget.input ~= nil then d = w.widget end end
        check(d ~= nil or not top().is_keyboard, "Ask takes a touch while the keyboard is open")
        while #UIManager._window_stack > 0 and top() ~= window() and top().focused ~= window() do UIManager:close(top()) end
        window():refresh() end,
    function() if not top().is_keyboard then require("pluginloader"):getPluginInstance("terminal").input_widget:onShowKeyboard(true) end end,
    function() check(top().is_keyboard, "the keyboard is there again") local k = top().placement_rect or top().dimen local before = #UIManager._window_stack
        touch(k.x + 2, k.y + k.h - 2) check(window() ~= nil and #UIManager._window_stack == before, "a touch in the keyboard's own area reaches no window")
        touch(closeButton()) end,
    function() shot("closed") check(window() == nil, "✕ puts Terminal away") check(keyboards() <= 1, "at most one keyboard is left: " .. keyboards())
        log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end,
}
local i = 0
local function step() i = i + 1 local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1.5, step) end end
step()
