--[[--
Where controls stand: in rings around one point, the focus, that the user chooses (masih, 2026-12-29).

    the hand     "right", "left" or "both" (setting kos_hand). It moves the controls only: the direction of the language
                 is something else, and both can be combined freely. With both hands there are two points and the
                 controls are shared out between them.
    the focus    a point as shares of the free area (setting kos_focus); unset = the lower corner of the hand, as far
                 from the edges as a whole button needs
    the order    what is pressed most lies nearest. Before there are enough presses, the more global control is nearer.
                 A new order is taken when UniOS starts, never under the finger, and only when it is clearly due.
    the distance two controls never come closer than Focus.GAP, on every page

    Focus.slots(area, centre, size, gap, max)   pure: { { x, y, ring }, … } = centres of round controls, nearest first
    Focus.share(list_a, list_b, max)            pure: two hands, by turns
    Focus.centres(area, hand, saved, size)      pure: the one or two points
    Focus.rank(ids, counts)                     pure: the order after the presses
    Focus.blocked(slots, size, gap, x, y, w, h) pure: does a rectangle come too near to a control?
    Focus.hand(), Focus.setHand(hand), Focus.setPoint(fx, fy), Focus.press(id), Focus.order(name, ids)

Pure parts: tools/corridor/focus_test.lua
]]

local Focus = {
    GAP = 8,          -- dp: the least distance between two controls
    SIZE = 56,        -- dp: a control with its name
    HANDS = { "right", "left", "both" },
    WIDE_DP = 600,    -- from this width on a screen is held with both hands, unless the user says otherwise
    ENOUGH = 5,       -- presses before a control may pass another one
    CLEARLY = 1.5,    -- and it has to be pressed this many times as often
}

---------------------------------------------------------------- pure

