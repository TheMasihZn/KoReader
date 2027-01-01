-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- No computation without a change (masih, 2027-01-01 19:51): what runs while nothing happens, and that a change is one pulse.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_truth_secret", { asked = 1 }) G_reader_settings:makeFalse("voicewave_enabled")
local UIManager, time = require("ui/uimanager"), require("ui/time")
local Screen = require("device").screen
local Registry, Windows, Wall = require("apps/kos/appregistry"), require("apps/kos/windows"), require("apps/kos/wall")
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then f = f + 1 L("FAIL", what) end end
local wakes, lays, paints, before = 0, 0, 0, Screen.beforePaint
local handle, lay = UIManager.handleInput, Wall._lay
UIManager.handleInput = function(...) wakes = wakes + 1 return handle(...) end
Wall._lay = function(...) lays = lays + 1 return lay(...) end
Screen.beforePaint = function(...) paints = paints + 1 return before(...) end
local function zero() wakes, lays, paints = 0, 0, 0 end
local function close(id) for _i, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id then w:close() return end end end
local looked = 0
local steps = {
    { 9, function() Registry:launch(Registry.app("wall")) end },
    { 0.1, function() -- a page under the one that covers all is marked: nothing of it is seen, so nothing is done
        local stack, style = UIManager._window_stack, require("apps/kos/winstyle")
        check(stack[2] and stack[#stack].widget.covers_fullscreen or stack[2], "there is something below")
        UIManager:forceRePaint()
        local held, hold = 0, style.hold
        style.hold = function(...) held = held + 1 return hold(...) end
        UIManager._dirty[stack[1].widget] = "ui"
        UIManager:_repaint()
        check(held == 0 and UIManager._dirty[stack[1].widget], "a covered page alone is no reason to paint, and it stays marked")
        style.hold = hold
        UIManager:whenAwake(0.5, function() looked = looked + 1 end)
    end },
    { 6, zero },
    { 0.1, function()
        L("at rest, 6 s:", "wakes", wakes, "paintings", paints, "layouts", lays, "looks", looked)
        check(wakes <= 8, "nearly nothing wakes UniOS: " .. wakes)
        check(paints <= 1, "nothing is painted but the clock's minute: " .. paints)
        check(lays == 0, "nothing is laid out: " .. lays)
        check(looked <= wakes, "what waits for the next happening never wakes it: " .. looked .. " of " .. wakes)
    end },
    { 2.5, function() zero() Registry:launch(Registry.app("settings")) end },
    { 2.5, function()
        L("a window opened:", "paintings", paints, "layouts", lays)
        check(lays == 1, "the table is laid out once for it: " .. lays)
        zero() close("settings") end },
    { 0.1, function()
        L("closed:", "paintings", paints, "layouts", lays)
        check(lays == 1, "and once when it goes: " .. lays) end },
}
local i = 0
local function go()
    i = i + 1
    local s = steps[i]
    if not s then L(("%d checks, %d failed"):format(n, f)) return UIManager:quit(f == 0 and 0 or 1) end
    local ok, err = xpcall(s[2], debug.traceback)
    check(ok, tostring(err))
    UIManager:scheduleIn(s[1], go)
end
UIManager:scheduleIn(3, go)
