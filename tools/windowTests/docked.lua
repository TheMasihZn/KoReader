-- UniOS's own keyboard docked as on Android (ui/dock.lua): letters must reach the field that is on the screen.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen, Dock = Device.screen, require("ui/dock")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
for _, name in ipairs({ "attach", "setReserve" }) do -- the dock is only on Android: be one while it looks
    local f = Dock[name]
    Dock[name] = function(...)
        local android, eink = Device.isAndroid, Device.hasEinkScreen
        Device.isAndroid, Device.hasEinkScreen = function() return true end, function() return false end
        local r = f(...)
        Device.isAndroid, Device.hasEinkScreen = android, eink
        return r
    end
end
Dock.install()
G_reader_settings:saveSetting("keyboard_use_system_ime", false)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- a computer has a keyboard of its own
local dialog
-- a strip of its own, too tall for one, the whole screen
local shapes = { {}, { description = ("line\n"):rep(20) }, { fullscreen = true } }
local shape = 1
local function shown()
    local all = {}
    for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "VirtualKeyboard" then all[#all + 1] = w.widget end end
    return all
end
local function state(when)
    local kbs, field = shown(), dialog._input_widget
    when = "shape " .. shape .. " " .. when
    log(when, "keyboards on screen:", #kbs, "docked:", tostring(kbs[1] and Dock.isDocked(kbs[1])), "screen", Screen:getWidth() .. "x" .. Screen:getHeight())
    check(#kbs == 1, when .. ": one keyboard, not " .. #kbs)
    check(kbs[#kbs] == field.keyboard, when .. ": the keyboard on screen is the field's own")
    if kbs[#kbs] then
        local before = dialog:getInputText()
        kbs[#kbs]:addChar("x")
        check(dialog:getInputText() == before .. "x", when .. ": the letter is in the field on screen: [" .. dialog:getInputText() .. "]")
    end
    return kbs[#kbs]
end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. shape .. name .. ".png") end
local steps = {
    function()
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", description = shapes[shape].description, fullscreen = shapes[shape].fullscreen, buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() shot("open") local kb = state("open") if kb and kb.texPage then kb:texPage(true) end end,
    function()
        local kb = shown()[#shown()]
        check(kb and kb.tex_page, "the ∑ page stays") shot("page") state("page")
        if kb then kb:texPage(false) end
    end,
    function() state("letters again") dialog:onCloseKeyboard() end,
    function() check(#shown() == 0, "closed: no keyboard left, not " .. #shown()) dialog:onShowKeyboard() end,
    function() state("opened again") shot("again") UIManager:close(dialog) end,
    function() check(#shown() == 0, "dialog closed: no keyboard left, not " .. #shown()) end,
}
local i = 0
local function step()
    i = i + 1
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) failed = failed + 1 log(n .. " checks, " .. failed .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1, step)
    elseif shapes[shape + 1] then shape, i = shape + 1, 0 UIManager:scheduleIn(1, step)
    else log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end
end
step()
