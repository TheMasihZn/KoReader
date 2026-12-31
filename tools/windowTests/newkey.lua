-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The + key of the LaTeX page with the keyboard docked as on Android: one keyboard at a time, and the field's own one comes back.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen, Dock = Device.screen, require("ui/dock")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
for _, name in ipairs({ "attach", "setReserve" }) do
    local f = Dock[name]
    Dock[name] = function(...)
        local a, e = Device.isAndroid, Device.hasEinkScreen
        Device.isAndroid, Device.hasEinkScreen = function() return true end, function() return false end
        local r = f(...)
        Device.isAndroid, Device.hasEinkScreen = a, e
        return r
    end
end
require("apps/kos/scaling").install(require("device")) -- as on Android
Dock.install()
G_reader_settings:saveSetting("keyboard_use_system_ime", false)
G_reader_settings:saveSetting("keyboard_mode", "docked") -- split halves are never docked
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
G_reader_settings:saveSetting("q_root", os.getenv("HOME") .. "/Q")
local dialog
local function kbs() local all = {} for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "VirtualKeyboard" then all[#all + 1] = w.widget end end return all end
local function editor() for _, w in ipairs(UIManager._window_stack) do if w.widget.input_fields then return w.widget end end end
local function shot(name) UIManager:forceRePaint(); (Screen.full_bb or Screen.bb):writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function free(when)
    local d, k = editor(), kbs()
    check(#k == 1, when .. ": one keyboard, not " .. #k)
    local top = Screen:getHeight() for _, x in ipairs(k) do if x.dimen and not Dock.isDocked(x) then top = math.min(top, x.dimen.y) end end
    local f = d.dialog_frame.dimen
    if not Dock.isDocked(k[#k]) then check(f.y + f.h <= top, when .. ": the dialog ends at " .. (f.y + f.h) .. ", the keyboard begins at " .. top) end
end
local steps = {
    function() dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } } UIManager:show(dialog) dialog:onShowKeyboard() end,
    function() kbs()[1]:texPage(true) end,
    function() kbs()[1]:texKeyEdit(nil) end,
    function() shot("new") free("new key")
        local d = editor() d.input_fields[1]:setText("vec") d.input_fields[2]:setText("\\vec{‸}")
        for _, row in ipairs(d.buttons) do for _, b in ipairs(row) do if b.is_enter_default then b.callback() end end end end,
    function() shot("saved") local k = kbs() check(not editor(), "the dialog is closed") check(#k == 1, "saved: one keyboard, not " .. #k)
        check(k[1] == dialog._input_widget.keyboard, "it is the field's own") check(k[1] and k[1].tex_page, "the page is still there") local has for _, row in ipairs(k[1].layout) do for _, key in ipairs(row) do local l = key.label if l == "vec" then has = true end end end check(has, "the new key is on it")
        if k[1] then k[1]:addChar("x") check(dialog:getInputText() == "x", "types into the field") check(Dock.isDocked(k[1]), "docked again") end end,
    function() kbs()[1]:texKeyEdit(nil) end,
    function() local d = editor() for _, row in ipairs(d.buttons) do for _, b in ipairs(row) do if b.id == "close" then b.callback() end end end end,
    function() local k = kbs() check(#k == 1 and k[1] == dialog._input_widget.keyboard, "cancelled: the field's keyboard is back") log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end,
}
local i = 0
local function step() i = i + 1 local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1.5, step) end end
step()
