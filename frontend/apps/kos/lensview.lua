-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
LensView: shows what UniOS's own keyboard covers, bent into the free space (apps/kos/lens.lua).

It sits between the windows and the screen. The windows paint their full picture as always. Just
before the keyboard paints itself, the covered part of that picture is copied away, bent, and drawn
into the space between the halves (split) or around the keyboard (floating). A strip above a split
keyboard takes part, so that the picture and a pointer run into the gap without a break. Before the next painting
under the keyboard the untouched picture is put back, so windows that repaint only a part of
themselves never see anything bent. Touches in the bent area are sent on with the place in the
untouched picture, past the keyboard.

    LensView.install()          once, when the UI is up
    LensView.toScreen(x, y)     where a place of the untouched picture is seen (for the pointer)
    LensView.toSource(x, y)     the place in the untouched picture under a place on the screen
    LensView.active()           the mapping in use, or nil

    LensView.takes(rect)        can what changes there, under the keyboard, be shown without painting the keyboard and other windows again?
    LensView.take(copy)         does it: copy(clean, x, y) puts the changed pixels into the untouched picture, whose corner is x, y on the screen

Setting keyboard_lens (off by default: masih, 2027-01-01, "where the keyboard has no key it must stay transparent", and the small picture needs
that very place). On or off, what lies behind the keys is blurred (apps/kos/keyblur.lua). Setting keyboard_lens_bent (default off): a floating keyboard bends what is
around it, like a lens, instead of showing what it covers straight and small beside it. A window with flows_around = true lays itself out around the
keyboard and is not bent.
]]

local Lens = require("apps/kos/lens")
local LensWarp = require("apps/kos/lenswarp")

local LensView = { map = nil, plan = nil, clean = nil, bent = false }

local function uiManager() return require("ui/uimanager") end

function LensView.enabled()
    return G_reader_settings:isTrue("keyboard_lens")
end

--- The part of the screen whose untouched page is kept, when it fits the keyboard as it stands now, or nil.
local placeKey
function LensView.covers(keyboard)
    return LensView.clean and LensView.map and placeKey(keyboard) == LensView.key and LensView.map.source or nil
end

function LensView.setEnabled(on)
    G_reader_settings:saveSetting("keyboard_lens", on and true or false)
    require("apps/kos/kbdplace").relayout() -- the keys stand on paper or on glass
end

function LensView.bends()
    return G_reader_settings:isTrue("keyboard_lens_bent")
end

function LensView.setBends(on)
    G_reader_settings:saveSetting("keyboard_lens_bent", on and true or false)
    uiManager():setDirty("all", "ui")
end

local function indexOf(widget)
    for i, w in ipairs(uiManager()._window_stack) do if w.widget == widget then return i end end
end

-- Does a window of the workspace lie under the keyboard?
local function windowBelow(workspace, r)
    for _, pane in ipairs(workspace) do
        if pane.rect and require("apps/kos/overlap").touch(pane.rect, r) then return true end
    end
    return false
end

-- The window that fills the screen under the keyboard says whether it makes room by itself. A window over it that the
-- keyboard covers does not: only the page itself makes room.
local function flowsBelow(keyboard)
    local stack = uiManager()._window_stack
    for i = (indexOf(keyboard) or 1) - 1, 1, -1 do
        local w = stack[i].widget
        if w.flows_around or w.focused and w.focused.flows_around then return true end -- (focused: in the workspace)
        if w.covers_fullscreen then return false end
        if w.allPanes and keyboard.placement_rect and windowBelow(w, keyboard.placement_rect) then return false end
    end
    return false
end

-- Pixels can be reached directly: 32 bit colour or 8 bit grey, not turned. An inverted page (the dark look)
-- is fine too, as long as the copy is inverted as well: pixels are moved as they are.
local function usable(bb)
    local Blitbuffer = require("ffi/blitbuffer")
    local t = bb:getType()
    if bb:getRotation() ~= 0 then return nil end
    if t == Blitbuffer.TYPE_BBRGB32 then return "uint32_t*", 4 end
    if t == Blitbuffer.TYPE_BB8 then return "uint8_t*", 1 end
end

local function pixels(bb)
    local ffi = require("ffi")
    local ctype, bytes = usable(bb)
    return { p = ffi.cast(ctype, bb.data), stride = tonumber(bb.stride) / bytes }, bytes == 1
end

function LensView.active()
    if not LensView.map then return nil end
    local place = require("apps/kos/kbdplace").get()
    return place.visible and LensView.map or nil
end

