-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every typed word becomes a character: typed on UniOS's keyboard, seen in the Characters program, changed, written by its line.
local U=require("ui/uimanager") for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
dofile(DIR .. "/pre.lua")
local Dev=require("device") local Screen=Dev.screen local det=Dev.input.gesture_detector local time=require("ui/time") local Event=require("ui/event")
local WI,WS,TI,Feed=require("apps/kos/wordicons"),require("apps/kos/wordsigns"),require("apps/kos/thumbinput"),require("apps/kos/wordfeed")
local Reg=require("apps/kos/appregistry") local W=require("apps/kos/windows")
local SW,SH=Screen:getWidth(),Screen:getHeight() local dp=function(k) return Screen:scaleBySize(k) end
local n,f=0,0
local L=function(...) local t={...} for i=1,#t do t[i]=tostring(t[i]) end io.stderr:write("DRIVE ",table.concat(t," "),"\n") end
local check=function(c,m) n=n+1 if not c then f=f+1 L("FAIL",m) end end
local function shot(k) U:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-"..k..".png") end
local tev={slot=0}
local function touch(x,y,up) tev.id,tev.x,tev.y,tev.timev=up and -1 or 1,math.floor(x+0.5),math.floor(y+0.5),time.now() for _,g in ipairs(det:feedEvent{tev}) do U:sendEvent(Event:new("Gesture",det:adjustGesCoordinate(g))) end end
local function ms() return time.to_us(time.monotonic())/1000 end
local function follow(pts,done) local i,t0=1,ms() touch(pts[1][1],pts[1][2])
    local function go() local due=math.min(#pts,1+math.floor((ms()-t0)/6)) while i<due do i=i+1 touch(pts[i][1],pts[i][2]) end
        if i<#pts then U:scheduleIn(0.005,go) else touch(pts[#pts][1],pts[#pts][2],true) U:scheduleIn(0.25,done) end end
    U:scheduleIn(0.005,go) end
local function find(w,test,depth) -- a widget inside a window
    if type(w)~="table" or (depth or 0)>14 then return end
    if test(w) then return w end
    for i=1,#w do local hit=find(w[i],test,(depth or 0)+1) if hit then return hit end end
end
local function button(win,text) return find(win.content or win,function(w) return w.text==text and w.callback end) end
local function word(win,name) return find(win.content or win,function(w) return w.record and w.record.word==name and w.on_tap end) end
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- a PC has keys of its own
local steps={} local function add(x) steps[#steps+1]=x end
local d,chars,app,win
do -- the word list comes from the APK on a phone
  local ST=require("apps/kos/swipetype") local root=OUT.."/q-"..TAG G_reader_settings:saveSetting("q_root",root) local dir=root.."/keyboard" os.execute("mkdir -p '"..dir.."'")
  local file=io.open(dir.."/words-en.tsv","w") file:write("hello\t900\nworld\t800\ntoo\t700\nto\t5000\n") file:close() ST.models.en=nil check(ST.model("en"),"word list")
end
os.remove(require("apps/kos/home").get().."/kosMagic/words.jsonl")
add(function(k) check(WI.isOn(),"on by itself") for _,a in ipairs(Reg:getApps()) do if a.id=="alphabet" or a.id=="kosAlphabet" then app=a end end Reg:launch(app)
  U:scheduleIn(0.3,function() app.plugin:showCharacters() U:scheduleIn(0.3,function() chars=W.list[#W.list] shot("empty") k() end) end) end)
-- typed with a finger on the keyboard
add(function(k) d=require("ui/widget/inputdialog"):new{title="Field",buttons={{{text="Close",id="close",callback=function() end}}}} U:show(d) d:onShowKeyboard() U:scheduleIn(0.4,k) end)
add(function(k) local kb=d._input_widget.keyboard local text,i="hello world too to ",0
  local function key(c) for _,row in ipairs(kb.layout) do for _,x in ipairs(row) do if x.key==c and x.dimen then return x.dimen end end end end
  local function go() i=i+1 local c=text:sub(i,i) if c=="" then return U:scheduleIn(0.3,k) end
    local r=key(c) or key(c:upper()) if not r then check(false,"no key "..c) return k() end
    touch(r.x+r.w/2,r.y+r.h/2) touch(r.x+r.w/2,r.y+r.h/2,true) U:scheduleIn(0.35,go) end go() end)
add(function(k) check(d:getInputText():lower()=="hello world too to ","typed: "..d:getInputText()) shot("typed") U:close(d)
  local t={} for i,r in ipairs(WI.words():list()) do t[i]=r.word:lower() end check(table.concat(t," ")=="to too world hello","characters: "..table.concat(t," "))
  U:scheduleIn(0.3,function() check(word(chars,"to") and word(chars,"world"),"seen without opening it again") shot("list") k() end) end)
-- many words, pages
add(function(k) local e={lang="en",layout="en",aspect=2.4,keys=WI.words().boards.en.keys} local t0=ms() local c=0
  for w in ("the you that what this with your know just not are all for was get there will like here want about they out come one right think now back good see going time how can really look say need tell yes take well okay why something make where some would could should from them then when who did been mean please little people maybe never sorry house friend school water keyboard character language finger letter book coffee better minimum international understand question picture"):gmatch("%a+") do local p={} for ch in w:gmatch(".") do p[#p+1]=e.keys[ch] end c=c+1 Feed.emit{word=w,lang="en",layout="en",aspect=2.4,keys=e.keys,path=p} end
  L(string.format("%d words, %.1f ms each",c,(ms()-t0)/c)) U:scheduleIn(0.5,function() check(word(chars,"picture") and not word(chars,"hello"),"the newest first") shot("many") local b=button(chars,"›") check(b and b.enabled~=false,"next page") k() end) end)
-- a word that nobody typed has an icon as well
add(function(k) local file=WI.file("window") check(file and require("libs/libkoreader-lfs").attributes(file,"size")>200,"icon of an untyped word") check(not WI.words():get("window") or WI.words():get("window").hidden,"not in the list") check(WI.file("سلام"),"Persian too, from the layout") check(not WI.file("a"),"one letter has no line") k() end)
-- one word: its terms
add(function(k) app.plugin:showWord("friend",function() end) U:scheduleIn(0.4,function() win=W.list[#W.list] shot("word") local p=find(win.content or win,function(w) return w.items and w.specs end) check(p,"controls")
  local before=WI.words():get("friend").form p.changed("angle",40) p.state.angle=40 p.state.corners=40 p.changed("corners",40) U:scheduleIn(0.2,function() shot("changed") check(WI.words():get("friend").form==before,"kept on closing only") win:close() U:scheduleIn(0.2,function() local r=WI.words():get("friend") check(r.form~=before and r.own and r.base==before,"changed: "..tostring(r.how))
  local form=r.form Feed.emit{word="friend",lang="en",aspect=2.4,keys=WI.words().boards.en.keys,path={{0.1,0.1},{0.9,0.9}}} check(WI.words():get("friend").form==form,"typing never changes it") k() end) end) end) end)
-- read from a picture
add(function(k) local BB=require("ffi/blitbuffer") local b=BB.new(1300,700,BB.TYPE_BBRGB32) b:fill(BB.COLOR_WHITE)
  local function put(w,x,y,size) for _,q in ipairs(WS.draw(WI.words():icon(w).series,900)) do b:paintRect(math.floor(x+size*q[1]),math.floor(y+size*q[2]),5,5,BB.COLOR_BLACK) end end
  put("coffee",220,180,260) put("water",650,190,240) put("picture",1050,180,240) put("better",300,500,280) put("minimum",800,500,250) b:paintRect(1050,420,130,120,BB.COLOR_BLACK)
  for i=0,60 do b:paintRect(1080+i,500+i%9*9,5,5,BB.COLOR_BLACK) end PIC=OUT.."/"..TAG.."-in.png" b:writePNG(PIC) b:free()
  check(button(chars,"Read a picture…"),"button") app.plugin:choosePicture() U:scheduleIn(0.4,function() shot("choose") local top=U:getTopmostVisibleWidget() check(top.choosing,"the chooser") U:close(top) app.plugin:readPicture(PIC)
  local t0=ms() local function look() local r=W.list[#W.list] local seen=find(r.content or r,function(w) return type(w.text)=="string" and w.text:find("coffee water picture") end)
    if not seen and ms()-t0<15000 then return U:scheduleIn(0.2,look) end
    shot("read") check(seen and seen.text:find("better minimum ?",1,true),"read: "..tostring(seen and seen.text)) L("read",seen and seen.text:gsub("\n"," / "),math.floor(ms()-t0).." ms") button(r,"Copy").callback() check(Dev.input.getClipboardText():find("minimum"),"copied") r:close() k() end U:scheduleIn(0.3,look) end) end)
-- written by its line on the thumb area
add(function(k) local pts={} for i=0,95 do local a=2*math.pi*i/96 pts[#pts+1]={SW-dp(120)+dp(100)*math.cos(a),SH-dp(170)+dp(110)*math.sin(a)} end TI.setOn(true) U:scheduleIn(0.2,function() follow(pts,function() check(TI.shown(),"area") k() end) end) end)
local function line(w,size) local p=WS.draw(WI.words():get(w).series,90) for _,q in ipairs(p) do q[1],q[2]=SW-dp(120)+size*q[1],SH-dp(170)+size*q[2] end return p end
add(function(k) d=require("ui/widget/inputdialog"):new{title="Field",buttons={{{text="Close",id="close",callback=function() end}}}} U:show(d) U:scheduleIn(0.3,function()
  follow(line("friend",dp(110)),function() check(d:getInputText()=="friend ","written: "..d:getInputText()) shot("written")
  follow(line("water",dp(90)),function() check(d:getInputText()=="friend water ","second: "..d:getInputText()) TI.erase() check(d:getInputText()=="friend ","erased whole: "..d:getInputText()) TI.erase() check(d:getInputText()=="friend","then letter by letter") U:close(d) k() end) end) end) end)
add(function(k) local r=WI.words():forget("water") check(r,"forgotten") local e=WI.words().boards.en check(not WI.words():typed{word="water",lang="en",keys=e.keys,aspect=2.4,path={e.keys.w,e.keys.a}},"stays forgotten") app.plugin:useAsIcon(WI.words():get("friend")) U:scheduleIn(0.3,function() shot("icon") k() end) end)
add(function(k) WI.useFor(WI.words():get("friend"),{id="alphabet"}) check(require("apps/kos/appicons").userFile("kos.app.alphabet"),"icon of a program") require("apps/kos/appicons").reset("kos.app.alphabet")
  WI.setOn(false) Feed.emit{word="zebra",lang="en",aspect=2.4,keys=WI.words().boards.en.keys,path={{0.1,0.1},{0.9,0.9}}} check(not WI.words():get("zebra"),"switched off") WI.setOn(true) TI.setOn(false) k() end)
local i=0
local function nxt() i=i+1 local s=steps[i] if not s then L(n.." checks, "..f.." failed") U:quit(0) return end
 local good,e=xpcall(function() s(function() U:scheduleIn(0.2,nxt) end) end,debug.traceback) if not good then f=f+1 L("ERROR step "..i,e) U:scheduleIn(0.3,nxt) end end
nxt()
