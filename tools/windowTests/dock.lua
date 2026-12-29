-- The keyboard in a strip of its own (ui/dock.lua, as on Android): what is typed reaches the field, also in a dialog too high for a strip.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Dock = require("ui/dock")
local docks = not require("apps/kos/kbdplace").overlays() -- a wide screen has a split keyboard over the windows
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() local s = Device.screen local bb = s.bb if s.full_bb then s.bb = s.full_bb end s:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") s.bb = bb end
G_reader_settings:saveSetting("q_root", os.getenv("HOME") .. "/Q")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
require("apps/kos/scaling").install(require("device")) -- as on Android
Dock.install()
local isAndroid = Device.isAndroid
for _, f in ipairs{ "attach", "setReserve" } do
    local call = Dock[f]
    Dock[f] = function(...)
        Device.isAndroid = function() return true end
        local r = { pcall(call, ...) }
        Device.isAndroid = isAndroid
        if not r[1] then check(false, r[2]) end
        return r[2]
    end
end
local function keyboards()
    local out = {}
    for _, w in ipairs(UIManager._window_stack) do if w.widget.KEYS and w.widget.inputbox then out[#out + 1] = w.widget end end
    return out
end
local steps, dialog = {}
for _, case in ipairs{ { "low", 1 }, { "high", 13 }, { "full", 1, true } } do
    local rows = {}
    for i = 1, case[2] do rows[i] = { { text = "Row " .. i, callback = function() end } } end
    steps[#steps + 1] = function()
        dialog = require("ui/widget/inputdialog"):new{ title = case[1], input = "", buttons = rows, fullscreen = case[3], condensed = case[3] }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end
    steps[#steps + 1] = function() end
    steps[#steps + 1] = function()
        shot(case[1])
        local k = keyboards()
        check(#k == 1, case[1] .. ": one keyboard, not " .. #k)
        check(not docks or Dock.isDocked(k[#k]), case[1] .. ": it has its strip")
        check(not docks or Dock.isDocked(dialog), case[1] .. ": and the dialog belongs to it")
        k[#k]:addChar("x")
        check(dialog:getInputText() == "x", case[1] .. ": typed into the field that is seen: '" .. dialog:getInputText() .. "'")
        if k[#k].texPage then
            k[#k]:texPage(true)
            check(keyboards()[1].tex_page, case[1] .. ": the page of LaTeX keys opens")
        end
    end
    steps[#steps + 1] = function()
        local k = keyboards()
        check(#k == 1 and (not k[1].texPage or k[1].tex_page), case[1] .. ": and stays open")
        k[1]:addChar("y")
        check(dialog:getInputText() == "xy", case[1] .. ": and types: '" .. dialog:getInputText() .. "'")
        shot(case[1] .. "-tex")
        UIManager:close(dialog)
    end
    steps[#steps + 1] = function() check(#keyboards() == 0, case[1] .. ": closed with its dialog") end
end
-- the taskbar's strip below, and a dialog with several fields: each types into its own
steps[#steps + 1] = function()
    Dock.setReserve(96)
    local fields = {}
    for i = 1, 8 do fields[i] = { description = "Field " .. i, text = "" } end
    dialog = require("ui/widget/multiinputdialog"):new{ title = "many", fields = fields, buttons = { { { text = "OK", callback = function() end } } } }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end
steps[#steps + 1] = function() keyboards()[1]:addChar("a") end
steps[#steps + 1] = function() dialog:onSwitchFocus(dialog.input_fields[2]) end
steps[#steps + 1] = function()
    shot("many")
    local k = keyboards()
    check(#k == 1 and (not docks or Dock.isDocked(k[1])), "many: one keyboard in its strip, not " .. #k)
    k[1]:addChar("b")
    local f = dialog:getFields()
    check(f[1] == "a" and f[2] == "b", "many: each field has its letter: '" .. f[1] .. "' '" .. f[2] .. "'")
    dialog:onCloseKeyboard()
end
steps[#steps + 1] = function()
    check(#keyboards() == 0 and Device.screen:getHeight() == Device.screen.full_bb:getHeight() - 96, "many: the space comes back, the bar's strip stays")
    UIManager:close(dialog)
end
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    UIManager:scheduleIn(0.6, function()
        local ok, err = xpcall(steps[i], debug.traceback)
        if not ok then check(false, err) end
        step()
    end)
end
step()
