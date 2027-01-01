-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A part of the screen that a widget takes for the whole screen.

KOReader's reader and file browser ask the Screen how big it is and draw from its corner. Beside a docked window
they must not: their pages would continue underneath it. `place` gives such a widget a rectangle instead:

    SubScreen.place(reader, rect)    it is told its new size, draws inside the rectangle, and gets touches measured
                                     from the rectangle's corner; menus and dialogs it opens from a touch stay in it too
    SubScreen.release(reader)        the whole screen again
    SubScreen.run(w, h, fn, …)       calls fn while Screen reports w x h (sizes of texts and icons don't change)
    SubScreen.outside(fn, …)         calls fn with the real screen, whoever called

apps/kos/workspace.lua does the placing.
]]

local SubScreen = {}

local scope -- { w, h, rect } while something runs inside a part of the screen
local telling = false -- our own size events, which a placed widget must hear

local function finish(before, ok, ...)
    scope = before
    if not ok then error((...), 0) end
    return ...
end

local function call(new_scope, fn, ...)
    local before = scope
    scope = new_scope
    return finish(before, pcall(fn, ...))
end

--- Pure: a gesture as the part of the screen at `rect` sees it, or nil when it is outside.
function SubScreen.translate(ges, rect)
    local p = ges.pos
    if p and (p.x < rect.x or p.y < rect.y or p.x >= rect.x + rect.w or p.y >= rect.y + rect.h) then return nil end
    local out = setmetatable({}, getmetatable(ges))
    for k, v in pairs(ges) do out[k] = v end
    for _, key in ipairs{ "pos", "start_pos", "end_pos" } do
        if ges[key] then
            local q = setmetatable({}, getmetatable(ges[key]))
            for k, v in pairs(ges[key]) do q[k] = v end
            q.x, q.y = q.x - rect.x, q.y - rect.y
            out[key] = q
        end
    end
    return out
end

--- The reader or the file browser.
function SubScreen.isMain(widget)
    return widget.name == "ReaderUI" or widget.file_chooser ~= nil and widget.covers_fullscreen == true
end

local tell

local function install()
    if SubScreen.installed then return end
    SubScreen.installed = true
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local getWidth, getHeight, getSize, scaleBySize = Screen.getWidth, Screen.getHeight, Screen.getSize, Screen.scaleBySize
    Screen.getWidth = function(s) return scope and scope.w or getWidth(s) end
    Screen.getHeight = function(s) return scope and scope.h or getHeight(s) end
    Screen.getSize = function(s)
        local size = getSize(s)
        if scope then size.w, size.h = scope.w, scope.h end
        return size
    end
    Screen.scaleBySize = function(s, px) return call(nil, scaleBySize, s, px) end

    -- What is refreshed in a part of the screen is measured from its corner: refresh the whole part.
    local setDirty = UIManager.setDirty
    UIManager.setDirty = function(um, widget, mode, region, dither, ...)
        local rect = type(widget) == "table" and rawget(widget, "_sub_rect") or scope and scope.rect
        if rect then
            if type(mode) == "function" then
                local ask = mode
                mode = function()
                    local m, r, d = ask()
                    return m, r and rect:copy(), d
                end
            elseif region then
                region = rect:copy()
            end
        end
        return setDirty(um, widget, mode, region, dither, ...)
    end

    -- Menus and dialogs made for a part of the screen are shown there.
    local show = UIManager.show
    UIManager.show = function(um, widget, ...)
        if type(widget) == "table" then
            if scope and SubScreen.isMain(widget) then -- made from inside a part, but it is for the whole screen
                local result = call(nil, show, um, widget, ...)
                call(nil, tell, widget)
                if SubScreen.before_show then call(nil, SubScreen.before_show, widget) end
                return result
            end
            if scope and scope.rect and not widget.is_whole_screen then
                SubScreen.place(widget, scope.rect, true)
            elseif rawget(widget, "_sub_popup") then
                SubScreen.release(widget, true)
            end
            if SubScreen.before_show then SubScreen.before_show(widget) end
        end
        return call(nil, show, um, widget, ...)
    end

    -- The keyboard belongs to the whole screen.
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    VirtualKeyboard.is_whole_screen = true
    for _, name in ipairs{ "init", "onScreenResize", "initLayer" } do
        local method = VirtualKeyboard[name]
        if method then VirtualKeyboard[name] = function(...) return call(nil, method, ...) end end
    end
end

