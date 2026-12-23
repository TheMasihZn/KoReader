--[[--
One answer of the first ALM on a small card that comes and goes by itself: what a long press on a corner shows.

No dialog: nothing has to be closed, a keyboard stays open, and every touch beside the card goes where it was
meant to. A tap puts the card away (a tap on it does nothing else). Holding the card calls `on_hold`.

    AlmGlance.show(answer, function() … end)    answer = { index, value, verse, verdict, advice }

`seconds` and `place` are pure (tests/kos/almglancetest.lua).
]]

local AlmGlance = {}

--- How long the card stays: enough to read it, between 5 and 20 seconds.
function AlmGlance.seconds(chars)
    return math.max(5, math.min(20, 3 + chars / 20))
end

--- Where it lies: always the same place, at the top in the middle, so that only those pixels are drawn again.
-- area = the free part of the screen; returns x, width and the largest height. dp = pixels in one dp.
function AlmGlance.place(area, dp)
    local margin = math.floor(12 * dp)
    local w = math.min(area.w - 2 * margin, math.floor(460 * dp))
    return area.x + math.floor((area.w - w) / 2), w, math.floor(area.h * 0.45)
end

local function characters(text)
    local n = 0
    for _ in text:gmatch("[%z\1-\127\194-\244]") do n = n + 1 end
    return n
end

local Card -- made when it is first needed: the pure part above runs without a screen
local current

local function cardClass()
    if Card then return Card end
    local Blitbuffer = require("ffi/blitbuffer")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local Screen = require("device").screen
    local Size = require("ui/size")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")

    Card = InputContainer:extend{
        name = "alm_glance",
        toast = true, -- above every window, dialog and keyboard, and takes nothing from them
        answer = nil,
        on_hold = nil,
    }

    function Card:init()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local area = require("apps/kos/winstyle").workArea(sw, sh)
        local x, w, max_h = AlmGlance.place(area, Screen:scaleBySize(1000) / 1000)
        local pad, gap = Size.padding.large, Size.padding.default
        local inner = w - 2 * pad - 2 * Size.border.window
        local a = self.answer
        local function text(s, face, bold, height)
            return TextBoxWidget:new{ text = s, face = face, bold = bold, width = inner, auto_para_direction = true,
                height = height, height_adjust = height ~= nil, height_overflow_show_ellipsis = height ~= nil }
        end
        local verdict = text(a.verdict, Font:getFace("infofont"), true)
        local advice = text(a.advice, Font:getFace("smallinfofont"))
        local face = Font:getFace("smallinfofont")
        local verse = text(a.verse, face)
        -- the verdict is always whole; a verse too long for the card ends in "…"
        local left = max_h - verdict:getSize().h - advice:getSize().h - 2 * (pad + gap)
        if verse:getSize().h > left then
            verse:free()
            verse = text(a.verse, face, false, math.max(left, 2 * verdict:getLineHeight()))
        end
        self[1] = FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Size.border.window,
            radius = Size.radius.window,
            padding = pad,
            margin = 0,
            VerticalGroup:new{ align = "left",
                verdict, VerticalSpan:new{ width = gap }, advice, VerticalSpan:new{ width = gap }, verse },
        }
        local size = self[1]:getSize()
        self.dimen = Geom:new{ x = x, y = area.y + Size.margin.default, w = size.w, h = size.h }
    end

    function Card:paintTo(bb) -- the window's own place in the stack is the screen's corner
        self[1]:paintTo(bb, self.dimen.x, self.dimen.y)
    end

    function Card:onShow()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
        self.leave = function() UIManager:close(self) end
        local a = self.answer
        UIManager:scheduleIn(AlmGlance.seconds(characters(a.verse .. a.verdict .. a.advice)), self.leave)
        return true
    end

    function Card:onCloseWidget()
        if self.leave then UIManager:unschedule(self.leave) end
        if current == self then current = nil end
        UIManager:setDirty(nil, function() return "ui", self.dimen end)
        self:free()
    end

    --- A hold on a corner gives the next answer, also where the card lies over the corner.
    -- UIManager hands every touch to a notice first. True, together with owns_touch, keeps it from the windows.
    function Card:onGesture(ges)
        local inside = ges.pos and ges.pos:intersectWith(self.dimen)
        self.owns_touch = false
        if ges.ges == "tap" then
            self.owns_touch = inside
            UIManager:close(self)
        elseif inside and ges.ges == "hold" and not require("apps/kos/almcorner").at(ges.pos) then
            self.owns_touch = true
            UIManager:close(self)
            if self.on_hold then self.on_hold() end
        end
        return self.owns_touch
    end

    function Card:onKeyPress() return false end
    function Card:onKeyRepeat() return false end
    function Card:onScreenResize() UIManager:close(self) return false end
    Card.onSetDimensions = Card.onScreenResize

    return Card
end

function AlmGlance.show(answer, on_hold)
    local UIManager = require("ui/uimanager")
    if current then UIManager:close(current) end
    current = cardClass():new{ answer = answer, on_hold = on_hold }
    UIManager:show(current)
    return current
end

return AlmGlance