--- The controls around `centre`: it holds the first one, then ring after ring, every two centres at least size + gap apart.
-- A ring is used where a whole control fits into the area, and its controls share that arc evenly.
function Focus.slots(area, centre, size, gap, max)
    local pitch, r = size + gap, size / 2
    local x0, y0, x1, y1 = area.x + r, area.y + r, area.x + area.w - r, area.y + area.h - r
    local out = { { x = centre.x, y = centre.y, ring = 0 } }
    local far = math.max(math.abs(centre.x - x0), math.abs(x1 - centre.x)) + math.max(math.abs(centre.y - y0), math.abs(y1 - centre.y))
    local ring = 1
    while #out < max and ring * pitch <= far do
        local step = math.deg(2 * math.asin(1 / (2 * ring)))
        local function at(deg)
            local a = math.rad(deg)
            return centre.x + ring * pitch * math.cos(a), centre.y - ring * pitch * math.sin(a)
        end
        local function fits(deg)
            local x, y = at(deg)
            return x >= x0 - 0.5 and x <= x1 + 0.5 and y >= y0 - 0.5 and y <= y1 + 0.5
        end
        -- the arcs inside the area, looked at degree by degree from a place outside it
        local from
        for d = 0, 359 do if not fits(d) then from = d break end end
        local arcs = {}
        if not from then
            local n = math.floor(360 / step + 0.001)
            arcs[1] = { first = 90, n = n, by = 360 / n }
        else
            local start
            for d = from + 1, from + 360 do
                if fits(d) then start = start or d
                elseif start then
                    local span = d - 1 - start
                    local n = math.floor(span / step + 0.001) + 1
                    arcs[#arcs + 1] = { first = start, n = n, by = n > 1 and span / (n - 1) or 0 }
                    start = nil
                end
            end
        end
        for _i, arc in ipairs(arcs) do
            for i = 0, arc.n - 1 do
                if #out >= max then break end
                local x, y = at(arc.first + i * arc.by)
                local free = true -- the ends of two arcs of one ring can lie close together
                for n = #out, 1, -1 do
                    if out[n].ring < ring then break end
                    free = free and (out[n].x - x) ^ 2 + (out[n].y - y) ^ 2 >= (pitch - 0.5) ^ 2
                end
                if free then out[#out + 1] = { x = x, y = y, ring = ring } end
            end
        end
        ring = ring + 1
    end
    return out
end

function Focus.share(a, b, max)
    local out = {}
    for i = 1, math.max(#a, #b) do
        for _i, list in ipairs{ a, b } do
            if list[i] and #out < max then out[#out + 1] = list[i] end
        end
    end
    return out
end

--- saved = { fx, fy } or nil. With both hands the second point is the first one's mirror image.
function Focus.centres(area, hand, saved, size)
    local r = size / 2
    local function point(fx, fy)
        return { x = math.max(area.x + r, math.min(area.x + area.w - r, area.x + fx * area.w)),
            y = math.max(area.y + r, math.min(area.y + area.h - r, area.y + fy * area.h)) }
    end
    local fx, fy = saved and saved[1] or hand == "left" and 0 or 1, saved and saved[2] or 1
    if hand == "both" and fx < 0.5 then fx = 1 - fx end
    if hand ~= "both" then return { point(fx, fy) } end
    return { point(fx, fy), point(1 - fx, fy) }
end

--- All controls of a page: { x, y, ring } for at most `max`, in the order in which they are to be filled.
function Focus.place(area, hand, saved, size, gap, max)
    local centres = Focus.centres(area, hand, saved, size)
    if #centres == 1 then return Focus.slots(area, centres[1], size, gap, max) end
    local half = math.floor((area.w - gap) / 2)
    local function side(x, c) -- each hand keeps to its own half
        local part = { x = x, y = area.y, w = half, h = area.h }
        c.x = math.max(x + math.min(size, half) / 2, math.min(x + half - math.min(size, half) / 2, c.x))
        return Focus.slots(part, c, size, gap, max)
    end
    return Focus.share(side(area.x + area.w - half, centres[1]), side(area.x, centres[2]), max)
end

function Focus.rank(ids, counts)
    local out = {}
    for i, id in ipairs(ids) do out[i] = id end
    for i = 2, #out do
        local n = i
        while n > 1 do
            local mine, before = counts[out[n]] or 0, counts[out[n - 1]] or 0
            if mine < Focus.ENOUGH or mine <= Focus.CLEARLY * before then break end
            out[n], out[n - 1] = out[n - 1], out[n]
            n = n - 1
        end
    end
    return out
end

function Focus.blocked(slots, size, gap, x, y, w, h)
    local r = size / 2 + gap / 2
    for _i, s in ipairs(slots or {}) do
        local dx = math.max(x - s.x, 0, s.x - x - w)
        local dy = math.max(y - s.y, 0, s.y - y - h)
        if dx * dx + dy * dy < r * r then return true end
    end
    return false
end

---------------------------------------------------------------- the user's choice

-- A folded and an unfolded screen are held differently: each has a hand and a point of its own.
local function wide()
    local ok, Device = pcall(require, "device")
    local screen = ok and type(Device) == "table" and Device.screen
    if not (screen and screen.getWidth and screen.getDPI) then return false end
    local dpi = screen:getDPI()
    return screen:getWidth() / ((dpi and dpi > 0 and dpi or 160) / 160) >= Focus.WIDE_DP
end
local function key(name) return wide() and name .. "_wide" or name end

function Focus.hand()
    local hand = G_reader_settings and G_reader_settings:readSetting(key("kos_hand"))
    for _i, h in ipairs(Focus.HANDS) do if h == hand then return h end end
    return wide() and "both" or Focus.HANDS[1]
end

local function changed()
    local UIManager = require("ui/uimanager")
    UIManager:broadcastEvent(require("ui/event"):new("HandChanged", Focus.hand()))
    UIManager:setDirty("all", "ui")
end

--- Another hand: the controls go to its side; a point chosen for the hand before is mirrored.
function Focus.setHand(hand)
    local p = Focus.point()
    if p and hand ~= "both" and (p[1] < 0.5) ~= (hand == "left") then
        G_reader_settings:saveSetting(key("kos_focus"), { 1 - p[1], p[2] })
    end
    G_reader_settings:saveSetting(key("kos_hand"), hand)
    -- programs in the sandbox read it from the file, to lay themselves out for this hand (LayoutHand.kt in the Android repository)
    if G_reader_settings.flush then G_reader_settings:flush() end
    -- the keys follow: divided between two hands, together for one
    local mode = G_reader_settings:readSetting("keyboard_mode")
    if mode == "docked" or mode == "split" then G_reader_settings:delSetting("keyboard_mode") end
    require("apps/kos/kbdplace").relayout()
    changed()
end

function Focus.nextHand()
    for i, h in ipairs(Focus.HANDS) do
        if h == Focus.hand() then return Focus.setHand(Focus.HANDS[i % #Focus.HANDS + 1]) end
    end
end

function Focus.point() return G_reader_settings and G_reader_settings:readSetting(key("kos_focus")) or nil end

--- The point that was touched, as shares of the free area; nil = back to the corner. One hand follows the point.
function Focus.setPoint(fx, fy)
    if fx then
        G_reader_settings:saveSetting(key("kos_focus"), { fx, fy })
        local hand = fx < 0.5 and "left" or "right"
        if Focus.hand() ~= "both" and Focus.hand() ~= hand then return Focus.setHand(hand) end
    else
        G_reader_settings:delSetting(key("kos_focus"))
    end
    changed()
end

--- How often something was pressed: a number for each control, nothing about what was typed or opened with it.
function Focus.press(id)
    if not id then return end
    local counts = G_reader_settings:readSetting("kos_press_counts") or {}
    counts[id] = (counts[id] or 0) + 1
    if counts[id] >= 1000 then for k, v in pairs(counts) do counts[k] = math.floor(v / 2) end end -- newer habits count more
    G_reader_settings:saveSetting("kos_press_counts", counts)
end

local orders = {}
--- The order of these ids for this run of UniOS (what is new comes last).
function Focus.order(name, ids)
    local known = orders[name]
    if not known then
        known = Focus.rank(ids, G_reader_settings:readSetting("kos_press_counts") or {})
        orders[name] = known
    end
    local want, out = {}, {}
    for _i, id in ipairs(ids) do want[id] = true end
    for _i, id in ipairs(known) do if want[id] then out[#out + 1] = id want[id] = nil end end
    for _i, id in ipairs(ids) do if want[id] then out[#out + 1] = id want[id] = nil end end
    return out
end
function Focus.forgetOrder() orders = {} end

return Focus
