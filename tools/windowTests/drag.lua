-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The drag shape (apps/kos/dragshape.lua), driven by touches like a finger's, 4 ms apart.
local U=require("ui/uimanager") for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
dofile(DIR .. "/pre.lua")
local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows") local WS=require("apps/kos/workspace") local time=require("ui/time")
local Dev=require("device") local Screen=Dev.screen local det=Dev.input.gesture_detector
local ok,D=pcall(require,"apps/kos/dragshape") if not ok then D=nil end
local SW,SH=Screen:getWidth(),Screen:getHeight()
local n,f=0,0
local L=function(...) io.stderr:write("DRIVE ",table.concat({...}," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local function sz(r) return r and (r.x..","..r.y.." "..r.w.."x"..r.h) or "nil" end
local function ms() return time.to_us(time.monotonic())/1000 end
local apps={} for _,a in ipairs(Reg:getApps()) do apps[a.id]=a end
local function open(id,split) Reg:launch(apps[id],{split=split,force=true}) return W.list[#W.list] end
local function ws() return WS.instance end
local Event=require("ui/event")
local tev={slot=0} -- the detector keeps this table for as long as the finger is down
local function touch(x,y,up) tev.id,tev.x,tev.y,tev.timev=up and -1 or 1,x,y,time.now() for _,g in ipairs(det:feedEvent{tev}) do U:sendEvent(Event:new("Gesture",det:adjustGesCoordinate(g))) end end
local function bar(p) local r=p.rect return r.x+math.floor(r.w*0.3), p.bar_low and r.y+r.h-20 or r.y+20 end
-- copy of the screen without the drag's marks, to compare afterwards
local BB=require("ffi/blitbuffer") local ffi=require("ffi")
local function copy() local b=BB.new(SW,SH,Screen.bb:getType()) b:blitFrom(Screen.bb,0,0,0,0,SW,SH) return b end
local function differ(a,b,skip) local d=0 for y=0,SH-1,3 do for x=0,SW-1,3 do if not (skip and skip(x,y)) then if a:getPixel(x,y):getColor8().a~=b:getPixel(x,y):getColor8().a then d=d+1 end end end end return d end
-- a drag along points, one touch every 4 ms; done(repaints, ms spent in repaints)
local real=U._repaint local reps,spent=0,0
U._repaint=function(self,...) local dirty=next(self._dirty) local t=ms() local r=real(self,...) if dirty then reps=reps+1 spent=spent+ms()-t end return r end
local function drag(x0,y0,x1,y1,steps,mid,done)
    reps,spent=0,0 touch(x0,y0) local i,t0=0,ms()
    -- like a real finger: the touches don't wait for the screen, those that are due come one after another
    local function go() local due=math.min(steps,math.floor((ms()-t0)/4)) while i<due do i=i+1 touch(x0+(x1-x0)*i/steps,y0+(y1-y0)*i/steps) end
        if i<steps then U:scheduleIn(0.004,go) else U:scheduleIn(0.3,function() mid() end) U:scheduleIn(0.6,function() touch(x1,y1) touch(x1,y1,true) U:scheduleIn(0.5,done) end) end end
    U:scheduleIn(0.02,go)
end
local steps={} local function add(x) steps[#steps+1]=x end
local A,B,clean,x,y
add(function(k) G_reader_settings:delSetting("kos_spen_mode") A=open("studio",{place="left"}) B=open("formulas",{place="float"}) k() end) add(function(k) k() end)
add(function(k) x,y=bar(B) local from=B.rect:copy() local dx,dy=-60,-50
  drag(x,y,x+dx,y+dy,60,function() shot("move")
    if D then local s=D.stats L(string.format("move: %d touches, %d frames, %.1f ms a frame, %d repaints of windows",s.touches,s.frames,s.ms/s.frames,reps))
      check(reps<=4,"windows are painted only at the start: "..reps) check(ws().move and ws().move.lifted==B,"the window is lifted") local r=D.rect() check(r and r.x==from.x+dx and r.y==from.y+dy,"shape under the finger "..sz(r).." from "..sz(from))
      check(s.frames<=s.touches,"never more frames than touches")
    else L(string.format("old: %d repaints, %.1f ms each",reps,spent/reps)) end
  end,function() check(not ws():_dragging(),"over") check(B.rect.x==math.max(0,from.x+dx),"window moved "..sz(B.rect)) if D then check(not D.active(),"shape gone") end k() end) end)
if D then
-- slow drawing: late places are skipped
add(function(k) local blit=Screen.refreshFastImp Screen.refreshFastImp=function(...) require("ffi/util").usleep(25000) return blit(...) end
  x,y=bar(B) drag(x,y,x+50,y+40,80,function() local s=D.stats L(string.format("slow screen: %d touches, %d frames",s.touches,s.frames)) check(s.frames<s.touches/2,"skipped late frames "..s.frames.."/"..s.touches) local r=D.rect() check(r and math.abs(r.x-(B.rect.x+50))<=1,"still at the finger "..sz(r).." "..sz(B.rect)) end,function() Screen.refreshFastImp=blit k() end) end)
-- what was covered comes back
add(function(k) clean=copy() x,y=bar(B) local from=B.rect:copy() drag(x,y,x+40,y-30,30,function() end,function() x,y=bar(B) drag(x,y,x-(B.rect.x-from.x),y-(B.rect.y-from.y),30,function() end,function() check(sz(B.rect)==sz(from),"back "..sz(B.rect)) check(differ(clean,copy())<40,"no marks left: "..differ(clean,copy())) k() end) end) end)
-- an edge: the shape becomes the landing place
add(function(k) x,y=bar(B) drag(x,y,SW-3,math.floor(SH/2),50,function() shot("edge") local r,want=D.rect(),ws():_edgePreview("right") check(ws().move and ws().move.edge=="right","edge") check(r and math.abs(r.x-want.x)<=3 and math.abs(r.w-want.w)<=3,"shape glides to the landing place "..sz(r).." want "..sz(want)) end,function() check(B.place=="right","docked "..tostring(B.place)) B=W.place(B,"float") k() end) end)
-- to the landing place and back without a jump, in place and in speed
add(function(k) local paint,seen=D._paint,{} D._paint=function(bb,r,style) seen[#seen+1]={t=ms(),x=r.x,w=r.w,h=r.h,style=style} return paint(bb,r,style) end
  local function smooth(what) local far,steps=0,0 for i=2,#seen do local a,b=seen[i-1],seen[i] local speed=math.abs(b.x-a.x)/math.max(4,b.t-a.t) far=math.max(far,speed) if b.w~=a.w then steps=steps+1 end end
    L(string.format("glide %s: %d pictures, %d of them change the size, fastest %.1f px/ms",what,#seen,steps,far)) check(steps>=3,what..": in steps "..steps) end
  local blit=Screen.refreshFastImp Screen.refreshFastImp=function(...) if seen[#seen] and seen[#seen].style=="place" then require("ffi/util").usleep(40000) end return blit(...) end -- a slow glide says nothing about the picture
  x,y=bar(B) local from=B.rect:copy() touch(x,y) touch(x+30,y+30) touch(x+40,y+40)
  U:scheduleIn(0.3,function() local start=D.rect() seen={} touch(SW-3,math.floor(SH/2))
    U:scheduleIn(0.5,function() local want=ws():_edgePreview("right") local e=seen[1] check(e and math.abs(e.x-start.x)<=math.abs(want.x-start.x)*0.5,"starts where it was "..tostring(e and e.x).." from "..start.x)
      smooth("to the edge") check(sz(D.rect())==sz(want),"arrives "..sz(D.rect())) seen={} touch(x+40,y+40)
      U:scheduleIn(0.5,function() smooth("back") local r=D.rect() check(r.w==from.w and r.h==from.h and r.x==from.x+40,"at the finger again "..sz(r)) check(seen[#seen].style=="window","the picture again "..seen[#seen].style)
        local count=#seen U:scheduleIn(0.2,function() check(#seen==count,"no frames once it is still") D._paint=paint Screen.refreshFastImp=blit touch(x,y) touch(x,y,true) U:scheduleIn(0.5,k) end) end) end) end) end)
-- S Pen mode
add(function(k) x,y=bar(B) drag(x,y,x+30,y-60,30,function() check(#D.trail()==0,"no trail while the mode is off") end,k) end)
add(function(k) clean=copy() G_reader_settings:makeTrue("kos_spen_mode") local r=A.rect drag(r.x+30,r.y+r.h-200,r.x+r.w-40,r.y+r.h-420,60,function() shot("trail") check(D.active() and #D.trail()>=55,"trail holds every touch: "..#D.trail()) check(not D.rect(),"no shape") L("repaints by the app under the pen: "..reps) check(differ(clean,Screen.bb)>50,"visible: "..differ(clean,Screen.bb)) end,function() check(not D.active(),"over") k() end) end)
add(function(k) x,y=bar(B) drag(x,y,x-60,y-70,40,function() shot("windowTrail") check(D.rect() and #D.trail()>=35,"window and trail "..#D.trail()) end,function() check(not D.active() and not ws():_dragging(),"over") G_reader_settings:delSetting("kos_spen_mode") k() end) end)
-- e-ink
add(function(k) Dev.hasEinkScreen=function() return true end ws():relayout() local px=0 local imp=Screen.refreshFastImp Screen.refreshFastImp=function(s,a,b,w,h,...) px=px+w*h return imp(s,a,b,w,h,...) end
  x,y=bar(B) local area=B.rect.w*B.rect.h drag(x,y,x+60,y+40,100,function() shot("eink") local s=D.stats L(string.format("e-ink: %d touches, %d frames, %.1f%% of the window's pixels refreshed a frame",s.touches,s.frames,100*px/s.frames/area)) check(s.frames<=9,"paced "..s.frames) check(not ws().move.lifted,"window stays") check(px/s.frames<area*0.25,"edges only") end,function() Screen.refreshFastImp=imp Dev.hasEinkScreen=function() return false end ws():relayout() U:setDirty("all","ui") U:scheduleIn(0.5,k) end) end)
-- with the split and the floating keyboard open: what they cover is bent beside them (apps/kos/lensview.lua)
for _,mode in ipairs{"split","floating"} do
local I
add(function(k) G_reader_settings:saveSetting("keyboard_lens",true) G_reader_settings:saveSetting("keyboard_mode",mode) G_reader_settings:makeTrue("virtual_keyboard_enabled")
  I=require("ui/widget/inputdialog"):new{title="Note",input="",buttons={{{text="OK",callback=function() end}}}} U:show(I) I:onShowKeyboard() U:scheduleIn(1,k) end)
add(function(k) shot("kbd-"..mode) local K=require("apps/kos/kbdplace") local Lens=require("apps/kos/lensview") check(K.keyboard and K.keyboard.visible,mode..": keyboard open") check(Lens.active(),mode..": bent")
  local bent=Lens.bent clean=copy() local from=B.rect:copy() L("kbd",mode,sz(from),sz(K.keyboard.placement_rect),tostring(bent))
  D.grab(from) D.to({x=from.x-40,y=from.y-30,w=from.w,h=from.h},"window")
  U:scheduleIn(0.3,function() shot("kbd-"..mode.."-drag") check(D.active(),mode..": shape") U:setDirty("all","ui") U:scheduleIn(0.3,function() shot("kbd-"..mode.."-painted")
    D.finish() U:scheduleIn(0.5,function() U:setDirty("all","ui") U:scheduleIn(0.5,function() shot("kbd-"..mode.."-after") check(differ(clean,copy())<40,mode..": no marks left: "..differ(clean,copy())) k() end) end) end) end) end)
-- a window partly under the keyboard: its picture would hold keys, so the outline moves
add(function(k) local r=require("apps/kos/kbdplace").keyboard.placement_rect local from={x=r.x+20,y=r.y-200,w=300,h=300} D.grab(from) D.to({x=from.x-20,y=from.y-60,w=300,h=300},"window")
  U:scheduleIn(0.3,function() shot("kbd-"..mode.."-outline") check(D.rect() and not D.ready(),mode..": outline over the keyboard") D.finish()
    U:scheduleIn(0.5,function() check(differ(clean,copy())<40,mode..": no marks of the outline: "..differ(clean,copy())) k() end) end) end)
add(function(k) U:close(I) U:scheduleIn(0.5,k) end)
end
-- a cancelled drag
add(function(k) x,y=bar(B) touch(x,y) touch(x+40,y+40) touch(x+60,y+50) U:scheduleIn(0.2,function() check(D.active(),"on") ws():_cancelDrag() check(not D.active(),"cancelled") touch(x+60,y+50,true) U:scheduleIn(0.4,function() check(not D.active() and not ws():_dragging(),"stays over") k() end) end) end)
end
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local good,e=xpcall(function() s(function() U:scheduleIn(0.3,nxt) end) end,debug.traceback) if not good then f=f+1 L("ERROR step "..i,e) U:scheduleIn(0.3,nxt) end end
nxt()
