-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Puts something that was written for the whole screen into a window: the open book, and the Text editor.

KOReader's reader and its full-screen InputDialog are entries of UIManager's window stack and stay that way, so all
that talks to them (events, plugins, their own menus) goes on working. What changes is where they appear: the window
(a pane of apps/kos/workspace.lua) paints them in its content area and hands them its touches and keys, while their own
entry in the stack paints nothing (or the wallpaper, when nothing lies below). apps/kos/subscreen.lua tells them how
big they are.

    GuestWindow.open(widget, { app, title, target, close = function(widget) … end })   → pane
        target: addPane options (place, shares, …); default: filling the screen
        close:  asks the widget to close, as its own Close button does; the window goes when the widget is closed

    GuestWindow.book()                    the open book when it is on the whole screen, or nil
    GuestWindow.placeBook(place, opts)    the open book in a window: "float", "left", "right", "bottom", "tile"
    GuestWindow.bookFullScreen()          and back
        The next book opens in the same window, and in the same place next time (setting kos_place_book).

KOReader can have one book open, so there is one book window.
]]

local Geom = require("ui/geometry")
local SubScreen = require("apps/kos/subscreen")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local _ = require("gettext")

local GuestWindow = {}

local reading -- the book's window: { widget = ReaderUI or nil while the next book opens, pane }

local function workspace() return require("apps/kos/workspace") end
local function windows() return require("apps/kos/windows") end

local BOOK = { id = "book", title = _("Book"), no_pair = true, single = true }

local function inStack(widget)
    for i, entry in ipairs(UIManager._window_stack) do
        if entry.widget == widget then return i end
    end
end

-- What the widget's own entry in the window stack does while its window shows it.
local function host(g, rect)
    local w = g.widget
    SubScreen.place(w, rect)
    if g.paint then return end
    g.paint, g.handle, g.covers = w.paintTo, w.handleEvent, w.covers_fullscreen
    w._hosted, w.moved_to = true, g.pane
    w.covers_fullscreen = inStack(w) == 1
    w.paintTo = function(_self, bb, x, y)
        if inStack(w) ~= 1 then return end
        local Style = require("apps/kos/winstyle")
        if Style.enabled() then bb:blitFrom(Style.wallpaper(bb:getWidth(), bb:getHeight()), x, y)
        else bb:paintRect(x, y, bb:getWidth(), bb:getHeight(), require("ffi/blitbuffer").COLOR_GRAY_E) end
    end
    w.handleEvent = function(self, event)
        local name = event.handler
        -- touches and keys come through the window
        if name == "onGesture" or name == "onKeyPress" or name == "onKeyRepeat" or name == "onTextInput" then return false end
        local handled = g.handle(self, event)
        if name == "onCloseWidget" then GuestWindow._closed(g) end
        return handled
    end
end

-- Gives the widget back to the window stack. `quiet`: it is going away, so its size doesn't matter.
local function unhost(g, quiet)
    local w = g.widget
    g.widget = nil
    if not (w and g.paint) then return w end
    g.paint, g.handle = nil, nil
    w._hosted, w.moved_to, w.covers_fullscreen = nil, nil, g.covers
    SubScreen.release(w, quiet)
    return w
end

function GuestWindow._closed(g)
    unhost(g, true)
    -- The reader closes also when another book follows: its window waits for that, or for the file browser.
    if g == reading then g.pane:refresh() return end
    UIManager:nextTick(function() g.pane:close(true) end)
end

-- The content of the window.
local Frame = Widget:extend{ guest = nil }

function Frame:getSize() return self.dimen end

function Frame:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local g = self.guest
    if not (g.widget and g.paint) then return end
    SubScreen.place(g.widget, self.dimen) -- the window may have been moved
    g.paint(g.widget, bb, 0, 0)
end

function Frame:handleEvent(event)
    local g, name = self.guest, event.handler
    if not (g.widget and g.handle) then return false end
    if name == "onGesture" then return g.handle(g.widget, event) end
    if name == "onKeyPress" or name == "onKeyRepeat" or name == "onTextInput" then
        return g.pane.workspace.focused == g.pane and g.handle(g.widget, event)
    end
    return false -- the rest reaches the widget through the window stack
end

