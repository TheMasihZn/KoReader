--[[--
Where UniOS's keyboard sits: docked, floating or split (like Samsung Keyboard), or in a
slot that the window layout manager gives it (like an IntelliJ tool window).

    docked    full width at the bottom. ui/dock.lua gives it its own strip, so nothing is
              hidden under it (ARCHITECTURE.md principle 6).
    split     the keys in two halves at the bottom corners for two thumbs. The middle is not
              drawn (masih 2026-12-23: see-through, no black bar): the text under it stays
              visible, and KbdPlace.get().gap is that free rectangle, for the touchpad and
              custom keys. On a wide screen (unfolded Fold, >= WIDE_DP) a keyboard that was
              never set to a mode opens split by itself.
    floating  a smaller keyboard over the windows. Drag its handle to move it; drop it near
              the bottom edge and it docks again.

The window layout manager can place it too:
    KbdPlace.dockInto(rect)   the keyboard fills rect (full-screen pixels), and ui/dock.lua
                              leaves it alone
    KbdPlace.dockInto(nil)    back to the user's own mode
    KbdPlace.get()            { mode = "docked"|"split"|"floating"|"slot", rect = {x,y,w,h},
                                visible = true|false }
After every change, and when it opens or closes, the keyboard broadcasts
"KeyboardPlacementChanged" with KbdPlace.get(). dockInto with the same rect again is a no-op.

Settings: keyboard_mode ("docked"/"split"/"floating", unset = docked, or split when wide), keyboard_float = {x, y, w} as
fractions of the screen, so a fold or rotation keeps the place.

The functions marked pure carry no device code (tools/corridor/kbdplace_test.lua).
]]

local KbdPlace = {
    MODES = { docked = true, split = true, floating = true },
    SNAP_PX = 48,        -- drop a floating keyboard this close to the bottom: it docks
    FLOAT_W = 0.72,      -- default floating width, share of the screen width
    FLOAT_MIN_W = 0.40,
    SPLIT_GAP = 0.30,    -- share of the width left empty between the two halves
    WIDE_DP = 600,       -- this wide (dp) or more: an unset mode means split
    last_gap = nil,      -- the free middle of a split keyboard (screen pixels), or nil
    slot = nil,          -- rect from the layout manager, or nil
    keyboard = nil,      -- the VirtualKeyboard on screen, or nil
    last_rect = nil,
}

local function setting(key, default)
    if G_reader_settings == nil then return default end
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

local function save(key, value)
    if G_reader_settings then G_reader_settings:saveSetting(key, value) end
end

---------------------------------------------------------------- pure

--- pure: clamp v into [lo, hi]
function KbdPlace.clamp(v, lo, hi)
    if hi < lo then return lo end
    return math.max(lo, math.min(hi, v))
end

--- pure: the floating keyboard's rectangle for a screen of sw x sh and a keyboard of kh px
-- (kh already for width w). frac = { x, y, w } as shares of the screen, or nil for the default
-- (centred, a little above the bottom).
function KbdPlace.floatRect(sw, sh, kh, frac)
    local w = math.floor(sw * KbdPlace.clamp((frac and frac.w) or KbdPlace.FLOAT_W, KbdPlace.FLOAT_MIN_W, 1))
    local x, y
    if frac and frac.x and frac.y then
        x, y = math.floor(frac.x * sw), math.floor(frac.y * sh)
    else
        x = math.floor((sw - w) / 2)
        y = sh - kh - math.floor(sh * 0.08)
    end
    x = KbdPlace.clamp(x, 0, sw - w)
    y = KbdPlace.clamp(y, 0, sh - kh)
    return { x = x, y = y, w = w, h = kh }
end

--- pure: the fractions to save for a floating rectangle
function KbdPlace.toFrac(rect, sw, sh)
    return { x = rect.x / sw, y = rect.y / sh, w = rect.w / sw }
end

