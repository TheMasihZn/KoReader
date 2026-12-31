-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Everything that comes and goes is written in the fixed line above the taskbar; nothing opens over a page.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Style, Taskbar, StatusLine = require("apps/kos/winstyle"), require("apps/kos/wintaskbar"), require("apps/kos/statusline")
local InfoMessage, Notification = require("ui/widget/infomessage"), require("ui/widget/notification")
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then f = f + 1 L("FAIL", what) end end
local function shot(k) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end
local SW, SH = Screen:getWidth(), Screen:getHeight()
local function page() -- a sum of the page above the bar
    UIManager:forceRePaint()
    local bb, sum, bottom = Screen.bb, 0, SH - Taskbar.height()
    for y = 0, bottom - 1, 3 do for x = 0, SW - 1, 3 do
        local c = bb:getPixel(x, y):getColorRGB32()
        sum = (sum * 31 + c.r + 256 * c.g + 65536 * c.b) % 2147483647
    end end
    return sum
end
local function tap(x, y, kind)
    UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = kind or "tap", pos = require("ui/geometry"):new{ x = x, y = y, w = 0, h = 0 }, time = require("ui/time").now() }))
end
local function top() return UIManager:getTopmostVisibleWidget() end
local steps, before, base = {}
local function add(wait, fn) steps[#steps + 1] = { wait, fn } end
local said, asks
add(1, function()
    check(Taskbar.height() == 2 * Style.q(1) + Screen:getHeight() % Style.q(1), "the bar with its line is two quanta, and what the screen has over whole ones")
    check(StatusLine.visible(), "the line is there")
    said, asks = StatusLine.place(SW, StatusLine.height(), SW >= Style.dp(600), require("apps/kos/ui/focus").hand() == "left")
    for _i, r in ipairs{ said, asks } do r.cx, r.cy = r.x + math.floor(r.w / 2), SH - Taskbar.height() + r.y + math.floor(r.h / 2) end
    before, base = page(), top()
    shot("empty")
    UIManager:show(InfoMessage:new{ text = "Saved.\nIn the folder Q.", timeout = 2 })
    check(page() == before, "a message changes nothing on the page")
    check(StatusLine.message().text == "Saved. In the folder Q." and StatusLine.message().new, "it stands in the line")
    shot("message")
end)
add(5, function()
    check(StatusLine.message() and not StatusLine.message().new, "after a while it is grey, and still there")
    check(top() == base, "nothing left on the stack")
    local called
    UIManager:show(InfoMessage:new{ text = "bye", timeout = 0.1, dismiss_callback = function() called = true end })
    Notification:notify("Font size 22", Notification.SOURCE_ALWAYS_SHOW)
    check(StatusLine.message().text == "Font size 22", "a notification too")
    add(0.5, function()
        check(called, "what waits for the end of a message is still called")
        check(top() == base, "nothing left on the stack")
        check(#Notification:getPastMessages() == 3, "all are kept")
        local work = InfoMessage:new{ text = "Loading…" }
        UIManager:show(work)
        check(page() == before and StatusLine.message().text == "Loading…", "work is told in the line")
        UIManager:forceRePaint()
        local real, others = UIManager.setDirty, 0
        UIManager.setDirty = function(self, w, ...) if w == base and select("#", ...) == 0 then others = others + 1 end return real(self, w, ...) end -- the bar names its own part
        UIManager:close(work)
        UIManager.setDirty = real
        check(others == 0, "its end paints no page again")
        check(StatusLine.message() == nil, "and goes with the work")
        local keep = InfoMessage:new{ text = "This has to be read." }
        UIManager:show(keep)
        check(top() == keep and page() ~= before, "what has to be read is a window until it is closed")
        UIManager:close(keep)
        local long = {} for i = 1, 60 do long[i] = "word" .. i end
        require("apps/kos/captions").update{ lines = { { text = table.concat(long, " ") } } }
        check(page() == before, "spoken words leave the page alone")
        shot("voice")
        require("apps/kos/captions").update{ lines = { { text = "هر صفحه‌ای که می‌روم باید متن حرفم را داشته باشد." } } }
        tap(asks.cx, asks.cy)
    end)
    add(1, function()
        check(page() == before, "ALM answers in its own line")
        shot("alm")
        tap(asks.cx, asks.cy)
    end)
    add(8, function()
        local card
        for _i, w in ipairs(UIManager._window_stack) do if w.widget.name == "alm_glance" then card = w.widget end end
        check(card, "a tap opens the whole answer, and it stays")
        shot("card")
        if card then
            tap(card.dimen.x + math.floor(card.dimen.w / 2), card.dimen.y + math.floor(card.dimen.h / 2))
            check(not UIManager:isWidgetShown(card), "until it is tapped")
        end
        tap(said.cx, said.cy)
        check(top() ~= base and (top().text or ""):find("Saved.", 1, true), "a tap on the message opens all of them")
        shot("past")
    end)
end)
local i = 0
local function nxt()
    i = i + 1
    local s = steps[i]
    if not s then L(n .. " checks, " .. f .. " failed") UIManager:quit(0) return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then check(false, err) end
        nxt()
    end)
end
nxt()
