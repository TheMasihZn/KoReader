-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The one sign for waiting: the font of the part that is going to change burns (apps/kos/ui/loading.lua). A server of the test (modelStandIn.py)
-- writes an answer slowly, word by word.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Loading, StatusLine = require("apps/kos/ui/loading"), require("apps/kos/statusline")
local InfoMessage = require("ui/widget/infomessage")
local time = require("ui/time")
local date, still = os.date, os.time()
os.date = function(form, t) return date(form, t or still) end -- the clock of the taskbar stands still, or a new minute counts as a change
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then f = f + 1 L("FAIL", what) end end
local function shot(k) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end
local function place(r) return r and (" (%d %d %d x %d)"):format(r.x, r.y, r.w, r.h) or " (nothing)" end
local function picture() return require("ffi").string(Screen.bb.data, tonumber(Screen.bb.stride) * Screen.bb:getHeight()) end
local function region(a, b) -- where two pictures differ
    local stride, w, h = tonumber(Screen.bb.stride), Screen.bb:getWidth(), Screen.bb:getHeight()
    local x1, y1, x2, y2 = w, h, -1, -1
    for y = 0, h - 1 do
        local p, q = a:sub(y * stride + 1, (y + 1) * stride), b:sub(y * stride + 1, (y + 1) * stride)
        if p ~= q then
            y1, y2 = math.min(y1, y), y
            for x = 0, w - 1 do if p:sub(x * 4 + 1, x * 4 + 4) ~= q:sub(x * 4 + 1, x * 4 + 4) then x1, x2 = math.min(x1, x), math.max(x2, x) end end
        end
    end
    return y2 >= 0 and { x = x1, y = y1, w = x2 - x1 + 1, h = y2 - y1 + 1 } or nil
end
-- How often is a whole window painted, and how many pictures does the fire make?
local pictures, cost, drawn, windows = 0, 0, 0, 0
local Own = require("apps/kos/ui/own")
local own = Own.paint
local function count(on)
    if not on then Own.paint = own return end
    pictures, cost, drawn = 0, 0, 0
    Own.paint = function(w, part, paint)
        local t = time.now()
        local r = own(w, part, function(bb)
            local at = time.now()
            paint(bb)
            drawn = drawn + time.to_ms(time.now() - at)
        end)
        pictures, cost = pictures + 1, cost + time.to_ms(time.now() - t)
        return r
    end
end
local function watch(w)
    local paint = w.paintTo
    windows = 0
    w.paintTo = function(...) windows = windows + 1 return paint(...) end
end
local function topmost() return UIManager:getTopmostVisibleWidget() end
local function viewer() for i = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[i].widget if w.box_widget then return w end end end

