-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The lock screen on paper: the face from the phone becomes the sleep picture, is drawn anew by the alarm, and goes when the device wakes.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

local q = OUT .. "/q-" .. TAG
os.execute("rm -rf '" .. q .. "'; mkdir -p '" .. q .. "/lockScreen'")
G_reader_settings:saveSetting("q_root", q)
-- a grey paper screen that can wake by itself
Device.hasEinkScreen = function() return true end
-- a paper screen never gets the night sky and its night mode; here they are on before this line, when the kernel is built
G_reader_settings:saveSetting("kos_sky", "off")
if Screen.night_mode then Screen:toggleNightMode() end
Screen.isColorEnabled = function() return false end
local tasks = {}
Device.wakeup_mgr = {
    addTask = function(_, s, f) tasks[#tasks + 1] = { s = s, f = f } end,
    removeTasks = function(_, _, f) for i = #tasks, 1, -1 do if tasks[i].f == f then table.remove(tasks, i) end end end,
    isWakeupAlarmScheduled = function() return #tasks > 0 end,
}
local LockFace = require("apps/kos/lockface")
local Screensaver = require("ui/screensaver")

local w, h = Screen:getWidth(), Screen:getHeight()
local face, own = LockFace.load(w, h)
check(not own and #face.layers == 3, "without a file the first face")
Screen:shot(q .. "/lockScreen/widget.png") -- stands for the picture of a phone's widget
local f = io.open(q .. "/lockScreen/face.json", "w")
f:write([[{ "background": "#000000", "always": true, "light": 0.05, "minutes": 10, "least": 15, "layers": [
 { "kind": "text", "x": 0.06, "y": 0.05, "w": 0.88, "h": 0.2, "text": "{time}", "weight": "bold" },
 { "kind": "text", "x": 0.06, "y": 0.26, "w": 0.88, "h": 0.04, "text": "{date} · {battery} %", "color": "#C8CDD8" },
 { "kind": "box", "x": 0.06, "y": 0.33, "w": 0.88, "h": 0.004, "color": "#60CDFF" },
 { "kind": "text", "x": 0.06, "y": 0.36, "w": 0.88, "h": 0.16, "text": "{file:today.txt}", "align": "left" },
 { "kind": "widget", "x": 0.06, "y": 0.55, "w": 0.5, "h": 0.35, "shot": "widget.png", "app": "a/.B" },
 { "kind": "picture", "x": 0.6, "y": 0.55, "w": 0.34, "h": 0.35, "file": "missing.png" },
 { "kind": "text", "x": 0.6, "y": 0.6, "w": 0.34, "h": 0.05, "text": "{weather}" } ] }]])
f:close()
f = io.open(q .. "/lockScreen/today.txt", "w")
f:write("Milk and bread\nفردا ساعت ۱۰ جلسه با استاد\nCall the printer about the very long thing that does not fit on one line of this screen at all\n") f:close()

G_reader_settings:saveSetting("screensaver_type", "lockface")
Screensaver:setup() Screensaver:show()
local top = Screensaver.screensaver_widget
check(top and UIManager:isWidgetShown(top), "the face is the sleep picture")
shot("ink")
check(#tasks == 1 and tasks[1].s >= 30 and tasks[1].s <= 630, "the alarm is set for the next round minute")
local function grey(x, y) return Screen.bb:getPixel(math.floor(x * w), math.floor(y * h)):getColor8().a end
check(grey(0.02, 0.02) == 255, "a black face is white paper")
check(grey(0.5, 0.3315) < 160, "the line is there")

local before = Screen.bb:copy()
f = io.open(q .. "/lockScreen/today.txt", "w") f:write("Something new\n") f:close()
tasks[1].f() table.remove(tasks, 1) -- as WakeupMgr does
check(#tasks == 1, "the alarm is set again")
local changed = false
for x = math.floor(w * .06), math.floor(w * .6), 3 do for y = math.floor(h * .37), math.floor(h * .5), 7 do
    if before:getPixel(x, y):getColor8().a ~= Screen.bb:getPixel(x, y):getColor8().a then changed = true end
end end
check(changed, "the alarm draws what is new")
before:free()

G_reader_settings:saveSetting("kos_lockface_ink", false)
UIManager:setDirty("all", "full") shot("dark")
check(grey(0.02, 0.02) == 0, "or black as on the phone")
Screen.night_mode = true
UIManager:setDirty("all", "full") UIManager:forceRePaint()
check(grey(0.02, 0.02) == 255, "night mode, which the panel turns round, changes nothing one sees")
Screen.night_mode = false
G_reader_settings:delSetting("kos_lockface_ink")

Screensaver:close_widget()
check(#tasks == 0 and not UIManager:isWidgetShown(top), "awake: no face, no alarm")

local app
for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == "lockscreen" then app = a end end
check(app, "the program Lock screen is there")
if app then
    require("apps/kos/appregistry"):launch(app)
    UIManager:scheduleIn(1, function()
        shot("program")
        log(n .. " checks, " .. failed .. " failed")
        UIManager:quit(failed == 0 and 0 or 1)
    end)
else
    log(n .. " checks, " .. failed .. " failed") UIManager:quit(1)
end
