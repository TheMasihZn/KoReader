-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Where the time goes from the start until the endless table rests: samples of the processor, by phase.
local UIManager = require("ui/uimanager")
local profile = require("jit.profile")
if os.getenv("NOJIT") then jit.off() jit.flush() end
if os.getenv("BEND") then -- not the first start: a bend that was kept (<width>x<height>.bend)
    local to = require("datastorage"):getSettingsDir() .. "/wall"
    require("util").makePath(to)
    require("ffi/util").copyFile(os.getenv("BEND"), to .. "/" .. os.getenv("BEND"):match("[^/]*$"))
end
BOOT = { at = {}, phase = "before the table", first = os.clock() }
local mine, sum = {}, {}
profile.start("fi2", function(thread, samples)
    local phase = BOOT.phase
    mine[phase], sum[phase] = mine[phase] or {}, (sum[phase] or 0) + samples
    for f in profile.dumpstack(thread, "pf;", 40):gmatch("[^;]+") do -- with all that it calls, each function once
        local m = mine[phase]
        if not m[f] or m[f].at ~= BOOT then m[f] = m[f] or { n = 0 } end
        if m[f].mark ~= sum[phase] then m[f].mark = sum[phase] m[f].n = m[f].n + samples end
    end
end)
function BOOT.log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
function BOOT.report()
    profile.stop()
    for phase, m in pairs(mine) do
        local ids = {} for f in pairs(m) do ids[#ids + 1] = f end
        table.sort(ids, function(a, b) return m[a].n > m[b].n end)
        BOOT.log(("PHASE %s: %.2f s"):format(phase, sum[phase] * 0.002))
        for i = 1, math.min(tonumber(os.getenv("TOP") or 45), #ids) do BOOT.log(("  %.3f %s"):format(m[ids[i]].n * 0.002, ids[i])) end
    end
end
UIManager:nextTick(function()
    local Wall = require("apps/kos/wall")
    local home, paint = Wall.home, Wall._paint
    Wall.home = function(...) BOOT.log(("%.2f s: the table is asked for"):format(os.clock())) BOOT.phase = "until the first picture" return home(...) end
    local n = 0
    Wall._paint = function(...)
        local r = paint(...)
        n = n + 1
        BOOT.log(("%.2f s: picture %d of the table"):format(os.clock(), n))
        BOOT.phase = "after the first picture"
        return r
    end
end)
