-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Entropy frames as pages of KOReader's page browser, one by one (apps/kos/entropyframes.lua).
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Geom = require("ui/geometry")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() return UIManager:getTopmostVisibleWidget() end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function reader() return require("apps/reader/readerui").instance end
local function launch(id)
    local Reg = require("apps/kos/appregistry")
    Reg:launch(Reg.app(id), { force = true, check = true })
end
local function press(widget, text, seen)
    seen = seen or {}
    if type(widget) ~= "table" or seen[widget] then return false end
    seen[widget] = true
    if widget.text == text and widget.callback then widget.callback() return true end
    for k, v in pairs(widget) do if k ~= "workspace" and k ~= "show_parent" and k ~= "parent" and k ~= "ui" and press(v, text, seen) then return true end end
    return false
end
local function program(id) -- its newest window
    local found
    for _, w in ipairs(require("apps/kos/windows").list) do
        if w.kos_app and w.kos_app.id == id and (not found or w.kos_instance > found.kos_instance) then found = w end
    end
    return found
end
local function swipe(direction)
    top():onSwipe(nil, { ges = "swipe", direction = direction, pos = Geom:new{ x = Screen:getWidth() / 2, y = Screen:getHeight() / 2, w = 0, h = 0 } })
end
local function thumbnails()
    local k = 0
    for i = 1, top().nb_grid_items do local g = top().grid[i][1][1] if g and g.is_page_thumbnail then k = k + 1 end end
    return k
end
local function open(name)
    launch(name)
    UIManager:scheduleIn(1, function()
        shot(name .. "-program")
        check(press(program(name), "Entropy frames, one by one"), name .. " has the button")
    end)
end
local function shown(name, pages)
    local w = top()
    check(w.nb_grid_items, name .. ": the page browser is open")
    if not w.nb_grid_items then
        for _, e in ipairs(UIManager._window_stack) do log(tostring(e.widget.name or e.widget.title or e.widget.id), tostring(e.widget.modal), tostring(e.widget.covers_fullscreen)) end
        return shot(name)
    end
    check(w.nb_pages == pages, name .. ": pages " .. tostring(w.nb_pages))
    local Rest = require("apps/kos/restkeyboard")
    check(Rest.enabled() and not Rest.wanted() and not Rest.isUp(), name .. ": no keyboard over the page browser")
    check(w.nb_grid_items == 1 and w.focus_page == 1, name .. ": one frame, the first: " .. w.nb_grid_items .. " " .. tostring(w.focus_page))
    check(thumbnails() == 1, name .. ": its picture is there")
    shot(name)
end
local steps = {
    function() open("entropy") end,
    function() shown("entropy", 61) swipe("west") swipe("west") end,
    function() check(top().focus_page == 3 and thumbnails() == 1, "two further: " .. tostring(top().focus_page)) shot("third") swipe("east") end,
    function() -- the keyboard comes and goes: another height
        local w, height, all = top(), Screen.getHeight, Screen:getHeight()
        local page = w.focus_page
        local function room(h)
            Screen.getHeight = function(self) return math.min(h, height(self)) end
            w:handleEvent(require("ui/event"):new("ScreenResize"))
            Screen.getHeight = height
            check(w.dimen.h == h and w[1].height == h and w.focus_page == page, "the page browser takes the height there is, on the same page: " .. w.dimen.h .. " of " .. h)
        end
        room(math.floor(all * 0.7))
        room(all)
        w:openBookMap(page)
        w = top()
        page = w.focus_page
        room(math.floor(all * 0.7))
        room(all)
        w:onClose()
        check(top().nb_grid_items, "back in the page browser")
    end,
    function() check(thumbnails() == 1, "its picture is there again") shot("resized") end,
    function() check(top().focus_page == 2, "one back") top():onPinch(nil, { direction = "diagonal" }) end,
    function() check(top().nb_grid_items == 4 and thumbnails() == 4, "two fingers show more") shot("more") end,
    function()
        local d = top().grid[3].dimen
        local page = top().grid[3].page_idx
        top():onTap(nil, { pos = Geom:new{ x = d.x + d.w / 2, y = d.y + d.h / 2, w = 0, h = 0 } })
        check(reader():getCurrentPage() == page, "a tap goes to the frame")
    end,
    function() shot("page") open("lightlab") end,
    function() shown("lightlab", 60) for _ = 1, 40 do swipe("west") end end,
    function() shot("lightlab-41") top():onClose() launch("entropy") end,
    function()
        check(press(program("entropy"), "Entropy frames, one by one"), "again")
    end,
    function()
        check(top().nb_grid_items == 4, "how many are shown is kept: " .. tostring(top().nb_grid_items))
        shot("again")
        local f = io.open(require("apps/kos/home").get() .. "/kosFrames/frames.record", "w")
        if not f then require("libs/libkoreader-lfs").mkdir(require("apps/kos/home").get() .. "/kosFrames") f = io.open(require("apps/kos/home").get() .. "/kosFrames/frames.record", "w") end
        f:write("- t: 1764500000\n  values: [5, 1.5, 10, 10, 10]\n  labels: {}\n- t: 1764500100\n  values: [5, 5, 10, 10]\n  labels: {}\n")
        f:close()
        open("frames")
    end,
    function()
        shown("frames", 2)
        local open = 0
        for _, e in ipairs(UIManager._window_stack) do if e.widget.nb_grid_items then open = open + 1 end end
        check(open == 1, "the page browser of the book before is closed: " .. open)
        log(("%d checks, %d failed"):format(n, failed))
        UIManager:quit(failed)
    end,
}
local function run(i)
    if not steps[i] then return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", "step " .. i, err) UIManager:quit(1) return end
    UIManager:scheduleIn(3, function() run(i + 1) end)
end
run(1)
