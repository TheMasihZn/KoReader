-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Marks over everything that is on the screen: where a selection begins, what the reader reads, a question for the thumb.

    ScreenMarks.install()              once at start (reader.lua), before ThumbInput.install()
    ScreenMarks.set(id, { x, y, w, h, paint = fn(bb, rect), touch = fn(ges, x, y) })   the same id again: moves it
    ScreenMarks.clear(id), ScreenMarks.get(id)
    ScreenMarks.onWindows(fn)          fn() after every repaint in which a window itself was painted

A mark takes touches only with `touch`; all others go to what lies below. The windows are not painted again for a mark:
what it covers is kept and put back.
]]

local ScreenMarks = {}

local marks, order, kept = {}, {}, {}
local layer = { name = "ScreenMarks", toast = true, invisible = true }
local watching = {}

local function UI() return require("ui/uimanager") end
local function clip(r, bb) return require("apps/kos/dragshape").clip(r, bb:getWidth(), bb:getHeight()) end

local function restore()
    local bb = require("device").screen.bb
    for i = #kept, 1, -1 do
        local k = kept[i]
        if k.screen == bb then bb:blitFrom(k.bb, k.x, k.y, 0, 0, k.w, k.h) end
        k.bb:free()
        kept[i] = nil
    end
end

function layer:paintTo(bb) -- luacheck: ignore 212
    restore()
    for _i, id in ipairs(order) do
        local m = marks[id]
        local r = clip({ x = math.floor(m.x), y = math.floor(m.y), w = math.ceil(m.w) + 1, h = math.ceil(m.h) + 1 }, bb)
        if r then
            local copy = require("ffi/blitbuffer").new(r.w, r.h, bb:getType())
            copy:blitFrom(bb, 0, 0, r.x, r.y, r.w, r.h)
            kept[#kept + 1] = { bb = copy, x = r.x, y = r.y, w = r.w, h = r.h, screen = bb }
            local ok, err = pcall(m.paint, bb, m)
            if not ok then require("logger").warn("ScreenMarks:", id, err) end
        end
    end
end

--- For apps/kos/ui/own.lua: what lies under the marks, kept to be put back.
function layer.keeps() return kept end
layer.lift = restore

function layer:handleEvent(event)
    self.owns_touch = nil
    local ges = event.handler == "onGesture" and event.args and event.args[1]
    local at = ges and (ges.ges == "pan" and ges.start_pos or ges.pos)
    if not at then return false end
    for i = #order, 1, -1 do
        local m = marks[order[i]]
        if m.touch and at.x >= m.x and at.y >= m.y and at.x < m.x + m.w and at.y < m.y + m.h then
            m.touch(ges, at.x - m.x, at.y - m.y)
            self.owns_touch = true -- nothing below it is under the finger; set last: a press on "Confirm" sends a touch of its own through here
            return true
        end
    end
    return false
end

local function indexOf(widget)
    for i, w in ipairs(UI()._window_stack) do if w.widget == widget then return i end end
end

-- Right above the windows, below the thumb area, the taskbar and messages.
local function place()
    local stack = UI()._window_stack
    local at = indexOf(layer)
    if at then table.remove(stack, at) end
    if #stack == 0 then return end
    at = 1
    for i = #stack, 1, -1 do if not stack[i].widget.toast then at = i + 1 break end end
    table.insert(stack, at, { x = 0, y = 0, widget = layer })
end

function ScreenMarks.install()
    if ScreenMarks.installed then return end
    ScreenMarks.installed = true
    local um = UI()
    local repaint = um._repaint
    um._repaint = function(self, ...)
        require("apps/kos/ui/own").settle(self)
        local windows, alone = false, false
        if next(self._dirty) then
            for key in pairs(self._dirty) do alone = alone or rawget(key, "workspace") and true end -- a pane that paints only itself
            -- what a full screen window covers is not painted, however dirty it is
            for i = #self._window_stack, 1, -1 do
                local w = self._window_stack[i].widget
                if self._dirty[w] and not w.toast then windows = true break end
                if w.covers_fullscreen then break end
            end
            -- put back before anything is painted, else a mark would be kept as part of the window
            if (windows or self._dirty[layer]) and indexOf(layer) then
                if windows then place() end -- a new window may have come
                restore()
                self._dirty[layer] = true
            end
        end
        repaint(self, ...)
        if #order == 0 then
            local at = indexOf(layer)
            if at then table.remove(self._window_stack, at) end
        end
        if windows or alone then
            for _i, fn in ipairs(watching) do
                local ok, err = pcall(fn)
                if not ok then require("logger").warn("ScreenMarks:", err) end
            end
        end
    end
end

function ScreenMarks.onWindows(fn) watching[#watching + 1] = fn end

local function redraw(a, b)
    local r = a and b and require("apps/kos/dragshape").union(a, b) or a or b
    ScreenMarks.install()
    if not indexOf(layer) then place() end
    UI()._dirty[layer] = true
    require("apps/kos/ui/own").quietly(UI().setDirty, UI(), nil, "ui", require("ui/geometry"):new{ x = math.max(0, math.floor(r.x)), y = math.max(0, math.floor(r.y)), w = math.ceil(r.w) + 2, h = math.ceil(r.h) + 2 })
end

function ScreenMarks.set(id, m)
    local before = marks[id]
    if not before then order[#order + 1] = id end
    marks[id] = m
    redraw(before, m)
end

function ScreenMarks.clear(id)
    local before = marks[id]
    if not before then return end
    marks[id] = nil
    for i, o in ipairs(order) do if o == id then table.remove(order, i) break end end
    redraw(before)
end

function ScreenMarks.get(id) return marks[id] end

--- Colours, and greys that differ on a screen without colours.
function ScreenMarks.color(name)
    local BB = require("ffi/blitbuffer")
    if require("device").screen:isColorEnabled() then
        return name == "red" and BB.ColorRGB32(0xD0, 0x20, 0x20, 0xFF) or BB.ColorRGB32(0x1A, 0x5F, 0xD0, 0xFF)
    end
    return name == "red" and BB.COLOR_BLACK or BB.COLOR_DARK_GRAY
end

function ScreenMarks.rect(bb, x, y, w, h, color)
    if require("ffi/blitbuffer").isColor8(color) then bb:paintRect(x, y, w, h, color) else bb:paintRectRGB32(x, y, w, h, color) end
end

function ScreenMarks.frame(bb, r, thick, color)
    for _i, e in ipairs(require("apps/kos/dragshape").edges(r, thick)) do ScreenMarks.rect(bb, e.x, e.y, e.w, e.h, color) end
end

--- An arrow like the pointer's (apps/kos/pointer.lua), in another colour.
function ScreenMarks.arrow(bb, x, y, size, color)
    local BB = require("ffi/blitbuffer")
    local edge = math.max(1, math.floor(size / 12))
    for pass = 1, 2 do
        local h = pass == 1 and size or size - edge * 4
        local px, py = pass == 1 and x or x + edge, pass == 1 and y or y + edge * 2
        for i = 0, h - 1 do
            local w = math.floor(i < h * 0.72 and i * 0.95 or (h - i) * 0.5) + 1
            ScreenMarks.rect(bb, px, py + i, w, 1, pass == 1 and BB.COLOR_WHITE or color)
        end
    end
end

local function textWidget(text, size, color, width)
    return require("ui/widget/textwidget"):new{ text = text, face = require("ui/font"):getFace("smallinfofont", size or 14),
        fgcolor = color, max_width = width }
end
ScreenMarks.text = textWidget

return ScreenMarks
