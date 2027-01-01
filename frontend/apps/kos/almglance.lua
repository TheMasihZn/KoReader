-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One answer of the first ALM: in ALM's own line above the taskbar, and whole on a playing card when that line is tapped or
the program ALM is opened. The card stays until the next tap, wherever it is (apps/kos/informative.lua); a tap on what
opened it, or a hold on a corner, gives a new one in its stead. Only without a taskbar does it come and go by itself.

The answer stands in the middle. At the bottom, once, is the card's place in the list: each of the 302 answers has its
own one of the 302 symbols of Holy Cart, and its number beside it. ✕ in the upper corner closes it, ⋯ beside it opens the window of ALM.

No dialog: nothing has to be closed, a keyboard stays open, and its keys and the taskbar work beside the card, as do
swipes. A tap puts the card away (a tap on it does nothing else).

    AlmGlance.show(answer, { number = 151, count = 302, on_more = function() … end, on_hold = function() … end })
        answer = { index, value, verse, verdict, advice }; on_more: ⋯ was tapped; on_hold: the card was held

`seconds` and `place` are pure (tests/kos/almfunctionstest.lua).
]]

local AlmGlance = {}

--- How long the card stays: enough to read it, between 5 and 20 seconds.
function AlmGlance.seconds(chars)
    return math.max(5, math.min(20, 3 + chars / 20))
end

--- Where it lies: in the middle of the free part of the screen, always the same, so that only those pixels are drawn
-- again. As high as 1.4 times its width, like a playing card; where there is no room for that, as high as there is.
-- area = the free part of the screen; returns x, y, width and height. dp = pixels in one dp.
function AlmGlance.place(area, dp)
    local margin = math.floor(12 * dp)
    local room = area.w - 2 * margin
    local w = math.min(room, math.floor(340 * dp))
    local h = math.min(area.h - 2 * margin, math.floor(1.4 * w))
    w = math.max(math.min(w, math.floor(h / 1.4)), math.min(room, math.floor(260 * dp)))
    return area.x + math.floor((area.w - w) / 2), area.y + math.floor((area.h - h) / 2), w, h
end

local function characters(text)
    local n = 0
    for _ in text:gmatch("[%z\1-\127\194-\244]") do n = n + 1 end
    return n
end

local Card -- made when it is first needed: the pure part above runs without a screen
-- AlmGlance.current: the card that lies there now; each corridor has its own (apps/kos/corridor.lua)

