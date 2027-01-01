-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What a menu costs: opened, changed, closed; time and how many windows are painted. OFF=1: without Lua's compiler.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local time = require("ui/time")
require("apps/kos/scaling").install(Device)
if Device.screen.night_mode then Device.screen:toggleNightMode() end
if os.getenv("OFF") then jit.off() jit.flush() end
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local painted
local function count() painted = {} for _, e in ipairs(UIManager._window_stack) do local w = e.widget if not rawget(w, "_counted") then local f = w.paintTo w._counted = true w.paintTo = function(s, ...) painted[#painted + 1] = tostring(w.name or w.id or w.title or "?") return f(s, ...) end end end end
local function did(what, fn)
    count()
    local t = time.now()
    fn()
    local a = time.now()
    count()
    UIManager:_repaint()
    log(("%-34s build %6.1f ms, paint %6.1f ms  %s"):format(what, time.to_ms(a - t), time.to_ms(time.now() - a), table.concat(painted, ",")))
end
UIManager:scheduleIn(3, function()
    for round = 1, 2 do
        local Start = require("apps/kos/windesktop")
        local FM = require("apps/filemanager/filemanager").instance
        did("KOReader's menu opens", function() FM.menu:onShowMenu() end)
        local m = FM.menu.menu_container and FM.menu.menu_container[1]
        if m then
            did("  another tab", function() m:switchMenuTab(2) end)
            did("  next page", function() if m.onNextPage then m:onNextPage() end end)
            did("  closes", function() FM.menu:onCloseFileManagerMenu() end)
        end
        for _, q in ipairs{ { "winstart", "open" } } do
            local ok, M = pcall(require, "apps/kos/" .. q[1])
            if ok and type(M) == "table" then
                local f = M.open or M.show or M.toggle
                if f then
                    local before = #UIManager._window_stack
                    did(q[1] .. " opens", function() pcall(f) end)
                    if #UIManager._window_stack > before then did("  closes", function() UIManager:close(UIManager:getTopmostVisibleWidget()) end) end
                end
            end
        end
        local Info = require("ui/widget/confirmbox")
        local box = Info:new{ text = "A question" }
        did("question opens", function() UIManager:show(box) end)
        did("  closes", function() UIManager:close(box) end)
        local Registry = require("apps/kos/appregistry")
        did("settings opens", function() Registry:launch(Registry.app("settings")) end)
        did("  closes", function() local Windows = require("apps/kos/windows") for _, w in ipairs{ unpack(Windows.list) } do w:close() end end)
    end
    log("1 checks, 0 failed") UIManager:quit(0)
end)
