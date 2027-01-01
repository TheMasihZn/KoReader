-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Android without e-ink: many areas that changed, one copy to the window, and every area is still told to who listens for it.
-- How large the display is: asked once for all sizes, not for each word (on Android that question goes through Java).
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Geom = require("ui/geometry")
require("apps/kos/scaling").install(Device)
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
UIManager:scheduleIn(3, function()
    local S = Device.screen
    local told, copies = 0, 0
    local own = rawget(S, "_updateWindow")
    S._updateWindow = function() copies = copies + 1 end
    local imp = S.refreshUIImp
    S.refreshUIImp = function(self, ...) told = told + 1 self:_updateWindow() end
    local function areas()
        told, copies = 0, 0
        for i = 0, 3 do UIManager:setDirty(nil, "ui", Geom:new{ x = 10, y = 10 + 200 * i, w = 50, h = 50 }) end
        UIManager:_repaint()
    end
    areas()
    check(told == 4 and copies == 4, "elsewhere as before: " .. told .. " " .. copies)
    S.whole_window = true
    areas()
    check(told == 4 and copies == 1, "four areas told, one copy: " .. told .. " " .. copies)
    S.refreshUIImp = function() error("broken") end
    UIManager:setDirty(nil, "ui", Geom:new{ x = 1, y = 1, w = 5, h = 5 }) UIManager:setDirty(nil, "ui", Geom:new{ x = 1, y = 300, w = 5, h = 5 })
    pcall(UIManager._repaint, UIManager)
    UIManager._refresh_stack = {}
    S.refreshUIImp = function(self, ...) self:_updateWindow() end
    areas()
    check(copies == 1, "an error doesn't leave the window without pictures")
    S.refreshUIImp, S._updateWindow, S.whole_window = imp, own, nil
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
