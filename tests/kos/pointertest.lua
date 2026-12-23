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
