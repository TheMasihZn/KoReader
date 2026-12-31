-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Dock: no UI element is hidden under another (ARCHITECTURE.md, principle 6).

KOReader draws its virtual keyboard, and the input dialog that types into it, on top of the
screen: the book or file list underneath is covered. The dock gives them their own space instead:

    ┌──────────────────────┐ 0
    │ content              │  everything else, laid out again in this smaller area
    ├──────────────────────┤ content.h
    │ input dialog         │  the dialog the keyboard types into (if any, not fullscreen)
    ├──────────────────────┤
    │ keyboard             │
    └──────────────────────┘ screen height

How: the screen's viewport shrinks to the content area (so every other widget sees a smaller
screen, exactly as on a window resize, and is told so with the same events), and the docked
widgets paint into their strips of the full buffer. When the keyboard closes, the viewport is
restored and the content is laid out at full size again.

Where it is on: Android with a non-e-ink screen in upright rotation (every refresh there pushes
the whole buffer, so the strips need no refresh of their own). Elsewhere, or with
G_reader_settings "dock_keyboard" = false, KOReader keeps its classic overlay.

`Dock.plan` is pure and tested on a desktop Lua (tools/corridor/test.lua).
@module ui.dock
]]

-- KOReader's logger at runtime; a silent stand-in when the pure part is tested on a desktop Lua
local has_logger, logger = pcall(require, "logger")
if not has_logger then logger = { info = function() end } end

local Dock = {}

--- Smallest share of the screen the content keeps when a dialog gets a strip of its own.
Dock.MIN_CONTENT = 0.25

--- Pure: the three rectangles, top to bottom, that never intersect and fill the screen.
-- The keyboard always gets its strip. The dialog gets one only if the content keeps at least
-- MIN_CONTENT of the height; otherwise dialog.h = 0 and the dialog is a window of the content
-- area (KOReader already sizes it for the space above the keyboard), so it can't reach under it.
function Dock.plan(w, h, keyboard_h, dialog_h)
    keyboard_h = math.max(0, math.min(keyboard_h or 0, h))
    dialog_h = math.max(0, dialog_h or 0)
    if h - keyboard_h - dialog_h < math.ceil(h * Dock.MIN_CONTENT) then dialog_h = 0 end
    local content_h = h - keyboard_h - dialog_h
    return {
        content = { x = 0, y = 0, w = w, h = content_h },
        dialog = { x = 0, y = content_h, w = w, h = dialog_h },
        keyboard = { x = 0, y = content_h + dialog_h, w = w, h = keyboard_h },
    }
end

--- Pure: do two rectangles share any pixel?
function Dock.intersects(a, b)
    return a.w > 0 and a.h > 0 and b.w > 0 and b.h > 0
        and a.x < b.x + b.w and b.x < a.x + a.w
        and a.y < b.y + b.h and b.y < a.y + a.h
end

-- Runtime -------------------------------------------------------------------

local state -- { keyboard, dialog, plan, w, h, dialog_dimen } while docked

function Dock.isDocked(widget)
    return state ~= nil and (widget == state.keyboard or (widget ~= nil and widget == state.dialog))
end

--- Width and height of the screen as if no keyboard were docked: a keyboard made now is laid out for it.
function Dock.size()
    if state then return state.w, state.h end
    local Screen = require("device").screen
    return Screen:getWidth(), Screen:getHeight()
end

local function supported(Device, Screen)
    if G_reader_settings and G_reader_settings:isFalse("dock_keyboard") then return false end
    if not (Device:isAndroid() and not Device:hasEinkScreen()) then return false end
    if Screen:getRotationMode() ~= 0 then return false end
    local vp = Screen.viewport
    -- someone else's viewport (e.g. a status bar offset): leave it alone. Our own bottom reserve
    -- (Dock.setReserve) is not foreign: the keyboard then docks right above it.
    return vp == nil or (vp.x == 0 and vp.y == 0 and vp.w == Screen.full_bb:getWidth()
        and vp.h == Screen.full_bb:getHeight() - (Dock.reserved_bottom or 0))
end

