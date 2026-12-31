-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The quantum: zoom and padding for the whole system, lists whose rows are whole quanta, dialogs no larger than what is in them.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen
require("apps/kos/scaling").install(Device) -- as on Android
local Quantum, Size, Style = require("apps/kos/ui/quantum"), require("ui/size"), require("apps/kos/winstyle")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local win, dialog
local function find(w, key, depth)
    if type(w) ~= "table" or depth > 16 then return end
    if w[key] and w.dimen then return w end
    for i = 1, #w do local hit = find(w[i], key, depth + 1) if hit then return hit end end
end
local Menu = require("ui/widget/menu")
local function list(asked)
    local items = {}
    for i = 1, 90 do items[i] = { text = "Row " .. i, mandatory = tostring(i) } end
    local m = Menu:new{ title = "Rows", item_table = items, items_per_page = asked, width = Screen:getWidth(), height = Screen:getHeight() }
    local out = { rows = m.perpage, h = m.item_dimen.h, left = m.available_height - m.perpage * m.item_dimen.h }
    m:free()
    return out
end
--- Everything that is a distance or a size is whole steps, everything that is a row whole quanta.
local function whole(when)
    local step, q = Quantum.px(), Style.q(1)
    check(step == math.floor(step) and step >= 1, when .. ": whole pixels")
    for _, group in ipairs{ "margin", "padding", "span", "radius", "item" } do
        for name, v in pairs(Size[group]) do if name ~= "_name" then check(v % step == 0, when .. ": Size." .. group .. "." .. name .. " = " .. v) end end
    end
    for _, asked in ipairs{ 0, 14 } do
        local l = list(asked > 0 and asked or nil)
        check(l.h % q == 0, when .. ": a row is whole quanta: " .. l.h .. " of " .. q)
        check(l.left >= 0 and l.left < l.h, when .. ": as many rows as fit, " .. l.left .. " pixels left")
    end
    local held = require("apps/kos/contextmenu").show{ title = "Held", items = { { text = "One" } } } -- the menu of a long press
    local one = find(held, "label_widget", 0)
    check(one and one.dimen.h == Style.q(2), when .. ": its rows are two quanta, not three: " .. tostring(one and one.dimen.h / q))
    UIManager:close(held)
    local rows = {}
    for i = 1, 3 do rows[i] = {{ text = "Line " .. i, callback = function() end }} end
    local d = require("ui/widget/buttondialog"):new{ buttons = rows }
    check(d.buttontable:getSize().h == 3 * q, when .. ": three lines of a menu are three quanta: " .. d.buttontable:getSize().h .. " of " .. q)
    d:free()
    check(require("apps/kos/navbar").height() == 2 * q + Screen:getHeight() % q, when .. ": the bar is two quanta, messages and ALM, the buttons, and what is left below the last line of the grid")
end
local rows_before, half
local STEP = Quantum.px()
local steps = {
    function()
        whole("standard")
        for w = 200, 1100, 90 do
            require("apps/kos/subscreen").run(w, w, function() check(Style.q(1) == Quantum.per() * Quantum.px() and Quantum.px() == STEP, "one quantum in every window, " .. w .. " wide") end)
        end
        rows_before = list().rows
        for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == "size" then require("apps/kos/appregistry"):launch(a, { force = true }) end end
    end,
    function()
        win = UIManager:getTopmostVisibleWidget()
        shot("size")
        local panel = find(win, "specs", 0)
        check(panel and panel.specs[1].key == "zoom" and panel.specs[2].key == "padding", "zoom and padding stand side by side")
        local step = Quantum.px()
        half = math.max(Quantum.least(), math.floor(step / 2))
        Quantum.set{ step = half }
        check(Quantum.px() == half, "a step has as many pixels as the zoom says: " .. Quantum.px())
    end,
    function()
        whole("half")
        check(list().rows > 0.8 * STEP / half * rows_before, "half the zoom, nearly twice the rows (fewer where the smallest zoom is reached): " .. list().rows .. " after " .. rows_before)
        shot("half")
        Quantum.set{ step = math.max(1, Quantum.px()) , padding = 0 }
    end,
    function()
        whole("no padding")
        shot("nopadding")
        G_reader_settings:delSetting("kos_ui_scale")
        Quantum.set{ padding = 2 }
    end,
    function()
        whole("double padding")
        check(list().rows < rows_before, "more padding, fewer rows")
        shot("padding2")
        Quantum.set{ padding = 1 }
    end,
    function()
        whole("standard again")
        local panel = find(win, "specs", 0)
        check(panel and panel.state.padding == 1 and panel.state.zoom == Style.q(1), "the window follows what was changed elsewhere")
        check(list().rows == rows_before, "back as before")
        dialog = require("ui/widget/buttondialog"):new{ title = "Home", buttons = {
            {{ text = "Open windows", align = "left", callback = function() end }}, {{ text = "Default", align = "left", callback = function() end }} } }
        UIManager:show(dialog)
    end,
    function()
        shot("dialog")
        check(dialog.movable.dimen.w < 0.6 * math.min(Screen:getWidth(), Screen:getHeight()), "a dialog is as wide as its lines: " .. dialog.movable.dimen.w)
        UIManager:close(dialog)
        dialog = require("ui/widget/confirmbox"):new{ text = "Remove it?", ok_text = "Remove" }
        UIManager:show(dialog)
    end,
    function()
        shot("confirm")
        check(dialog.movable.dimen.w < 0.6 * math.min(Screen:getWidth(), Screen:getHeight()), "a question is as wide as its words: " .. dialog.movable.dimen.w)
        UIManager:close(dialog)
    end,
}
local function go(i)
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(failed > 0 and 1 or 0)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 n = n + 1 log("FAIL", err) end
    UIManager:scheduleIn(1.2, function() go(i + 1) end)
end
go(1)
