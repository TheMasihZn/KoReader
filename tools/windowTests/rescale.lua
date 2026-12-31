-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A smaller window that nobody reported: a long press on the desktop fits the interface to it
-- (apps/kos/displayprofiles.lua), and the menu opens with the same press.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = Device.screen
local Size = require("ui/size")
local Scaling = require("apps/kos/scaling")
local Style = require("apps/kos/winstyle")
local Dock = require("ui/dock")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() -- the bar is a toast above everything
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return w end
    end
end
local function find(name)
    for _, w in ipairs(UIManager._window_stack) do if w.widget.name == name then return w.widget end end
end
local function hold(x, y)
    local desktop = find("kos_desktop")
    return desktop:onPanelHold(nil, { ges = "hold", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function barFits() return (Dock.reserved_bottom or 0) == require("apps/kos/wintaskbar").height() end
Scaling.install(Device)
local real, fit = Scaling.windowFitScale, 1
Scaling.windowFitScale = function() return fit end
-- one bar for the whole screen, as on Android
local setReserve = Dock.setReserve
Dock.setReserve = function(h)
    local android = Device.isAndroid
    Device.isAndroid = function() return true end
    local strip = setReserve(h)
    Device.isAndroid = android
    return strip
end
local before, rows
local steps = {
    function()
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
        require("apps/filemanager/filemanager").instance.voicewave.Runtime.updateStrip()
    end,
    function()
        check(find("kos_desktop"), "the desktop is open")
        check(barFits() and Dock.reserved_bottom > 0, "one bar at the bottom: " .. tostring(Dock.reserved_bottom))
        before = { item = Size.item.height_default, dp = Style.dp(100) }
        shot("before")
        fit = 0.6 -- the window is smaller now, and no event says so
        check(Size.item.height_default == before.item, "nothing has noticed")
        local top_before = top()
        hold(Screen:getWidth() - 5, Screen:getHeight() / 2)
        check(Size.item.height_default < before.item, "sizes follow: " .. before.item .. " -> " .. Size.item.height_default)
        check(math.abs(Style.dp(100) - before.dp * 0.6) <= 100 / 4 / 2 + 1, -- a step is a whole number of pixels
             "at the scale of the window")
        check(top() ~= top_before and top().buttons, "the menu opened with the same press")
    end,
    function()
        shot("after")
        check(barFits(), "the bar at the bottom follows: " .. tostring(Dock.reserved_bottom))
        check(find("kos_desktop"), "the desktop is still there")
        UIManager:close(top())
        local laid_out = 0
        local relayout = require("apps/kos/displayprofiles").relayout
        require("apps/kos/displayprofiles").relayout = function(...) laid_out = laid_out + 1 return relayout(...) end
        hold(Screen:getWidth() - 5, Screen:getHeight() / 2)
        check(laid_out == 0, "nothing is laid out again when everything fits")
        UIManager:close(top())
        G_reader_settings:saveSetting("kos_rescale_on_hold", false)
        fit = 1
        hold(Screen:getWidth() - 5, Screen:getHeight() / 2)
        check(laid_out == 0 and Size.item.height_default < before.item, "switched off: only the menu")
        UIManager:close(top())
        G_reader_settings:delSetting("kos_rescale_on_hold")
        hold(Screen:getWidth() - 5, Screen:getHeight() / 2)
        check(laid_out == 1 and Size.item.height_default == before.item, "back to the full size")
        UIManager:close(top())
    end,
    function() -- Android's taskbar can slide up over the lowest rows: UniOS's bar is all that lies there
        local AndroidBars = require("apps/kos/androidbars")
        rows = AndroidBars.coveredRows
        AndroidBars.coveredRows = function() return Style.dp(70) end
        UIManager:broadcastEvent(Event:new("CoveredRowsChanged"))
    end,
    function()
        shot("covered")
        check(Dock.reserved_bottom == Style.dp(70) + Style.q(1), "the bar takes the rows that can be covered: " .. tostring(Dock.reserved_bottom))
        local area = require("apps/kos/windows").workArea()
        check(area.y + area.h <= Screen:getHeight(), "windows end above it")
        require("apps/kos/androidbars").coveredRows = rows
        UIManager:broadcastEvent(Event:new("CoveredRowsChanged"))
    end,
    function() check(Dock.reserved_bottom == 2 * Style.q(1), "and is low again without it: " .. tostring(Dock.reserved_bottom)) end,
}
local function run(i)
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        Scaling.windowFitScale = real
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, err) end
    UIManager:scheduleIn(0.7, function() run(i + 1) end)
end
run(1)
