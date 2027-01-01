-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- History as a window of the Windows look, and an app started from the Home search while another app is open.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_win_controls", "bottom")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Windows = require("apps/kos/windows")
local fm = require("apps/filemanager/filemanager").instance
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() return UIManager:getTopmostVisibleWidget() end
local function tap(d)
    UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = d.x + d.w / 2, y = d.y + d.h / 2, w = 0, h = 0 },
        time = require("ui/time").now() }))
end
local list
local steps = {
    function()
        for i = 1, 40 do
            local path = OUT .. "/empty/" .. i .. ".epub"
            io.open(path, "w"):close()
            require("readhistory"):addItem(path, os.time() - i * 50000)
        end
        fm:handleEvent(Event:new("ShowHist"))
    end,
    function()
        list = top()
        check(list.name == "history" and list.win_list, "History has the window bar")
        local bar, page = list.title_bar.buttons[1].dimen, list.page_info:getSize()
        check(bar.y > Screen:getHeight() * 0.8, "the bar is at the bottom")
        check(list.items_top_y == 0, "the rows start at the top")
        check(list.item_dimen.h * list.perpage + page.h + list.title_bar:getHeight() <= Screen:getHeight(), "rows, pages and bar fit")
        Screen:shot(OUT .. "/" .. TAG .. "-history.png")
        tap(bar)
    end,
    function() check(top() ~= list, "the left button opens the menu") UIManager:close(top()) end,
    function() tap(list.title_bar.buttons[#list.title_bar.buttons].dimen) end,
    function()
        check(top() ~= list, "close closes")
        UIManager:broadcastEvent(Event:new("KosOpenApp", "settings"))
    end,
    function() check(#Windows.list == 1, "one app is open") UIManager:broadcastEvent(Event:new("ShowOverview")) end,
    function()
        for _, row in ipairs(fm.overview:search("Quick")) do
            if tostring(row.body):find("^Quick") then return row.callback() end
        end
        check(false, "Quick settings is found")
    end,
    function() check(#Windows.list == 2, "Quick settings opens over an app") end,
}
-- Programs that are an order to Explorer, started while Home is in front and the taskbar, a toast, lies over it
local bar = require("ui/widget/widget"):new{ toast = true, dimen = Geom:new{ w = 0, h = 0 }, getSize = function(w) return w.dimen end, paintTo = function() end }
local function front()
    for k = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[k].widget
        if not w.toast then return w end
    end
end
for _, id in ipairs{ "history", "favorites", "collections", "dictionary", "wikipedia", "settings" } do
    steps[#steps + 1] = function()
        for k = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[k] if w and w.widget ~= fm then UIManager:close(w.widget) end end
        fm:handleEvent(Event:new("ShowAppLauncher"))
        UIManager:show(bar)
    end
    steps[#steps + 1] = function()
        check(front().name == "kos_desktop", "Home is in front before " .. id)
        local AppRegistry = require("apps/kos/appregistry")
        AppRegistry:launch(AppRegistry.app(id), { force = true })
    end
    steps[#steps + 1] = function() check(front() ~= fm and front().name ~= "kos_desktop", id .. " opens with Home in front") end
end
local i = 0
local function step()
    i = i + 1
    if not steps[i] then
        for k = 1, 40 do os.remove(OUT .. "/empty/" .. k .. ".epub") end
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(0)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step " .. i, err) end
    UIManager:scheduleIn(0.7, step)
end
step()
