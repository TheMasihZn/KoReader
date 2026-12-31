-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A dialog that opens while the resting keyboard is docked lies above it, and Back closes it at once.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager = require("ui/uimanager")
local Device = require("device")
Device.hasKeys = function() return true end -- as on Android: Back is a key
local Screen, Dock, Rest = Device.screen, require("ui/dock"), require("apps/kos/restkeyboard")
local is = Device.isAndroid
Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
require("apps/kos/scaling").install(Device)
Dock.install()
local Taskbar = require("apps/kos/wintaskbar") Taskbar.hosted = true Dock.setReserve(Taskbar.height())
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function dlg() for i = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[i].widget if w.dialog_frame then return w end end end
local function shot(name) UIManager:forceRePaint(); (Screen.full_bb or Screen.bb):writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function above(when)
    local d = dlg()
    check(d, when .. ": a dialog") if not d then return end
    UIManager:forceRePaint()
    local f, w, whole = d.dialog_frame.dimen, Dock.size()
    local kb = require("apps/kos/kbdplace").keyboard
    log(when, "screen_height", tostring(d.screen_height), "area", tostring(d[1].dimen.h), "Screen", Screen:getHeight(), "whole", whole, "full_bb", Screen.full_bb and Screen.full_bb:getHeight() or "none", "frame", f.y, f.h, "kv", tostring(d.keyboard_visible))
    check(d[1].dimen.h <= whole - kb.dimen.h, when .. ": laid out in " .. d[1].dimen.h .. " of " .. (whole - kb.dimen.h))
    if f.h > d[1].dimen.h then return end -- higher than all there is: it is bent into the gap of a split keyboard
    check(f.y + f.h <= whole - kb.dimen.h, when .. ": ends at " .. (f.y + f.h) .. ", the keyboard begins at " .. (whole - kb.dimen.h))
end
local steps = {
    function() require("apps/kos/startpage").go() end,
    function() local K = require("apps/kos/kbdplace") check(Rest.isUp() and (K.overlays() or Dock.isDocked(K.keyboard)), "Home with its docked keyboard") require("apps/kos/usearch").show("x") end,
    function() shot("search") above("search") require("apps/kos/startpage").back() end,
    function() check(not dlg(), "Back closed the dialog at once") if dlg() then UIManager:close(dlg()) end check(Rest.isUp(), "the resting keyboard is back")
        local d d = require("ui/widget/inputdialog"):new{ title = "Note", input = "", description = ("line\n"):rep(12), buttons = { { { text = "OK", callback = function() end } } } } UIManager:show(d) d:onShowKeyboard() end,
    function() above("note") dlg():onScreenResize() end,
    function() shot("note") above("note, laid out again") UIManager:close(dlg()) end,
    function() local d = require("ui/widget/multiinputdialog"):new{ title = "Two", fields = { { text = "" }, { text = "" } }, buttons = { { { text = "OK", callback = function() end } } } } UIManager:show(d) d:onShowKeyboard() end,
    function() shot("two") above("two fields") log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end,
}
local i = 0
local function step() i = i + 1 local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1.5, step) end end
step()
