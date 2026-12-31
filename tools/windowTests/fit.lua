-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Windows are only as large as their content, the keyboard has one place, and no strip is seen behind the marks
-- (functions/fitWindows.function).
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Device = require("device")
local Screen = Device.screen
local Menu = require("ui/widget/menu")
local TextViewer = require("ui/widget/textviewer")
local KeyValuePage = require("ui/widget/keyvaluepage")
local ListWindow = require("apps/kos/listwindow")
local Workspace = require("apps/kos/workspace")
local KbdPlace = require("apps/kos/kbdplace")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function top() return UIManager:getTopmostVisibleWidget() end
local function tapAt(x, y)
    UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = require("ui/time").now() }))
end
local function rows(count, word)
    local t = {}
    for i = 1, count do t[i] = { text = (word or "Row") .. " " .. i, callback = function() end } end
    return t
end
local H, W = Screen:getHeight(), Screen:getWidth()
local function small(r, what)
    check(r.h < H * 0.81, what .. " is not as high as the screen: " .. r.h .. " of " .. H)
    local b = require("ui/size").border.window + 1 -- its frame lies just outside the lines of the grid
    check(r.x >= -b and r.y >= -b and r.x + r.w <= W + b and r.y + r.h <= H + b, what .. " lies inside the screen")
    check(math.abs(r.x - (W - r.x - r.w)) <= require("apps/kos/ui/quantum").rows(1) + 2 * b, what .. " stands in the middle, on the nearest line")
    local low = require("apps/kos/ui/fit").area().h
    check(low >= r.y + r.h - b and low - r.y - r.h <= Screen:scaleBySize(24), what .. " stands at the bottom: " .. H - r.y - r.h)
