-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The controls around the focus (apps/kos/ui/focus.lua, focusring.lua) and the keyboard that is always open
-- (apps/kos/restkeyboard.lua), with real touches.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- the computer has real keys, a phone hasn't
local UIManager = require("ui/uimanager")
local Device = require("device")
Device.hasKeys = function() return true end -- as on Android: Back is a key
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, StartPage = require("apps/kos/windows"), require("apps/kos/startpage")
local Focus, Ring, Rest = require("apps/kos/ui/focus"), require("apps/kos/focusring"), require("apps/kos/restkeyboard")
local KbdPlace = require("apps/kos/kbdplace")
-- DOCK=1: the bar and the keyboard have strips of their own, as on Android (ui/dock.lua)
local laid = 0 -- how often the pages were laid out again
if os.getenv("DOCK") then
    local Dock, Taskbar, is = require("ui/dock"), require("apps/kos/wintaskbar"), Device.isAndroid
    Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
    require("apps/kos/scaling").install(require("device")) -- as on Android
    Dock.install()
    Taskbar.hosted = true
    Dock.setReserve(Taskbar.height())
    local set = Screen.setViewport
    Screen.setViewport = function(...) laid = laid + 1 return set(...) end
end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
require("document/credocument").getEPubCFIFromXPointer = function() end
if os.getenv("NARROW") then
    Screen.scaleBySize = function(_, v) return math.ceil(v * 3.02) end
    UIManager:broadcastEvent(Event:new("ScreenResize", Screen:getSize()))
end
local function top()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not (w.toast or w.is_keyboard) then return w end
    end
end
local function home() local t = top() return t.name == "kos_desktop" and t end
local function touch(x, y, ges)
    UIManager:sendEvent(Event:new("Gesture", { ges = ges or "tap", pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = require("ui/time").now() }))
end
local function tap(h) touch(h.x + h.w / 2, h.y + h.h / 2) end
local function control(panel, id) for _, h in ipairs(panel.hits) do if h.control == id then return h end end end
local function keyRow() return KbdPlace.get().rect end
local function key(char)
    local kb = KbdPlace.keyboard
    for _, row in ipairs(kb.layout) do for _, k in ipairs(row) do if k.key == char and k.dimen then return k.dimen end end end
end
local function keyboards() local c = 0 for _, e in ipairs(UIManager._window_stack) do if e.widget.is_keyboard then c = c + 1 end end return c end
local book = OUT .. "/focus-" .. TAG .. ".txt"
local wait = function() end

