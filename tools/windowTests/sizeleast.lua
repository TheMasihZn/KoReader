-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The smallest zoom that the program Size offers can still be read and touched, and the same finger brings the old one back.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen
require("apps/kos/scaling").install(Device) -- as on Android
local Quantum = require("apps/kos/ui/quantum")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function find(w, depth)
    if type(w) ~= "table" or depth > 16 then return end
    if w.specs and w.dimen then return w end
    for i = 1, #w do local hit = find(w[i], depth + 1) if hit then return hit end end
end
local function panel() return find(UIManager:getTopmostVisibleWidget(), 0) end
local first, height
local steps = {
    function()
        first = Quantum.rows(1)
        for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == "size" then require("apps/kos/appregistry"):launch(a, { force = true }) end end
    end,
    function()
        local p = panel()
        shot("before")
        check(p.specs[1].min < first and first <= p.specs[1].max, "the zoom of now is one of those offered: " .. p.specs[1].min .. " to " .. p.specs[1].max .. ", now " .. first)
        p:set(p.items[1], p.specs[1].min)
    end,
    function()
        local p = panel()
        shot("least")
        local mm = Quantum.rows(1) / Screen:getDPI() * 25.4
        log("least row", tostring(Quantum.rows(1)), "pixels", ("%.1f mm"):format(mm))
        check(mm >= 3, "a row can still be read and touched: " .. ("%.1f mm"):format(mm))
        check(Quantum.standard() * Quantum.per(Quantum.padding()) == first, "the standard size is known at every zoom")
        -- with the keyboard open there is less room: the old size is offered all the same
        height = Screen.getHeight
        Screen.full_bb = Screen.bb -- as ui/dock.lua does: the scale is that of the whole screen
        Screen.getHeight = function(self) return math.min(height(self), 6 * first) end
        p:set(p.items[1], p.specs[1].min + p.specs[1].step) -- the window is built again
    end,
    function()
        local p = panel()
        check(p.specs[1].max >= first, "the old size is offered in little room too: " .. p.specs[1].max .. " of " .. first)
        Screen.getHeight, Screen.full_bb = height, nil
        p:set(p.items[1], first)
    end,
    function()
        shot("back")
        check(Quantum.rows(1) == first, "the old zoom is back: " .. Quantum.rows(1) .. " of " .. first)
        for _, stored in ipairs{ 1, 11, 30 } do
            G_reader_settings:saveSetting("kos_ui_scale", stored)
            check(Quantum.px() >= Quantum.least(), "a smaller size that was stored before counts as the smallest: " .. Quantum.px() .. " of " .. Quantum.least())
        end
        G_reader_settings:saveSetting("kos_ui_scale", 180)
        check(require("apps/kos/scaling").uiPercent() == 180, "a larger one is kept")
        Quantum.set{ step = 1 }
        check(Quantum.px() == Quantum.least(), "nothing sets a smaller one")
        for _, item in ipairs(require("apps/kos/scaling").menuItems(Device)) do
            if item.callback and item.text_func and item.text_func():find("Interface size", 1, true) then item.callback() break end
        end
        local spin = UIManager:getTopmostVisibleWidget()
        check(spin.value_min and spin.value_min >= require("apps/kos/scaling").leastPercent(), "the setting Interface size has the same limit: " .. tostring(spin.value_min))
    end,
}
local function go(i)
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(failed > 0 and 1 or 0)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 n = n + 1 log("FAIL", err) end
    UIManager:scheduleIn(2, function() go(i + 1) end)
end
go(1)
