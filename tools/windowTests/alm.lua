-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A long press on a corner writes one ALM answer into ALM's line above the taskbar, and nothing opens over the page: on the desktop, over an app, over search,
-- over dialogs with and without a keyboard.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- a PC has keys of its own
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local W, H = Screen:getWidth(), Screen:getHeight()
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function touch(kind, x, y)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 },
        time = require("ui/time").now() }))
end
local function top()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return w end
    end
end
local function card()
    for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "alm_glance" then return w.widget end end
end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local StatusLine = require("apps/kos/statusline")
local function openCard() local a = StatusLine.lastAnswer() return require("apps/kos/almglance").open(a.answer, a.opts) end
local CORNERS = { { 6, 6 }, { W - 6, 6 }, { 6, H - 6 }, { W - 6, H - 6 } }
local function everyCorner(where, corners)
    if card() then UIManager:close(card()) end
    local below, last = top(), StatusLine.lastAnswer()
    for i, c in ipairs(corners or CORNERS) do
        touch("hold", c[1], c[2]) touch("hold_release", c[1], c[2])
        local now = StatusLine.lastAnswer()
        check(now and now ~= last and not card(), where .. ": corner " .. i .. " gives an answer")
        check(top() == below, where .. ": corner " .. i .. " opens no window")
        last = now
    end
    UIManager:forceRePaint()
    if last then
        local d = openCard().dimen
        check(d.x >= 0 and d.y >= 0 and d.x + d.w <= W and d.y + d.h <= H, where .. ": the card fits")
    end
    shot(where)
end
local AlmGlance = require("apps/kos/almglance")
local seconds = AlmGlance.seconds
local dialog
local function keyboard() local k = top() return k and k.is_keyboard and k or nil end
local steps = {
    function()
        everyCorner("desktop")
        touch("tap", card().dimen.x + 20, card().dimen.y + 20)
        check(not card(), "a tap puts it away")
        UIManager:broadcastEvent(Event:new("AlmAsk"))
        check(not card() and StatusLine.lastAnswer(), "asking ALM opens nothing")
        openCard()
        check(card() and card().number and card().count == 302, "asking ALM answers at once, with its place in the list")
        local m = card().more
        touch("tap", m.x + m.w / 2, m.y + m.h / 2)
        local window
        for _, w in ipairs(UIManager._window_stack) do if w.widget.title == "Ask ALM" then window = w.widget end end
        check(not card() and window, "the three dots open the window")
        shot("window")
        local x = window.title_bar.right_button
        check(x and x.dimen and x.dimen.x + x.dimen.w <= W, "the window has a small cross")
        if x then touch("tap", x.dimen.x + x.dimen.w / 2, x.dimen.y + x.dimen.h / 2) end
        check(not UIManager:isWidgetShown(window), "the cross closes the window")
        UIManager:close(window)
        local cross = openCard().close
        check(not cross:intersectWith(card().more), "the cross and the dots have places of their own")
        shot("card")
        touch("tap", cross.x + cross.w / 2, cross.y + cross.h / 2)
        check(not card() and top() ~= window, "the cross closes the card and opens nothing")
        local all, long = require("apps/kos/almanswers").load("plugins/alm.koplugin/source.csv")
        for i = 1, 603, 2 do local x = all:at(i) if x and (not long or #x.verse > #long.verse) then long = x end end
        for _, night in ipairs{ false, true } do
            if night then Screen:toggleNightMode() UIManager:setDirty("all", "full") end
            local c = AlmGlance.open(long, { number = all.position[long.index], count = 302 })
            local low = 0
            for i = 2, #c.parts do
                local w, x, y = c.parts[i][1], c.parts[i][2], c.parts[i][3]
                local size = w:getSize()
                check(x >= 0 and x + size.w <= c.dimen.w and y >= 0 and y + size.h <= c.dimen.h, "the longest answer: part " .. i .. " lies on the card")
                if i > 5 then check(y + size.h <= c.parts[4][3] + 1, "the longest answer: part " .. i .. " ends above the symbol") end
                low = low + 1
            end
            check(low >= 5, "the longest answer: everything is there")
            shot(night and "longest-night" or "longest")
            UIManager:close(c)
        end
        Screen:toggleNightMode() UIManager:setDirty("all", "full")
        AlmGlance.seconds = function() return 1 end
        G_reader_settings:saveSetting("kos_navbar", false) -- no bar, so no line: the card comes and goes as before
        touch("hold", 6, 6) check(card(), "shown again")
    end,
    function()
        check(not card(), "it goes by itself")
        AlmGlance.seconds = seconds
        G_reader_settings:delSetting("kos_navbar")
        require("apps/kos/usearch").show()
    end,
    function() everyCorner("search", keyboard() and { CORNERS[1], CORNERS[2] }) end,
    function()
        pcall(dofile, DIR .. "/pre.lua")
        dialog = require("ui/widget/inputdialog"):new{ title = "Name", input = "abc",
            buttons = { { { text = "Close", id = "close", callback = function() UIManager:close(dialog) end } } } }
        UIManager:show(dialog) dialog:onShowKeyboard()
    end,
    function()
        local k = keyboard()
        check(k, "the keyboard is open")
        everyCorner("dialog", { CORNERS[1], CORNERS[2] })
        local d, lowest = card().dimen, H
        for _, h in pairs(k.halves_rect or { k.placement_rect or k.dimen }) do lowest = math.min(lowest, h.y) end
        check(d.y + d.h <= lowest, "the card leaves the keys free")
        check(keyboard() == k and dialog:getInputText() == "abc", "the keyboard and the text stay")
        UIManager:close(card())
        for i = 3, 4 do -- the lower corners lie on keys, also on those of a split keyboard
            local r = k.placement_rect -- the bar may lie below the keys
            local y = math.min(CORNERS[i][2], r.y + r.h - 6)
            touch("hold", CORNERS[i][1], y) touch("hold_release", CORNERS[i][1], y)
            check(not card(), "a key keeps its long press " .. i)
        end
    end,
    function()
        pcall(dofile, DIR .. "/pre.lua")
        UIManager:show(require("ui/widget/confirmbox"):new{ text = "A question" })
    end,
    function() everyCorner("question") UIManager:close(card()) UIManager:close(top())
        UIManager:broadcastEvent(Event:new("KosOpenApp", "settings")) end,
    function()
        everyCorner("app")
        local d = card().dimen
        touch("hold", d.x + d.w / 2, d.y + d.h - 10)
        check(not card() and top().buttons, "holding the card opens what ALM can do")
        shot("menu")
        top().buttons[1][1].callback()
    end,
    function() check((top().title or ""):find("^ALM #"), "the same answer stays open") shot("open") UIManager:close(top())
        local all
        for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == "alm" then all = a end end check(all, "ALM is an app") require("apps/kos/appregistry"):launch(all)
        check(card(), "the app is the card") shot("app-card") UIManager:close(card()) end,
    function() pcall(dofile, DIR .. "/pre.lua") require("apps/filemanager/filemanager").instance.alm:showChronicle()
        check(select(2, top().text:gsub("#", "")) >= 14, "every answer is in the chronicle") end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step", i, tostring(err)) end
    UIManager:scheduleIn(2.5, step)
end
step()