--- Pure: the content rectangle and the reserved strip for a screen of w x h with `reserve` px kept
-- at the bottom. They never intersect and fill the screen.
function Dock.reservePlan(w, h, reserve)
    reserve = math.max(0, math.min(math.floor(reserve or 0), h))
    return { content = { x = 0, y = 0, w = w, h = h - reserve }, strip = { x = 0, y = h - reserve, w = w, h = reserve } }
end

local function applyReserve(Screen, reserve)
    local Geom = require("ui/geometry")
    local bb = Screen.full_bb or Screen.bb -- full_bb exists only once a viewport was set
    local plan = Dock.reservePlan(bb:getWidth(), bb:getHeight(), reserve)
    Screen:setViewport(Geom:new(plan.content))
    return plan
end

-- Tell every window except the docked ones that the screen now has `size`
-- (the same events Android's window resize sends).
local held -- while Dock.once settles the strips: the caller lays everything out itself, one time
local function relayoutOthers(size, skip)
    if held then return end
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    for _, window in ipairs(UIManager._window_stack) do
        local widget = window.widget
        if widget ~= skip.keyboard and widget ~= skip.dialog then
            widget:handleEvent(Event:new("SetDimensions", size))
            widget:handleEvent(Event:new("ScreenResize", size))
            widget:handleEvent(Event:new("RedrawCurrentPage"))
        end
    end
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    if FileManager and FileManager.instance then
        FileManager.instance:relayout()
    end
    UIManager:setDirty("all", "full")
end

function Dock.attach(keyboard)
    local Device = require("device")
    local Geom = require("ui/geometry")
    local Screen = Device.screen
    if state or not (keyboard and keyboard.visible and keyboard.dimen) then return end
    -- A floating keyboard, or one in the window layout manager's slot, is placed by apps/kos/kbdplace.
    local ok_kp, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if ok_kp and KbdPlace.overlays() then return end
    if not supported(Device, Screen) then
        logger.info("Dock: not here (setting off, e-ink, rotated or a foreign viewport): keyboard overlays")
        return
    end

    local w, h = Screen:getWidth(), Screen:getHeight()
    local dialog = keyboard.inputbox and keyboard.inputbox.parent
    if not (dialog and dialog.dialog_frame and dialog[1] and not dialog.in_window) then
        dialog = nil
    end
    local dialog_h = dialog and not dialog.fullscreen and dialog.dialog_frame:getSize().h or 0
    local plan = Dock.plan(w, h, keyboard.dimen.h, dialog_h)
    if plan.content.h <= 0 then -- a keyboard as tall as the screen: keep the classic overlay
        logger.info("Dock: keyboard", keyboard.dimen.h, "leaves no space on a screen of", h)
        return
    end
    local title = dialog and dialog.title or "?"
    if dialog and not dialog.fullscreen and plan.dialog.h == 0 then
        logger.info("Dock: dialog", title, dialog_h, "px is too tall for a strip: it stays in the area above the keyboard")
    end

    state = { keyboard = keyboard, dialog = dialog, plan = plan, w = w, h = h }
    Screen:setViewport(Geom:new(plan.content))

    -- Docked widgets paint into their strips of the full buffer.
    keyboard[1].dimen = Geom:new{ w = w, h = h }
    local keyboard_paint = keyboard.paintTo -- the class method (instances have none of their own)
    keyboard.paintTo = function(self, _, x, y)
        return keyboard_paint(self, Screen.full_bb, x, y)
    end
    if dialog and plan.dialog.h == 0 then
        -- It is laid out above the keyboard already. Telling it of the new size would make it close this
        -- keyboard and open another, and the one that is seen would type into a field that is gone.
        state.dialog_dimen = dialog[1].dimen
        dialog[1].dimen = Geom:new{ w = w, h = plan.content.h }
    elseif dialog then
        state.dialog_dimen = dialog[1].dimen
        dialog[1].dimen = Geom:new{ w = w, h = plan.dialog.h }
        local dialog_paint = dialog.paintTo
        dialog.paintTo = function(self, _, x, _y)
            return dialog_paint(self, Screen.full_bb, x, plan.dialog.y)
        end
    end
    logger.info(string.format("Dock: keyboard %d px, dialog %d px%s, content %dx%d",
        plan.keyboard.h, plan.dialog.h, plan.dialog.h > 0 and "" or " (none, too tall or fullscreen)", w, plan.content.h))
    relayoutOthers(Screen:getSize(), state)
end

--- Another keyboard of the same height takes the place of the docked one: nothing has to be laid out again.
-- True when it did.
function Dock.adopt(from, to)
    if not (state and state.keyboard == from and not state.dialog and to.dimen and from.dimen and to.dimen.h == from.dimen.h) then return false end
    local class_paint = getmetatable(to).__index.paintTo
    from.paintTo, state.keyboard = nil, to
    to[1].dimen = require("ui/geometry"):new{ w = state.w, h = state.h }
    to.paintTo = function(self, _, x, y) return class_paint(self, require("device").screen.full_bb, x, y) end
    return true
end

function Dock.release()
    if not state then return end
    local Device = require("device")
    local Geom = require("ui/geometry")
    local Screen = Device.screen
    local s = state
    state = nil
    s.keyboard.paintTo = nil
    if s.dialog then
        s.dialog.paintTo = nil
        if s.dialog_dimen then s.dialog[1].dimen = s.dialog_dimen end
    end
    if Screen.full_bb then
        Screen:setViewport(Geom:new{ x = 0, y = 0, w = s.w, h = s.h })
    end
    logger.info("Dock: released, content back to", s.w, "x", s.h)
    relayoutOthers(Screen:getSize(), s)
end

--- Keeps a strip of `h` px along the bottom of the screen for a widget that paints there itself
-- (the voice wave); everything else lays out again above it, and a keyboard docks above it.
-- 0 gives the strip back. Returns the strip's rectangle (in full-screen pixels), or nil where
-- the dock does not work (e-ink, rotated, a foreign viewport).
function Dock.setReserve(h)
    local Device = require("device")
    local UIManager = require("ui/uimanager")
    local Screen = Device.screen
    h = math.max(0, math.floor(h or 0))
    local bb = Screen.full_bb or Screen.bb -- full_bb exists only once a viewport was set
    if not bb then return nil end
    local current = Dock.reserved_bottom or 0
    if h == current then
        return Dock.reservePlan(bb:getWidth(), bb:getHeight(), h).strip
    end
    local keyboard = state and state.keyboard
    if keyboard then Dock.release() end -- undock first: its viewport would look foreign
    if h > 0 and not supported(Device, Screen) then
        local vp = Screen.viewport
        logger.info("Dock: no reserve here (setting off, e-ink, rotated or a foreign viewport): rotation",
            Screen:getRotationMode(), "viewport", vp and string.format("%d,%d %dx%d", vp.x, vp.y, vp.w, vp.h),
            "buffer", bb:getWidth(), "x", bb:getHeight(), "reserved", Dock.reserved_bottom)
        if keyboard then UIManager:nextTick(function() Dock.attach(keyboard) end) end
        return nil
    end
    Dock.reserved_bottom = h
    local plan = applyReserve(Screen, h)
    logger.info("Dock: reserve", h, "px at the bottom, content", plan.content.w, "x", plan.content.h)
    relayoutOthers(Screen:getSize(), {})
    if keyboard then UIManager:nextTick(function() Dock.attach(keyboard) end) end
    return plan.strip
end

--- The reserved bottom strip in full-screen pixels (h = 0 when there is none).
function Dock.reserveRect()
    local Screen = require("device").screen
    local bb = Screen.full_bb or Screen.bb
    return Dock.reservePlan(bb:getWidth(), bb:getHeight(), Dock.reserved_bottom or 0).strip
end

--- Plan again (the keyboard changed height, the dialog was rebuilt).
function Dock.replan()
    if not state then return end
    local keyboard = state.keyboard
    Dock.release()
    Dock.attach(keyboard)
end

--- Other sizes for everything (zoom, padding, density): the strip at the bottom, the docked keyboard and its dialog take their
-- new heights at once, and the caller then lays out the rest one time (all but Dock.isDocked), not once for each of them.
-- Dock.strip, when there is one, measures the strip at the bottom anew (the voice wave's, with the taskbar).
function Dock.once()
    local keyboard = state and state.keyboard
    held = true
    local ok, err = pcall(function()
        if keyboard then Dock.release() end
        if Dock.strip then Dock.strip() end
        if not keyboard then return end
        local Event = require("ui/event")
        local size = require("device").screen:getSize()
        for _i, widget in ipairs{ keyboard.inputbox and keyboard.inputbox.parent or keyboard, keyboard } do
            widget:handleEvent(Event:new("SetDimensions", size))
            widget:handleEvent(Event:new("ScreenResize", size))
        end
        Dock.attachVisible() -- the dialog may have opened another keyboard
    end)
    held = nil
    if not ok then logger.warn("Dock: once", err) end
end

--- Hooks the keyboard, the input dialog and screen resizes. Call once the UI is up.
function Dock.install()
    if Dock.installed then return end
    Dock.installed = true
    logger.info("Dock: installed")
    local UIManager = require("ui/uimanager")
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    local InputDialog = require("ui/widget/inputdialog")
    local Device = require("device")

    -- Sizes follow the shorter side of the screen. A docked keyboard makes a wide screen lower than it is wide: letters
    -- and buttons must not get smaller with it.
    local bySize = Device.screen.scaleBySize
    Device.screen.scaleBySize = function(self, px)
        if not state then return bySize(self, px) end
        return bySize(setmetatable({ -- all else is the real screen's: apps/kos/scaling.lua reads more than its size
            getWidth = function() return state.w end, getHeight = function() return state.h end }, { __index = self }), px)
    end

    local onShow = VirtualKeyboard.onShow
    VirtualKeyboard.onShow = function(self, ...)
        local r = onShow(self, ...)
        UIManager:nextTick(function() Dock.attach(self) end)
        return r
    end
    local onCloseWidget = VirtualKeyboard.onCloseWidget
    VirtualKeyboard.onCloseWidget = function(self, ...)
        if state and state.keyboard == self then Dock.release() end
        return onCloseWidget(self, ...)
    end
    -- A new layer (shift, symbols, another layout) rebuilds the keyboard at the viewport's size:
    -- put it back at the bottom of the full screen; plan again only if its height changed.
    local initLayer = VirtualKeyboard.initLayer
    VirtualKeyboard.initLayer = function(self, ...)
        local r = initLayer(self, ...)
        if state and state.keyboard == self then
            local Geom = require("ui/geometry")
            self[1].dimen = Geom:new{ w = state.w, h = state.h }
            if self.dimen.h ~= state.plan.keyboard.h then
                UIManager:nextTick(Dock.replan)
            end
        end
        return r
    end
    -- The dialog rebuilds itself for a keyboard of another height: undock, let it, dock again.
    local heightChanged = InputDialog.onKeyboardHeightChanged
    if heightChanged then
        InputDialog.onKeyboardHeightChanged = function(self, ...)
            local keyboard = state and state.dialog == self and state.keyboard
            if keyboard then Dock.release() end
            local r = heightChanged(self, ...)
            if keyboard then UIManager:nextTick(function() Dock.attach(keyboard) end) end
            return r
        end
    end
    -- A real window resize (fold, split screen) replaces the buffer: undock first.
    local Screen = Device.screen
    -- A keyboard that is already open (shown before this hook existed, or kept open across a
    -- resize) is docked as found.
    local function isKeyboard(widget)
        local mt = getmetatable(widget)
        while mt do
            if mt == VirtualKeyboard then return true end
            mt = getmetatable(mt)
        end
        return false
    end
    local function attachVisible()
        for _, window in ipairs(UIManager._window_stack) do
            if isKeyboard(window.widget) and window.widget.visible then
                Dock.attach(window.widget)
                return
            end
        end
    end
    local resize = Screen.resize
    if resize then
        Screen.resize = function(self, ...)
            Dock.release()
            local r = resize(self, ...)
            -- the new buffer comes with a full-size viewport: keep the bottom reserve (the
            -- window manager's own resize events then lay everything out in what is left)
            if (Dock.reserved_bottom or 0) > 0 and (self.full_bb or self.bb) then applyReserve(self, Dock.reserved_bottom) end
            UIManager:nextTick(attachVisible)
            return r
        end
    end
    Dock.attachVisible = attachVisible
    UIManager:nextTick(attachVisible)
end

return Dock
