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
local data = require("datastorage"):getDataDir()
local opened = "settings" -- the program named Settings
local book = OUT .. "/desktop-" .. TAG .. ".txt"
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
        -- a name on two lines: the row below starts under it
        local Style = require("apps/kos/winstyle")
        local real = Style.apps
        Style.apps = function() local a = real() for _, app in ipairs(a) do if app.id == "files" then app.title = "Terminal emulator window" end end return a end
        UIManager:setDirty("all", "ui")
        UIManager:scheduleIn(0.3, function()
            Style.apps = real
            local cells = {}
            for _, h in ipairs(top().hits) do if h.hold and h.w == Style.dp(112) then cells[#cells + 1] = h end end
            check(#cells > 1 and cells[2].y - cells[1].y > Style.dp(136), "a name on two lines gets a higher cell")
            shot("twolines")
            -- as many icons as pinned, also with names on two lines
            local pins, some = Style.pins("kos_win_desktop"), {}
            for i, app in ipairs(Style.unique(real())) do if i <= 9 then some[i] = app.id end end
            G_reader_settings:saveSetting("kos_win_desktop", some)
            UIManager:setDirty("all", "ui") UIManager:forceRePaint()
            local names = {}
            local bar = top()[1]
            for _, h in ipairs(top().hits) do if h.hold and h.h > Style.dp(60) and h.y + h.h <= Screen:getHeight() - (bar and bar.height or 0) then names[h.x .. "," .. h.y] = true end end
            local count = 0
            for _ in pairs(names) do count = count + 1 end
            check(count >= #some + 1, "every pinned icon is on the desktop: " .. count - 1 .. " of " .. #some)
            shot("nine")
            -- a phone after the first start: UniOS's own programs and all built-in pages
            some = {}
            for i, app in ipairs(Style.unique(real())) do if i <= 17 then some[i] = app.id end end
            G_reader_settings:saveSetting("kos_win_desktop", some)
            UIManager:setDirty("all", "ui") UIManager:forceRePaint()
            count = 0
            for _, h in ipairs(top().hits) do if h.hold and h.w == h.h and h.w < Style.dp(60) and h.y + h.h <= Screen:getHeight() - (bar and bar.height or 0) then count = count + 1 end end
            check(#some == 17 and count == 17, "seventeen icons on the desktop: " .. count .. " of " .. #some)
            shot("seventeen")
            G_reader_settings:saveSetting("kos_win_desktop", pins)
        end)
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
