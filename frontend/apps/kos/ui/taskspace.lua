-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What runs, drawn on the one grid: every task is a body, its area = its share of the phone's processing, and the grid bends softly around it
(Manifold.soft). What is left of the grid is what is free: a busy phone has a narrow grid. (masih, 2026-12-31)

    TaskSpace:new{ width =, height =, tasks = { { name =, share = 0 to 100, callback = }, … } }

A static picture: it is computed only when a task came or went or its share moved by more than NEWS points, otherwise the same dots are painted
again. The bodies are there at once; the bent grid, 0.1 to 0.3 s of work, follows after the first picture and is never made for a page nobody sees.
]]
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Manifold = require("apps/kos/ui/manifold")
local Quantum = require("apps/kos/ui/quantum")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")

local TaskSpace = InputContainer:extend{ width = nil, height = nil, tasks = nil }

local NEWS = 2
local kept -- { key =, shares =, room =, circles =, edges =, dots = }: the last picture; dots = nil: the grid is not made yet

-- everything is drawn in dots: the edges of the bodies, then the grid where four of its cells meet
local function grid(k)
    local D, q, dots, shapes = Quantum.scale(9), k.q, { unpack(k.edges) }, {}
    for _i, c in pairs(k.circles) do shapes[#shapes + 1] = c end
    local map = Manifold.soft(shapes, k.room, nil, math.max(20, math.floor(k.room.w / Quantum.scale(5))))
    for _i, p in ipairs(map:crossings(q)) do if map:contains(p[1], p[2]) then dots[#dots + 1] = p end end
    k.dots = Manifold.dots(dots, D)
end

function TaskSpace:init()
    local q = Quantum.rows(1)
    local w, h = self.width, math.max(2 * q, math.floor(self.height / q) * q)
    self.dimen = Geom:new{ x = 0, y = 0, w = w, h = h }
    local shares, key = {}, { w, h, q }
    for i, t in ipairs(self.tasks) do shares[i], key[i + 3] = math.floor(t.share + 0.5) / 100, t.name end
    key = table.concat(key, "|")
    local same = kept and kept.key == key
    for i, share in ipairs(shares) do same = same and math.abs(share - kept.shares[i]) * 100 < NEWS + 0.5 end
    if not same then
        local room = { x = 0, y = 0, w = w, h = h }
        local circles, edges = Manifold.pack(shares, room, q, { x = w, y = h }, Quantum.scale(9)), {}
        for _i, c in pairs(circles) do
            local n = math.max(6, math.floor(2 * math.pi * c.r / Quantum.scale(9) / 1.5 + 0.5))
            for k = 1, n do edges[#edges + 1] = { c.cx + c.r * math.cos(2 * math.pi * k / n), c.cy + c.r * math.sin(2 * math.pi * k / n) } end
        end
        kept = { key = key, shares = shares, room = room, q = q, circles = circles, edges = edges }
    end
    self.picture, self.circles, self.dots = kept, kept.circles, kept.dots or kept.edges
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end

function TaskSpace:getSize() return self.dimen end

function TaskSpace:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local k = self.picture
    self.dots = k.dots or k.edges
    if not k.dots and not k.asked then
        k.asked = true
        UIManager:scheduleIn(0.05, function()
            if k ~= kept then return end -- another one is asked for by now
            grid(k)
            UIManager:setDirty("all", function() return "ui", self.dimen end)
        end)
    end
    local px = require("apps/kos/ui/grid").size()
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
