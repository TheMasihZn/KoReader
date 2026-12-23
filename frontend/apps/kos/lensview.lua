--[[--
LensView: shows what UniOS's own keyboard covers, bent into the free space (apps/kos/lens.lua).

It sits between the windows and the screen. The windows paint their full picture as always. Just
before the keyboard paints itself, the covered part of that picture is copied away, bent, and drawn
into the space between the halves (split) or around the keyboard (floating). Before the next painting
under the keyboard the untouched picture is put back, so windows that repaint only a part of
themselves never see anything bent. Touches in the bent area are sent on with the place in the
untouched picture, past the keyboard.

    LensView.install()          once, when the UI is up
    LensView.toScreen(x, y)     where a place of the untouched picture is seen (for the pointer)
    LensView.toSource(x, y)     the place in the untouched picture under a place on the screen
    LensView.active()           the mapping in use, or nil

Setting keyboard_lens (default on). A window with flows_around = true lays itself out around the
keyboard and is not bent.
]]

local Lens = require("apps/kos/lens")
local LensWarp = require("apps/kos/lenswarp")

local LensView = { map = nil, plan = nil, clean = nil, bent = false }

local function uiManager() return require("ui/uimanager") end

function LensView.enabled()
    return G_reader_settings:nilOrTrue("keyboard_lens")
end

function LensView.setEnabled(on)
    G_reader_settings:saveSetting("keyboard_lens", on and true or false)
    uiManager():setDirty("all", "ui")
end

local function indexOf(widget)
    for i, w in ipairs(uiManager()._window_stack) do if w.widget == widget then return i end end
end

-- The window that fills the screen under the keyboard says whether it makes room by itself.
local function flowsBelow(keyboard)
    local stack = uiManager()._window_stack
    for i = (indexOf(keyboard) or 1) - 1, 1, -1 do
        local w = stack[i].widget
        if w.flows_around then return true end
        if w.covers_fullscreen then return false end
    end
    return false
end

-- Pixels can be reached directly: 32 bit colour or 8 bit grey, not turned, not inverted.
local function usable(bb)
    local Blitbuffer = require("ffi/blitbuffer")
    local t = bb:getType()
    if bb:getRotation() ~= 0 or bb:getInverse() ~= 0 then return nil end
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
    LensView.map, LensView.plan, LensView.clean, LensView.key, LensView.bent = nil, nil, nil, nil, false
end

-- The mapping for the keyboard as it stands now; prepared again only when that changed.
local function prepare(keyboard, bb)
    local place = require("apps/kos/kbdplace").get()
    local r, g = keyboard.placement_rect, place.gap or {}
    if not (LensView.enabled() and r and place.visible and usable(bb)) or flowsBelow(keyboard) then return false end
    local w, h = bb:getWidth(), bb:getHeight()
    local quick = keyboard.float_live ~= nil -- being dragged
    local key = table.concat({ place.mode, r.x, r.y, r.w, r.h, g.x or 0, g.y or 0, g.w or 0, g.h or 0, w, h,
        bb:getType(), tostring(quick) }, ",")
    if key == LensView.key then return LensView.map ~= nil end
    free()
    LensView.key = key
    local map = Lens.forKeyboard({ mode = place.mode, visible = true, rect = r, gap = place.gap },
        { x = 0, y = 0, w = w, h = h })
    if not map then return false end
    local s = map.source
    if s.x < 0 or s.y < 0 or s.x + s.w > w or s.y + s.h > h then return false end
    LensView.map = map
    LensView.plan = LensWarp.new(map, w, h, quick)
    LensView.clean = require("ffi/blitbuffer").new(s.w, s.h, bb:getType())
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

--- Just before the keyboard paints itself.
function LensView.beforeKeyboard(keyboard, bb)
    local old = LensView.key
    if LensView.bent and LensView.key and not LensView.fresh then
        -- Only the keyboard itself is painted again. Same place: the bent picture is still there.
        local before = LensView.map
        local r = keyboard.placement_rect
        if before and r and before.kb and before.kb.x == r.x and before.kb.y == r.y and before.kb.w == r.w and before.kb.h == r.h then return end
        restore()
    end
    LensView.fresh = false
    if not prepare(keyboard, bb) then return end
    local map, s = LensView.map, LensView.map.source
    local r = keyboard.placement_rect
    map.kb = { x = r.x, y = r.y, w = r.w, h = r.h }
    LensView.clean:blitFrom(bb, 0, 0, s.x, s.y, s.w, s.h)
    local dst, bw = pixels(bb)
    LensView.plan:draw(dst, (pixels(LensView.clean)), bw)
    LensView.bent = true
    local Geom = require("ui/geometry")
    uiManager():setDirty(nil, "ui", Geom:new{ x = s.x, y = s.y, w = s.w, h = s.h })
    return old ~= LensView.key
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
        local ok, err = pcall(LensView.beforeKeyboard, self, bb)
        if not ok then logger.warn("LensView:", err) free() end
        return paint(self, bb, ...)
    end

    local repaint = UIManager._repaint
    UIManager._repaint = function(self, ...)
        if LensView.bent then
            local keyboard = require("apps/kos/kbdplace").keyboard
            if not keyboard or not keyboard.visible then -- closed: leave the plain picture behind
                restore()
                free()
            elseif paintsBelow(keyboard) then
                restore()
                LensView.fresh = true
            end
        else
            LensView.fresh = true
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
