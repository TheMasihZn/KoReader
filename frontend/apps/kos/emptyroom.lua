--[[--
Empty room is never only empty: it belongs to the page it lies on, so a finger that drags there scrolls that page
(masih, 2026-12-31). Two questions about a widget and everything in it:

    Room.takes(widget, x, y)       does something at x, y do something with a drag of its own?
    Room.scroller(widget, x, y)    the place that scrolls and lies nearest to x, y: widget, rectangle; or nil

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

function Room.takes(widget, x, y)
    local yes = false
    Room.each(widget, function(_w, r) yes = yes or x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h end)
    return yes
end

function Room.scroller(widget, x, y)
    local best, at, near = nil, nil, 1 / 0
    Room.each(widget, function(w, r)
        local dx, dy = math.max(r.x - x, 0, x - r.x - r.w + 1), math.max(r.y - y, 0, y - r.y - r.h + 1)
        local far = dx * dx + dy * dy
        if far < near then best, at, near = w, r, far end
    end)
    return best, at
end

--- Sends an event to the windows. False when it was a drag and nothing there does anything with one.
function Room.send(event)
    local UIManager = require("ui/uimanager")
    if UIManager:sendEvent(event) then return true end
    local ges = event.handler == "onGesture" and event.args[1]
    if not ges or ges.ges ~= "pan" and ges.ges ~= "swipe" then return true end
    if ges.ges == "swipe" then return false end
    local at = ges.start_pos or ges.pos -- a quick one ends as a swipe: is somebody waiting for that?
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return Room.takes(w, at.x, at.y) end
    end
    return false
end

return Room
