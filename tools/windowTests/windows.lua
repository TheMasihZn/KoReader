-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
dofile(DIR .. "/pre.lua")
do local D=require("document/credocument") function D:getEPubCFIFromXPointer() end end
local U=require("ui/uimanager") local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows") local WS=require("apps/kos/workspace") local Event=require("ui/event") local Geom=require("ui/geometry") local time=require("ui/time")
local Dev=require("device") local Screen=Dev.screen local FM=require("apps/filemanager/filemanager")
local SW,SH=Screen:getWidth(),Screen:getHeight()
local n,f=0,0
local L=function(...) io.stderr:write("DRIVE ",table.concat({...}," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local function P(a) return a and Geom:new{x=a[1],y=a[2],w=0,h=0} end
local function g(kind,pos,start,e) U:sendEvent(Event:new("Gesture",{ges=kind,pos=P(pos),start_pos=P(start),end_pos=P(e),time=time.now(),relative={x=0,y=0},distance=0,direction="east"})) end
local apps={} for _,a in ipairs(Reg:getApps()) do apps[a.id]=a end
local function open(id,split) Reg:launch(apps[id],{split=split,force=true}) return W.list[#W.list] end
local function ws() return WS.instance end
local function rd() return require("apps/reader/readerui").instance end
local function sz(r) return r and (r.x..","..r.y.." "..r.w.."x"..r.h) or "nil" end
local function overlap(a,b) return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h end
local SS=require("apps/kos/subscreen")
local steps={} local function add(x) steps[#steps+1]=x end
os.execute("rm -rf /tmp/windowTests/books/long.sdr; mkdir -p /tmp/windowTests/books; for i in $(seq 1 400); do echo \"Line $i of a long book, with enough words that it wraps at the edge of the page and shows its width.\"; done > /tmp/windowTests/books/long.txt")
local A,B,C,D,R local OW,OH
-- a book beside docks
add(function() FM.instance:openFile("/tmp/windowTests/books/long.txt") end) add(function() end) add(function() end)
add(function() R=rd() check(R,"book open") A=open("studio",{place="left"}) end) add(function() end)
add(function() local r=SS.rectOf(R) shot("book-left") check(r and not overlap(r,A.rect) and r.x+r.w<=SW,"book beside dock "..sz(r).." dock "..sz(A.rect)) check(R.dimen.w==r.w and R.dimen.h==r.h,"book size "..R.dimen.w) check(Screen:getWidth()==SW,"screen untouched")
 local w=W.workArea() check(w.x==r.x and w.w==r.w,"workArea") 
 local p=R:getCurrentPage() g("tap",{r.x+r.w*0.9,r.y+r.h/2}) check(R:getCurrentPage()==p+1,"tap turns page "..p.."->"..R:getCurrentPage()) end)
add(function() B=open("formulas",{place="bottom"}) end) add(function() end)
add(function() local r=SS.rectOf(R) shot("book-two") check(not overlap(r,B.rect) and not overlap(r,A.rect),"book above bottom dock") g("tap",{r.x+r.w/2,r.y+5}) end) add(function() end)
add(function() shot("book-menu") local t=U:getTopmostVisibleWidget() check(t~=ws(),"menu opened") for _=1,3 do local q=U:getTopmostVisibleWidget() if q~=ws() then L("closing "..tostring(q.name)..sz(SS.rectOf(q)).." w="..tostring(q.dimen and q.dimen.w)) U:close(q) end end end)
add(function() ws():hidePane(B) end) add(function() check(R.dimen.h>SH*0.7,"book grows back "..R.dimen.h) ws():hideWorkspace() end) add(function() check(not SS.rectOf(R) and R.dimen.w==SW and R.dimen.h==SH,"book full again "..R.dimen.w.."x"..R.dimen.h) W.raise(A) end)
add(function() check(SS.rectOf(R),"book placed again") for _,p in ipairs(ws():allPanes()) do p:close(true) end end)
add(function() check(R.dimen.w==SW,"book full after closing") A=open("studio",{place="left"}) R:handleEvent(Event:new("Home")) end) add(function() end) add(function() end)
-- the desktop / Files / a book opened from the dock
local strip -- like the one that paints the taskbar and takes its touches: it lies over every window, a raised one too
add(function() shot("home") strip=require("ui/widget/widget"):new{toast=true,invisible=true,dimen=Geom:new{x=0,y=0,w=0,h=0},paintTo=function() end} U:show(strip) W.toFront(U._window_stack[1].widget) check(U._window_stack[#U._window_stack].widget==strip,"a raised window stays under the strip")
 W.raise(A) check(U._window_stack[#U._window_stack].widget==strip and U._window_stack[#U._window_stack-1].widget==ws(),"and the workspace, in front of the others") U:close(strip) end) add(function() end)
add(function() shot("home-dock") do local z={} for _,w in ipairs(U._window_stack) do z[#z+1]=tostring(w.widget.name or w.widget.title or "?") end L("stack "..table.concat(z,",").." front "..tostring(ws() and ws():isInFront()).." root "..tostring(ws() and ws().root)) end filemanagerutil=require("apps/filemanager/filemanagerutil") if FM.instance then FM.instance:openFile("/tmp/windowTests/books/long.txt") else L("no FM") end end) add(function() end) add(function() end) add(function() end)
add(function() R=rd() local r=R and SS.rectOf(R) shot("book-from-dock") check(r and ws():isInFront(),"opened book beside the dock "..sz(r)) if R then R:handleEvent(Event:new("Home")) end end) add(function() end) add(function() end)
-- full-screen app behind docks
add(function() for _,p in ipairs({unpack(W.list)}) do p:close(true) end dofile(DIR .. "/pre.lua") G_reader_settings:delSetting("kos_place_studio") C=open("alphabet") check(not C.workspace,"full") A=open("studio",{place="left"}) end) add(function() end)
add(function() shot("app-behind") check(C._place and C._place.x>=A.rect.x+A.rect.w,"app shrinks "..sz(C._place)) check(C.content_width<=C._place.w,"content") check(C.config and C.config.width,"config") ws():hidePane(A) end) add(function() end)
add(function() check(C._place and C._place.x==ws().stripe_w,"beside the stripe "..sz(C._place)) shot("app-stripe") A:close(true) end) add(function() end)
add(function() check(C._place==nil,"full again") end)
-- stuck drag
add(function() C=W.place(C,"tile") A=open("studio",{place="left"}) end)
add(function() local d=ws().dividers[1] local p={d.rect.x+3,d.rect.y+300} local w=A.rect.w g("pan",{p[1]+60,p[2]},p) check(ws().drag,"divider drag") shot("divider") g("two_finger_pan_release",{p[1]+60,p[2]}) check(not ws():_dragging(),"other gesture ends it") g("pan",{p[1]+60,p[2]},p) check(ws().drag,"again") g("pan",{900,700},{800,600}) check(not ws().drag,"other finger ends it") check(A.rect.w==w,"dock unchanged") end)
-- float edges, three fingers through the detector
local det=Dev.input.gesture_detector
local function fingers(k,id) local t={} for i,p in ipairs(k) do t[i]={slot=i-1,id=id or i,x=p[1],y=p[2],timev=time.now()} end det:feedEvent(t) end
local function three(cx,cy,r1,r2) for i=0,5 do local r=r1+(r2-r1)*i/5 fingers{{cx-r,cy},{cx+r,cy-r/2},{cx,cy+r}} end fingers({{cx-r2,cy},{cx+r2,cy},{cx,cy+r2}},-1) end
add(function() D=open("formulas",{place="float"}) local r=D.rect:copy() g("pan",{r.x+r.w+60,r.y+r.h/2},{r.x+r.w+5,r.y+r.h/2}) g("pan_release",{r.x+r.w+60,r.y+r.h/2}) check(D.rect.w>=r.w+50,"right edge from just outside "..D.rect.w-r.w)
 r=D.rect:copy() local down=math.max(30,require("apps/kos/ui/quantum").rows(1)) g("pan",{r.x+r.w/2,r.y+down},{r.x+r.w/2,r.y-6}) g("pan_release",{r.x+r.w/2,r.y+down}) check(D.rect.h<=r.h-30,"top edge") end)
add(function() local r=D.rect:copy() three(r.x+r.w/2,r.y+r.h/2,150,100) check(D.rect.w<r.w*0.75 and D.rect.w>=r.w*0.6 or D.rect.w==ws().min_size,"pinch float "..r.w.."->"..D.rect.w) check(not ws():_dragging(),"done") shot("pinched") end)
add(function() W.minimize(D) local r=A.rect:copy() three(r.x+r.w/2,r.y+r.h/2,100,130) check(A.rect.w>r.w*1.15 or A.rect.h>r.h*1.15,"spread dock "..r.w.."->"..A.rect.w) end)
add(function() local r=C.rect:copy() three(r.x+r.w/2,r.y+r.h/2,150,90) check(C.place=="float" and C.rect.w<r.w*0.8,"pinch centre floats") end)
-- fold: another screen size
-- gather, spread
add(function() W.gatherAll() for _,p in ipairs(ws():allPanes()) do check(p.place=="tile","gathered") end shot("gather") end)
add(function() W.spreadAll() local v=ws():allPanes() local hit=0 for i,p in ipairs(v) do check(p.place=="float","spread") for j=i+1,#v do if overlap(p.rect,v[j].rect) then hit=hit+1 end end end L("spread overlaps "..hit) shot("spread") check(G_reader_settings:readSetting("kos_place_studio").place=="left","app keeps its own place") end)
-- desktops
add(function() W.newDesktop() check(W.desktops().count==2 and W.desktops().current==2,"new desktop") check(WS.instance==nil,"empty") end) add(function() shot("desk2") local E=open("pendulums",{place="right"}) check(E.desk==2 and #ws():allPanes()==1,"window on 2") W.switchDesktop(1) end)
add(function() check(ws() and ws().shown and #ws():allPanes()==3,"desktop 1 back") shot("desk1") W.moveToDesktop(D,2) check(#ws():allPanes()==2 and D.desk==2,"moved") W.raise(D) check(W.desktops().current==2 and ws():isVisible(D),"raise switches") shot("desk2b") end)
add(function() W.closeDesktop(2) check(W.desktops().count==1 and #ws():allPanes()==4,"closed desktop: "..#ws():allPanes()) end)
add(function() W.showSwitcher() end) add(function() shot("switcher") U:close(U:getTopmostVisibleWidget()) for _,p in ipairs(ws():allPanes()) do p:close(true) end check(#W.list==0 and WS.instance==nil and next(WS.desktops)==nil,"all closed") end)
add(function() G_reader_settings:saveSetting("kos_open_as","window") C=open("themes") check(C.place=="float","opens as window") ws():toggleMaximize(C) C:close(true) end)
add(function() C=open("themes") check(C.workspace,"in ws") G_reader_settings:delSetting("kos_open_as") C:close(true) end)
-- the screen changes: fold and unfold
local function resize(w,h) local s=Screen s:_newBB(w,h) s.screen_size.w,s.screen_size.h=w,h SW,SH=s:getWidth(),s:getHeight() local z=s:getSize() for _,e in ipairs{"SetDimensions","ScreenResize","RedrawCurrentPage"} do U:broadcastEvent(Event:new(e,z)) end end
local F0
add(function() require("apps/reader/readerui"):showReader("/tmp/windowTests/books/long.txt") end) add(function() end) add(function() end)
add(function() R=rd() A=open("studio",{place="left"}) D=open("formulas",{place="float"}) F0=D.rect:copy() end) add(function() end)
add(function() local ow,oh=SW,SH OW,OH=ow,oh resize(math.floor(ow*0.6),math.floor(oh*0.7)) check(SW<ow,"screen resized "..SW.."x"..SH) end) add(function() end)
add(function() local r=SS.rectOf(R) shot("folded") check(math.abs(D.rect.w-F0.w*0.6)<=require("apps/kos/ui/quantum").rows(1) or D.rect.w==ws().min_size,"float follows w "..F0.w.."->"..D.rect.w) check(math.abs(D.rect.h-F0.h*0.7)<=require("apps/kos/ui/quantum").rows(1),"float follows h") check(r and r.x+r.w<=SW and not overlap(r,A.rect) and R.dimen.w==r.w,"book follows "..sz(r)) resize(OW,OH) end) add(function() end)
add(function() shot("unfolded") check(math.abs(D.rect.w-F0.w)<4 or F0.w*0.6<ws().min_size,"back "..D.rect.w) check(not overlap(SS.rectOf(R),A.rect),"book") for _,p in ipairs(ws():allPanes()) do p:close(true) end end)
add(function() dofile(DIR .. "/pre.lua") D=open("themes",{place="float"}) D=W.place(D,"float",{want={x=10,y=60,w=SW-20,h=math.max(ws().min_size,math.floor(SH*0.2))}})
 D.build=function(_,w) return require("ui/widget/textboxwidget"):new{text=("tall "):rep(3000),face=require("ui/font"):getFace("infofont",18),width=w} end D:refresh() end) add(function() end)
add(function() local sc=D._scroller check(sc,"tall content scrolls") if not sc then return end shot("scroll0") local d=D.dimen local x,y=d.x+d.w/2,d.y+d.h*0.8 g("swipe",{x,y},nil,{x,y-120}) local e=Event:new("Gesture",{ges="swipe",pos=P{x,y},end_pos=P{x,y-120},distance=120,direction="north",time=time.now()}) U:sendEvent(e) check(sc:getScrolledOffset().y>50,"swipe scrolls "..sc:getScrolledOffset().y) end) add(function() end)
add(function() shot("scroll1") local o=D._scroller:getScrolledOffset().y D:refresh() check(D._scroller and D._scroller:getScrolledOffset().y==o,"stays after refresh") D:close(true) end)
-- a program that says where its rows go (apps/kos/ui/place.lua): pages to the right, the buttons stay
add(function() D=open("pendulums",{place="float"}) D=W.place(D,"float",{want={x=10,y=60,w=SW-20,h=math.max(ws().min_size,math.floor(SH*0.2))}}) end) add(function() end)
add(function() local p=D.placed check(p and p.displays>1,"low window: more than one page") if not p then return end shot("page1") local bar=p[1].bar or p.bar check(not bar or bar.overlap_offset[2]+bar.height<=p.places()[-1].y,"the line is above the buttons") local low=p.places()[-1].y local d=D.dimen local x,y=d.x+d.w/2,d.y+d.h*0.3
 U:sendEvent(Event:new("Gesture",{ges="swipe",pos=P{x,y},end_pos=P{x-200,y},distance=200,direction="west",time=time.now()})) check(D.place_state.page==2,"swipe turns the page "..D.place_state.page) D:refresh() check(D.place_state.page==2 and D.placed.places()[-1].y==low,"stays after refresh") end) add(function() shot("page2") D:close(true) end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local ok,e=xpcall(s,debug.traceback) if not ok then f=f+1 L("ERROR step "..i,e) end U:scheduleIn(0.35,nxt) end
nxt()
