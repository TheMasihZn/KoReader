-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Where the parts of a screen go: counted from both ends, as in a Python list (functions/fromTheEnd.function).

A screen is described, not calculated. x counts the displays (pages) from the first to the right without an end, y counts
the rows of one display from its top edge down without an end. A negative number counts from the end, so y[-1] is the
last row that can still be painted, whatever the size of the screen, and y[-2] the one above it.

A program's `build(window, width, height)` (apps/kos/appwindow.lua) returns this instead of a widget:

    return { y = {
        [1]  = { rest = 0.4, function(w, h) return picture end },  -- takes what the others leave, at least 0.4 of the height
        [2]  = formulas,                                           -- any widget, as high as it is
        [-2] = hint,
        [-1] = buttons,                                            -- always at the bottom edge, on every display
    } }

What does not fit between the two ends goes on at the next display (x + 1), and the seek bar shows where you are. Several
displays by hand: { x = { [1] = { y = … }, [-1] = { y = … } } }. Numbers may have gaps: only their order counts.

The rule for a program made by a person or by an LLM: what is always needed (the buttons that act) is at y[-1], near the
thumb; what is read is at y[1], y[2], …; exactly one part is the rest. No program calculates a y itself.
]]

local Quantum = require("apps/kos/ui/quantum")
local Place = {}

--- Pure: the thing at place i of a table that may have gaps, as list[i] in Python. -1 is the last.
function Place.at(list, i)
    if list[i] ~= nil then return list[i] end
    local order = Place.order(list)
    return order[i > 0 and i or #order + 1 + i] and list[order[i > 0 and i or #order + 1 + i]]
end

--- Pure: the indices from the first to the last: 1, 2, 3 … -3, -2, -1.
function Place.order(list)
    local order = {}
    for i in pairs(list) do if type(i) == "number" and i ~= 0 then order[#order + 1] = i end end
    table.sort(order, function(a, b)
        if (a > 0) ~= (b > 0) then return a > 0 end
        return a < b
    end)
    return order
end

--- Pure: places rows on displays that are `height` high.
-- rows: { { index, height } or { index, rest = least part of the height }, … }; gap: between two rows;
-- bar: what the seek bar needs above the last rows when there is more than one display (or `always`).
-- @return a list of displays, each a list of { index, y, height } from top to bottom, and the y of the bar (or nil)
function Place.solve(height, rows, gap, bar, always)
    gap = gap or 0
    local by, sizes = {}, {}
    for _, r in ipairs(rows) do by[r[1]], sizes[r[1]] = r, r[2] or 0 end
    local order = Place.order(by)
    local low, flow, room = {}, {}, height
    for k = #order, 1, -1 do -- the end first: it is always seen
        local i = order[k]
        local h = math.min(sizes[i], height)
        if i > 0 or (#low > 0 and room - h < 0) then
            table.insert(flow, 1, i)
        else
            table.insert(low, 1, { i, room - h, h })
            room = room - h - gap
        end
    end
    room = math.max(0, room)
    local function fill(space)
        local taken, rest = 0, nil
        for _, i in ipairs(flow) do
            if by[i].rest and not rest then rest = i else taken = taken + sizes[i] + gap end
        end
        local pages, page, y = {}, {}, 0
        for _, i in ipairs(flow) do
            local h = i == rest and math.max(by[i].rest * height, space - taken) or sizes[i]
            h = math.floor(math.min(h, space))
            if #page > 0 and y + h > space then
                pages[#pages + 1], page, y = page, {}, 0
            end
            page[#page + 1] = { i, y, h }
            y = y + h + gap
        end
        if #page > 0 or #pages == 0 then pages[#pages + 1] = page end
        return pages
    end
    local pages, at = fill(room), nil
    if (always or #pages > 1) and bar and bar > 0 and room > 2 * bar then
        at = room - bar
        pages = fill(at)
    end
    for _, page in ipairs(pages) do
        for _, r in ipairs(low) do page[#page + 1] = { r[1], r[2], r[3] } end
    end
    return pages, at
end

--- Is this what build returned: a description, not a widget?
function Place.is(t) return type(t) == "table" and not t.getSize and (type(t.y) == "table" or type(t.x) == "table") end

-- a widget may have a field `rest` of its own
local function isRest(part) return not part.getSize and part.rest end
local function sized(widget) return widget:getSize().h end

--- The widget for a description. state.page keeps the display when the content is made again.
function Place.new(o)
    local Geom = require("ui/geometry")
    local OverlapGroup = require("ui/widget/overlapgroup")
    local Screen = require("device").screen
    local SeekBar = require("apps/kos/ui/seekbar")
    local UIManager = require("ui/uimanager")
    local width, height, state = o.width, o.height, o.state or {}
    local gap, bar_h = o.gap or 2 * Quantum.scale(4), Quantum.rows(1)
    local displays = {}
    local columns = o.x or { [1] = { y = o.y } }
    local order, bar_y = Place.order(columns), nil
    local needs = 0 -- how high it is without the empty space in the middle; nil when a part takes what is left
    for _, c in ipairs(order) do
        local y, rows = columns[c].y, {}
        for _, i in ipairs(Place.order(y)) do
            local part = y[i]
            rows[#rows + 1] = isRest(part) and { i, rest = part.rest } or { i, sized(part) }
            needs = needs and not isRest(part) and needs + rows[#rows][2] + (#rows > 1 and gap or 0) or nil
        end
        local pages, at = Place.solve(height, rows, gap, bar_h, #order > 1)
        for _, page in ipairs(pages) do displays[#displays + 1] = { page, y } end
        if at then bar_y = math.min(bar_y or height, at) end
    end
    state.page = math.max(1, math.min(state.page or 1, #displays))

    local rows = OverlapGroup:new{ dimen = Geom:new{ x = 0, y = 0, w = width, h = height }, allow_mirroring = false }
    local made = {}
    local function show()
        local page, y = displays[state.page][1], displays[state.page][2]
        for i = #rows, 1, -1 do rows[i] = nil end
        rows.now = {}
        for k, r in ipairs(page) do
            local part = y[r[1]]
            if isRest(part) then
                made[part] = made[part] or part[1](width, r[3])
                part = made[part]
            end
            part.overlap_offset = { 0, r[2] }
            rows[k], rows.now[r[1]] = part, { y = r[2], h = r[3], widget = part }
        end
        if rows.bar then rows[#rows + 1] = rows.bar end
        if o.over then rows[#rows + 1] = o.over(rows.now) end -- one thing that lies over all rows (ui/timebar.lua)
    end
    local function go(page)
        state.page = page
        show()
        UIManager:setDirty(o.show_parent or "all", function() return "ui", rows.dimen end)
    end
    if o.over then -- painted last, so touched first
        function rows.handleEvent(group, event)
            local top = event.handler == "onGesture" and group[#group]
            return top and top:handleEvent(event) or OverlapGroup.handleEvent(group, event)
        end
    end
    local function get() return state.page, #displays end
    if #displays > 1 and bar_y then -- in a very low window only the swipe turns the page
        rows.bar = SeekBar:new{ width = width, height = bar_h, get = get, go = go, show_parent = o.show_parent }
        rows.bar.overlap_offset = { 0, bar_y }
    end
    show()
    local whole = #displays > 1 and SeekBar.pages(rows, get, go) or rows
    whole.places, whole.displays = function() return rows.now end, #displays
    whole.needs = #displays == 1 and needs or nil
    return whole
end

return Place
