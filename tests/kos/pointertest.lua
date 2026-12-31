-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The pointer crossing a bent picture that leaps by 300 px: it glides over, with a made-up clock, screen and lens.
package.path = "frontend/?.lua;" ..package.path
local now,q=0,{}
package.loaded["ui/uimanager"]={scheduleIn=function(_,d,f) q[#q+1]={now+d,f} end,unschedule=function(_,f) for i=#q,1,-1 do if q[i][2]==f then table.remove(q,i) end end end}
package.loaded["device"]={screen={getWidth=function() return 1000 end,getHeight=function() return 1000 end,scaleBySize=function(_,x) return x end},hasEinkScreen=function() return false end}
package.loaded["ui/time"]={monotonic=function() return now end,realtime=function() return now end,to_us=function(t) return t*1e6 end,to_ms=function(t) return t*1e3 end}
package.loaded["apps/kos/lensview"]={toScreen=function(x,y) return x<500 and x or x+300,y end}
local P=require("apps/kos/pointer") P.moveTo(400,500,"stick")
local last,most,frames=P.rect().x,0,0
for i=1,120 do now=now+0.016 local due={} for k=#q,1,-1 do if q[k][1]<=now+1e-9 then due[#due+1]=table.remove(q,k)[2] end end for _,f in ipairs(due) do f() end
 if i<=30 then P.nudge(5,0,"stick") end local x=P.rect().x most=math.max(most,math.abs(x-last)) last=x end
assert(most<100 and last+1==550+300)
print("pointer ok")

-- In the bent picture above and between the halves of a split keyboard, with the real lens: pushed evenly from above
-- into the gap, the pointer is seen at most about a quarter faster than on the flat screen (Lens.pace joins smoothly), and its speed never jumps.
local Lens = require("apps/kos/lens")
package.loaded["device"].screen.getHeight = function() return 1700 end
local map = assert(Lens.forKeyboard({ mode = "split", visible = true, rect = { x = 0, y = 1100, w = 1000, h = 540 },
    gap = { x = 350, y = 1100, w = 300, h = 540 }, seam = 22 }, { x = 0, y = 0, w = 1000, h = 1700 }))
assert(map.kind == "strip")
local view = package.loaded["apps/kos/lensview"]
view.active = function() return map end
view.toScreen = function(x, y) local a, b = map:toScreen(x, y) return a or x, b or y end
-- Pushes 3 px a frame for so many frames; returns the fastest and slowest seen step, the largest change, the end.
local function ride(x0, y0, dx, dy, frames)
    P.hide()
    P.moveTo(x0, y0, "stick")
    local x, y = view.toScreen(x0, y0)
    local before, most, least, change = nil, 0, 9, 0
    for _ = 1, frames do
        now = now + 0.016
        P.nudge(dx, dy, "stick")
        local p = P.get()
        local nx, ny = view.toScreen(p.x, p.y)
        local step = math.sqrt((nx - x) ^ 2 + (ny - y) ^ 2)
        most, least = math.max(most, step), math.min(least, step)
        if before then change = math.max(change, math.abs(step - before)) end
        x, y, before = nx, ny, step
    end
    print(string.format("from %d, %d: seen %.2f to %.2f px a frame, largest change %.2f", x0, y0, least, most, change))
    return most, least, change, P.get()
end
for _, column in ipairs{ 500, 420, 200, 30 } do
    local most, _, change, p = ride(column, 300, 0, 3, 420)
    assert(most < 3.9 and change < 0.6 and p.y > 1200, "down into the gap at " .. column .. ", ends at " .. p.y)
end
local most, least, _, p = ride(100, 1300, 3, 0, 250)
assert(most < 1.6 and least > 0.4 and p.x > 800, "across the gap, where 1000 px are seen in 300")
-- Straight through the middle of a floating keyboard: slower near it, but it gets to the other side.
for _, smooth in ipairs{ false, true } do -- straight beside it, and bent around it
map = assert(Lens.forKeyboard({ mode = "floating", smooth = smooth, visible = true, rect = { x = 300, y = 700, w = 400, h = 300 } },
    { x = 0, y = 0, w = 1000, h = 1700 }))
for _, column in ipairs{ 500, 503, 530, 620 } do
    p = select(4, ride(column, 400, 0, 3, 500))
    assert(p.y > 1100, "past the keyboard at " .. column .. ": " .. p.y)
end
end
print("pointer pace ok")
