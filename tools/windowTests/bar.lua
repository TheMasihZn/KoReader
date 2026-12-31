-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
dofile(DIR .. "/pre.lua")
local U=require("ui/uimanager") local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows") local WS=require("apps/kos/workspace") local Event=require("ui/event") local Geom=require("ui/geometry") local time=require("ui/time")
local TB=require("apps/kos/wintitlebar") TB.atBottom=function() return true end
local Dev=require("device") local Screen=Dev.screen local SW,SH=Screen:getWidth(),Screen:getHeight()
local n,f=0,0
local L=function(...) io.stderr:write("DRIVE ",table.concat({...}," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local function P(a) return a and Geom:new{x=a[1],y=a[2],w=0,h=0} end
local function g(kind,pos,start,e) U:sendEvent(Event:new("Gesture",{ges=kind,pos=P(pos),start_pos=P(start),end_pos=P(e),time=time.now(),relative={x=0,y=0},distance=0,direction="east"})) end
local function drag(a,b) for i=1,6 do g("pan",{a[1]+(b[1]-a[1])*i/6,a[2]+(b[2]-a[2])*i/6},a) end g("pan_release",b) end
local apps={} for _,a in ipairs(Reg:getApps()) do apps[a.id]=a end
local function open(id,split) Reg:launch(apps[id],{split=split,force=true}) return W.list[#W.list] end
local function ws() return WS.instance end
local function sz(r) return r and (r.x..","..r.y.." "..r.w.."x"..r.h) or "nil" end
local function bar(p) if p.workspace then local d=p.dimen return {d.x+d.w*0.45,d.y+d.h-p.title_bar:getHeight()/2-3} end local r=p.bar_rect return {r.x+r.w*0.45,r.y+r.h/2} end
local function tapclose(p) local d=p.dimen or p.bar_rect local x=(p.workspace and p.dimen.x+p.dimen.w or SW)-25 g("tap",{x,bar(p)[2]}) end
local A,B,C local steps={} local function add(x) steps[#steps+1]=x end
add(function() A=open("studio") check(A.bar_low and A.bar_rect.y>SH*0.7,"bar low "..sz(A.bar_rect)) for _,k in ipairs{"on_float","on_split","on_pair"} do check(A.title_bar[k],k) end check(not A.title_bar.on_swap,"no swap") end)
add(function() shot("full") local s=bar(A) g("pan",{s[1]+160,s[2]+2},s) A=A.moved_to check(A and A.place=="float","pulled off") check(ws().move and not ws().move.edge,"no dock at once") g("pan",{s[1]+160,s[2]-200},s) g("pan_release",{s[1]+160,s[2]-200}) check(A.place=="float","floats") local b=bar(A) check(math.abs(b[2]-(s[2]-200))<30,"bar under finger "..b[2].." "..s[2]-200) end)
add(function() shot("float") local r=A.rect:copy() local b=bar(A) drag(b,{b[1]+30,b[2]-60}) check((A.rect.y<=r.y-1 or A.rect.y==0) and A.rect.h==r.h,"bar moves "..sz(r).." -> "..sz(A.rect)) end)
add(function() local r=A.rect:copy() local x=r.x+r.w/2 drag({x,r.y+r.h+6},{x,r.y+r.h-60}) check(A.rect.h<=r.h-50 and A.rect.y==r.y,"lower edge resizes") r=A.rect:copy() drag({x,r.y+4},{x,r.y+4+math.max(40,require("apps/kos/ui/quantum").rows(1))}) check(A.rect.h<=r.h-39,"upper edge resizes") end)
add(function() local b=bar(A) local ar=ws():area() drag(b,{b[1],ar.h-4}) check(A.place=="bottom","docks at bottom "..A.place) end)
add(function() shot("dockbottom") check(A.title_bar.on_float,"cb") A.title_bar.on_float() check(A.place=="float" and A.title_bar.floating,"float btn") A.title_bar.on_float() check(A.place=="bottom" and not A.title_bar.floating,"back to dock "..A.place) A.title_bar.on_float() end)
add(function() A.title_bar.on_opacity() check(A.opacity==0.75) A.title_bar.on_opacity() check(A.opacity==0.5) check(G_reader_settings:readSetting("kos_place_studio").opacity==0.5,"kept") end)
add(function() shot("opacity") A.title_bar.on_opacity() check(A.opacity==nil,"solid") A.title_bar.on_split() end) add(function() end)
add(function() shot("picker") check(A.place=="tile","tile") local t=U:getTopmostVisibleWidget() check(t~=ws(),"picker open") W.raise(A) B=open("formulas",{next_to=A}) check(ws():isSplit(A) and A.title_bar.split and B.title_bar.split,"split") end)
add(function() shot("split") local r=A.rect:copy() local dir=ws().root.dir A.title_bar.on_swap() check(A.rect.x~=r.x or A.rect.y~=r.y,"swap") A.title_bar.on_rotate() check(ws().root.dir~=dir,"rotate") end)
add(function() ws():showPaneMenu(A) end) add(function() shot("menu") U:close(U:getTopmostVisibleWidget()) shot("rotated") A.title_bar.on_rotate() A.title_bar.on_pair() check(#W.pairs()==1,"pair saved "..#W.pairs()) end)
add(function() local t=U:getTopmostVisibleWidget() if t~=ws() then U:close(t) end A.title_bar.on_split() check(ws().maximized==A,"split off = alone") A.title_bar.on_split() check(ws():isSplit(A),"split again") end)
add(function() A.title_bar.on_float() C=open("pendulums",{place="tile"}) for _,p in ipairs(ws():allPanes()) do if p==B then p:close(true) end end local pa for _,a in ipairs(Reg:getApps()) do if a.id:match("^pair:") then pa=a end end check(pa,"pair on home") Reg:launch(pa,{force=true}) end)
add(function() shot("pair") check(#ws():getPanes()==2 and ws():isVisible(A) and A.place=="tile" and not ws():isVisible(C),"pair opens") check(#W.list==3,"list "..#W.list) A.title_bar.on_pair() end)
add(function() local t=U:getTopmostVisibleWidget() check(t~=ws(),"asks") if t.ok_callback then t.ok_callback() end U:close(t) check(#W.pairs()==0,"removed") end)
add(function() local k=#W.list local p=ws():getPanes()[1] tapclose(p) check(#W.list==k-1,"close button works "..sz(p.dimen or p.bar_rect).." place "..tostring(p.place).." "..(p.title_bar and p.title_bar.width or 0)) for _,q in ipairs({unpack(W.list)}) do q:close(true) end end)
add(function() dofile(DIR .. "/pre.lua") for _,k in ipairs{"studio","formulas","pendulums"} do open(k,{place="float"}) end end) add(function() shot("cascade") local v=ws().floats check(v[2].rect.y<v[1].rect.y,"cascade up") local seen=ws():_paneAt(P{v[1].rect.x+20,bar(v[1])[2]}) check(seen==v[1],"lower bar visible") A=v[3] ws():toggleMaximize(A) end)
add(function() local b=bar(A) drag(b,{b[1],b[2]-300}) check(ws().maximized==nil and A.place=="float","pulled from max") check(A.rect.y==0 or math.abs(bar(A)[2]-(b[2]-300))<40+require("apps/kos/ui/quantum").rows(1)/2,"bar under finger "..bar(A)[2].." "..b[2]-300) for _,q in ipairs({unpack(W.list)}) do q:close(true) end A=open("studio",{place="left"}) B=open("alphabet") end) add(function() end)
add(function() for _,q in ipairs({unpack(W.list)}) do q:close(true) end G_reader_settings:delSetting("kos_place_studio") G_reader_settings:saveSetting("kos_place_alphabet",{place="full"}) B=open("alphabet") A=open("studio",{place="left"}) end) add(function() end)
add(function() shot("behind") check(not B.workspace and B.bar_rect.x>=A.rect.x+A.rect.w,"bar beside dock "..sz(B.bar_rect)) local b=bar(B) drag(b,{b[1],b[2]-200}) check(B.moved_to and B.moved_to.place=="float","pulled off beside dock") end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local ok,e=xpcall(s,debug.traceback) if not ok then f=f+1 L("ERROR step "..i,e) end U:scheduleIn(0.35,nxt) end
nxt()
