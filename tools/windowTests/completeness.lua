-- Opens every program made so far, as "Is UniOS complete?" does on the phone, and closes it again.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Completeness = require("apps/kos/completeness")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
-- Programs that exist only in the Android app.
local ANDROID = { logcat = true, privbridge = true, ideoutputs = true }
local before = #UIManager._window_stack
Completeness.run(function(results)
    check(#results == #Completeness.PROGRAMS + #Completeness.PARTS, "a result for each: " .. #results)
    for _, r in ipairs(results) do
        log(r.state, r.id, r.detail)
        check(r.state ~= "fail" or ANDROID[r.id], r.id .. ": " .. r.detail)
    end
    UIManager:scheduleIn(1, function()
        check(#require("apps/kos/windows").list == 0, "no window is left open")
        check(math.abs(#UIManager._window_stack - before) <= 1, "nothing is left on the screen")
        for name, p in pairs(require("pluginloader").loaded_plugins) do if name == "completeness" then p:launchApp() end end
        UIManager:scheduleIn(1, function()
            UIManager:forceRePaint()
            Screen:shot(OUT .. "/" .. TAG .. "-result.png")
            log(n .. " checks, " .. failed .. " failed")
            UIManager:quit(0)
        end)
    end)
end)