local function free()
    if LensView.clean then LensView.clean:free() end
    LensView.map, LensView.plan, LensView.clean, LensView.key, LensView.full_key, LensView.bent = nil, nil, nil, nil, nil, false
end

-- The dialog one is typing into stays straight.
local function dialogRect(keyboard)
    local dialog = keyboard.inputbox and keyboard.inputbox.parent
    local d = dialog and not dialog.fullscreen and dialog.dialog_frame and dialog.dialog_frame.dimen
    return d and d.x and { x = d.x, y = d.y, w = d.w, h = d.h } or nil
end

-- A keyboard that floats over the dialog one types into pushes it aside (apps/kos/overlap.lua: neither
-- may lie on the other). While the keyboard is being dragged the dialog waits.
local function makeRoomForDialog(keyboard)
    local k, d = keyboard.placement_rect, dialogRect(keyboard)
    local movable = d and keyboard.inputbox.parent.movable
    if not (k and movable and movable.setMovedOffset) or keyboard.float_live or keyboard.gap_rect
        or not require("apps/kos/kbdplace").overlays() then return end
    local Overlap = require("apps/kos/overlap")
    if not Overlap.touch(k, d) then return end
    local Screen = require("device").screen
    local placed = Overlap.solve({
        { id = "keyboard", x = k.x, y = k.y, w = k.w, h = k.h, priority = 1 },
        { id = "dialog", x = d.x, y = d.y, w = d.w, h = d.h, priority = 2 },
    }, { x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    local to = placed[2]
    if not to then return end -- no room anywhere: it stays where it is, under the keyboard
    local offset = movable:getMovedOffset()
    movable:setMovedOffset{ x = offset.x + to.x - d.x, y = offset.y + to.y - d.y }
    uiManager():setDirty("all", "ui")
end

-- Where the keyboard is, as one text: another text means the mapping has to be prepared again.
placeKey = function(keyboard)
    local place = require("apps/kos/kbdplace").get()
    local r, g = keyboard.placement_rect, place.gap or {}
    if not (r and place.visible) then return nil end
    -- What else lies in the gap: widget:covers() gives rectangles; a widget without it fills the gap.
    local covered = {}
    if keyboard.gap_widget and place.gap then
        covered = keyboard.gap_widget.covers and keyboard.gap_widget:covers() or { place.gap }
    end
    local parts = { place.mode, tostring(place.see_through), place.seam or 0, r.x, r.y, r.w, r.h, g.x or 0, g.y or 0, g.w or 0, g.h or 0, tostring(keyboard.float_live ~= nil) }
    local halves = place.halves and { place.halves.left, place.halves.right }
    for _, k in ipairs(halves or {}) do for _, v in ipairs{ k.x, k.y, k.w, k.h } do parts[#parts + 1] = v end end
    local keep = dialogRect(keyboard)
    for _, list in ipairs{ covered, { keep } } do
        for _, c in ipairs(list) do
            for _, v in ipairs{ c.x, c.y, c.w, c.h } do parts[#parts + 1] = v end
        end
    end
    return table.concat(parts, ","), place, r, covered, { keep }
end

-- The mapping for the keyboard as it stands now; prepared again only when that changed.
local function prepare(keyboard, bb)
    local key, place, r, covered, keep = placeKey(keyboard)
    if not (key and LensView.enabled() and usable(bb)) or flowsBelow(keyboard) then free() return false end
    local w, h = bb:getWidth(), bb:getHeight()
    local bent = LensView.bends() and (place.mode == "floating" or place.mode == "reach")
    local full_key = table.concat({ key, tostring(bent), w, h, bb:getType(), bb:getInverse() }, ",")
    if full_key == LensView.full_key then return LensView.map ~= nil end
    free()
    LensView.key, LensView.full_key = key, full_key
    -- the rows under a split or reach keyboard hold the window's bar: they stay straight
    local low = h
    if place.mode == "split" or place.mode == "reach" then low = math.min(h, r.y + r.h)
    elseif place.mode == "apart" then low = h - require("apps/kos/kbdplace").lift() end
    local map = Lens.forKeyboard({ mode = place.mode, visible = true, rect = r, gap = place.gap, see_through = place.see_through, smooth = bent, seam = place.seam, halves = place.halves and { place.halves.left, place.halves.right } },
        { x = 0, y = 0, w = w, h = low }, covered, keep)
    if not map then return false end
    local s = map.source
    if s.x < 0 or s.y < 0 or s.x + s.w > w or s.y + s.h > h then return false end
    LensView.map = map
    LensView.plan = LensWarp.new(map, w, h, keyboard.float_live ~= nil) -- quicker while it is dragged
    LensView.clean = require("ffi/blitbuffer").new(s.w, s.h, bb:getType())
    LensView.clean:setInverse(bb:getInverse())
    return true
end

-- Will this round paint something under the keyboard? (the same walk as UIManager:_repaint)
local function paintsBelow(keyboard)
    local UIManager = uiManager()
    local stack, at = UIManager._window_stack, indexOf(keyboard)
    if not at then return false end
    local start = 1
    for i = #stack, 1, -1 do if stack[i].widget.covers_fullscreen then start = i break end end
    if at < start then return false end
    for i = start, at - 1 do if UIManager._dirty[stack[i].widget] then return true end end
    return false
end

local function restore()
    local Screen = require("device").screen
    local s = LensView.map.source
    if s.x + s.w <= Screen.bb:getWidth() and s.y + s.h <= Screen.bb:getHeight() then
        Screen.bb:blitFrom(LensView.clean, s.x, s.y, 0, 0, s.w, s.h)
    end
    LensView.bent = false
end

-- Draws the small picture from the untouched one. What was not free stays: the keys, and the own keys between the halves.
local function draw(bb, glass)
    local dst, bw = pixels(bb)
    LensView.plan:draw(dst, (pixels(LensView.clean)), bw)
    local m, white = LensView.map, require("ffi/blitbuffer").COLOR_WHITE
    if m.kind ~= "strip" or glass then return end
    for i = 0, math.ceil(m.n) - 1 do -- beside the narrowing picture: the keyboard's ground, not the page once more
        local free = m:_free(m.band.y + i + 0.5)[1]
        local l, r = math.floor(free[1]), math.ceil(free[2])
        if l > m.band.x then bb:paintRect(m.band.x, m.band.y + i, l - m.band.x, 1, white) end
        if r < m.band.x + m.band.w then bb:paintRect(r, m.band.y + i, m.band.x + m.band.w - r, 1, white) end
    end
end

--- Just before the keyboard paints itself. When the bent picture is still on the screen, only the
-- keyboard itself is painted again and there is nothing to do.
function LensView.beforeKeyboard(keyboard, bb)
    local d = dialogRect(keyboard) -- a dialog that just opened has a place only now that it was painted
    if d and keyboard.placement_rect and not keyboard.float_live and require("apps/kos/overlap").touch(keyboard.placement_rect, d) then
        uiManager():nextTick(function() if keyboard.visible then makeRoomForDialog(keyboard) end end)
    end
    if LensView.bent then
        if keyboard.glass and not require("apps/kos/bendkeys").pulling(keyboard) then -- the page is seen between the keys: back to it, and the small picture once more
            restore()
            draw(bb, true)
            LensView.bent = true
        end
        return
    end
    if not prepare(keyboard, bb) then return end
    local s = LensView.map.source
    LensView.clean:blitFrom(bb, 0, 0, s.x, s.y, s.w, s.h)
    draw(bb, keyboard.glass)
    if keyboard.glass then -- what is behind the keys is blurred
    elseif LensView.map.kind == "hole" or LensView.map.kind == "gap" and LensView.map.shape then -- what was here is beside the keyboard now, not behind its keys too
        local k = LensView.map.shape
        bb:paintRect(k.x, k.y, k.w, k.h, require("ffi/blitbuffer").COLOR_WHITE)
    elseif LensView.map.kind == "pair" then
        for _, half in ipairs{ LensView.map.one, LensView.map.two } do
            local k = half.shape
            bb:paintRect(k.x, k.y, k.w, k.h, require("ffi/blitbuffer").COLOR_WHITE)
        end
    end
    LensView.bent = true
    uiManager():setDirty(nil, "ui", require("ui/geometry"):new{ x = s.x, y = s.y, w = s.w, h = s.h })
end

--- Is what the screen shows at `rect` (or a part of it) this small picture, with nothing over the keyboard? Then a window under it that
-- changed needs no other window to be painted again: `take` is enough.
function LensView.takes(rect)
    local map = LensView.bent and LensView.active()
    local keyboard = map and require("apps/kos/kbdplace").keyboard
    if not map or keyboard.float_live or placeKey(keyboard) ~= LensView.key then return false end
    local touch = require("apps/kos/overlap").touch
    if not touch(rect, map.source) then return false end
    local stack = uiManager()._window_stack
    for i = (indexOf(keyboard) or #stack) + 1, #stack do
        local w = stack[i].widget
        local d = w.dimen
        if not w.invisible and (not (d and d.x and d.w and d.h) or d.x == 0 and d.y == 0 or touch(d, map.source) or touch(d, map.bounds)) then return false end
    end
    return true
end

function LensView.take(copy)
    local s, o = LensView.map.source, LensView.map.bounds
    copy(LensView.clean, s.x, s.y)
    local keyboard, bb = require("apps/kos/kbdplace").keyboard, require("device").screen.bb
    local seen = require("ui/geometry"):new{ x = o.x, y = o.y, w = o.w, h = o.h } -- what has to be refreshed
    if not keyboard.glass then draw(bb) return seen end
    keyboard:paintTo(bb, 0, 0) -- it is seen behind and between the keys too
    return seen:combine(require("ui/geometry"):new{ x = s.x, y = s.y, w = s.w, h = s.h })
end

---------------------------------------------------------------- places

function LensView.toScreen(x, y)
    local map = LensView.active()
    if not map then return x, y end
    local sx, sy = map:toScreen(x, y)
    if not sx then return x, y end
    return sx, sy
end

function LensView.toSource(x, y)
    local map = LensView.active()
    if not map then return x, y end
    local sx, sy = map:toSource(x, y)
    if not sx then return x, y end
    return sx, sy
end

-- A gesture that began in the bent area, as the window under it must see it.
local function mapped(map, ges)
    local Geom = require("ui/geometry")
    local copy = {}
    for k, v in pairs(ges) do copy[k] = v end
    for _, name in ipairs{ "pos", "start_pos", "end_pos" } do
        local p = ges[name]
        if p then
            local x, y = map:toSource(p.x, p.y)
            copy[name] = Geom:new{ x = math.floor(x or p.x), y = math.floor(y or p.y), w = p.w or 0, h = p.h or 0 }
        end
    end
    local a, b = copy.start_pos or copy.pos, copy.end_pos or copy.pos
    if a and b and a ~= b then
        if ges.relative then copy.relative = { x = b.x - a.x, y = b.y - a.y } end
        if ges.distance then copy.distance = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) end
    end
    return copy
end

-- Is the keyboard the window that gets touches now (no menu or dialog above it)?
local function keyboardOnTop()
    local stack = uiManager()._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not w.toast then return w == require("apps/kos/kbdplace").keyboard end
    end
end

function LensView.install()
    if LensView.installed then return end
    LensView.installed = true
    local UIManager = uiManager()
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    local logger = require("logger")

    local paint = VirtualKeyboard.paintTo
    VirtualKeyboard.paintTo = function(self, bb, ...)
        if self.glass and require("apps/kos/keyblur").skips(self) then return end -- nothing of it changed
        if bb ~= require("device").screen.bb then return paint(self, bb, ...) end -- only its shape is asked for (apps/kos/ui/own.lua)
        local ok, err = pcall(LensView.beforeKeyboard, self, bb)
        if not ok then logger.warn("LensView:", err) free() end
        return paint(self, bb, ...)
    end

    local repaint = UIManager._repaint
    UIManager._repaint = function(self, ...)
        local open = require("apps/kos/kbdplace").keyboard
        if open and open.visible then require("apps/kos/ui/own").settle(self) end
        if open and open.visible and next(self._dirty) then
            local ok, err = pcall(makeRoomForDialog, open)
            if not ok then logger.warn("LensView:", err) end
        end
        if LensView.bent then
            local keyboard = require("apps/kos/kbdplace").keyboard
            if not keyboard or not keyboard.visible then -- closed: leave the untouched picture behind
                restore()
                free()
            elseif not require("apps/kos/keyblur").stays(keyboard) and paintsBelow(keyboard) or (self._dirty[keyboard] and placeKey(keyboard) ~= LensView.key) then
                restore()
            end
        end
        return repaint(self, ...)
    end

    local send = UIManager.sendEvent
    UIManager.sendEvent = function(self, event)
        local ges = event.handler == "onGesture" and event.args and event.args[1]
        local map = LensView.bent and not LensView.passing and LensView.active()
        if ges and ges.pos and map and keyboardOnTop() then
            local from = ges.start_pos or ges.pos
            -- an on-going drag stays with whoever got its first touch
            local dragging = require("apps/kos/kbdplace").keyboard.drag
            if not dragging and map:contains(from.x, from.y) then
                LensView.passing = true
                local ok, res = pcall(send, self, require("ui/event"):new("Gesture", mapped(map, ges)))
                LensView.passing = false
                if not ok then error(res, 0) end
                return res
            end
        end
        return send(self, event)
    end

    local handle = VirtualKeyboard.handleEvent
    VirtualKeyboard.handleEvent = function(self, event)
        if LensView.passing and event.handler == "onGesture" then return false end
        return handle(self, event)
    end
end

return LensView