local function cardClass()
    if Card then return Card end
    local Blitbuffer = require("ffi/blitbuffer")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local ImageWidget = require("ui/widget/imagewidget")
    local Geom = require("ui/geometry")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local Screen = require("device").screen
    local Size = require("ui/size")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local UIManager = require("ui/uimanager")
    local TextWidget = require("ui/widget/textwidget")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")

    --- The free part of the screen: without the taskbar, docked windows and an open keyboard.
    local function freeArea()
        local area = require("apps/kos/winstyle").workArea(Screen:getWidth(), Screen:getHeight())
        local stack = UIManager._window_stack
        for i = #stack, 1, -1 do
            local k = stack[i].widget
            if k.is_keyboard then
                local top = area.y + area.h
                for _, d in pairs(k.halves_rect or { k.placement_rect or k.dimen }) do top = math.min(top, d.y) end
                if top - area.y >= area.h / 3 then area.h = top - area.y end
            end
        end
        return area
    end

    local function icon(file, size)
        return ImageWidget:new{ file = file, width = size, height = size, alpha = true, original_in_nightmode = false }
    end

    Card = InputContainer:extend{
        name = "alm_glance",
        informative = true, -- a tap beside it closes it
        toast = true, -- above every window, dialog and keyboard, and takes nothing from them
        answer = nil,
        number = nil, count = nil, -- its place in the list
        on_more = nil, on_hold = nil,
    }

    function Card:init()
        local dp = Screen:scaleBySize(1000) / 1000
        local function px(n) return math.floor(n * dp) end
        local x, y, w, h = AlmGlance.place(freeArea(), dp)
        self.dimen = Geom:new{ x = x, y = y, w = w, h = h }
        local pad, gap = px(20), px(10)
        local border = Size.border.window
        self[1] = WidgetContainer:new{ dimen = self.dimen:copy() }
        self.parts = {} -- { widget, x, y } counted from the card's corner
        local function put(widget, at_x, at_y) self.parts[#self.parts + 1] = { widget, math.floor(at_x), math.floor(at_y) } end
        put(FrameContainer:new{ background = Blitbuffer.COLOR_WHITE, bordersize = border, radius = px(16), padding = 0, margin = 0,
            WidgetContainer:new{ dimen = Geom:new{ w = w - 2 * border, h = h - 2 * border } } }, 0, 0)

        -- ✕ in the upper corner and ⋯ beside it, each with a place to touch that is larger than it looks
        local dots, touch = px(24), px(48)
        put(icon("resources/icons/mdlight/kos.win.close.svg", dots), w - (touch + dots) / 2, (touch - dots) / 2)
        self.close = Geom:new{ x = x + w - touch, y = y, w = touch, h = touch } -- a tap on the card closes it in any case
        put(icon("resources/icons/mdlight/kos.win.more.svg", dots), w - touch - (touch + dots) / 2, (touch - dots) / 2)
        self.more = Geom:new{ x = x + w - 2 * touch, y = y, w = touch, h = touch }

        -- asked inside a corridor: its name in the other upper corner, so that it is clear which one answers
        local Corridor = package.loaded["apps/kos/corridor"]
        local where = Corridor and Corridor.path()
        if where then
            local name = TextWidget:new{ text = where, face = Font:getFace("x_smallinfofont"), padding = 0, max_width = w - pad - 2 * touch }
            put(name, pad, (touch - name:getSize().h) / 2)
        end

        -- at the bottom: its symbol and its number in the list
        local bottom = h - pad
        if self.number then
            local size = px(32)
            local file = require("apps/kos/appicons").suitFile((self.number - 1) % 302 + 1)
            local number = TextWidget:new{ text = self.number .. " / " .. self.count, face = Font:getFace("smallinfofont"), padding = 0 }
            local n = number:getSize()
            local left = (w - n.w - (file and size + gap or 0)) / 2
            bottom = bottom - size
            if file then
                put(icon(file, size), left, bottom)
                left = left + size + gap
            end
            put(number, left, bottom + (size - n.h) / 2)
            bottom = bottom - gap
        end

        -- the answer, in the middle of what is left; a long verse gets smaller letters, then ends in "…"
        local a, inner, top = self.answer, w - 2 * pad, touch
        local function text(str, face, bold, height)
            return TextBoxWidget:new{ text = str, face = face, bold = bold, width = inner, alignment = "center", auto_para_direction = true,
                height = height, height_adjust = height ~= nil, height_overflow_show_ellipsis = height ~= nil }
        end
        local small = Font:getFace("smallinfofont")
        local verdict, advice, verse, room
        for step = 10, 7, -1 do
            if verse then verse:free() verdict:free() advice:free() end
            local face = Font:getFace("smallinfofont", small.orig_size * step / 10)
            verdict = text(a.verdict, Font:getFace("infofont", Font:getFace("infofont").orig_size * step / 10), true)
            advice, verse = text(a.advice, face), text(a.verse, face)
            room = bottom - top - verdict:getSize().h - advice:getSize().h - 2 * gap
            if verse:getSize().h <= room then break end
        end
        if verse:getSize().h > room then
            local face = verse.face
            local line = verse:getLineHeight()
            verse:free()
            verse = room >= line and text(a.verse, face, false, room) or nil -- on a very low screen the verse is left out
        end
        local all = { verdict, advice, verse }
        local high = (#all - 1) * gap
        for _i, t in ipairs(all) do high = high + t:getSize().h end
        local at = top + math.max(0, (bottom - top - high) / 2)
        for _i, t in ipairs(all) do
            put(t, pad, at)
            at = at + t:getSize().h + gap
        end
        for i, part in ipairs(self.parts) do self[1][i] = part[1] end -- so that they are freed with the card
    end

    function Card:paintTo(bb) -- the window's own place in the stack is the screen's corner
        for _i, part in ipairs(self.parts) do part[1]:paintTo(bb, self.dimen.x + part[2], self.dimen.y + part[3]) end
    end

    function Card:onShow()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
        if self.stays then return true end
        self.leave = function() UIManager:close(self) end
        local a = self.answer
        UIManager:scheduleIn(AlmGlance.seconds(characters(a.verse .. a.verdict .. a.advice)), self.leave)
        return true
    end

    function Card:onCloseWidget()
        if self.leave then UIManager:unschedule(self.leave) end
        if AlmGlance.current == self then AlmGlance.current = nil end
        UIManager:setDirty(nil, function() return "ui", self.dimen end)
        self:free()
    end

    --- A hold on a corner gives the next answer, also where the card lies over the corner.
    -- UIManager hands every touch to a notice first. True, together with owns_touch, keeps it from the windows.
    function Card:onGesture(ges)
        local inside = ges.pos and ges.pos:intersectWith(self.dimen)
        self.owns_touch = false
        if ges.ges == "tap" and inside then
            self.owns_touch = true
            UIManager:close(self)
            if self.on_more and ges.pos:intersectWith(self.more) then self.on_more() end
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

--- An answer goes into ALM's own line above the taskbar (apps/kos/statusline.lua); the card opens when that is tapped,
-- and stays until the next tap; while it is open a new answer takes its place. Without such a line the card comes and goes by itself.
function AlmGlance.show(answer, opts, whole)
    local StatusLine = require("apps/kos/statusline")
    if StatusLine.visible() then
        StatusLine.answer(answer, opts)
        return (whole or AlmGlance.current) and AlmGlance.open(answer, opts) or nil
    end
    return AlmGlance.open(answer, opts, false)
end

function AlmGlance.open(answer, opts, stays)
    local UIManager = require("ui/uimanager")
    if AlmGlance.current then UIManager:close(AlmGlance.current) end
    local card = cardClass():new{ answer = answer, number = opts.number, count = opts.count, on_more = opts.on_more, on_hold = opts.on_hold, stays = stays ~= false }
    AlmGlance.current = card
    UIManager:show(card)
    return card
end

return AlmGlance
