-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Energy: opens, fills, its account closes, the settings and the price work, and a pretended phone is measured.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Screen = require("device").screen
local Energy = require("apps/kos/energy")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function find(widget, words, depth, button)
    if type(widget) ~= "table" or (depth or 0) > 24 then return end
    for _, key in ipairs{ "text", "tex" } do if type(widget[key]) == "string" and widget[key]:find(words, 1, true) and (not button or widget.callback) then return widget end end
    for i = 1, #widget do local hit = find(widget[i], words, (depth or 0) + 1, button) if hit then return hit end end
end
local function top() return UIManager._window_stack[#UIManager._window_stack].widget end
local function press(words) local b = find(top(), words, 0, true) check(b ~= nil, "a button " .. words) if b and b.callback then b.callback() end end
local e
local make = Energy.new
Energy.new = function(...) e = make(...) return e end
local steps = {
    function() UIManager:broadcastEvent(Event:new("KosOpenApp", "energy")) end,
    function() end,
    function() check(e ~= nil, "the program is open") press("Step") check(e.t >= 60 - 1e-6 and e.t < 86, "a step is a minute, in whole pictures: " .. e.t) press("Play") end,
    function() end, function() end,
    function() press("Pause") check(e.t > 600, "it fills") check(math.abs(e:account().open) < 1e-3, "every joule is explained") shot("filling") end,
    function() for _ = 1, 600 do e:advance(60) end press("Step") shot("full") end,
    function() press("Parameters") end,
    function() shot("settings") press("Formulas") end,
    function() Energy._device = nil press("Measure") end,
    function() check(find(top(), "does not say") ~= nil, "a computer has no such battery") UIManager:close(top()) end,
    function() Energy._device = function() return { at = os.time() - 1800, uah = 1000000, volts = 3.8, plugged = "wireless" } end press("Measure") end,
    function() Energy._device = function() return { at = os.time(), uah = 1800000, volts = 4, plugged = "wireless" } end press("Measure") end,
    function()
        local kept = G_reader_settings:readSetting("energy_measure")
        check(kept.last and not kept.first and math.abs(kept.last.watts - 6.24) < 0.05, "measured: " .. tostring(kept.last and kept.last.watts))
        local later = 0
        for _ = 1, 3 do press("Step") later = e.t press("Measure") check(e.t == later, "Measure leaves the time as it was") end
        shot("measured")
    end,
}
local function go(i)
    if not steps[i] then io.stderr:write(("%d checks, %d failed\n"):format(n, failed)) return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, err) end
    UIManager:scheduleIn(0.8, function() go(i + 1) end)
end
go(1)