local function open(g, app, title, target, close)
    local Windows = windows()
    local ws = workspace():getInstance()
    local params = {
        title = title,
        build = function(pane, width, height)
            g.pane = pane
            local at = g.frame and g.frame.dimen or pane.rect
            g.frame = Frame:new{ guest = g, dimen = Geom:new{ x = at.x, y = at.y, w = width, h = height } }
            if g.widget then SubScreen.outside(host, g, g.frame.dimen) end
            pane.guest = g.widget
            return g.frame
        end,
        -- The widget asks about unsaved text itself.
        confirm_close = function() if g.widget then close(g.widget) else g.pane:close(true) end end,
        on_close = function()
            if g == reading then reading = nil end
            if g.frame then g.frame.guest = {} end
            local w = unhost(g, true)
            if w then UIManager:nextTick(function() if inStack(w) then g.drop(w) end end) end
        end,
    }
    local before = Windows.launching_app
    if app == BOOK and not app.icon_args then
        app.icon_args = { file = require("apps/kos/appicons").file("kos.app.continue") }
    end
    Windows.launching_app = app
    g.pane = ws:addPane(params, target)
    Windows.launching_app = before
    g.pane.guest = g.widget
    if ws.shown and not ws.batch then Windows.toFront(ws) end
    return g.pane
end

function GuestWindow.open(widget, o)
    return SubScreen.outside(function()
        local target = o.target or windows().targetFor(o.app) or { place = "tile", max = true, auto = true }
        local g = { widget = widget, drop = function(w) UIManager:close(w) end }
        if not inStack(widget) then UIManager:show(widget) end
        return open(g, o.app, o.title, target, o.close)
    end)
end

------------------------------------------------------------------------
-- The open book
------------------------------------------------------------------------

local function reader()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local r = ReaderUI and ReaderUI.instance
    return r and r.document and inStack(r) and r or nil
end

local function titleOf(r)
    return r.doc_props and r.doc_props.display_title or r.document.file:match("[^/]+$")
end

function GuestWindow.book()
    local r = reader()
    if r and not r._hosted then return r, titleOf(r) end
end

--- The window of the open book, or nil.
function GuestWindow.bookPane() return reading and reading.pane end

function GuestWindow.placeBook(place, opts)
    return SubScreen.outside(function()
        if reading then return windows().place(reading.pane, place, opts) end
        local r = reader()
        if not r then return end
        local ws = workspace():getInstance()
        local target = { place = place }
        for k, v in pairs(opts or {}) do target[k] = v end
        if target.want then target.shares = require("apps/kos/docklayout").toShares(ws:area(), target.want) end
        reading = { widget = r, drop = function(w) if w.document then w:onHome() end end }
        local pane = open(reading, BOOK, titleOf(r), target, function(w) w:onHome() end)
        pane.float_from = "max"
        return pane
    end)
end

--- The whole screen for the book again, without a window bar; docks beside it stay.
function GuestWindow.bookFullScreen()
    if not (reading and reading.widget) then return end
    return SubScreen.outside(function()
        local g, ws = reading, reading.pane.workspace
        local r = unhost(g)
        g.pane.was_full = true -- the next book opens on the whole screen too
        g.pane.book_stays = true -- it only leaves its window: Home must not open over it
        g.pane:close(true)
        if ws.shown and ws.root then windows().toFront(r) end
        UIManager:setDirty("all", "full")
    end)
end

--- Called before a main widget is shown (apps/kos/subscreen.lua).
function GuestWindow.beforeShow(widget)
    if widget.name ~= "ReaderUI" then -- the file browser: the last book was closed
        if reading and not reading.widget then reading.pane:close(true) end
        return
    end
    UIManager:nextTick(function()
        if not inStack(widget) or not widget.document or widget._hosted then return end
        if reading then
            reading.widget = widget
            local ws = reading.pane.workspace
            if ws.shown then windows().toFront(ws) end
            reading.pane:setTitle(titleOf(widget))
            ws:relayout()
            return
        end
        local saved = G_reader_settings:readSetting("kos_place_book")
        if type(saved) == "table" and saved.place == "full" then return end
        if type(saved) == "table" or G_reader_settings:readSetting("kos_open_as") == "window" then
            local t = windows().targetFor(BOOK)
            GuestWindow.placeBook(t.place, t)
        end
    end)
end

--- Where to put the book, for the window list.
function GuestWindow.bookMenu(after)
    local dialog
    local function button(text, place)
        return { text = text, callback = function()
            UIManager:close(dialog)
            if after then after() end
            GuestWindow.placeBook(place)
        end }
    end
    dialog = require("ui/widget/buttondialog"):new{
        title = select(2, GuestWindow.book()),
        buttons = {
            { button(_("Dock left"), "left"), button(_("Dock bottom"), "bottom"), button(_("Dock right"), "right") },
            { button(_("Float"), "float"), button(_("Beside the others"), "tile") },
        },
    }
    UIManager:show(dialog)
end

return GuestWindow
