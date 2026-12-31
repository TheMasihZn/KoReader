-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests of apps/kos/androidbars (Android's bars, camera, back/home/recents), no device needed:
--   luajit tools/corridor/androidbars_test.lua        (from the repository root)
package.path = "frontend/?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local settings = {}
G_reader_settings = {
    readSetting = function(_, k) return settings[k] end,
    saveSetting = function(_, k, v) settings[k] = v end,
    nilOrTrue = function(_, k) return settings[k] ~= false end,
}
local stack, dirty, ticks = {}, 0, {}
local function flush() while ticks[1] do table.remove(ticks, 1)() end end
local UIManager = {
    _window_stack = stack,
    nextTick = function(_, fn) ticks[#ticks + 1] = fn end,
    setDirty = function() dirty = dirty + 1 end,
}
function UIManager:show(w) stack[#stack + 1] = { widget = w } end
function UIManager:close(w) for i = #stack, 1, -1 do if stack[i].widget == w then table.remove(stack, i) end end end
package.loaded["ui/uimanager"] = UIManager
package.loaded["logger"] = { warn = print, info = function() end }
local did = {}
local Windows = { list = {} }
function Windows.minimize() did[#did + 1] = "min" end
function Windows.putAway() did[#did + 1] = "close" end
function Windows.place(_, place) did[#did + 1] = place end
function Windows.showSwitcher()
    did[#did + 1] = "switcher"
    UIManager:show({ covers_fullscreen = true })
end
package.loaded["apps/kos/windows"] = Windows
package.loaded["apps/kos/startpage"] = { go = function() did[#did + 1] = "home" end }
local WinTitleBar = {}
package.loaded["apps/kos/wintitlebar"] = WinTitleBar

local B = require("apps/kos/androidbars")

-- the launcher's report
check(B.parseState("") == nil and B.parseState(nil) == nil and B.parseState("junk") == nil, "no report")
local st = B.parseState("0,90,0,126;90;0;1180:home,1500:restore,1620:close;120;1812,1960")
check(st.top == 90 and st.bottom == 126 and st.strip == 90 and #st.buttons == 3 and st.size == 120, "report")
check(B.parseState("0,0,0,0;0;0;;0;0,0") ~= nil, "report before the first layout")
check(B.buttonAt(st, 1200, -40) == "home" and B.buttonAt(st, 1700, -1) == "close", "buttons in the strip")
check(B.buttonAt(st, 1340, -40) == nil, "the camera is not a button")
check(B.buttonAt(st, 1200, 5) == nil and B.buttonAt(st, 1200, -91) == nil, "outside the strip")

-- choices
check(B.shown({}, "status") and B.shown({}, "nav", "book"), "both bars are shown by default")
local c = { status = "hide", places = { book = { nav = "hide" }, ["app:x"] = { status = "show" } } }
check(not B.shown(c, "status") and B.shown(c, "status", "app:x") and not B.shown(c, "status", "book"), "status by place")
check(not B.shown(c, "nav", "book") and B.shown(c, "nav"), "nav by place")
check(B.nextChoice(nil) == "show" and B.nextChoice("show") == "hide" and B.nextChoice("hide") == nil, "menu cycle")
check(B.wish{ status = true, nav = false, buttons = { "home" }, home = true, camera = 0.75 }
    == "status=1;nav=0;buttons=home;bg=ff000000;dark=0;home=1;recents=0;camera=0.750", "wish text")

-- with a launcher
local report, wish, keys = "0,100,0,126;0;0;;120;1812,1950", nil, ""
check(B.attach(function() return nil end) == false and not B.available(), "an older launcher: nothing happens")
check(B.attach(function(name, text)
    if name == "screenState" then return report end
    if name == "screenWish" then wish = text end
    if name == "navTake" then local k = keys; keys = ""; return k end
end), "attach")
local w, h = B.taken()
check(w == 0 and h == 226, "share of the bars")
w, h = B.size()
check(w == 1812 and h == 1950, "size of the surface")
local ev_hook, ges_hook
B.install({
    registerEventAdjustHook = function(_, f) ev_hook = f end,
    registerGestureAdjustHook = function(_, f) ges_hook = f end,
}, 3, 53, 54)
B.start()
flush()
local ev = { type = 3, code = 54, value = 150 }
ev_hook(nil, ev)
check(ev.value == 50, "touches in surface pixels")
ev = { type = 3, code = 57, value = 150 }
ev_hook(nil, ev)
check(ev.value == 150, "other events untouched")

check(wish:find("status=1;nav=1", 1, true) and wish:find("recents=0", 1, true), "defaults sent: " .. wish)
local laid = 0
local win = { covers_fullscreen = true, title_bar = {}, kos_app = { id = "x" }, _layout = function() laid = laid + 1 end,
    close = function() did[#did + 1] = "close" end, toggleMaximize = function() did[#did + 1] = "restore" end }
Windows.list[1] = win
UIManager:show(win)
flush()
check(wish:find("buttons=home,restore,close", 1, true) and wish:find("recents=1", 1, true), "window in front: " .. wish)
check(not WinTitleBar.caption_elsewhere(win), "with the status bar the title bar keeps its buttons")

-- the status bar goes away: strip beside the camera
report = "0,90,0,126;90;0;1180:home,1500:restore,1620:close;120;1812,1960"
local sized = 0
B.wake(function() sized = sized + 1 end, function(v) return v end)
flush()
check(sized == 1 and laid == 1 and WinTitleBar.caption_elsewhere(win), "title bar gives its buttons away once")
B.wake(function() end, function(v) return v end)
flush()
check(laid == 1, "no second layout")
check(not WinTitleBar.caption_elsewhere({}), "other windows keep theirs")
local ges = { ges = "tap", pos = { x = 1700, y = -30 } }
ges_hook(nil, ges)
flush()
check(ges.ges == "camera_strip" and did[#did] == "close", "tap on close")
ges = { ges = "tap", pos = { x = 1520, y = -30 } }
ges_hook(nil, ges)
flush()
check(did[#did] == "float", "tap on float")
ges = { ges = "tap", pos = { x = 1700, y = 30 } }
ges_hook(nil, ges)
flush()
check(ges.ges == "tap", "a tap below is the window's")

check(wish:find(";room=1", 1, true), "room for the phone's keyboard by default")
settings.kos_phone_keyboard_room = false
B.sync()
check(not wish:find("room", 1, true) and not B.makesRoom(), "room switched off")
settings.kos_phone_keyboard_room = nil
B.sync()

check(wish:find(";covered=1", 1, true), "asks what may be covered")
check(B.parseState("0,116,0,54;0;0;;103;1812,2006;81").covered == 81, "rows that may be covered")
check(B.parseState("0,116,0,54;0;0;;103;1812,2006").covered == 0, "an older launcher")

-- window controls at the bottom: only Home stays beside the camera
WinTitleBar.atBottom = function() return true end
B.sync()
check(wish:find("buttons=home;", 1, true) and not WinTitleBar.caption_elsewhere(win), "controls at the bottom")
WinTitleBar.atBottom = function() return false end
B.sync()

-- Android's keys
keys = "back"
local events = B.wake(function() end, function(v) return v end)
flush()
check(events and events[1] == 1 and events[2] == 0, "back is a key press")
keys = "home"
check(B.wake(function() end, function(v) return v end) == nil, "home is no key press")
flush()
check(did[#did] == "home", "home")
keys = "recents"
B.wake(function() end, function(v) return v end)
flush()
check(did[#did] == "switcher" and wish:find("recents=0", 1, true), "recents: next press is Android's")
UIManager:close(stack[#stack].widget)
flush()
check(wish:find("recents=1", 1, true), "list closed: recents is ours again")
settings.kos_android_bars = { places = { ["app:x"] = { nav = "hide" } } }
B.sync()
check(wish:find("status=1;nav=0", 1, true), "bars of one app")
UIManager:show({ covers_fullscreen = true, in_switcher = false })
flush()
check(wish:find("home=0", 1, true) and wish:find("nav=1", 1, true), "at home, Home is Android's")
UIManager:show({ toast = true })
flush()
UIManager:show({ name = "ReaderUI", document = {} })
flush()
settings.kos_android_bars = { places = { book = { status = "hide" } } }
B.sync()
check(wish:find("status=0;nav=1", 1, true), "bars in books")

print(string.format("androidbars: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
