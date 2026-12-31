--[[--
What runs, drawn on the one grid: every task is a body, its area = its share of the phone's processing, and the grid bends softly around it
(Manifold.soft). What is left of the grid is what is free: a busy phone has a narrow grid. (masih, 2026-12-31)

    TaskSpace:new{ width =, height =, tasks = { { name =, share = 0 to 100, callback = }, … } }

A static picture: it is computed only when a share has changed by a whole percent, otherwise the same dots are painted again.
]]
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Manifold = require("apps/kos/ui/manifold")
local Quantum = require("apps/kos/ui/quantum")
local Screen = require("device").screen
local TextWidget = require("ui/widget/textwidget")

local TaskSpace = InputContainer:extend{ width = nil, height = nil, tasks = nil }

local kept -- { key =, circles =, dots = }: the last picture

function TaskSpace:init()
    local q = Quantum.rows(1)
    local w, h = self.width, math.max(2 * q, math.floor(self.height / q) * q)
    self.dimen = Geom:new{ x = 0, y = 0, w = w, h = h }
    local shares, key = {}, { w, h, q }
    for i, t in ipairs(self.tasks) do
        shares[i] = math.floor(t.share + 0.5) / 100
        key[#key + 1] = t.name .. "=" .. shares[i]
    end
    key = table.concat(key, "|")
    if not kept or kept.key ~= key then
        local room = { x = 0, y = 0, w = w, h = h }
        local circles = Manifold.pack(shares, room, q, { x = w, y = h }, Screen:scaleBySize(9))
        local shapes = {}
        for _i, c in pairs(circles) do shapes[#shapes + 1] = c end
        -- everything is drawn in dots: the edges of the bodies, then the grid where four of its cells meet
        local D, dots = Screen:scaleBySize(9), {}
        for _i, c in ipairs(shapes) do
            local n = math.max(6, math.floor(2 * math.pi * c.r / D / 1.5 + 0.5))
            for k = 1, n do dots[#dots + 1] = { c.cx + c.r * math.cos(2 * math.pi * k / n), c.cy + c.r * math.sin(2 * math.pi * k / n) } end
        end
        local map = Manifold.soft(shapes, room, nil, math.max(20, math.floor(w / Screen:scaleBySize(5))))
        for _i, p in ipairs(map:crossings(q)) do if map:contains(p[1], p[2]) then dots[#dots + 1] = p end end
        kept = { key = key, circles = circles, dots = Manifold.dots(dots, D) }
    end
    self.circles, self.dots = kept.circles, kept.dots
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end

function TaskSpace:getSize() return self.dimen end

function TaskSpace:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local px = math.max(1, Screen:scaleBySize(2))
    for _i, p in ipairs(self.dots) do bb:paintRect(math.floor(x + p[1] - px / 2), math.floor(y + p[2] - px / 2), px, px, Blitbuffer.COLOR_BLACK) end
    for i, c in pairs(self.circles) do
        -- name and percent, no smaller than can be read; where they do not fit the list below says them
        local t = self.tasks[i]
        local share = math.floor(t.share + 0.5) .. " %"
        for n = 1, 16 do -- both, or the percent alone
            local size = 16 - (n - 1) % 8
            local rows, high, wide = {}, 0, 0
            for k, text in ipairs(n <= 8 and { t.name, share } or { share }) do
                rows[k] = TextWidget:new{ text = text, face = Font:getFace("cfont", size) }
                high, wide = high + rows[k]:getSize().h, math.max(wide, rows[k]:getSize().w)
            end
            local fits = (wide / 2) ^ 2 + (high / 2) ^ 2 < (0.95 * c.r) ^ 2
            local top = y + c.cy - high / 2
            for _k, row in ipairs(rows) do
                local s = row:getSize()
                if fits then row:paintTo(bb, math.floor(x + c.cx - s.w / 2), math.floor(top)) top = top + s.h end
                row:free()
            end
            if fits then break end
        end
    end
end

function TaskSpace:onTap(_arg, ges)
    for i, c in pairs(self.circles) do
        if (ges.pos.x - self.dimen.x - c.cx) ^ 2 + (ges.pos.y - self.dimen.y - c.cy) ^ 2 <= c.r ^ 2 then self.tasks[i].callback() return true end
    end
end

return TaskSpace
