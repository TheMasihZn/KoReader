-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Empty room is never only empty: it belongs to the page it lies on, so a finger that drags there scrolls that page
(masih, 2026-12-31). Two questions about a widget and everything in it:

    Room.takes(widget, x, y, up)   does something at x, y do something with a drag of its own? up: the drag goes up or down, and pages turn sideways
    Room.scroller(widget, x, y)    the place that scrolls and lies nearest to x, y: widget, rectangle; or nil
    Room.free(squares)             { true or false, … }: where nothing of the window in front takes any touch (the endless table shows there what is below)
    Room.lead(widget, ges, rect)   gives a drag that nobody used to that place (apps/kos/gestureforward.lua)

A list that is shown whole has nothing to scroll and counts as empty.
]]

local Room = {}

local KINDS = { pan = true, swipe = true, hold_pan = false }

--- The rectangles in which this widget itself (not its children) answers to a drag.
local function own(w, found)
    if type(w.ges_events) ~= "table" or w.no_drag or w._is_scrollable == false or (w.page_num or w.pages or 2) == 1 then return end
    for _name, seq in pairs(w.ges_events) do
        for _i, g in ipairs(type(seq) == "table" and seq or {}) do
            if KINDS[g.ges] then
                local r = g.range
                if type(r) == "function" then r = r() end
                if r and r.w and r.w > 0 and r.h > 0 then found(w, r) end
            end
        end
    end
end

local function walk(w, found, seen)
    if type(w) ~= "table" or seen[w] then return end
    seen[w] = true
    for _i, child in ipairs(w) do walk(child, found, seen) end
    own(w, found)
end

function Room.each(widget, found) walk(widget, found, {}) end

function Room.takes(widget, x, y, upright)
    local yes = false
    Room.each(widget, function(w, r) yes = yes or not (upright and w.onTurnPage) and x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h end)
    return yes
end

function Room.scroller(widget, x, y, rect)
    local best, at, near = nil, nil, 1 / 0
    Room.each(widget, function(w, r)
        if not (w._scrollBy or w.scrollText or w.onTurnPage) then return end -- a slider or a drawing also takes drags, but not from elsewhere
        r = w.dimen or r
        if rect then r = r:intersect(rect) end
        if r.w <= 0 or r.h <= 0 then return end
        local dx, dy = math.max(r.x - x, 0, x - r.x - r.w + 1), math.max(r.y - y, 0, y - r.y - r.h + 1)
        local far = dx * dx + dy * dy
        if far < near then best, at, near = w, r, far end
    end)
    return best, at
end

local function plainHandlers()
    local out = {}
    for _i, name in ipairs{ "ui/widget/eventlistener", "ui/widget/widget", "ui/widget/container/widgetcontainer", "ui/widget/container/inputcontainer", "ui/widget/focusmanager" } do
        local class = package.loaded[name]
        if class and class.handleEvent then out[class.handleEvent] = true end
    end
    return out
end

function Room.free(squares)
    local top
    for _i, e in ipairs(require("ui/uimanager")._window_stack) do if not e.widget.toast then top = e.widget end end
    local out, busy, plain, seen = {}, {}, plainHandlers(), {}
    local function add(r) if r and r.w and r.w > 0 and r.h > 0 then busy[#busy + 1] = r end end
    local function look(w)
        if type(w) ~= "table" or seen[w] then return end
        seen[w] = true
        for _i, child in ipairs(w) do look(child) end
        local hits = type(w.hits) == "table" and w.hits -- it knows itself where a touch does something (Style.panel)
        for _name, seq in pairs(not hits and type(w.ges_events) == "table" and w.ges_events or {}) do for _i, g in ipairs(type(seq) == "table" and seq or {}) do
            local r = g.range
            if type(r) == "function" then r = r() end
            if w ~= top and (g.ges == "tap" or g.ges == "hold" or g.ges == "double_tap") then
                add(r)
            end
        end end
        if hits then
            local at = w.dimen or { x = 0, y = 0 }
            for _i, h in ipairs(hits) do if h.w then add({ x = at.x + h.x, y = at.y + h.y, w = h.w, h = h.h }) end end
        elseif #w == 0 and w.handleEvent and not plain[w.handleEvent] and w ~= top then
            add(w.dimen)
        end -- it looks at touches itself, who knows where
    end
    look(top)
    for i, s in ipairs(squares) do
        out[i] = top ~= nil
        for _j, r in ipairs(busy) do if s.x < r.x + r.w and r.x < s.x + s.w and s.y < r.y + r.h and r.y < s.y + s.h then out[i] = false break end end
    end
    return out
end

local DRAG = { pan = true, pan_release = true, swipe = true }

--- `rect`: the window or pane it belongs to. The drag goes on as if it had begun at the nearest place that scrolls.
function Room.lead(widget, ges, rect)
    if Room.outside or not DRAG[ges.ges] or not ges.pos or ges.mousewheel_direction or ges.from_mousewheel then return false end
    local from = ges.start_pos or ges.pos
    if ges.ges ~= "pan_release" then
        local w, r = Room.scroller(widget, from.x, from.y, rect)
        Room.led = w and { w = w, dx = math.max(r.x, math.min(r.x + r.w - 1, from.x)) - from.x, dy = math.max(r.y, math.min(r.y + r.h - 1, from.y)) - from.y }
    end
    local led = Room.led
    if not led then return false end
    if ges.ges ~= "pan" then Room.led = nil end
    local moved = setmetatable({}, { __index = ges })
    for k, v in pairs(ges) do moved[k] = v end
    for _i, k in ipairs{ "pos", "start_pos", "end_pos" } do
        if ges[k] then moved[k] = ges[k]:copy() moved[k].x, moved[k].y = ges[k].x + led.dx, ges[k].y + led.dy end
    end
    return led.w:onGesture(moved) and true or false -- not first to what is in it: a slider there was not touched
end

--- Sends an event to the windows. False when it was a drag and nothing there does anything with one.
function Room.send(event)
    local UIManager = require("ui/uimanager")
    Room.outside = true -- the page around it scrolls, not what is in it
    local ok, used = pcall(UIManager.sendEvent, UIManager, event)
    Room.outside = nil
    if not ok then error(used, 0) end
    if used then return true end
    local ges = event.handler == "onGesture" and event.args[1]
    if ges and ges.span then return false end -- two fingers: the table's (masih, 2026-12-31 19:23)
    if not ges or ges.ges ~= "pan" and ges.ges ~= "swipe" then return true end
    if ges.ges == "swipe" then return false end
    local at = ges.start_pos or ges.pos -- a quick one ends as a swipe: is somebody waiting for that?
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return Room.takes(w, at.x, at.y, ges.relative and math.abs(ges.relative.y) > math.abs(ges.relative.x)) end
    end
    return false
end

return Room
