-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The desktop: programs as their last picture (apps/kos/lastframe.lua), the back button of the bar, which does what
-- Android's Back does (apps/kos/startpage.lua), and the smooth wallpaper (apps/kos/winwall.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
Device.hasKeys = function() return true end -- as on Android: Back is a key
local Event = require("ui/event")
local Screen = Device.screen
local lfs = require("libs/libkoreader-lfs")
local Windows = require("apps/kos/windows")
local LastFrame = require("apps/kos/lastframe")
local StartPage = require("apps/kos/startpage")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return w end
    end
end
local function onDesktop() return top().name == "kos_desktop" end
local function name() return tostring(top().name or top().title) end
local function open(id) UIManager:broadcastEvent(Event:new("KosOpenApp", id)) end
local function shot(what) Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
-- The release these tests run in can be older than our sources: without this a text book can't be closed there.
require("document/credocument").getEPubCFIFromXPointer = function() end
local function tap(h)
    local pos = require("ui/geometry"):new{ x = h.x + math.floor(h.w / 2), y = h.y + math.floor(h.h / 2), w = 0, h = 0 }
    UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = pos, time = require("ui/time").now() }))
end
if os.getenv("NARROW") then -- a folded phone: only about 300 units wide
    Screen.scaleBySize = function(_, n) return math.ceil(n * 3.02) end
end
local data = require("datastorage"):getDataDir()
local opened = "settings" -- the program named Settings
local book = OUT .. "/desktop-" .. TAG .. ".txt"
check(Screen.night_mode and G_reader_settings:isTrue("night_mode"), "the first start is dark")
local steps = {
    function() UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end,
    function()
        check(onDesktop(), "the desktop is open: " .. name())
        check(not LastFrame.has(opened), "no picture before the first use")
        open("settings")
    end,
    function() end, function() end,
    function() check(#Windows.list == 1 and not onDesktop(), "an app is open: " .. name()) StartPage.back() end,
    function() end,
    function()
        check(onDesktop() and #Windows.list == 0, "back from the only app: the desktop, " .. name())
        check(LastFrame.has(opened), "the app left its picture")
        StartPage.back()
    end,
    function()
        check(onDesktop(), "back on the desktop stays there: " .. name())
        local f = io.open(book, "w") f:write("A book.\n") f:close()
        require("apps/reader/readerui"):showReader(book)
    end,
    function() end, function() end, function() end,
    function() check(top().document ~= nil, "a book is open: " .. name()) StartPage.back() end,
    function() end, function() end,
    function()
        check(onDesktop(), "back from the book: the desktop, " .. name())
        check(LastFrame.has("continue"), "the book left its picture")
        G_reader_settings:saveSetting("back_to_exit", "always")
        check(not StartPage.backEndsHere(), "a chosen Back setting stays")
        G_reader_settings:delSetting("back_to_exit")
        shot("pictures")
        G_reader_settings:saveSetting("kos_win_pictures", false)
        check(not LastFrame.has(opened), "switched off")
        UIManager:setDirty("all", "ui")
    end,
    function()
        shot("icons")
        G_reader_settings:delSetting("kos_win_pictures")
        local found = require("apps/kos/ui/sky").active() and "the sky"
        for file in lfs.dir(data .. "/cache") do found = found or file:match("^wallpaper%-%d+x%d+%-day%.raw$") end
        check(found ~= nil, "the smooth wallpaper is kept as a file")
        check(lfs.attributes(data .. "/cache/lastframe/" .. opened .. ".png", "size") > 1000, "the picture is a file")
        os.remove(book)
    end,
    -- Home as the one main page: every program, the open windows, their cross, and the Home button
    function()
        local home, Grid, Style = top(), require("apps/kos/programgrid"), require("apps/kos/winstyle")
        check(not home.plan.windows, "no row for windows while none is open")
        local seen, count = {}, 0
        for page = 1, home.programs.pages do
            home.programs.page = page
            UIManager:setDirty(home, "ui") UIManager:forceRePaint()
            for _, h in ipairs(home.hits) do
                check(h.x >= 0 and h.y >= 0 and h.x + h.w <= Screen:getWidth() and h.y + h.h <= Screen:getHeight(), "a touch area is on the screen")
                local id = h.app and h.app.id or h.control == "settings" and "settings" -- it stands among the controls
                if id and not seen[id] then seen[id] = true count = count + 1 end
            end
            shot("page" .. page)
        end
        check(count == #Style.apps(), "every program is on Home: " .. count .. " of " .. #Style.apps())
        check(not Grid.turn(home.programs, 1), "the last page is the last")
        home.programs.page = 1
        open("settings")
    end,
    function() open("dice") end,
    function() end,
    function() check(#Windows.list == 2, "two programs are open: " .. #Windows.list) StartPage.toggle() end,
    function() end,
    function()
        check(onDesktop() and top().plan.windows ~= nil, "the Home button: Home, with the open windows")
        check(#Windows.list == 2, "both are still open")
        shot("windows")
        StartPage.toggle()
    end,
    function() end,
    function()
        check(Windows.isActive(StartPage.last) and StartPage.last.kos_app.id == "dice", "and back to the window that was in front")
        StartPage.toggle()
    end,
    function() end,
    function()
        for _, h in ipairs(top().hits) do if h.closes then tap(h) break end end
    end,
    function() end,
    function()
        check(onDesktop() and #Windows.list == 1, "the cross closes one window and Home stays: " .. #Windows.list .. " " .. name())
        for _, h in ipairs(top().hits) do if h.opens then tap(h) break end end
    end,
    function() end,
    function()
        check(not onDesktop() and #Windows.list == 1 and Windows.isActive(Windows.list[1]), "a card opens its window: " .. name())
        StartPage.go()
    end,
    function() end,
    function()
        for _, h in ipairs(top().hits) do if h.closes then tap(h) break end end
    end,
    function() end,
    function()
        check(onDesktop() and #Windows.list == 0 and not top().plan.windows, "the last one closed: its row is gone")
        for _, h in ipairs(top().hits) do if h.app and h.app.id == "files" then tap(h) break end end
    end,
    function() end,
    function() check(not onDesktop(), "a program opens from Home: " .. name()) StartPage.go() end,
    function() end,
    function()
        check(onDesktop(), "the desktop before a small window")
        for _, h in ipairs(top().hits) do if h.control == "settings" then tap(h) break end end
    end,
    function() end,
    function()
        local behind
        for _, w in ipairs(UIManager._window_stack) do behind = behind or w.widget.name == "kos_desktop" end
        check(#Windows.list == 1 and behind, "Home stays behind a program opened from it")
        shot("small")
        Windows.putAway(Windows.list[1])
    end,
    function() end,
    function() check(onDesktop(), "the desktop before ALM") open("alm") end,
    function() end,
    function()
        local card
        for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "alm_glance" then card = w.widget end end
        check(card ~= nil, "ALM's card is there")
        if card then UIManager:close(card) end
        check(onDesktop(), "after ALM's card the desktop is still there: " .. name())
    end,
}
local function run(i)
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, err) end
    UIManager:scheduleIn(0.7, function() run(i + 1) end)
end
run(1)
