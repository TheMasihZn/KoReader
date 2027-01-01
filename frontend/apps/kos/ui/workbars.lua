-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What is being worked on, one row each, a thin line under it as long as the part that is done (apps/kos/work.lua).

    WorkBars:new{ width =, most = height, words = function(work) return left, right end, open = function(work) end }   -- work = nil: all of them

It is as high as it has rows, and nothing without work. `most` is never passed: the last row then says how many more there are.
bars:renew() takes over what the works say now; false when the number of rows is another one, then it has to be made again.
]]
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Quantum = require("apps/kos/ui/quantum")
local TextWidget = require("ui/widget/textwidget")
local Work = require("apps/kos/work")
local T = require("ffi/util").template
local _ = require("gettext")

local WorkBars = InputContainer:extend{ width = nil, most = nil, words = nil, open = nil }

function WorkBars:rows()
    local works = Work.list()
    local room = math.max(1, math.floor(self.most / Quantum.rows(1)))
    if #works <= room then return works, 0 end
    local out = {}
    for i = 1, room - 1 do out[i] = works[i] end
    return out, #works - #out
end

function WorkBars:init()
    self.works, self.more = self:rows()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = Quantum.rows(1) * (#self.works + (self.more > 0 and 1 or 0)) }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end

function WorkBars:renew()
    local works, more = self:rows()
    if #works ~= #self.works or (more > 0) ~= (self.more > 0) then return false end
    self.works, self.more = works, more
    return true
end

function WorkBars:getSize() return self.dimen end

function WorkBars:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local q, pad, line = Quantum.rows(1), Quantum.scale(8), math.max(2, Quantum.scale(2))
    local face, room = Font:getFace("smallinfofont"), self.width - 2 * pad
    bb:paintRect(x, y, self.width, self.dimen.h, Blitbuffer.COLOR_WHITE)
    local function text(s, most, at, top, right)
        local t = TextWidget:new{ text = s, face = face, max_width = math.max(1, math.floor(most)) }
        local w = t:getSize()
        t:paintTo(bb, math.floor(right and at - w.w or at), math.floor(top + (q - line - w.h) / 2))
        t:free()
        return w.w
    end
    for i, w in ipairs(self.works) do
        local top, left, right = y + (i - 1) * q, self.words(w)
        local taken = text(right, room * 0.6, x + pad + room, top, true)
        text(left, room - taken - pad, x + pad, top)
        bb:paintRect(x + pad, top + q - line, room, line, Blitbuffer.COLOR_LIGHT_GRAY)
        if w.part then bb:paintRect(x + pad, top + q - line, math.floor(room * w.part + 0.5), line, Blitbuffer.COLOR_BLACK) end
    end
    if self.more > 0 then text(T(_("%1 more"), self.more), room, x + pad, y + #self.works * q) end
end

function WorkBars:onTap(_arg, ges)
    local w = self.works[math.floor((ges.pos.y - self.dimen.y) / Quantum.rows(1)) + 1]
    self.open(w)
    return true
end

return WorkBars