local spare
--- One buffer, shared: painting never nests.
function SubScreen.buffer(w, h, bb_type)
    if spare and (spare:getWidth() ~= w or spare:getHeight() ~= h or spare:getType() ~= bb_type) then
        spare:free()
        spare = nil
    end
    spare = spare or require("ffi/blitbuffer").new(w, h, bb_type)
    return spare
end

function SubScreen.run(w, h, fn, ...)
    install()
    return call({ w = w, h = h }, fn, ...)
end

function SubScreen.outside(fn, ...)
    return call(nil, fn, ...)
end

--- The part of the screen that is being painted or touched right now, or nil: the whole one.
function SubScreen.where() return scope and scope.rect end

--- The rectangle a widget was given, or nil.
function SubScreen.rectOf(widget)
    return rawget(widget, "_sub_rect")
end

-- Tells a widget the size it now has.
function tell(widget)
    local Event = require("ui/event")
    local size = require("device").screen:getSize()
    telling = true
    local ok, err = pcall(function()
        widget:handleEvent(Event:new("SetDimensions", size))
        widget:handleEvent(Event:new("ScreenResize", size))
        widget:handleEvent(Event:new("RedrawCurrentPage"))
        if widget.file_chooser and widget.reinit then widget:reinit(widget.path, widget.focused_file) end
    end)
    telling = false
    if not ok then require("logger").err("SubScreen: resizing failed:", err) end
end

--- @param quiet true: the widget was already made for this size (a menu or dialog)
function SubScreen.place(widget, rect, quiet)
    install()
    local Geom = require("ui/geometry")
    local old = rawget(widget, "_sub_rect")
    rect = Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = rect.h }
    if old and old.x == rect.x and old.y == rect.y and old.w == rect.w and old.h == rect.h then return end
    widget._sub_rect = rect
    widget._sub_popup = quiet or nil
    if not old then
        local saved = {}
        for _, name in ipairs{ "paintTo", "handleEvent", "reinit", "init" } do saved[name] = rawget(widget, name) or false end
        widget._sub_saved = saved
        local paintTo, handleEvent, reinit = widget.paintTo, widget.handleEvent, widget.reinit
        local function inside(fn, ...)
            local r = widget._sub_rect
            return call({ w = r.w, h = r.h, rect = r }, fn, ...)
        end
        widget.paintTo = function(self, bb, x, y, ...)
            local r = self._sub_rect
            -- the screen may have become smaller since
            local w, h = math.min(r.w, bb:getWidth() - r.x), math.min(r.h, bb:getHeight() - r.y)
            if w <= 0 or h <= 0 then return end
            -- On a buffer of its own: a full-width fill on bb:viewport(…) runs on into the pixels beside it.
            local part = SubScreen.buffer(r.w, r.h, bb:getType())
            part:blitFrom(bb, 0, 0, r.x, r.y, w, h) -- menus and dialogs leave some of it as it was
            inside(paintTo, self, part, x, y, ...)
            bb:blitFrom(part, r.x, r.y, 0, 0, w, h)
        end
        widget.handleEvent = function(self, event)
            local name = event.handler
            if telling then return inside(handleEvent, self, event) end
            if name == "onGesture" and event.args and event.args[1] then
                local ges = SubScreen.translate(event.args[1], self._sub_rect)
                if not ges then return false end
                return inside(handleEvent, self, require("ui/event"):new("Gesture", ges))
            end
            -- The screen's size is not this widget's: the workspace gives it a new rectangle.
            if name == "onSetDimensions" or name == "onScreenResize" then return false end
            -- In a window (apps/kos/guestwindow.lua) all it opens stays there.
            if self._hosted and name ~= "onCloseWidget" then return inside(handleEvent, self, event) end
            return call(nil, handleEvent, self, event)
        end
        -- A dialog lays itself out again for other reasons than its size, such as the keyboard.
        local init = widget.init
        if reinit then widget.reinit = function(...) return inside(reinit, ...) end end
        if init then widget.init = function(...) return inside(init, ...) end end
    end
    if not quiet and not (old and old.w == rect.w and old.h == rect.h) then
        call({ w = rect.w, h = rect.h, rect = rect }, tell, widget)
    end
end

function SubScreen.release(widget, quiet)
    if not rawget(widget, "_sub_rect") then return end
    for name, method in pairs(widget._sub_saved) do widget[name] = method or nil end
    widget._sub_rect, widget._sub_saved, widget._sub_popup = nil, nil, nil
    if not quiet then call(nil, tell, widget) end
end

return SubScreen