local steps = {}
local function add(wait, fn) steps[#steps + 1] = { wait, fn } end
local before, message, first, alm, window
add(1, function()
    UIManager:forceRePaint()
    before = picture()
    message = InfoMessage:new{ text = "Downloading…" }
    UIManager:show(message)
    UIManager:forceRePaint()
    first = picture()
    count(true)
end)
add(1, function()
    count(false)
    L("line", "pictures", pictures, "ms each", ("%.2f"):format(cost / math.max(1, pictures)), "of it the fire", ("%.2f"):format(drawn / math.max(1, pictures)))
    check(pictures <= 27 and (pictures >= 15 or cost / 1000 > 0.18), "24 pictures a second, or as many as fit in a quarter of the time: " .. pictures)
    check(cost / 1000 < 0.35, ("%.2f of the time"):format(cost / 1000))
    local r = region(first, picture())
    check(r and r.h <= StatusLine.height() and r.y > Screen:getHeight() / 2, "only the line of the message changes" .. place(r))
    shot("line")
    UIManager:close(message)
    UIManager:forceRePaint()
    count(true)
end)
add(0.5, function()
    count(false)
    check(pictures == 0, "nothing waits: nothing is painted")
    check(StatusLine.message() == nil, "the message is gone")
    G_reader_settings:saveSetting("kos_navbar", false)
    message = InfoMessage:new{ text = "Calculating… (tap to stop)" }
    UIManager:show(message)
    UIManager:forceRePaint()
    first = picture()
    watch(message)
end)
add(1, function()
    local r, d = region(first, picture()), message.movable.dimen
    check(r and r.x >= d.x and r.y >= d.y and r.x + r.w <= d.x + d.w and r.y + r.h <= d.y + d.h, "a message in a window burns in there" .. place(r))
    check(windows == 0, "the window itself is not painted for it: " .. windows)
    shot("message")
    -- what comes over it hides it: no picture any more
    local cover = require("apps/kos/appwindow"):open{ title = "Cover", build = function(_w, w, h)
        return require("ui/widget/container/widgetcontainer"):new{ dimen = require("ui/geometry"):new{ w = w, h = h } } end }
    window = cover
    UIManager:close(message)
    UIManager:forceRePaint()
    count(true)
end)
add(0.5, function()
    count(false)
    check(pictures == 0, "a closed message makes no picture: " .. pictures)
    UIManager:close(window)
    G_reader_settings:delSetting("kos_navbar")
    G_reader_settings:saveSetting("alm_endpoint", os.getenv("UNIOS_MODEL_STANDIN") .. "/v1/chat/completions")
    alm = require("apps/filemanager/filemanager").instance.alm
    local t = time.now()
    for k = 0, 63 do Loading.map(k) end
    L("maps", ("%.1f"):format(time.to_ms(time.now() - t)))
    alm:ask("What is light?")
    window = viewer()
    check(window and window.waiting, "the window of the answer is there at once")
    UIManager:forceRePaint()
    first = picture()
    shot("alm-before")
end)
add(0.5, function()
    check(window.box_widget.text:find("thinking"), "nothing has come yet")
    local r = region(first, picture())
    local d = window.frame.dimen
    check(r and r.y >= d.y and r.y + r.h <= d.y + d.h, "it burns while the model reads" .. place(r) .. " in" .. place(d))
end)
add(2, function()
    local words = window.box_widget.text
    check(words:find("^Light") and #words < 600, "the first words are there: " .. #words)
    check(window.waiting and window.scroll_widget._loading, "its last line burns")
    UIManager:forceRePaint()
    first = picture()
    local _x, y, _w, h = Loading.last(window.scroll_widget, 0, 0)
    check(y and h < Screen:getHeight() / 10, "one line")
    local works = require("apps/kos/work").of("alm")
    check(#works == 1 and works[1].step == "thinking", "the Task manager knows it")
    shot("alm-words")
    count(true)
end)
add(7, function()
    L("words", "pictures", pictures, "ms each", ("%.2f"):format(cost / math.max(1, pictures)), "of it the fire", ("%.2f"):format(drawn / math.max(1, pictures)))
    count(false)
    check(window.box_widget.text:find("end%.$") and not window.waiting, "the whole answer: " .. window.box_widget.text:sub(-20))
    check(not window.scroll_widget._loading, "the fire is out")
    UIManager:forceRePaint()
    first = picture()
    count(true)
    shot("alm-end")
end)
add(0.6, function()
    count(false)
    local r = region(first, picture())
    check(pictures == 0 and not r, "then nothing moves and nothing is painted: " .. pictures .. (r and (" %d %d %d %d"):format(r.x, r.y, r.w, r.h) or ""))
    check(#require("apps/kos/work").of("alm") == 0, "and no work is left")
    UIManager:close(window)
    alm:ask("Once more")
    window = viewer()
end)
add(2.5, function()
    window:setText("One more word", true) -- it is painted and closed before its fire has made a picture
    UIManager:forceRePaint()
    UIManager:close(window)
    count(true)
end)
add(1.5, function()
    count(false)
    check(pictures == 0, "closed before the end: no fire, " .. pictures)
    check(#require("apps/kos/work").of("alm") == 0, "and the model stops")
    -- the cost of a whole page that burns
    local a = require("apps/kos/animator")
    check(a and select(2, Loading.map(0)) == 128, "the fire has no edges: 128 points a side")
end)
local i = 0
local function step()
    i = i + 1
    local s = steps[i]
    if not s then L("DONE", n .. " checks, " .. f .. " failed") return UIManager:quit(f == 0 and 0 or 1) end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then f = f + 1 L("FAIL", tostring(err)) end
        step()
    end)
end
step()
