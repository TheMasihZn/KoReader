-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Each program alone on the endless table, untouched: how often is it asked, painted, and the whole table painted for it? One line each.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Registry = require("apps/kos/appregistry")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_wall_own", os.getenv("OWN") ~= "0")
Device.hasEinkScreen = function() return false end
local PART, OF = tonumber(os.getenv("PART") or 1), tonumber(os.getenv("OF") or 1)
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local Wall, Own = require("apps/kos/wall"), require("apps/kos/corridorown")
local count
for _i, m in ipairs{ { Wall, "paintTo" }, { Wall, "_paint" }, { Own, "turn" } } do
    local real = m[1][m[2]]
    m[1][m[2]] = function(...) if count then count[m[2]] = (count[m[2]] or 0) + 1 end return real(...) end
end
local who = {}
local sd = UIManager.setDirty
function UIManager:setDirty(w, ...)
    if count then local f = debug.traceback("", 2):gsub("\n%s*", " < "):gsub("frontend/", ""):gsub("stack traceback:", ""):sub(1, 600) who[f] = (who[f] or 0) + 1 end
    return sd(self, w, ...)
end
local si = UIManager.schedule
function UIManager:schedule(t, fn, ...)
    if count then local d = debug.getinfo(fn, "S") local f = "TIMER " .. d.short_src .. ":" .. d.linedefined who[f] = (who[f] or 0) + 1 end
    return si(self, t, fn, ...)
end
local wall, i = nil, PART - OF
local function step()
    i = i + OF
    local it = wall.items[i]
    if not it then log("1 checks, 0 failed") return UIManager:quit(0) end
    if not it.app or os.getenv("ONLY") and not (" "..os.getenv("ONLY").." "):find(" "..it.app.id.." ",1,true) then return step() end
    local id, before = it.app.id, #UIManager._window_stack
    if wall.gone then Registry:launch(Registry.app("wall")) wall = Wall.current before = #UIManager._window_stack end
    local ok, p = pcall(wall.show, wall, id)
    UIManager:scheduleIn(4, function()
        local s = ok and type(p) == "table" and wall.live[p.id]
        count = {}
        local cpu = os.clock()
        UIManager:scheduleIn(3, function()
            local c = count
            count = nil
            log(("%-14s %s turn %d paintTo %d whole %d cpu %.0f ms"):format(id, s and (s.own and "sandbox" or "light") or "outside", c.turn or 0, c.paintTo or 0, c._paint or 0, 1000 * (os.clock() - cpu)))
            for f, k in pairs(who) do if k > 1 then log("  ", k, f) end end
            who = {}
            if s and s.own and (c.turn or 0) > 1 then log("    due", tostring(s:ask("run", "local U, t, o = require('ui/uimanager'), require('ui/time'), {} for _i, k in ipairs(U._task_queue) do local d = debug.getinfo(k.action, 'S') o[#o + 1] = d.short_src .. ':' .. d.linedefined .. ' in ' .. math.floor(t.to_s(k.time - t.now())) end return table.concat(o, ', ')"))) end
            if s and not s.own then local u, t = s.ui, {} for w in pairs(u._dirty) do local inn for _j, e in ipairs(u._window_stack) do if e.widget == w then inn = true end end t[#t+1] = tostring(type(w)=="table" and (w.name or w.title or w.id) or w) .. (inn and " in" or " not in the stack") end
                log("    left", tostring(s.asleep), "damage", tostring(s.damage), "rs", #u._refresh_stack, "rf", #u._refresh_func_stack, table.concat(t, ";")) end
            if s then wall:close(p, true) end
            while #UIManager._window_stack > before do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
            UIManager:scheduleIn(0.1, step)
        end)
    end)
end
Registry:launch(Registry.app("wall"))
UIManager:scheduleIn(1, function() wall = Wall.current wall.over = false wall:_changed() step() end)
