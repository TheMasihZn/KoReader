-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Handwriting: the font of UniOS in the user's own hand (apps/kos/handletters.lua, functions/myHand.function).

A character stands on the board; the user writes over it, stretches it, and goes to the next one. Every stroke is kept at
once in <home>/kosMagic/letters.jsonl, and two seconds after the last one the font is made again.
]]
local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Controls = require("apps/kos/ui/controls")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HandLetters = require("apps/kos/handletters")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local Screen = require("device").screen
local Style = require("apps/kos/winstyle")
local TextBoxWidget = require("ui/widget/textboxwidget")
local ThumbInput = require("apps/kos/thumbinput")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "handwriting", is_doc_only = false }

local WIDE, TOP, LOW = 150, 100, 40 -- what the board shows, in the units of the letters: from 100 above the line to 40 below
local GREY = Blitbuffer.Color8(0xB0)

local slots = require("apps/kos/handslots").slots

local function dot(bb, x, y, r, color) bb:paintCircle(math.floor(x + 0.5), math.floor(y + 0.5), math.max(1, r), color) end

--- points in the units of the letters; (ox, oy) is where 0, 0 lies.
local function draw(bb, points, ox, oy, k, color)
    local r = math.max(1, math.floor(HandLetters.PENS.Regular * k / 2 + 0.5))
    Style.pixels(bb, function() -- a circle is painted pixel by pixel
        for i = 2, #points do
            local a, b = points[i - 1], points[i]
            local n = math.max(1, math.ceil(k * math.max(math.abs(b[1] - a[1]), math.abs(b[2] - a[2])) / math.max(1, r / 2)))
            for j = 0, n do dot(bb, ox + k * (a[1] + (b[1] - a[1]) * j / n), oy + k * (a[2] + (b[2] - a[2]) * j / n), r, color) end
        end
    end)
end

