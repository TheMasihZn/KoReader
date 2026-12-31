-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The thumb area (apps/kos/thumbinput.lua), driven by touches like a finger's.
local U=require("ui/uimanager") for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
dofile(DIR .. "/pre.lua")
local Dev=require("device") local Screen=Dev.screen local det=Dev.input.gesture_detector local time=require("ui/time")
local TI,P,Ring,Act,D=require("apps/kos/thumbinput"),require("apps/kos/pointer"),require("apps/kos/thumbring"),require("apps/kos/actions"),require("apps/kos/dragshape")
local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows") local WS=require("apps/kos/workspace")
local Event=require("ui/event")
local SW,SH=Screen:getWidth(),Screen:getHeight()
local n,f=0,0
local L=function(...) local t={...} for i=1,#t do t[i]=tostring(t[i]) end io.stderr:write("DRIVE ",table.concat(t," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) U:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local BB=require("ffi/blitbuffer")
local function copy() local b=BB.new(SW,SH,Screen.bb:getType()) b:blitFrom(Screen.bb,0,0,0,0,SW,SH) return b end
local function differ(a,b) local d=0 for y=0,SH-1,3 do for x=0,SW-1,3 do if a:getPixel(x,y):getColor8().a~=b:getPixel(x,y):getColor8().a then d=d+1 end end end return d end
local dp=function(k) return Screen:scaleBySize(k) end
local tev={slot=0}
local function touch(x,y,up) tev.id,tev.x,tev.y,tev.timev=up and -1 or 1,x,y,time.now() for _,g in ipairs(det:feedEvent{tev}) do U:sendEvent(Event:new("Gesture",det:adjustGesCoordinate(g))) end end
local function ms() return time.to_us(time.monotonic())/1000 end
-- a touch along points in real time: 6 ms each; then rest (s) before lifting, or stays down
local function follow(pts,rest,done,stay) local i,t0=1,ms() touch(pts[1][1],pts[1][2])
    local function go() local due=math.min(#pts,1+math.floor((ms()-t0)/6)) while i<due do i=i+1 touch(pts[i][1],pts[i][2]) end
        if i<#pts then U:scheduleIn(0.005,go) else U:scheduleIn(rest or 0.001,function() if not stay then touch(pts[#pts][1],pts[#pts][2],true) end U:scheduleIn(0.25,done) end) end end
    U:scheduleIn(0.005,go) end
local cx,cy,rx,ry=SW-dp(120),SH-dp(170),dp(85),dp(95)
local function poly(k,fn) local t={} for i=0,k do local x,y=fn(i/k) t[#t+1]={math.floor(x+0.5),math.floor(y+0.5)} end return t end
local lasso=poly(90,function(t) local a=2*math.pi*t return cx+rx*math.cos(a)+6*math.sin(9*a),cy+ry*math.sin(a) end)
local function vee(size,k,dx) return poly(k or 40,function(t) return cx+(dx or 0)+size*(t-0.5),cy+size*((t<0.5 and 2*t or 2-2*t)-0.5) end) end
local function bow(size,k) return poly(k or 40,function(t) return cx+size/2*math.cos(math.pi*t),cy-size/2*math.sin(math.pi*t) end) end
local function zig(size) return poly(60,function(t) local u=t*3 local s=math.floor(math.min(u,2.999)) local v=u-s return cx+size*((s%2==0 and v or 1-v)-0.5),cy+size*(t-0.5) end) end
local steps={} local function add(x) steps[#steps+1]=x end
local function slot(id) local out for _,s in ipairs(TI._plan().slots) do if s.item.id==id then out=s.rect end end return out and {x=out.x+out.w/2,y=out.y+out.h/2} end
local clean -- the same desktop without the area
add(function(k) os.remove(require("apps/kos/home").get().."/kosMagic/magic.jsonl") check(not TI.shown(),"off at first") U:setDirty("all","full") k() end)
add(function(k) TI.setOn(true) U:scheduleIn(0.2,function() shot("setup") check(not TI.shown(),"being drawn") k() end) end)
add(function(k) follow(poly(20,function(t) return cx+20*t,cy end),0,function() check(not TI.shown(),"too small") k() end) end)
add(function(k) follow(lasso,0,function() check(TI.shown(),"drawn") shot("area") local s=TI._plan().slots check(#s>=5,"functions around it "..#s) L("slots",#s)
  for _,x in ipairs(s) do local r=x.rect check(r.x>=0 and r.y>=0 and r.x+r.w<=SW and r.y+r.h<=SH-require("apps/kos/navbar").height(),"on the screen, off the taskbar "..x.item.id) check(r.w>=x.item.text_w and r.h>=x.item.text_h+x.item.icon_size,"larger than its content") end
  local k2=G_reader_settings:readSetting("keyboard_reach_area") check(k2 and #k2.points==96 and k2.points[1][1]<=1,"shared with the keyboard") k() end) end)
-- painted many times: never over itself
add(function(k) local one=copy() local i=0 local function go() i=i+1 U:setDirty(i%2==0 and "all" or U._window_stack[1].widget,"ui") if i<8 then U:scheduleIn(0.03,go) else U:scheduleIn(0.1,function() local d=differ(one,copy()) check(d<30,"same after repaints "..d) k() end) end end go() end)
-- characters
add(function(k) local A=TI.alphabet() local function sh(p,q,r) return {p,q,r} end
  check(A:enroll(sh(vee(100),vee(140),vee(120)),{"do:app.formulas"}),"enrol vee") check(A:enroll(sh(bow(100),bow(140),bow(120)),{"a"}),"enrol bow") k() end)
add(function(k) follow(bow(dp(80),25),0,function() shot("letter") check(TI._row()=="a","letter "..tostring(TI._row())) k() end) end)
add(function(k) follow(bow(dp(110),90),0,function() check(TI._row()=="aa","slow and large "..tostring(TI._row())) k() end) end)
add(function(k) TI.erase() check(TI._row()=="a","erased") follow(zig(dp(90)),0,function() shot("unknown") check(TI._row()=="a","unknown changes nothing") check(slot("new"),"New is offered") TI.erase() k() end) end)
-- two characters in one touch: pause between them
add(function(k) local p=bow(dp(80),30) follow(p,0.5,function() local q=p[#p] check(TI._row()=="a","taken at the pause "..tostring(TI._row()))
   follow(poly(30,function(t) return q[1]+dp(80)*(1-math.cos(math.pi*t))/2,q[2]-dp(40)*math.sin(math.pi*t) end),0.001,function() k() end) end,true) end)
add(function(k) TI.erase() TI.erase() local before=#W.list follow(vee(dp(90)),0,function() check(#W.list==before+1,"opened the app: "..#W.list) shot("app") k() end) end)
-- into a text field
add(function(k) local d=require("ui/widget/inputdialog"):new{title="Field",buttons={{{text="Close",id="close",callback=function() end}}}} DLG=d U:show(d) U:scheduleIn(0.2,function() shot("field") follow(bow(dp(60)),0,function() check(d:getInputText()=="a","typed "..d:getInputText()) U:close(d) k() end) end) end)
-- the stick
add(function(k) local got={} local old=package.loaded["apps/kos/inputlayer"] or require("apps/kos/inputlayer") local tap=old.tap old.tap=function(x,y) got[#got+1]={x,y} end RESTORE=function() old.tap=tap end GOT=got
  touch(cx,cy) U:scheduleIn(0.5,function() local a=P.get() check(a and a.visible,"pointer") local x0=a and a.x local t=0 local paints=0 local real=U._repaint U._repaint=function(s,...) local go=next(s._dirty) local t1=ms() local r=real(s,...) if go then paints=paints+1 t=t+ms()-t1 end return r end
    touch(cx-dp(40),cy) U:scheduleIn(0.6,function() U._repaint=real local b=P.get() L(string.format("pointer moved %d px, %d frames, %.1f ms each",b.x-x0,paints,t/math.max(1,paints))) check(b.x<x0-50 and b.y==a.y,"moves left") check(math.abs(b.at/1000-os.time())<3,"clock time") shot("stick")
      check(#D.trail()==0,"no trail while it is a stick") touch(cx,cy) touch(cx,cy,true) check(TI.knocked()==false and #got==0,"a finger leaving is no knock") TI.knock() check(#got==1 and got[1][1]==math.floor(P.get().x),"knock clicks there") TI.knock() check(#got==2,"twice") k() end) end) end)
add(function(k) touch(cx,cy) touch(cx,cy,true) U:scheduleIn(0.3,function() check(#GOT==3,"a tap in the area clicks") check(TI.knocked() and #GOT==4,"knock after a pause") P.hide() RESTORE() k() end) end)
add(function(k) local got local send=U.sendEvent U.sendEvent=function(s,e) if e.handler=="onGesture" then got=e.args[1] end return send(s,e) end touch(cx+3,cy) touch(cx+3,cy,true) U.sendEvent=send check(got and got.ges=="tap" and got.pos.x==cx+3,"a tap goes below") k() end)
-- the ring
add(function(k) local ran=0 check(Ring.offer{id="t1",text="Confirm",callback=function() ran=ran+1 return true end},"offer") U:scheduleIn(0.2,function() local s=slot("t1") check(s,"offered place") shot("ring") touch(s.x,s.y) touch(s.x,s.y,true) check(ran==1,"tap runs it") 
   -- drawn out to it and waited, without lifting
   follow(poly(30,function(t) return cx+(s.x-cx)*t,cy+(s.y-cy)*t end),1.0,function() check(ran==2,"waited on it: "..ran) touch(s.x,s.y,true) check(ran==2,"not again on lifting") Ring.withdraw("t1") check(not slot("t1"),"withdrawn") k() end,true) end) end)
add(function(k) local m=slot("more") if not m then L("all fit") return k() end local a=TI._plan().slots[1].item.id touch(m.x,m.y) touch(m.x,m.y,true) U:scheduleIn(0.2,function() check(TI._plan().slots[1].item.id~=a,"turned") shot("more") k() end) end)
-- in a window
add(function(k) for _,a in ipairs(Reg:getApps()) do if a.id=="thumbinput" then APP=a end end check(APP,"app") Reg:launch(APP) U:scheduleIn(0.4,function() shot("settings") APP.plugin:openWindow() k() end) end)
add(function(k) U:scheduleIn(0.3,function() local w=W.list[#W.list] w=W.place(w,"float") U:scheduleIn(0.5,function() shot("window") local p,r=TI._plan(),w.rect check(p.window and TI.shown(),"in the window") check(p.rect.x>=r.x-2 and p.rect.x+p.rect.w<=r.x+r.w+2 and p.rect.y>=r.y-2 and p.rect.y+p.rect.h<=r.y+r.h+2,"inside it") w:close() U:scheduleIn(0.3,function() check(TI.shown() and not TI._plan().window,"back over everything") k() end) end) end) end)
add(function(k) local app for _,a in ipairs(Reg:getApps()) do if a.id=="alphabet" or a.id=="kosAlphabet" then app=a end end check(app,"alphabet") Reg:launch(app) U:scheduleIn(0.4,function() shot("alphabet") app.plugin:showCharacters() U:scheduleIn(0.4,function() shot("characters") k() end) end) end)
add(function(k) check(#Act.list()>60,"actions "..#Act.list()) local bad=0 for _,a in ipairs(Act.list(true)) do if not a.note then bad=bad+1 L("no note",a.id) end end check(bad==0,"explained") Act.pick("What does it do?",function() end) U:scheduleIn(0.3,function() shot("actions") k() end) end)
add(function(k) for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end TI.setOn(false) U:scheduleIn(0.5,function() U:setDirty("all","full") U:forceRePaint() clean=copy() TI.setOn(true) U:scheduleIn(0.5,function() U:forceRePaint() check(TI.shown(),"the area is remembered") check(differ(clean,copy())>100,"seen again") TI.setOn(false) U:scheduleIn(0.3,function() U:forceRePaint() local d=differ(clean,copy()) check(d<60,"no marks left "..d) shot("end") k() end) end) end) end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local good,e=xpcall(function() s(function() U:scheduleIn(0.2,nxt) end) end,debug.traceback) if not good then f=f+1 L("ERROR step "..i,e) U:scheduleIn(0.3,nxt) end end
nxt()
