-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Pointing and speaking (apps/kos/pointing.lua) and the reader (apps/kos/screeneye.lua): in a book, a PDF, a window's text and a list.
dofile(DIR .. "/pre.lua")
do local D=require("document/credocument") function D:getEPubCFIRangeFromXPointers() end function D:getEPubCFIFromXPointer() end end
local U,Event,time=require("ui/uimanager"),require("ui/event"),require("ui/time")
local Dev=require("device") local Screen=Dev.screen local SW,SH=Screen:getWidth(),Screen:getHeight() local det=Dev.input.gesture_detector
local Po,Eye,Tx,Ma,Tr,IL=require("apps/kos/pointing"),require("apps/kos/screeneye"),require("apps/kos/screentext"),require("apps/kos/screenmarks"),require("apps/kos/pointertrail"),require("apps/kos/inputlayer")
local P,W,G=require("apps/kos/pointer"),require("apps/kos/windows"),require("apps/kos/guestwindow") local FM=require("apps/filemanager/filemanager") local AW=require("apps/kos/appwindow")
local n,f=0,0
local L=function(...) local t={...} for i=1,#t do t[i]=tostring(t[i]) end io.stderr:write("DRIVE ",table.concat(t," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) U:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local function read(p) local h=io.open(p,"rb") local s=h and h:read("*a") or "" if h then h:close() end return s end
local BB=require("ffi/blitbuffer")
local function copy() U:forceRePaint() local b=BB.new(SW,SH,Screen.bb:getType()) b:blitFrom(Screen.bb,0,0,0,0,SW,SH) return b end
local function differ(a,b) local d=0 for y=0,SH-1,2 do for x=0,SW-1,2 do if a:getPixel(x,y):getColor8().a~=b:getPixel(x,y):getColor8().a then d=d+1 end end end return d end
local tev={slot=0}
local function finger(x,y) for _,up in ipairs{false,true} do tev.id,tev.x,tev.y,tev.timev=up and -1 or 1,x,y,time.now() for _,g in ipairs(det:feedEvent{tev}) do U:sendEvent(Event:new("Gesture",det:adjustGesCoordinate(g))) end end end
local D=OUT.."/point-"..TAG.."/" os.execute("rm -rf "..D.."; mkdir -p "..D)
G_reader_settings:saveSetting("q_root",D.."Q")
do local h=io.open(D.."book.txt","w") for i=1,60 do h:write("Chapter line "..i.." tells of a river and seven old bridges, and of the people who built every one of them by hand.\n\n") end h:close()
 local s={} for i=1,12 do s[i]="1 0 0 1 60 "..(760-i*40).." Tm (Sentence number "..i.." of the printed page) Tj" end s="BT /F1 18 Tf "..table.concat(s," ").." ET"
 local o={"<</Type/Catalog/Pages 2 0 R>>","<</Type/Pages/Kids[3 0 R]/Count 1>>","<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>","<</Length "..#s..">>\nstream\n"..s.."\nendstream","<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"}
 local t,at="%PDF-1.4\n",{} for i,x in ipairs(o) do at[i]=#t t=t..i.." 0 obj\n"..x.."\nendobj\n" end local xr=#t t=t.."xref\n0 6\n0000000000 65535 f \n" for i=1,5 do t=t..string.format("%010d 00000 n \n",at[i]) end t=t.."trailer<</Size 6/Root 1 0 R>>\nstartxref\n"..xr.."\n%%EOF"
 h=io.open(D.."print.pdf","w") h:write(t) h:close() end
local function now() return math.floor(time.to_ms(time.realtime())) end
-- says a sentence as the transcript brings it, 300 ms a word, ending now
local function said(s,ago) local words={} for w in s:gmatch("%S+") do words[#words+1]={w} end local from=now()-(ago or 0)-#words*300 for i,w in ipairs(words) do w[2],w[3]=from+(i-1)*300,from+i*300 end
 local h=io.open(D.."Q/voice/transcript.jsonl","a") h:write(require("json").encode{text=s,start="x",words=words},"\n") h:close() end
local VL=require("apps/kos/voicelyrics") local function poll() VL.pollFeed(D.."Q") end
os.execute("mkdir -p "..D.."Q/voice; touch "..D.."Q/voice/transcript.jsonl") VL.q_root=D.."Q" poll()
local function comments() return read(D.."Q/voice/comments.jsonl") end
local function line(list,what) for _,e in ipairs(list) do if e.text and e.text:find(what,1,true) then return e end end end
local steps={} local function add(x) steps[#steps+1]=x end local function wait(k) for _=1,k or 1 do add(function(k2) k2() end) end end
local R,list,B
local function rd() return require("apps/reader/readerui").instance end
add(function(k) FM.instance:openFile(D.."book.txt") k() end) wait(4)
local from_end,to_end -- when the two sounds ended: drawing takes its time on a slow machine
local function book(name,far) return function(k) R=rd() check(R,"book") local t0=now() list=Tx.scan() L(name,#list,"things,",now()-t0,"ms") local c={} for _,e in ipairs(list) do if e.text and e.text:find("^Chapter") then c[#c+1]=e end end local a,b=c[1],c[3] or c[2] check(a and b,"lines read") for i=1,math.min(3,#list) do L(list[i].kind,list[i].text) end
  P.moveTo(a.x+dpx(30),a.y+a.h/2,"stick") U:scheduleIn(0.9,function() from_end=now() Po.sound{id="point.from",from=from_end-600,to=from_end} local begun=Po._state() check(begun and begun.reader==R,"began in the book") shot(name.."-from")
   P.moveTo(b.x+b.w*0.5,b.y+b.h/2,"stick") U:scheduleIn(0.9,function() to_end=now() Po.sound{id="point.to",from=to_end-600,to=to_end} local _b,sel=Po._state() check(sel and sel.kind=="book" and sel.text:find("river") and select(2,sel.text:gsub("Chapter",""))==math.min(3,#c),"selected "..tostring(sel and sel.text)) L("selected",sel and sel.text:gsub("%s+"," ")) shot(name.."-to")
    -- the same two sentences come written, some seconds later, then the comment
    local before=#R.annotation.annotations said("from here",now()-from_end) said("up to here",now()-to_end) poll() local _c,s2=Po._state() check(s2==sel,"not done twice") said("This is wrong, please change it.",-1900) poll() check(#R.annotation.annotations==before+1,"saved as a highlight "..#R.annotation.annotations)
    local an=R.annotation.annotations[before+1] check(an and an.note=="This is wrong, please change it.","note "..tostring(an and an.note)) check(comments():find("This is wrong, please change it.",1,true),"comments.jsonl") said("And say why.",-3000) poll() check(an.note=="This is wrong, please change it. And say why.","second sentence "..an.note) check(#R.annotation.annotations==before+1,"one highlight") shot(name.."-comment")
    said("never mind",-3500) poll() check(#R.annotation.annotations==before,"taken back "..#R.annotation.annotations) check(comments():find("taken_back"),"noted") local _d,s3=Po._state() check(not s3,"nothing selected") check(not Ma.get("point.say") and not Ma.get("point.from"),"no marks") k() end) end) end end
function dpx(x) return Screen:scaleBySize(x) end
add(book("book"))
-- over a page turn
add(function(k) list=Tx.scan() local a=line(list,"line 2 ") P.moveTo(a.x+dpx(20),a.y+a.h/2,"stick") U:scheduleIn(0.7,function() Po.sound{id="point.from",from=now()-400,to=now()} R:handleEvent(Event:new("GotoViewRel",1)) U:scheduleIn(0.4,function() list=Tx.scan() local b for _,e in ipairs(list) do if e.kind=="book" then b=b or e end end P.moveTo(b.x+b.w*0.6,b.y+b.h/2,"stick") U:scheduleIn(0.7,function() Po.sound{id="point.to",from=now()-400,to=now()} local _,sel=Po._state() check(sel and sel.text:find("line 2") and #sel.text>300,"over two pages "..tostring(sel and #sel.text)) shot("pages") said("never mind",-900) poll() R:handleEvent(Event:new("GotoViewRel",-1)) k() end) end) end) end)
-- in a window beside the edge: places are the screen's, the book's are its window's
add(function(k) B=G.placeBook("right") k() end) wait(2)
add(book("docked"))
add(function(k) B:close() k() end) wait(3)
add(function(k) if rd() then rd():onHome() end k() end) wait(3)
add(function(k) FM.instance:openFile(D.."print.pdf") k() end) wait(4)
add(function(k) R=rd() list=Tx.scan() local a,b=line(list,"number 2 "),line(list,"number 4 ") check(a and b,"PDF read "..#list) if not a then return k() end P.moveTo(a.x+a.w*0.05,a.y+a.h/2,"stick") U:scheduleIn(0.7,function() Po.sound{id="point.from",from=now()-400,to=now()} P.moveTo(b.x+b.w*0.95,b.y+b.h/2,"stick") U:scheduleIn(0.7,function() Po.sound{id="point.to",from=now()-400,to=now()} local _,sel=Po._state() check(sel and sel.kind=="book" and sel.text:find("Sentence number 2") and sel.text:find("printed page"),"PDF "..tostring(sel and sel.text)) shot("pdf") said("Nice.",-900) poll() check(#R.annotation.annotations==1 and R.annotation.annotations[1].note=="Nice.","PDF note") said("never mind",-1500) poll() check(#R.annotation.annotations==0,"PDF taken back") R:onHome() k() end) end) end) wait(3)
-- a paragraph in a window, both sentences in one breath, only written
local Box=require("ui/widget/textboxwidget") local Face=require("ui/font") local win
add(function(k) win=AW:open{title="Letter",build=function(w,wi,he) local g=require("ui/widget/verticalgroup"):new{align="left"} g[1]=Box:new{text=("The quick brown fox jumps over the lazy dog. "):rep(12),face=Face:getFace("infofont",20),width=wi-20}
   g[2]=require("ui/widget/buttontable"):new{width=wi-20,show_parent=w,buttons={{{text="Save",callback=function() SAVED=(SAVED or 0)+1 end},{text="Delete all",callback=function() DELETED=(DELETED or 0)+1 end}},{{text="Open",callback=function() end},{text="Open",callback=function() end}}}} return g end} U:scheduleIn(3,k) end)
add(function(k) list=Tx.scan() local t=line(list,"quick brown") check(t and t.kind=="text","paragraph "..tostring(t and t.kind)) check(line(list,"Save") and line(list,"Save").kind=="button","a button") Tr.clear() Tr.moved(t.x+20,t.y+10,"stick",now()-3000) Tr.moved(t.x+t.w*0.6,t.y+t.h*0.4,"stick",now()-1300)
  local h=io.open(D.."Q/voice/transcript.jsonl","a") local o=now() h:write(require("json").encode{text="از اینجا تا اینجا غلطه، عوضش کن",start="x",words={{"از",o-2900,o-2600},{"اینجا",o-2600,o-2000},{"تا",o-1200,o-1000},{"اینجا",o-1000,o-600},{"غلطه،",o-500,o-300},{"عوضش",o-300,o-200},{"کن",o-200,o}}},"\n") h:close() poll()
  local _,sel=Po._state() check(sel and sel.kind=="text" and sel.text:find("^The quick"),"paragraph "..tostring(sel and sel.kind).." "..tostring(sel and sel.text)) L("box",sel and sel.text) check(Ma.get("point.line1") and Ma.get("point.line2"),"shown") check(comments():find("غلطه، عوضش کن",1,true),"comment in Persian") shot("paragraph") check(read(D.."Q/voice/pointing.jsonl"):find("⟨2⟩"),"places kept") local q=Po.withPlaces("از اینجا تا اینجا غلطه، عوضش کن") L(q) check(q:find("⟨2⟩ x="),"for a model") check(Po.withPlaces("Something else")=="Something else","other questions as they are") said("never mind",-900) poll() said("Dictated words go on.") poll() check(VL.lastLyric()=="Dictated words go on.","dictation "..tostring(VL.lastLyric())) k() end)
-- the reader
local plain
add(function(k) U:scheduleIn(3.2,k) end) -- until the notices are gone
add(function(k) P.hide() for _,id in ipairs{"point.say","point.from"} do Ma.clear(id) end U:setDirty("all","full") plain=copy() Eye.setOn(true) local tries=0 local function look() tries=tries+1 if not (Ma.get("eye.frame") and Ma.get("eye.arrow")) and tries<40 then return U:scheduleIn(0.1,look) end check(Ma.get("eye.sign"),"the eye") check(Ma.get("eye.frame") and Ma.get("eye.arrow"),"reads") shot("eye-reads") k() end U:scheduleIn(1.1,look) end) wait(8)
add(function(k) local tries=0 local function look() tries=tries+1 local _,going=Eye._state() if (going or Ma.get("eye.frame")) and tries<60 then return U:scheduleIn(0.1,look) end k() end look() end)
add(function(k) check(not Ma.get("eye.frame"),"finished") U:forceRePaint() local d=differ(plain,copy()) L("pixels of the eye",d) check(d<1500,"nothing left but the eye "..d) local _,going=Eye._state() check(not going,"rests") check(Eye.heard("press Save"),"asked") U:scheduleIn(0.3,function() shot("eye-asks") local q=Eye._state() check(q and q.on.text=="Save","about Save") check(not SAVED,"not yet") local y=Ma.get("eye.yes") check(y,"own buttons without the thumb area")
   IL.tap(math.floor(y.x+y.w/2),math.floor(y.y+y.h/2),"model") check(Eye._state()~=nil and not SAVED,"a program can't confirm") IL.enabled=true
   finger(math.floor(y.x+y.w/2),math.floor(y.y+y.h/2)) U:scheduleIn(0.6,function() check(SAVED==1,"pressed "..tostring(SAVED)) check(U:getTopmostVisibleWidget()==win or not U:getTopmostVisibleWidget().title or U:getTopmostVisibleWidget().title~=require("gettext")("Search"),"nothing below Confirm pressed") check(not Eye._state() and not Ma.get("eye.yes"),"done") k() end) end) end)
add(function(k) check(Eye.heard("بزن روی Delete all"),"Persian") U:scheduleIn(0.2,function() shot("eye-final") local o=Ma.get("eye.no") finger(math.floor(o.x+o.w/2),math.floor(o.y+o.h/2)) U:scheduleIn(0.5,function() check(not DELETED and not Eye._state(),"No is no") check(Eye.heard("press Open"),"two of them") check(not Eye._state(),"asks which") shot("eye-two") check(not Eye.heard("press the moon") ,"unknown") k() end) end) end)
add(function(k) Eye.heard("press Save") win:close() U:scheduleIn(0.5,function() check(Eye._state(),"still asks") Eye.confirm() check(SAVED==1,"the screen changed: nothing pressed") k() end) end) wait()
-- typing, and a password
add(function(k) DLG=require("ui/widget/inputdialog"):new{title="Name",input="",buttons={{{text="Close",id="close",callback=function() end}}}} U:show(DLG) U:scheduleIn(0.5,function() list=Tx.scan() check(Eye.heard("type Hello World into Name"),"type") shot("eye-types") Eye.confirm() U:scheduleIn(0.8,function() check(DLG:getInputText()=="Hello World","typed "..DLG:getInputText()) U:close(DLG) k() end) end) end)
add(function(k) DLG=require("ui/widget/inputdialog"):new{title="Key",input="secret123",text_type="password",buttons={{{text="Close",id="close",callback=function() end}}}} U:show(DLG) U:scheduleIn(0.5,function() local bad for _,e in ipairs(Tx.scan()) do if e.text and (e.text:find("secret") or e.text:find("%*%*%*")) then bad=e.text end end check(not bad,"password read "..tostring(bad)) U:close(DLG) k() end) end)
-- what needs him
add(function(k) G_reader_settings:saveSetting("kos_eye_watch",{"deadline"}) win=AW:open{title="Mail",build=function(w,wi) return Box:new{text="The deadline is on Monday.",face=Face:getFace("infofont",20),width=wi-20} end} local tries=0 local function look() tries=tries+1 if not Ma.get("eye.need") and tries<80 then return U:scheduleIn(0.1,look) end L("seen after",tries/10) check(Ma.get("eye.need"),"red") shot("eye-red") win:close() k() end U:scheduleIn(0.1,look) end) wait(12)
add(function(k) for _,a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id=="pointspeak" then APP=a end end check(APP,"app") require("apps/kos/appregistry"):launch(APP) U:scheduleIn(2.5,function() shot("settings") APP.plugin:lesson({id="point.from",title="From here",note="x"}) check(true) k() end) end)
-- a lesson, with the phone's side played
add(function(k) local top=U:getTopmostVisibleWidget() for i=#U._window_stack,1,-1 do local w=U._window_stack[i].widget if w.text and not w.toast then U:close(w) break end end local file=D.."said.jsonl" io.open(file,"w"):close() G_reader_settings:makeTrue("voice_ipa_stream")
  Po._call=function(m,a) if m=="soundSaidFile" then return file elseif m=="soundSentences" then return "app.formulas\t3\n" elseif m=="soundTeach" then TAUGHT=a return 1 elseif m=="soundForget" then return 1 end end
  local function put(s) local h=io.open(file,"a") h:write(s,"\n") h:close() end
  APP.plugin:lesson(require("apps/kos/actions").get("point.from")) check(TAUGHT=="point.from","lesson") U:scheduleIn(0.6,function() put('{"teach":"point.from","n":2}') U:scheduleIn(0.5,function() shot("lesson") put('{"teach":"point.from","done":3}') U:scheduleIn(0.5,function() shot("learned") for _,q in ipairs({unpack(W.list)}) do q:close(true) end local c=#W.list put('{"id":"app.formulas","from":'..(now()-700)..',"to":'..now()..',"score":0.03}') U:scheduleIn(1.2,function() check(#W.list==c+1,"own sentence opens the app") APP.plugin:sentences() U:scheduleIn(0.4,function() shot("sentences") for _,q in ipairs({unpack(W.list)}) do q:close(true) end k() end) end) end) end) end) end)
-- off: the eye is gone, and a finger on it does it
add(function(k) local s=Ma.get("eye.sign") finger(math.floor(s.x+s.w/2),math.floor(s.y+s.h/2)) U:scheduleIn(0.4,function() check(not Eye.isOn() and not Ma.get("eye.sign"),"switched off by its eye") k() end) end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local good,e=xpcall(function() s(function() U:scheduleIn(0.25,nxt) end) end,debug.traceback) if not good then f=f+1 L("ERROR step "..i,e) U:scheduleIn(0.3,nxt) end end
nxt()
