-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The simple page is seen while UniOS starts and never again; the endless table is Home (masih, 2027-01-01 15:29).
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Screen = require("ui/event"), Device.screen
local Registry, Windows = require("apps/kos/appregistry"), require("apps/kos/windows")
local StartPage, Wall = require("apps/kos/startpage"), require("apps/kos/wall")
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function stack() local o = {} for _i, e in ipairs(UIManager._window_stack) do local w = e.widget o[#o + 1] = tostring(w.name or w.title or w.id or "?"):sub(1, 30) .. (w.toast and "*" or "") end return table.concat(o, " > ") end
if os.getenv("REST") then G_reader_settings:saveSetting("virtual_keyboard_enabled", true) require("apps/kos/restkeyboard").update() end -- with the keyboard that is always open
G_reader_settings:saveSetting("kos_truth_secret", { asked = 1 }) -- its question comes half a minute after the start
local desktop
for _i, e in ipairs(UIManager._window_stack) do if e.widget.name == "kos_desktop" then desktop = e.widget end end
check(desktop ~= nil, "the first page is below")
local seen = 0
local drawAll = desktop and desktop.drawAll
if desktop then desktop.drawAll = function(...) seen = seen + 1 return drawAll(...) end end
local function home(what)
    local wall = Wall.inFront()
    check(wall and wall.over and not wall.full, what .. ": the table is in front | " .. stack())
    check(seen == 0, what .. ": the simple page was not painted: " .. seen)
    seen = 0
    return wall
end
local function open(id) Registry:launch(Registry.app(id)) end
local function front() for _i, w in ipairs(Windows.list) do if Windows.isActive(w) then return w end end end
local function event(name, ...) UIManager:broadcastEvent(Event:new(name, ...)) end
local wall
local steps = {
    function() end,
    function() wall = home("after the start")
        local place = require("apps/kos/kbdplace").get()
        if os.getenv("REST") then check(place and place.visible and wall.dimen.y + wall.H <= place.rect.y + 1, "the table ends above the keyboard") end shot("start") open("settings") end,
    function() local w = front() check(w and w.kos_app.id ~= "wall", "a program in front") StartPage.go() end,
    function() home("the Home button") shot("home") local on for _i, p in ipairs(wall.sheets) do on = on or p.app == "settings" end check(on, "the open program lies on the table") StartPage.toggle() end,
    function() check(wall.full, "Home once more: back into the program") StartPage.toggle() end,
    function() home("and Home again") open("dice") end,
    function() local w = front() if w and w.kos_app.id ~= "wall" then Windows.minimize(w) end end,
    function() home("minimized") open("energy") end,
    function() local w = front() if w and w.kos_app.id ~= "wall" then w:close() end end,
    function() home("the program closed") Windows.minimizeAll() end,
    function() home("everything minimized") wall.window:close() end,
    function() home("the table itself closed") check(Wall.current == wall and not wall.gone, "it stays") require("apps/kos/closedwindows").putAway(wall.window) end,
    function() home("put away") StartPage.back() end,
    function() home("Back with nothing left") event("ShowAppLauncher") end,
    function() home("the event of a gesture") event("ShowAppLauncher", { only_if_closed = true }) end,
    function() home("after a book") event("Suspend") event("Resume") end,
    function() home("UniOS comes back to the front") UIManager:close(wall.window) end, -- gone without being asked
    function() wall = home("the table ended by something else") shot("again")
        local opened
        local Menu = require("apps/kos/contextmenu")
        local show = Menu.show
        Menu.show = function(o) opened = o.items end
        wall:_hold({ hit = {} }, 10, 10)
        Menu.show = show
        local has for _i, it in ipairs(opened or {}) do has = has or it.callback and it.text == require("gettext")("Home and windows") end
        check(has, "what only the simple page had is in the menu of the table")
        Wall.open = function() error("broken") end
        wall.window:close(true)
    end,
    function()
        local top, painted = UIManager:getTopmostVisibleWidget(), false
        check(top and top.name == "kos_desktop", "a table that cannot open leaves the simple page | " .. stack())
        local real = top.drawAll
        top.drawAll = function(...) painted = true return real(...) end
        UIManager:setDirty(top, "ui") UIManager:forceRePaint()
        check(painted, "and that one works: nobody is locked out")
    end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(1.5, nextStep)
end
nextStep()
