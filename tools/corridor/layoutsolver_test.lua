-- run from the repository root:  luajit tools/corridor/layoutsolver_test.lua
package.path = "./frontend/?.lua;" .. package.path
local L = require("apps/kos/layoutsolver")
local fails, n = 0, 0
local function check(c, m) n = n + 1; if not c then fails = fails + 1; print("FAIL", m) end end

-- Fold 5 folded (904x2316) and open (1812x2176), S23 FE (1080x2340), external 1920x1080, Kindle 1072x1448
local screens = {
    { name = "fold-folded", w = 904, h = 2316, insets = { top = 80, bottom = 48 } },
    { name = "fold-open", w = 1812, h = 2176, insets = { top = 80, bottom = 48 } },
    { name = "fold-open-kb", w = 1812, h = 2176, insets = { top = 80, bottom = 48 }, keyboard = 700 },
    { name = "s23fe-land", w = 2340, h = 1080, insets = { left = 90, right = 48 } },
    { name = "external", w = 1920, h = 1080 },
    { name = "kindle", w = 1072, h = 1448 },
    { name = "tiny", w = 300, h = 200 },
}
local sets = {
    {},
    { { id = "a", focused = true } },
    { { id = "a", aspect = 16 / 9 } },
    { { id = "sim", kind = "assistant" }, { id = "app", focused = true } },
    { { id = "a" }, { id = "b", aspect = 4 / 3, focused = true }, { id = "c" } },
    { { id = "a" }, { id = "b" }, { id = "c" }, { id = "d" }, { id = "e" }, { id = "f", focused = true } },
}
for _, s in ipairs(screens) do
    for k, ws in ipairs(sets) do
        local r = L.solve(s, ws)
        local ok, why = L.check(s, r)
        check(ok, s.name .. " set " .. k .. ": " .. tostring(why))
        for _, w in ipairs(ws) do
            if w.focused then check(r.windows[w.id] ~= nil, s.name .. " focused window hidden, set " .. k) end
        end
    end
end
-- 1/3 : 2/3 split on the open Fold
local r = L.solve({ w = 1812, h = 2176 }, { { id = "sim" }, { id = "app" } }, { columns_above_ratio = 0.5 })
check(r.mode == "columns" and r.windows.sim.w == 604 and r.windows.app.w == 1208, "1/3:2/3 columns " .. tostring(r.windows.sim.w))
-- keyboard is a filler, windows stay above it
r = L.solve({ w = 1000, h = 2000, keyboard = 600 }, { { id = "a" } })
check(r.windows.a.h == 1400, "above keyboard")
-- rules from a file
local p = os.tmpname()
local f = io.open(p, "w"); f:write("{ two_window_shares = { 1, 1 } }"); f:close()
local rules = L.loadRules(p); os.remove(p)
r = L.solve({ w = 1000, h = 500 }, { { id = "a" }, { id = "b" } }, rules)
check(r.windows.a.w == 500, "rules file halves")
print(fails == 0 and ("ALL OK (" .. n .. " checks)") or (fails .. " of " .. n .. " failed"))
os.exit(fails == 0 and 0 or 1)