end
local menu, viewer, page, win, box, count
local pictures, keyboard = {}, {}
local steps = {
    ------------------------------------------------ lists
    function() menu = Menu:new{ title = "Three rows", item_table = rows(3) } UIManager:show(menu) end,
    function()
        shot("list")
        check(menu.fit_at, "a short list has its own size")
        small(menu.dimen, "a short list")
        check(menu.dimen.h < menu.item_dimen.h * 3 + menu.title_bar:getHeight() + Screen:scaleBySize(30), "and is no higher than its rows")
        for i, item in ipairs(menu.item_group) do
            if item.dimen then check(item.dimen.y >= menu.dimen.y and item.dimen.y + item.dimen.h <= menu.dimen.y + menu.dimen.h, "row " .. i .. " lies in the window") end
        end
        menu:switchItemTable("Six rows", rows(6))
    end,
    function()
        check(menu.dimen.h > menu.item_dimen.h * 6, "with more rows it grows")
        small(menu.dimen, "the grown list")
        menu:switchItemTable("Many rows", rows(200))
    end,
    function()
        check(not menu.fit_at and menu.dimen.h == H, "a list that needs several pages gets the screen")
        menu:switchItemTable("Two rows", rows(2))
    end,
    function()
        small(menu.dimen, "the list with two rows again")
        tapAt(W / 2, math.floor(menu.dimen.y / 2))
    end,
    function() check(not UIManager:isWidgetShown(menu), "a tap beside the list closes it") end,
    ------------------------------------------------ texts
    function() viewer = TextViewer:new{ title = "Short", text = "One line.\nAnother line." } UIManager:show(viewer) end,
    function()
        shot("text")
        check(viewer.fit, "a short text has its own size")
        small(viewer.frame.dimen, "a short text")
        local shown = viewer.box_widget
        check(shown:getVisLineCount() >= shown:getAllLineCount() and not viewer.scroll_widget._shorter, "nothing of it is cut")
        UIManager:close(viewer)
        viewer = TextViewer:new{ title = "Long", text = ("A sentence that goes on for a while. "):rep(900) } UIManager:show(viewer)
    end,
    function()
        check(not viewer.fit and viewer.frame.dimen.h > H * 0.9, "a long text gets the screen")
        UIManager:close(viewer)
    end,
    ------------------------------------------------ tables
    function() page = KeyValuePage:new{ title = "Facts", kv_pairs = { { "Name", "UniOS" }, { "Kernel", "Rust" }, { "Windows", "3" } } } UIManager:show(page) end,
    function()
        shot("facts")
        check(page.fit, "a short table has its own size")
        if page.fit then small(page.dimen, "a short table") end
        UIManager:close(page)
        local many = {}
        for i = 1, 100 do many[i] = { "Key " .. i, i } end
        page = KeyValuePage:new{ title = "Facts", kv_pairs = many } UIManager:show(page)
    end,
    function() check(not page.fit and page.dimen.h == H, "a long table gets the screen") UIManager:close(page) end,
    ------------------------------------------------ program windows
    function() count = 2 win = ListWindow.list{ title = "Program", items = function() return rows(count) end } end,
    function()
        shot("program")
        check(win.fit and win.place == "float", "a program with two rows floats in its own size")
        small(win.rect, "a program with two rows")
        local before = win.rect:copy()
        count = 5 win:refresh()
        check(win.rect.h > before.h, "it grows with its content")
        check(win.rect.y + win.rect.h == before.y + before.h, "upwards: its bar stays where it is")
        count = 2 win:refresh()
        check(win.rect.h == before.h and win.rect.y == before.y, "and shrinks again")
        count = 300 win:refresh()
        check(win.rect.y >= 0 and win.rect.y + win.rect.h <= H, "with very many rows it stays inside the screen")
        win:close()
    end,
    function() win = ListWindow.text{ title = "Words", text = "Only these words." } end,
    function()
        check(win.fit, "a program with one line of text has its own size")
        if win.rect then small(win.rect, "a program with one line") end
        win.workspace:toggleMaximize(win)
    end,
    function()
        check(win.rect.h > H * 0.8, "maximized it fills the screen: " .. win.rect.h)
        win.workspace:toggleMaximize(win)
    end,
    function()
        small(win.rect, "back from maximized")
        check(not Workspace:getInstance():hasSideWindows(), "it does not count as a layout that the next program joins")
        win:close()
    end,
    ------------------------------------------------ the keyboard: one place, one grid
    function()
        G_reader_settings:saveSetting("keyboard_mode", "reach")
        win = ListWindow.list{ title = "Below", items = function() return rows(300) end }
        box = require("ui/widget/inputdialog"):new{ title = "Type", input = "", buttons = { { { text = "Close", callback = function() end } } } }
        UIManager:show(box) box:onShowKeyboard()
    end,
    function()
        shot("keyboard")
        local kb = box._input_widget.keyboard
        local r = kb.placement_rect
        check(r and r.y + r.h <= H, "the keyboard lies in the screen")
        check(r.y + r.h <= require("apps/kos/ui/fit").area().h - win.title_bar:getHeight(), "and not over the window's bar")
        local dialog = box.dialog_frame.dimen
        check(dialog.y + dialog.h <= r.y, "the dialog ends above the keyboard")
        local bb = Screen.bb
        local corner = bb:getPixel(1, r.y + 1):getColor8().a
        check(corner == bb:getPixel(1, r.y + r.h - 2):getColor8().a, "no strip behind the keyboard")
        check(#(kb.reach_dropped or {}) <= (H > W and W / Screen:getDPI() * 25.4 > 60 and 0 or 99), "all keys fit in the area: " .. #(kb.reach_dropped or {}) .. " do not")
        local first = {}
        local function spots()
            local xs = {}
            for _, row in ipairs(kb.layout) do for _, key in ipairs(row) do xs[#xs + 1] = key.width .. "x" .. key.height end end
            return kb.placement_rect.x .. "," .. kb.placement_rect.y .. "," .. kb.placement_rect.w .. "," .. kb.placement_rect.h, xs[1]
        end
        first[1], first[2] = spots()
        for _, layer in ipairs{ "Sym", "Shift" } do
            kb:setLayer(layer)
            local place, key = spots()
            check(place == first[1], "the keyboard stays in its place with " .. layer .. ": " .. place .. " and " .. first[1])
            check(key == first[2], "its keys keep their size with " .. layer .. ": " .. tostring(key) .. " and " .. tostring(first[2]))
            kb:setLayer(layer)
        end
        UIManager:close(box) win:close()
    end,
    ------------------------------------------------ narrow buttons
    function()
        for _i, w in ipairs{ 100, 130, 160, 200, 260, 320, 400 } do
            local t = require("ui/widget/buttontable"):new{ width = Screen:scaleBySize(w), buttons = {{
                { text = "Back", means = "back", callback = function() end }, { text = "All pages", means = "contents", callback = function() end },
                { text = "Copy", means = "copy", callback = function() end }, { text = "Open with", means = "open", callback = function() end } }} }
            for _j, b in ipairs(t.buttons_layout[1]) do
                local broken = b.told_by ~= "icon" and b.label_widget.has_split_inside_word
                check(not broken, w .. " dp for four buttons: " .. b.text .. " is not broken inside a word")
            end
            t:free()
        end
    end,
    ------------------------------------------------ opened above the keyboard
    function()
        local ws = Workspace:getInstance()
        ws.real_area = ws.area
        ws.area = function(self) local a = ws.real_area(self) return Geom:new{ x = a.x, y = a.y, w = a.w, h = math.floor(a.h * 0.45) } end
        local Reg = require("apps/kos/appregistry")
        Reg:launch(Reg.app("handwriting"), { force = true })
    end,
    function()
        local ws = Workspace:getInstance()
        win = ws.focused
        if not (win and win.title == "Handwriting") then win = nil end -- on a wide screen it fills all
        count = win and win.rect.h or 0
        shot("little-room")
        ws.area = nil
        ws:relayout()
        if win then
            log("height", count, "then", win.rect.h, "of", H)
            check(win.rect.h > count * 1.2, "with the keyboard gone it is as large as its content: " .. count .. " then " .. win.rect.h)
            shot("more-room")
            local h = win.rect.h
            ws:relayout()
            check(win.rect.h == h, "and stays so")
            win:close()
        end
    end,
}
local i = 0
local function nxt()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("FAIL step", i, err) end
    UIManager:scheduleIn(0.7, nxt)
end
nxt()
