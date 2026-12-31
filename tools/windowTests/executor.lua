-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Errors in timers, paintings and events leave UniOS running; the signals and their reasons are in the chronicle (apps/kos/executor.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Executor = require("apps/kos/executor")
local Widget = require("ui/widget/widget")
local Geom = require("ui/geometry")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
G_reader_settings:saveSetting("q_root", os.getenv("HOME") .. "/Q")
local restarts = 0
UIManager.restartKOReader = function() restarts = restarts + 1 end
local later, painted = false, 0
local broken = Widget:new{ dimen = Geom:new{ x = 0, y = 0, w = 50, h = 50 }, paintTo = function() painted = painted + 1 error("cannot be painted") end }
local steps = {
    function()
        UIManager:scheduleIn(0.05, function() error("a timer") end)
        UIManager:scheduleIn(0.1, function() later = true end)
    end,
    function() check(later, "the timer after the broken one runs") UIManager:show(broken) end,
    function()
        check(painted > 0 and painted < 5 and not UIManager:isWidgetShown(broken), "a window that can't be painted is closed, painted " .. painted)
        check(restarts == 0, "three errors are no reason to start again")
        local e = Widget:new{ modal = true, handleEvent = function(_, ev) if ev.handler == "onBoom" then error("an event") end end }
        UIManager:show(e)
        UIManager:sendEvent(require("ui/event"):new("Boom"))
        UIManager:sendEvent(require("ui/event"):new("Boom"))
        check(restarts == 1, "the fifth within ten seconds is")
        UIManager:close(e)
        check(require("apps/kos/actions").run("system.home") ~= false, "an action")
        check(require("apps/kos/actions").run("system.nothing") == false, "an unknown action says no")
        Executor.assistant()
        -- from Home: the menu's own event goes to every window, not only to the one on top
        local before = restarts
        local top = Widget:new{ covers_fullscreen = true }
        UIManager:show(top)
        require("dispatcher"):execute({ restart = true })
        check(restarts > before, "Restart reaches UniOS under another window")
        UIManager:close(top)
    end,
    function()
        local text = Executor.report()
        for _i, want in ipairs{ "in%.error%.loop", "in%.error%.painting", "in%.error%.event", "out%.system%.home", "out%.system%.nothing[^\n]*✗", "out%.assistant%.open" } do
            check(text:find(want), want .. " is in the chronicle")
        end
        log(text)
        UIManager:forceRePaint()
        require("device").screen:shot(OUT .. "/" .. TAG .. "-assistant.png")
    end,
}
local function go(i)
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") UIManager:quit(failed > 0 and 1 or 0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR", err) end
    UIManager:scheduleIn(1.5, function() go(i + 1) end)
end
go(1)
