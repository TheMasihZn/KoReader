-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A drag on empty room of a window scrolls the nearest thing in it that scrolls (apps/kos/emptyroom.lua).
dofile(DIR .. "/pre.lua")
local U = require("ui/uimanager")
local Room = require("apps/kos/emptyroom")
local Geom = require("ui/geometry")
local Event = require("ui/event")
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(c, m) n = n + 1 if not c then f = f + 1 L("FAIL", m) end end
local function ges(kind, x, y, dx, dy)
    return U:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x + (kind == "swipe" and 0 or dx), y = y + (kind == "swipe" and 0 or dy), w = 0, h = 0 },
        start_pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, relative = { x = dx, y = dy }, direction = dx < 0 and "west" or "north", distance = math.abs(dx + dy), time = 0 }))
end
local function empty(win)
    local r = win.dimen
    for iy = 36, 4, -1 do for ix = 19, 1, -1 do
        local x, y = math.floor(r.x + r.w * ix / 20), math.floor(r.y + r.h * iy / 40)
        if not Room.takes(win.workspace or win, x, y) and not (win.bar_rect and win.bar_rect:contains(Geom:new{ x = x, y = y, w = 0, h = 0 })) then return x, y end
    end end
end

local list, slider
local win = require("apps/kos/appwindow"):open{ title = "Room", build = function(window, w, h)
    local VerticalGroup = require("ui/widget/verticalgroup")
    local rows = VerticalGroup:new{ align = "left" }
    for i = 1, 60 do rows[i] = require("ui/widget/textwidget"):new{ text = "Row " .. i, face = require("ui/font"):getFace("cfont", 18) } end
    list = require("ui/widget/container/scrollablecontainer"):new{ dimen = Geom:new{ w = math.floor(w / 2), h = math.floor(h / 2) }, show_parent = window, rows }
    slider = require("ui/widget/container/inputcontainer"):new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = 40 }, require("ui/widget/verticalspan"):new{ width = 40 } }
    slider.ges_events = { Slide = { require("ui/gesturerange"):new{ ges = "pan", range = function() return slider.dimen end } } }
    function slider:onSlide() self.moved = true return true end
    return VerticalGroup:new{ align = "left", list, slider }
end }
U:scheduleIn(1, function()
    local x, y = empty(win)
    check(x and Room.scroller(win, x, y) == list, "the list is found from the empty room")
    ges("pan", x, y, 0, -60) ges("pan", x, y, 0, -160) ges("pan_release", x, y, 0, -160)
    local first = list._scroll_offset_y
    check(first > 0, "a drag there scrolls it: " .. first)
    ges("pan", x, y, 0, -60) ges("swipe", x, y, 0, -200)
    check(list._scroll_offset_y > first, "a quick one too: " .. list._scroll_offset_y)
    check(not slider.moved, "a slider is not moved from elsewhere")
    Room.outside = true
    local was = list._scroll_offset_y
    ges("pan", x, y, 0, 60)
    check(list._scroll_offset_y == was, "on the endless table the drag is the table's")
    Room.outside = nil
    win:close(true)
    L(("%d checks, %d failed"):format(n, f))
    U:quit(f)
end)
