-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every empty place offers UniOS's own programs (functions/appDrawer.function).
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_make_room", true)
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Style = require("apps/kos/winstyle")
local Start = require("apps/kos/winstart")
local Drawer = require("apps/kos/appdrawer")
local Windows = require("apps/kos/windows")
local AppWindow = require("apps/kos/appwindow")
local ListWindow = require("apps/kos/listwindow")
local Menu = require("ui/widget/menu")
local KeyValuePage = require("ui/widget/keyvaluepage")
local Workspace = require("apps/kos/workspace")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function tapAt(x, y)
    UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = require("ui/time").now() }))
end
-- the parts seen in a widget
local function parts(w, out, seen)
    out, seen = out or {}, seen or {}
    if type(w) ~= "table" or seen[w] then return out end
    seen[w] = true
    if (w.kind == "grid" or w.kind == "button" or w.kind == "icon") and w.hits then out[#out + 1] = w end
    for _, c in ipairs(w) do parts(c, out, seen) end
    return out
end
local function one(w, kind, what)
    local list = parts(w)
    check(#list == 1 and list[1].kind == kind, what .. ": " .. #list .. " " .. tostring(list[1] and list[1].kind))
    return list[1]
end
local function tapPart(part) -- its first program or its button
    local h = part.hits[1]
    tapAt(h.x + h.w / 2, h.y + h.h / 2)
end
local function startTap(id) -- a program in the list over everything
    local top = UIManager:getTopmostVisibleWidget()
    for i, app in ipairs(top.apps or {}) do if app.id == id then top:open(app) return true, i end end
end
local function rows(count)
    local t = {}
    for i = 1, count do t[i] = { text = "Row " .. i, callback = function() end } end
    return t
end
local function small(win, w, h) return require("ui/widget/verticalspan"):new{ width = h } end
local function overlaps(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end
local dp = Style.dp
local ids = {}
for _, app in ipairs(Style.apps()) do ids[app.id] = app end
local function openOf(id) for _, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id then return w end end end
local menu, page, win, other
local FIRST, SECOND = "dice", "quicktoggles"
local steps = {
    function()
        local d = function(v) return v end
        check(Drawer.plan(400, 600, d, true) == "grid", "an empty place gets the list")
        check(Drawer.plan(400, 600, d) == "button", "a free part gets the button")
        check(Drawer.plan(200, 600, d, true) == "button", "too narrow for the list: the button")
        check(Drawer.plan(100, 100, d) == "icon", "narrower still: its icon")
        check(Drawer.plan(400, 30, d) == nil, "no room, no button")
        check(ids[FIRST] and ids[SECOND], "the programs of this test are there")
        menu = Menu:new{ title = "Nothing in it", item_table = {}, fit_content = false } UIManager:show(menu)
    end,
    function()
        shot("emptylist")
        local g = one(menu, "grid", "an empty list")
        check(g and g.pages and g.dimen.y + g.dimen.h <= Screen:getHeight(), "the list lies on the screen")
        menu:switchItemTable("Some rows", rows(4))
    end,
    function()
        shot("shortlist")
        local b = one(menu, "button", "a list with four rows")
        local last = menu.item_group[#menu.item_group].dimen
        check(b and b.dimen.y >= last.y + last.h, "it begins below the last row")
        if b then tapPart(b) end
    end,
    function()
        shot("start")
        check(Start.isOpen(), "its button opens UniOS's list of programs")
        Start.close()
        menu:switchItemTable("Many rows", rows(300))
    end,
    function() check(#parts(menu) == 0, "a full page has no button") UIManager:close(menu) end,
    function()
        page = KeyValuePage:new{ title = "Facts", kv_pairs = {}, covers_fullscreen = true } UIManager:show(page)
    end,
    function() if not page.fit then one(page, "grid", "an empty table") end UIManager:close(page) end,
    ------------------------------------------------ windows
    function() Windows.launching_app = nil win = AppWindow:open{ title = "Blank", build = function() end } end,
    function()
        win = win.moved_to or win shot("blank") one(win, "grid", "a window with nothing in it")
        Windows.launching_app = { id = "wall", title = "Another", icon = "appbar.menu" } -- another program starts, and this window is laid out anew
        win:refresh()
        local function icons(w) local n = w.app and 1 or 0 for _, c in ipairs(w) do if type(c) == "table" then n = n + icons(c) end end return n end
        check(icons(win.title_bar) == 0, "a window without a program doesn't take the icon of the one that starts")
        Windows.launching_app = nil
        win:close()
    end,
    function()
        for _, app in ipairs{ ids[FIRST] } do require("apps/kos/appregistry"):launch(app, { split = { place = "tile", auto = true } }) end
        win = openOf(FIRST)
        check(win and win.place == "tile", "a program in the centre")
    end,
    function()
        shot("tile")
        check(win.title_bar.on_apps ~= nil, "the window has the button on its bar")
        win.title_bar.on_apps()
        check(Start.isOpen(), "which opens the list")
        check(startTap(SECOND), "and there is another program")
    end,
    function()
        shot("two")
        other = openOf(SECOND)
        check(other and other.workspace == win.workspace and other.place == "tile", "the other program came into the layout")
        if other then
            check(win.workspace:isVisible(win) and win.workspace:isVisible(other), "both are seen")
            check(not overlaps(win.rect, other.rect), "neither hides the other")
        end
        local before = #Windows.list
        Drawer.open(ids[SECOND], win)
        check(#Windows.list == before, "a program that is open comes, it isn't started twice")
    end,
    function()
        -- content that ends early in a tile
        win.build = function(w, width) return small(w, width, dp(60)) end
        win.workspace:closePane(other)
        win:refresh()
    end,
    function()
        shot("part")
        local b = one(win, "button", "a window whose content ends early")
        if b then
            check(b.dimen.y + b.dimen.h <= win.rect.y + win.rect.h - win.title_bar:getHeight() + 2, "it lies above the bar")
            tapPart(b)
        end
    end,
    function() check(Start.isOpen(), "a tap on it opens the list") Start.close() end,
    function()
        UIManager:broadcastEvent(Event:new("ShowAppLauncher", { split = { next_to = win, dir = "row" } }))
    end,
    function()
        check(Start.isOpen(), "\"Add window beside\" shows the same list")
        startTap(SECOND)
    end,
    function()
        other = openOf(SECOND)
        check(other and other.place == "tile" and other.rect.x >= win.rect.x + win.rect.w, "and the program stands beside it")
        win.workspace:toggleFloat(other)
    end,
    function()
        G_reader_settings:saveSetting("kos_app_drawer", false)
        win:refresh()
        check(#parts(win) == 0 and win.title_bar.on_apps == nil, "switched off, nothing is there")
        G_reader_settings:delSetting("kos_app_drawer")
        for i = #Windows.list, 1, -1 do Windows.list[i]:close() end
    end,
    ------------------------------------------------ Explorer
    function()
        UIManager:broadcastEvent(Event:new("KosCloseHome"))
        local FM = require("apps/filemanager/filemanager")
        require("util").makePath(OUT .. "/empty/void")
        if FM.instance then FM.instance.file_chooser:changeToPath(OUT .. "/empty/void") end
    end,
    function()
        shot("folder")
        local FM = require("apps/filemanager/filemanager")
        if FM.instance then one(FM.instance.file_chooser, "grid", "an empty folder") end
        local bar
        local function find(w, seen)
            if type(w) ~= "table" or seen[w] then return end
            seen[w] = true
            if w.on_apps then bar = w end
            for _, c in ipairs(w) do find(c, seen) end
        end
        find(FM.instance, {})
        check(bar, "Files has the button on its bar")
        if bar then bar.on_apps() check(startTap(FIRST), "a program is chosen there") end
    end,
    function()
        shot("besideFiles")
        local files, dice = openOf("files"), openOf(FIRST)
        check(files and dice and files.place == "tile" and dice.place == "tile" and not overlaps(files.rect, dice.rect), "it stands beside Files")
    end,
    function() log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end,
}
local function run(i)
    if not steps[i] then return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 n = n + 1 log("ERROR step", i, err) end
    if i == #steps and not ok then UIManager:quit(1) end
    UIManager:scheduleIn(1.2, function() run(i + 1) end)
end
run(1)