--- pure: should a floating keyboard dropped at rect dock? (its bottom near the screen's bottom)
function KbdPlace.shouldSnap(rect, sh)
    return rect.y + rect.h >= sh - KbdPlace.SNAP_PX
end

--- pure: a floating rectangle moved by (dx, dy), kept on screen
function KbdPlace.moved(rect, dx, dy, sw, sh)
    return {
        x = KbdPlace.clamp(rect.x + dx, 0, sw - rect.w),
        y = KbdPlace.clamp(rect.y + dy, 0, sh - rect.h),
        w = rect.w, h = rect.h,
    }
end

--- pure: where to split a row of keys. widths = width factors of the keys in the row.
-- Returns the index of the last key of the left half (the half point by width, not count).
function KbdPlace.splitIndex(widths)
    local total = 0
    for _, w in ipairs(widths) do total = total + w end
    local acc, best, best_d = 0, 1, math.huge
    for i, w in ipairs(widths) do
        acc = acc + w
        local d = math.abs(acc - total / 2)
        if d < best_d then best, best_d = i, d end
    end
    if best >= #widths then best = #widths - 1 end
    return math.max(1, best)
end

--- pure: the mode in force. saved = keyboard_mode (nil when never chosen); w_px and dpi of the screen.
function KbdPlace.effectiveMode(saved, w_px, dpi)
    if KbdPlace.MODES[saved] then return saved end
    local dp = (w_px or 0) / (((dpi and dpi > 0) and dpi or 160) / 160)
    return dp >= KbdPlace.WIDE_DP and "split" or "docked"
end

--- pure: the free middle of a split keyboard: between the halves, as tall as they are.
function KbdPlace.gapRect(sw, sh, left_w, right_w, kh)
    local w = sw - left_w - right_w
    if w <= 0 then return nil end
    return { x = left_w, y = sh - kh, w = w, h = kh }
end

--- pure: the next mode for the handle's mode button: docked -> split -> floating -> docked
function KbdPlace.nextMode(mode)
    if mode == "docked" then return "split" end
    if mode == "split" then return "floating" end
    return "docked"
end

---------------------------------------------------------------- runtime

--- The user's mode (the layout manager's slot does not change it).
function KbdPlace.mode()
    local w, dpi = 0, 160
    local ok, Device = pcall(require, "device")
    if ok and type(Device) == "table" and Device.screen then
        local sc = Device.screen
        w = (sc.full_bb and sc.full_bb:getWidth()) or (sc.getWidth and sc:getWidth()) or 0
        dpi = (sc.getDPI and sc:getDPI()) or 160
    end
    return KbdPlace.effectiveMode(setting("keyboard_mode", nil), w, dpi)
end

--- Is the keyboard drawn over the windows (so ui/dock.lua must not give it a strip)?
function KbdPlace.overlays()
    if KbdPlace.slot ~= nil then return true end
    local m = KbdPlace.mode()
    return m == "floating" or m == "split"
end

function KbdPlace.floatFrac()
    return setting("keyboard_float", nil)
end

function KbdPlace.saveFloat(rect, sw, sh)
    save("keyboard_float", KbdPlace.toFrac(rect, sw, sh))
end

function KbdPlace.get()
    local kb = KbdPlace.keyboard
    return {
        mode = KbdPlace.slot and "slot" or KbdPlace.mode(),
        rect = KbdPlace.last_rect,
        gap = KbdPlace.last_gap,
        visible = kb ~= nil and kb.visible == true,
    }
end

--- pure: same rectangle?
function KbdPlace.sameRect(a, b)
    if a == nil or b == nil then return a == b end
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function dock()
    local ok, Dock = pcall(require, "ui/dock")
    if ok then return Dock end
end

--- Re-lays out the keyboard on screen after a mode or slot change.
local function relayout()
    local kb = KbdPlace.keyboard
    if not kb then return end
    local Dock = dock()
    if Dock and Dock.isDocked and Dock.isDocked(kb) and Dock.release then Dock.release() end
    if kb.onScreenResize then kb:onScreenResize() end
    if Dock and not KbdPlace.overlays() and kb.visible and Dock.installed and Dock.attach then
        local UIManager = require("ui/uimanager")
        UIManager:nextTick(function() Dock.attach(kb) end)
    end
    local UIManager = require("ui/uimanager")
    UIManager:setDirty("all", "ui")
end

function KbdPlace.setMode(mode)
    if not KbdPlace.MODES[mode] then return end
    save("keyboard_mode", mode)
    relayout()
end

--- For the window layout manager: put the keyboard into rect, or (nil) give it back.
function KbdPlace.dockInto(rect)
    if KbdPlace.sameRect(rect, KbdPlace.slot) then return end -- relayouts call this again and again
    KbdPlace.slot = rect and { x = rect.x, y = rect.y, w = rect.w, h = rect.h } or nil
    relayout()
end

--- Called by the keyboard after it laid itself out.
function KbdPlace.announce(keyboard, rect, gap)
    KbdPlace.keyboard = keyboard
    KbdPlace.last_rect = rect
    KbdPlace.last_gap = gap
    local ok, UIManager = pcall(require, "ui/uimanager")
    local ok_e, Event = pcall(require, "ui/event")
    if ok and ok_e and UIManager.broadcastEvent then
        UIManager:broadcastEvent(Event:new("KeyboardPlacementChanged", KbdPlace.get()))
    end
end

--- Called when the keyboard opens or closes: the layout manager reserves its space only while it is up.
function KbdPlace.visibilityChanged(keyboard)
    KbdPlace.announce(keyboard, KbdPlace.last_rect, KbdPlace.last_gap)
end

function KbdPlace.forget(keyboard)
    if KbdPlace.keyboard == keyboard then
        KbdPlace.announce(keyboard, KbdPlace.last_rect, KbdPlace.last_gap) -- visible = false now
        KbdPlace.keyboard = nil
    end
end

return KbdPlace