--- Home as it stands now: the bar, the controls, the programs, the keyboard.
local function whole(hand)
    local h = home()
    check(h, hand .. ": Home is in front")
    if not h then return end
    UIManager:forceRePaint()
    local floor = Rest.isUp() and keyRow().y or Screen:getHeight()
    local controls, apps, finds = {}, {}, {}
    for _, a in ipairs(h.hits) do
        if a.control then controls[#controls + 1] = a end
        if a.search then finds[a.search] = a end
        if a.app then apps[#apps + 1] = a end
        check(a.x >= 0 and a.x + a.w <= Screen:getWidth(), hand .. ": a touch area is on the screen")
        if a.control or a.app then check(a.y + a.h <= floor, hand .. ": above the keyboard") end
    end
    check(#controls >= 3 and #apps >= 4, hand .. ": " .. #controls .. " controls, " .. #apps .. " programs")
    for i, a in ipairs(controls) do
        for j = i + 1, #controls do
            local b = controls[j]
            check(a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y, hand .. ": two controls do not overlap")
        end
        for _, b in ipairs(apps) do
            check(a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y, hand .. ": no program under a control")
        end
    end
    -- search: a small button, one in the lower corner of each hand in use
    check((finds.right ~= nil) == (hand ~= "left" and hand ~= "point") and (finds.left ~= nil) == (hand == "left" or hand == "both" or hand == "point"), hand .. ": search stands on the side of the hand")
    for side, a in pairs(finds) do
        check(a.w < Screen:getWidth() * 0.5 and a.h == 2 * require("apps/kos/winstyle").q(1) - 2 * require("apps/kos/winstyle").pad() and a.y + a.h <= floor, hand .. ": search is as wide as its word: " .. a.w)
        check(side == "right" and a.x + a.w > Screen:getWidth() * 0.9 or side == "left" and a.x < Screen:getWidth() * 0.1, hand .. ": search in the corner, " .. side)
        for _, list in ipairs{ controls, apps } do for _, b in ipairs(list) do
            check(a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y, hand .. ": nothing under search")
        end end
    end
    return h, controls
end

local steps = {
    function() Focus.setHand("right") UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end, wait,
    function()
        local _, c = whole("right")
        check(Rest.isUp() and keyboards() == 1, "the keyboard is open on Home")
        check(c[1].x > Screen:getWidth() / 2, "the first control lies at the right")
        shot("right")
        Focus.setHand("left")
    end, wait,
    function()
        local _, c = whole("left")
        check(c[1].x < Screen:getWidth() / 2, "the first control lies at the left")
        shot("left")
        Focus.setHand("both")
    end, wait,
    function()
        local _, c = whole("both")
        check((c[1].x < Screen:getWidth() / 2) ~= (c[2].x < Screen:getWidth() / 2), "both hands: one on each side")
        check(KbdPlace.get().mode == "split", "both hands: the keys are divided")
        shot("both")
        Focus.setHand("right")
    end, wait,
    function() check(KbdPlace.get().mode == "docked", "one hand: all keys together") laid = 0 tap(key("s")) end, wait,
    function()
        local d = top()
        check(d.getInputText and d:getInputText() == "s", "a key goes to the search: " .. tostring(d.getInputText and d:getInputText()))
        check(keyboards() == 1 and not Rest.isUp(), "one keyboard: the field's, " .. keyboards() .. tostring(Rest.isUp()))
        shot("search")
        UIManager:close(d)
    end, wait,
    function()
        check(home() and Rest.isUp() and keyboards() == 1, "the field is gone, the keyboard stays")
        check(laid == 0, "one keyboard takes the other's place: no page is laid out again, " .. laid)
        for _, h in ipairs(top().hits) do if h.app and h.app.id == "settings" then return tap(h) end end
        UIManager:broadcastEvent(Event:new("KosOpenApp", "settings"))
    end, wait, wait,
    function()
        local w = Windows.list[1]
        check(#Windows.list == 1 and Rest.isUp(), "a program opens above the keyboard")
        check(w and (w.rect and w.rect.y + w.rect.h or Screen:getHeight()) <= keyRow().y, "and ends above it: " .. (w and w.rect and w.rect.y + w.rect.h or "?") .. ", " .. keyRow().y)
        shot("program")
        Ring.open(Screen:getWidth() - 40, Screen:getHeight())
    end, wait,
    function()
        check(Ring.window and top() == Ring.window, "the controls are open")
        shot("ring")
        touch(5, 5)
        check(not Ring.window, "a touch beside them takes them away")
        Ring.open(Screen:getWidth() - 40, Screen:getHeight())
    end, wait,
    function() tap(control(Ring.window, "keyboard")) end, wait,
    function()
        check(not Ring.window and not Rest.isUp(), "the keyboard was put away for this program")
        check(#Windows.list == 1, "the program stays")
        StartPage.back()
    end, wait,
    function() check(home() and #Windows.list == 0 and Rest.isUp(), "back: Home, and there the keyboard is open") tap(control(top(), "keyboard")) end, wait,
    function() check(home() and not Rest.isUp(), "away on Home too") whole("away") shot("away") tap(control(top(), "keyboard")) end, wait,
    function()
        check(Rest.isUp(), "and back")
        local r = top().plan.programs
        touch(r.x + r.w * 0.5, r.y + 2, "hold")
    end, wait,
    function()
        if not home() then UIManager:close(top()) end
        Focus.setPoint(0.3, 0.7)
    end, wait,
    function()
        check(Focus.hand() == "left", "a point at the left: the left hand")
        whole("point") shot("point")
        Focus.setPoint() Focus.setHand("right")
        local f = io.open(book, "w") f:write("A book.\n") f:close()
        require("apps/reader/readerui"):showReader(book)
    end, wait, wait, wait,
    function() check(top().document and not Rest.isUp(), "a book has the whole page") StartPage.go() end, wait, wait,
    function() check(home() and Rest.isUp(), "Home again, with the keyboard") os.remove(book) end,
}
local function run(i)
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, err) end
    UIManager:scheduleIn(0.6, function() run(i + 1) end)
end
run(1)