--- The strokes of a slot and whether they are the user's own.
local function strokes(slot)
    local r, out = HandLetters.letters():get(slot.k), {}
    if r then
        for part in r.line:gmatch("[^;]+") do
            local f = {}
            for n in part:gmatch("%S+") do f[#f + 1] = tonumber(n) end
            out[#out + 1] = HandLetters.points(f)
        end
        return out, true
    end
    for i, d in ipairs(slot.d) do out[i] = HandLetters.curve(d) end
    return out, false
end

---------------------------------------------------------------- the board

local Board = InputContainer:extend{ width = 300, height = 280, slot = nil, on_stroke = nil }

function Board:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.k = self.width / WIDE
    local function inside(x, y)
        local r = self.dimen
        return self.painted and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h and ThumbInput.inFront(self.show_parent)
    end
    if Board.stop then Board.stop() end -- a new one takes the place of the one before
    Board.stop = ThumbInput.capture{ inside = inside, done = function(points)
        local p = {}
        for i, q in ipairs(points) do p[i] = { (q[1] - self.dimen.x) / self.k - 15, (q[2] - self.dimen.y) / self.k - TOP } end
        self.on_stroke(p)
    end }
end

function Board:getSize() return self.dimen end

function Board:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y, self.painted = x, y, true
    local k, w = self.k, self.dimen.w
    local ox, oy = x + 15 * k, y + TOP * k
    for _i, line in ipairs{ -76, -50, 0, 29 } do bb:paintRect(x, math.floor(oy + line * k), w, line == 0 and 2 or 1, GREY) end
    local list, own = strokes(self.slot)
    if not own then ox = x + w / 2 - self.slot.w * k / 2 end
    for _i, p in ipairs(list) do draw(bb, p, ox, oy, k, own and Blitbuffer.COLOR_BLACK or GREY) end
    -- the height at which a letter reaches the next one
    local join = math.floor(oy + HandLetters.JOIN * k)
    if self.slot.j:find("l", 1, true) then bb:paintRect(x, join, math.floor(w * 0.35), 3, Blitbuffer.COLOR_BLACK) end
    if self.slot.j:find("r", 1, true) then bb:paintRect(x + math.floor(w * 0.65), join, math.floor(w * 0.35), 3, Blitbuffer.COLOR_BLACK) end
end

---------------------------------------------------------------- all characters

local Cell = InputContainer:extend{ size = 60, slot = nil, on_tap = nil }

function Cell:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.size, h = self.size }
    self.ges_events = { CellTap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end

function Cell:getSize() return self.dimen end
function Cell:onCellTap() self.on_tap() return true end

function Cell:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local k, list, own = self.size / 160, strokes(self.slot)
    local x0, x1 = math.huge, -math.huge
    for _i, p in ipairs(list) do for _j, q in ipairs(p) do x0, x1 = math.min(x0, q[1]), math.max(x1, q[1]) end end
    for _i, p in ipairs(list) do draw(bb, p, x + self.size / 2 - k * (x0 + x1) / 2, y + 110 * k, k, own and Blitbuffer.COLOR_BLACK or GREY) end
end

---------------------------------------------------------------- the program

function App:launchApp()
    local L = HandLetters.letters()
    local at = 1
    for i, s in ipairs(slots) do if s.k == G_reader_settings:readSetting("kos_hand_at") then at = i end end
    local all, page, how, win = false, nil, nil, nil

    local function go(i)
        at, all = (i - 1) % #slots + 1, false
        G_reader_settings:saveSetting("kos_hand_at", slots[at].k)
        win:refresh()
    end
    local function write(raw)
        L:write(slots[at].k, raw, how)
        win:refresh()
    end

    local function one(w, width, height)
        local slot = slots[at]
        local r = L:get(slot.k)
        how = { wide = r and r.wide or 100, high = r and r.high or 100, soft = r and r.soft or HandLetters.SOFT }
        local group = VerticalGroup:new{ align = "left" }
        local name = slot.n == slot.c and slot.n or slot.n .. "  ·  " .. slot.e
        local hint = {}
        if (slot.u or ""):find(" ") then hint[1] = T(_("Without dots, for %1."), slot.u) end
        if slot.j ~= "" then hint[#hint + 1] = _("It joins the next letter on the thick line.") end
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("cfont", 16), width = width,
            text = T("%1    %2 / %3", name, L:count(), #slots) .. "\n" .. (#hint > 0 and table.concat(hint, " ") or " ") })
        local bar = ButtonTable:new{ width = width, show_parent = w, buttons = { {
            { text = _("All"), callback = function() all, page = true, nil win:refresh() end },
            { text = _("Undo"), enabled = r ~= nil, callback = function()
                local raw = L:raw(slot.k)
                table.remove(raw)
                write(raw)
            end },
            { text = _("Clear"), enabled = r ~= nil, callback = function() L:clear(slot.k) win:refresh() end },
        }, {
            { text = _("Previous"), callback = function() go(at - 1) end },
            { text = _("Next"), callback = function() go(at + 1) end },
        } } }
        local rest = height - group[1]:getSize().h - bar:getSize().h
        local board
        -- there from the beginning: the board must not move between two strokes of a letter
        local panel = Controls.new{ width = width, height = math.floor(rest * 0.4), state = how, show_parent = w, specs = {
            { key = "wide", name = _("Width"), unit = "%", min = 50, max = 200, step = 1 },
            { key = "high", name = _("Height"), unit = "%", min = 50, max = 200, step = 1 },
            { key = "soft", name = _("Softness"), unit = "%", min = 0, max = 100, step = 1 },
        }, changed = function()
            local raw = L:raw(slot.k)
            if #raw == 0 then return end -- the first stroke takes them along
            L:write(slot.k, raw, how)
            UIManager:setDirty(win, "ui", board.dimen)
        end }
        local wide = math.floor(math.min(width, (rest - panel:getSize().h) * WIDE / (TOP + LOW)))
        board = Board:new{ width = wide, height = math.floor(wide * (TOP + LOW) / WIDE), slot = slot, show_parent = w, on_stroke = function(p)
            local raw = L:raw(slot.k)
            for _i, q in ipairs(p) do q[1], q[2] = q[1] * 100 / how.wide, q[2] * 100 / how.high end -- it is written on as it is seen
            raw[#raw + 1] = p
            write(raw)
        end }
        table.insert(group, board)
        table.insert(group, panel)
        table.insert(group, bar)
        return group
    end

    local function many(w, width, height)
        local group, size = VerticalGroup:new{ align = "left" }, Screen:scaleBySize(64)
        if Board.stop then Board.stop() Board.stop = nil end
        local columns = math.max(1, math.floor(width / size))
        local function buttons(pages)
            return ButtonTable:new{ width = width, show_parent = w, buttons = { {
                { text = "‹", enabled = page > 1, callback = function() page = page - 1 win:refresh() end },
                { text = _("Back"), callback = function() all = false win:refresh() end },
                { text = "›", enabled = page < pages, callback = function() page = page + 1 win:refresh() end },
            } } }
        end
        local seen = page
        page = page or 1
        local rows = math.max(1, math.floor((height - buttons(1):getSize().h) / size))
        local each = rows * columns
        page = math.min(seen or math.ceil(at / each), math.ceil(#slots / each))
        for y = 0, rows - 1 do
            local line = HorizontalGroup:new{}
            for x = 1, columns do
                local i = (page - 1) * each + y * columns + x
                if slots[i] then table.insert(line, Cell:new{ slot = slots[i], size = size, show_parent = w, on_tap = function() go(i) end }) end
            end
            if #line > 0 then table.insert(group, line) end
        end
        table.insert(group, buttons(math.ceil(#slots / each)))
        return group
    end

    win = AppWindow:open{ title = _("Handwriting"), build = function(w, width, height) return (all and many or one)(w, width, height) end,
        on_close = function() if Board.stop then Board.stop() Board.stop = nil end end }
end

return App
