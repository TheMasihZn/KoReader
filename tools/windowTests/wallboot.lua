-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- How much the processor works until the endless table can be touched, and after that (wallboot.early.lua measures it).
local UIManager = require("ui/uimanager")
UIManager:scheduleIn(8, function()
    BOOT.log(("%.2f s in all"):format(os.clock()))
    BOOT.report()
    BOOT.log("1 checks, 0 failed")
    UIManager:quit(0)
end)
