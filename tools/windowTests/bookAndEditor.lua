-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
dofile(DIR .. "/pre.lua")
do local D=require("document/credocument") function D:getEPubCFIFromXPointer() end end
local U=require("ui/uimanager") local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows") local WS=require("apps/kos/workspace") local G=require("apps/kos/guestwindow") local SS=require("apps/kos/subscreen") local Event=require("ui/event") local Geom=require("ui/geometry") local time=require("ui/time")
G_reader_settings:saveSetting("kos_win_controls","bottom")
local Dev=require("device") local Screen=Dev.screen local SW,SH=Screen:getWidth(),Screen:getHeight() local FM=require("apps/filemanager/filemanager")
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
local function rd() return require("apps/reader/readerui").instance end
local function sz(r) return r and (r.x..","..r.y.." "..r.w.."x"..r.h) or "nil" end
local function bar(p) local d=p.dimen return {d.x+d.w*0.45,d.y+d.h-p.title_bar:getHeight()/2-3} end
local function overlap(a,b) return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h end
local function top() return U:getTopmostVisibleWidget() end
local function inside(a,b) return a.x>=b.x and a.y>=b.y and a.x+a.w<=b.x+b.w and a.y+a.h<=b.y+b.h end
local function read(p) local h=io.open(p,"rb") local s=h and h:read("*a") if h then h:close() end return s end
os.execute("mkdir -p " .. OUT .. "/books-" .. TAG .. "; for i in $(seq 1 400); do echo \"Line $i of a long book, with enough words that it wraps at the edge of the page and shows its width.\"; done > " .. OUT .. "/books-" .. TAG .. "/long.txt; cp " .. OUT .. "/books-" .. TAG .. "/long.txt " .. OUT .. "/books-" .. TAG .. "/second.txt; seq 1 80 > " .. OUT .. "/books-" .. TAG .. "/notes.txt")
local D="" .. OUT .. "/books-" .. TAG .. "/"
local steps={} local function add(x) steps[#steps+1]=x end local function wait(k) for _=1,k or 1 do add(function() end) end end
local R,B,A,E,TE,I
add(function() FM.instance:openFile(D.."long.txt") end) wait(3)
add(function() R=rd() check(R and G.book()==R,"book full") check(R.dimen.h>SH*0.85,"full size") B=G.placeBook("float") check(B.place=="float" and B.kos_app.id=="book","floats") end) wait()
add(function() shot("book-float") local r=SS.rectOf(R) check(r and inside(r,B.rect),"book inside "..sz(r).." in "..sz(B.rect)) check(R.dimen.w==r.w and R.dimen.h==r.h,"size told") check(not G.book() and G.bookPane()==B) check(rd()==R)
 local p=R:getCurrentPage() g("tap",{r.x+r.w*0.9,r.y+r.h/2}) check(R:getCurrentPage()==p+1,"tap turns page") g("tap",{r.x-15>0 and r.x-15 or r.x+r.w+15,r.y+r.h/2}) check(R:getCurrentPage()==p+1,"outside doesn't")
 U:sendEvent(Event:new("GotoViewRel",1)) check(R:getCurrentPage()==p+2,"sent action once "..R:getCurrentPage()-p) U:broadcastEvent(Event:new("GotoViewRel",1)) check(R:getCurrentPage()==p+3,"broadcast once "..R:getCurrentPage()-p) end)
add(function() local x,y=B.rect.x,B.rect.y local b=bar(B) drag(b,{b[1]+40,b[2]-50}) check(B.rect.x~=x or B.rect.y~=y,"moved") end) wait()
add(function() local r=SS.rectOf(R) check(inside(r,B.rect),"follows "..sz(r)) g("tap",{r.x+r.w/2,r.y+4}) end) wait()
add(function() shot("book-menu") local t=top() check(t~=ws(),"menu") if t~=ws() then check(inside(SS.rectOf(t) or {x=0,y=0,w=9999,h=9999},B.rect),"menu inside") end R:handleEvent(Event:new("CloseReaderMenu")) R:handleEvent(Event:new("CloseConfigMenu")) check(top()==ws(),"menu closed") end)
add(function() W.place(B,"left") A=open("studio",{place="bottom"}) end) wait()
add(function() shot("book-dock") check(B.place=="left" and not overlap(B.rect,A.rect),"docked") check(inside(SS.rectOf(R),B.rect),"inside dock") W.place(B,"tile") end) wait()
add(function() shot("book-tile") check(ws():getPanes()[1]==B and not overlap(B.rect,A.rect)) W.minimize(B) end) wait()
add(function() shot("book-hidden") local p=R:getCurrentPage() g("tap",{SW*0.9,SH*0.3}) check(R:getCurrentPage()==p,"hidden gets no taps") W.raise(B) W.place(B,"right") end) wait()
add(function() R:switchDocument(D.."second.txt") end) wait(4)
add(function() local q=rd() check(q and q~=R and q.document.file==D.."second.txt","second book") R=q check(G.bookPane()==B and SS.rectOf(R) and inside(SS.rectOf(R),B.rect),"same window") check(B.title:match("second"),"title "..B.title) shot("book-second") 
 local d for _,s in ipairs(ws():allPanes()) do if s==B then d=true end end check(d and #ws():allPanes()==2,"panes "..#ws():allPanes()) end)
add(function() ws():toggleMaximize(B) end) wait()
add(function() shot("book-back") check(G.book()==R and not G.bookPane(),"whole screen again") check(not overlap(SS.rectOf(R) or R.dimen,A.rect),"beside the dock") check(G_reader_settings:readSetting("kos_place_book").place=="full","no place") A:close(true) end) wait()
add(function() check(R.dimen.w==SW and R.dimen.h==SH or not SS.rectOf(R),"full") B=G.placeBook("right") R:onHome() end) wait(3)
add(function() shot("book-closed") check(FM.instance and not rd(),"closed") check(#W.list==0,"window gone "..#W.list) FM.instance:openFile(D.."long.txt") end) wait(4)
add(function() R=rd() B=G.bookPane() check(B and B.place=="right","opens docked as before") if B then B:close() end end) wait(3)
add(function() check(FM.instance and not rd() and not G.bookPane(),"X closes the book") G_reader_settings:delSetting("kos_place_book") for _,q in ipairs({unpack(W.list)}) do q:close(true) end end) wait()
-- text editor
add(function() TE=FM.instance.texteditor check(TE,"plugin") TE:loadSettings() TE.show_keyboard_on_start=false TE:checkEditFile(D.."notes.txt",true) end) wait(2)
add(function() I=TE.input E=I.moved_to check(E and E.workspace and ws().maximized==E,"editor window fills") shot("edit-full") check(inside(SS.rectOf(I),E.rect),"inside") E.title_bar.on_float() end) wait()
add(function() shot("edit-float") check(E.place=="float" and inside(SS.rectOf(I),E.rect),"editor floats "..E.place) check(I.dialog_frame:getSize().h<=SS.rectOf(I).h+2,"fits "..I.dialog_frame:getSize().h.." "..SS.rectOf(I).h) W.place(E,"left") A=open("studio") end) wait()
add(function() shot("edit-dock") check(E.place=="left") I:addTextToInput("hello ") check(I:isTextEdited(),"edited") E:close() end) wait(2)
add(function() shot("edit-ask") local t=top() check(t~=ws(),"asks to save") check(E.workspace and I.moved_to==E,"still open") if t~=ws() then U:close(t) end W.place(E,"float") end) wait()
add(function() check(I:getInputText():match("hello"),"text kept") G_reader_settings:makeTrue("virtual_keyboard_enabled") I:toggleKeyboard(true) end) wait(4)
add(function() shot("edit-kbd") check(I.dialog_frame:getSize().h<=SS.rectOf(I).h+2,"fits with keyboard") local K=require("apps/kos/kbdplace").get() L("KV",tostring(K.visible),tostring(K.rect and K.rect.y),tostring(WS.keyboardSlot())) L("KB",tostring(ws():_keyboardTop()),tostring(ws()._kbd_top),sz(ws():area()),K.mode,tostring(Screen:getHeight()),tostring(ws().shown)) check(I:isKeyboardVisible(),"keyboard") check(K.rect and E.rect.y+E.rect.h<=K.rect.y+2 or K.mode=="floating","ends above keyboard "..sz(E.rect).." k "..sz(K.rect)) I._input_widget.keyboard:addChar("Z") check(I:getInputText():match("Z"),"types") U:close(U:getTopmostVisibleWidget()==I and nil) end)
add(function() I:toggleKeyboard(false) end) wait(3)
add(function() shot("edit-nokbd") check(I.dialog_frame:getSize().h<=SS.rectOf(I).h+2,"fits without keyboard") check(not I:isKeyboardVisible(),"kbd gone") check(I:getInputText():match("Z"),"text kept 2") local b=I.button_table:getButtonById("save") b.callback() end) wait(2)
add(function() check((read(D.."notes.txt") or ""):match("hello"),"saved") TE:checkEditFile(D.."long.txt",true) end) wait(2)
add(function() check(TE.input~=I and TE.input.moved_to~=E,"second editor") local c=0 for _,w in ipairs(W.list) do if w.kos_app and w.kos_app.id=="texteditor" then c=c+1 end end check(c==2,"two editors "..c) TE:checkEditFile(D.."notes.txt",true) check(ws().focused==E,"raises") shot("edit-two") E:close() end) wait(2)
add(function() check(not I.moved_to,"closed editor") local s=0 for _,e in ipairs(U._window_stack) do if e.widget==I then s=s+1 end end check(s==0,"off the stack") for _,q in ipairs({unpack(W.list)}) do q:close(true) end end) wait(2)
add(function() local s=0 for _,e in ipairs(U._window_stack) do if e.widget==TE.input then s=s+1 end end check(s==0 and #W.list==0,"all closed "..s.." "..#W.list) G_reader_settings:delSetting("kos_place_texteditor") for _,a in ipairs(Reg:getApps()) do apps[a.id]=a end Reg:launch(apps.texteditor,{split={place="right"},force=true}) check(TE.next_window or FM.instance.texteditor.next_window,"target kept") end) wait()
add(function() U:close(top()) FM.instance.texteditor:checkEditFile(D.."notes.txt",true) end) wait(2)
add(function() E=FM.instance.texteditor.input.moved_to check(E.place=="right","opens where asked "..tostring(E.place)) shot("edit-right") FM.instance:openFile(D.."long.txt") end) wait(4)
add(function() shot("edit-and-book") R=rd() check(R and SS.rectOf(R) and not overlap(SS.rectOf(R),E.rect),"book beside editor") for _,q in ipairs({unpack(W.list)}) do q:close(true) end W.gatherAll() end) wait()
add(function() check(G.bookPane() and G.bookPane().place=="tile","gather takes the book") W.showSwitcher() end) wait() add(function() U:close(top()) end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local ok,e=xpcall(s,debug.traceback) if not ok then f=f+1 L("ERROR step "..i,e) end U:scheduleIn(0.35,nxt) end
nxt()
