-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- "Close UniOS" ends UniOS, with Home and other windows open and after a book as well.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Reg = require("apps/kos/appregistry")
local n, failed, code = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 io.stderr:write("DRIVE FAIL ", what, "\n") end end
local function finish() io.stderr:write(("%d checks, %d failed\n"):format(n, failed)) end
local quit = UIManager.quit
UIManager.quit = function(self, c, implicit)
    code = c or 0
    quit(self, c, implicit)
    check(code == 0, "it ends without an error, code " .. code)
    check(#self._window_stack == 0, "no window is left")
    finish()
end
UIManager:scheduleIn(1, function()
    Reg:launch("alphabet", { force = true })
    UIManager:scheduleIn(1, function()
        require("dispatcher"):execute({ exit = true })
        UIManager:scheduleIn(3, function() check(false, "UniOS is still there") UIManager.quit = quit finish() UIManager:quit(1) end)
    end)
end)
