-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What only informs goes away at a tap anywhere else, and a tap where it was opened brings a new one. Questions stay.
dofile(DIR .. "/pre.lua")
local UIManager, Event, Geom = require("ui/uimanager"), require("ui/event"), require("ui/geometry")
local Screen = require("device").screen
local Style, Taskbar, StatusLine = require("apps/kos/winstyle"), require("apps/kos/wintaskbar"), require("apps/kos/statusline")
local InfoMessage = require("ui/widget/infomessage")
local W, H = Screen:getWidth(), Screen:getHeight()
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then f = f + 1 L("FAIL", what) end end
local function touch(kind, x, y)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, direction = "north", distance = 100, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = require("ui/time").now() }))
    UIManager:forceRePaint()
end
local function shot(k) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end
local function card() for _i, w in ipairs(UIManager._window_stack) do if w.widget.name == "alm_glance" then return w.widget end end end
local function shown(w) return UIManager:isWidgetShown(w) end
-- a page of its own, with one button that opens something; counts every tap it gets
local page, button, opened, taps, make = nil, { x = 40, y = 200, w = 200, h = 80 }, {}, 0, nil
local function open() opened[#opened + 1] = make() UIManager:show(opened[#opened]) UIManager:forceRePaint() end
local function newPage()
    page = require("ui/widget/container/inputcontainer"):new{ name = "test_page", covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
    page.ges_events = { Any = { require("ui/gesturerange"):new{ ges = "tap", range = page.dimen } } }
    page[1] = Taskbar:new{ width = W }
    function page:paintTo(bb) bb:paintRect(0, 0, W, H, require("ffi/blitbuffer").COLOR_WHITE) page[1]:paintTo(bb, 0, H - Taskbar.height()) bb:paintRect(button.x, button.y, button.w, button.h, require("ffi/blitbuffer").COLOR_GRAY) end
    function page:onAny(_, ges)
        taps = taps + 1
        if ges.pos.x >= button.x and ges.pos.x < button.x + button.w and ges.pos.y >= button.y and ges.pos.y < button.y + button.h then
            require("apps/kos/informative").area(button)
            open()
        end
        return true
    end
    UIManager:show(page)
end
local function last() return opened[#opened] end
local function closeAll() for _i, w in ipairs(opened) do UIManager:close(w) end opened, taps = {}, 0 end
local line
local function informs(what)
    touch("tap", 60, 220)
    local first = last()
    check(#opened == 1 and shown(first), what .. ": opens")
    touch("tap", 20, 20)
    check(not shown(first) and taps == 1, what .. ": a tap elsewhere closes it and does no more")
    touch("tap", 60, 220)
    local second = last()
    touch("tap", 220, 270) -- another part of the same button
    check(#opened == 3 and not shown(second) and shown(last()), what .. ": a tap where it was opened brings a new one at once")
    shot(what)
    local before = StatusLine.lastAnswer()
    touch("tap", line.x, line.y)
    check(not shown(last()), what .. ": a tap on the bar closes it")
    check(card() or StatusLine.lastAnswer() ~= before, what .. ": and the bar does its work")
    if card() then UIManager:close(card()) end
    closeAll()
end
local steps = {
    function()
        local _said, asks = StatusLine.place(W, StatusLine.height(), W >= Style.dp(600), require("apps/kos/ui/focus").hand() == "left")
        line = { x = asks.x + math.floor(asks.w / 2), y = H - Taskbar.height() + asks.y + math.floor(asks.h / 2) }
        newPage()
        UIManager:forceRePaint()
        touch("tap", line.x, line.y)
        if not card() then touch("tap", line.x, line.y) end
        local one, answer = card(), StatusLine.lastAnswer()
        check(one and one.answer == answer.answer, "ALM's card opens")
        shot("alm")
        touch("swipe", 20, 20)
        check(card() == one, "a swipe leaves the card")
        touch("tap", line.x, line.y)
        check(card() and card() ~= one and card().answer == StatusLine.lastAnswer().answer and StatusLine.lastAnswer() ~= answer, "a tap on ALM's line brings a new answer in its stead")
        local two = card()
        touch("hold", 6, 6) touch("hold_release", 6, 6)
        check(card() and card() ~= two, "a hold on a corner too")
        local before = taps
        touch("tap", 20, 300)
        check(not card() and taps == before, "a tap elsewhere closes the card and does no more")
        touch("tap", 20, 300)
        check(taps == before + 1, "the next tap is the page's again")
        taps = 0
    end,
    function()
        for i = #UIManager._window_stack, 1, -1 do -- what came by itself meanwhile
            local w = UIManager._window_stack[i].widget
            if w == page then break end
            if not w.toast then L("meanwhile", tostring(w.text or w.title or w.name)) UIManager:close(w) end
        end
        make = function() return InfoMessage:new{ text = "This has to be read." } end
        informs("message")
        make = function() return require("ui/widget/textviewer"):new{ title = "Short", text = "A few words." } end
        informs("text")
    end,
    function()
        make = function() return InfoMessage:new{ text = "Not to be closed.", dismissable = false } end
        open() touch("tap", 20, 20) touch("tap", line.x, line.y)
        check(shown(last()), "what can't be closed stays")
        closeAll() if card() then UIManager:close(card()) end
        make = function() return require("ui/widget/confirmbox"):new{ text = "A question", dismissable = false } end
        open() touch("tap", 20, 20) touch("tap", line.x, line.y)
        check(shown(last()) and not card(), "a question that wants an answer stays")
        closeAll()
        make = function() return InfoMessage:new{ text = "One" } end
        touch("tap", 60, 220)
        UIManager:close(page) newPage() -- below the message, which is modal
        touch("tap", 60, 220)
        check(#opened == 1 and not shown(opened[1]), "another page lies there now: nothing of it is pressed")
        closeAll()
        local back = 0
        make = function() return InfoMessage:new{ text = "Back" } end
        open()
        require("apps/kos/informative").before{ ges = "tap", pos = Geom:new{ x = 5, y = H - 5, w = 0, h = 0 } }
        local bar = Taskbar:new{ width = W }
        bar:pressBack(function() back = back + 1 end)
        check(back == 0 and not shown(last()), "Back closes it and goes no further")
        closeAll() UIManager:close(page)
    end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then L(n .. " checks, " .. f .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then f = f + 1 L("ERROR step", i, tostring(err)) end
    UIManager:scheduleIn(1, step)
end
step()
