-- The control for time (apps/kos/ui/timebar.lua): its place, the drag, and the past of a simulation.
package.path = "frontend/?.lua;" .. package.path
for _i, name in ipairs{ "ffi/blitbuffer", "device", "ui/font", "ui/geometry", "ui/widget/textwidget", "ui/uimanager" } do
    package.preload[name] = function() return {} end
end
package.preload["ui/widget/container/inputcontainer"] = function() return { extend = function(_, t) return t end } end
package.preload["apps/kos/ui/quantum"] = function() return { scale = function(n) return n end } end
local TimeBar = require("apps/kos/ui/timebar")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

local room = { x = 0, y = 0, w = 400, h = 900 }
local r = TimeBar.rect(room, { 1, 1 }, 40, 6)
check(r.x == 360 and r.y == 660 and r.w == 40 and r.h == 240, "the lower right end")
for _i, p in ipairs{ { 0, 0 }, { 0.3, 0.7 }, { 1, 0.5 } } do
    r = TimeBar.rect(room, p, 40, 6)
    local back = TimeBar.placeAt(room, r.x, r.y, r.w, r.h)
    check(math.abs(back[1] - p[1]) < 0.002 and math.abs(back[2] - p[2]) < 0.002, "it is found again where it was put")
end
check(TimeBar.rect({ x = 0, y = 0, w = 400, h = 130 }, { 1, 1 }, 40, 6).h == 120, "low room: fewer whole quanta")
check(TimeBar.move(10, 50, 100, 60, 0) == 40, "down is after")
check(TimeBar.move(10, -50, 100, 60, 0) == 0, "up is before, and there is nothing before 0")
check(math.abs(TimeBar.move(10, 50, 100, 60, 3) - 13) < 1e-9, "far beside the line it is finer")

-- a simulation that can only go forward, and is not the same for the same step: x' = a x mod m
local function advance(s) s.x = s.x * 16807 % 2147483647 s.log[#s.log % 5 + 1] = s.x end
local function copy(s) local l = {} for i, v in ipairs(s.log) do l[i] = v end return { x = s.x, log = l } end
local sim = { x = 7, log = {} }
local H, truth = TimeBar.History.new({ keep = copy, back = copy, advance = advance }, sim), { [0] = 7 }
for k = 1, 3000 do advance(sim) H:seen(sim) truth[k] = sim.x end
local count = 0
for _k in pairs(H.states) do count = count + 1 end
check(count <= 241 and H.last == 3000, "bounded: " .. count)
for _i, k in ipairs{ 0, 1, 2, 15, 16, 17, 1499, 2999, 3000 } do check(H:at(k).x == truth[k], "frame " .. k) end
sim = H:at(1234)
check(H.last == 3000 and H:at(2000).x == truth[2000], "after going back, what came after is still there")
sim = H:at(1234) advance(sim) H:seen(sim)
check(H.last == 1235 and H:at(1235).x == truth[1235], "going on from there, what came after begins anew")
check(H:at(1234).x == truth[1234], "the past stays")
check(TimeBar.History.new({ keep = function() end }, {}).last == 0, "what can't be kept has no past")
print(("timebar: %d checks, %d failed"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
