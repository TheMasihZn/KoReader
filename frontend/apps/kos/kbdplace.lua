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
    reach     the keys laid out inside the area the thumb reaches, any shape (apps/kos/reachkeys):
              setting keyboard_reach_area, or by default a quarter disc at the bottom right corner
              (one hand) as large as a thumb reaches.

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
    MODES = { docked = true, split = true, floating = true, reach = true },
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
    if mode == "floating" then return "reach" end
    return "docked"
end

--- pure: the area the thumb reaches, in screen pixels, for reach mode. saved = keyboard_reach_area:
-- { kind = "polygon", points = { {fx, fy}, ... } } or { kind = "circle", cx, cy, r } or
-- { kind = "rect", x, y, w, h }, in fractions of the screen's width (x) and height (y; r of the
-- width), so a fold or rotation keeps it. Default: a quarter disc at the bottom right corner with
-- the radius a thumb reaches (65 mm, at most 95% of the width and 45% of the height).
-- `gap` = the space kept to the edge of the screen, the same as between two keys.
-- `lift` = the rows at the bottom it keeps free; the thumb reaches as far as before.
function KbdPlace.reachArea(sw, sh, dpi, saved, gap, lift)
    gap = gap or 0
    local area = KbdPlace._reachArea(sw - gap, sh - gap - (lift or 0), dpi, saved, sh)
    area.from_bottom = true
    local b = require("apps/kos/reachkeys").bounds(area)
    area.from_right = b.x + b.w / 2 > sw / 2
    return area
end

function KbdPlace._reachArea(sw, sh, dpi, saved, screen_h)
    if type(saved) == "table" and saved.kind == "polygon" and type(saved.points) == "table" and #saved.points >= 3 then
        local pts = {}
        for i, p in ipairs(saved.points) do pts[i] = { (p[1] or p.x) * sw, (p[2] or p.y) * sh } end
        return { kind = "polygon", points = pts }
    elseif type(saved) == "table" and saved.kind == "circle" and saved.r then
        return { kind = "circle", cx = saved.cx * sw, cy = saved.cy * sh, r = saved.r * sw }
    elseif type(saved) == "table" and saved.kind == "rect" and saved.w then
        return { kind = "rect", x = saved.x * sw, y = saved.y * sh, w = saved.w * sw, h = saved.h * sh }
    end
    local r = math.min(65 / 25.4 * ((dpi and dpi > 0) and dpi or 160), sw * 0.95, (screen_h or sh) * 0.45)
    local pts = { { sw, sh } }
    for i = 0, 12 do
        local a = math.pi + i / 12 * (math.pi / 2) -- from the left (180°) up to straight up (270°)
        pts[#pts + 1] = { sw + r * math.cos(a), sh + r * math.sin(a) }
    end
    return { kind = "polygon", points = pts }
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

--- How many pixels at the bottom a keyboard over the windows leaves free, so that it doesn't cover the bar of the
-- window under it (masih, 2026-12-26). Always the same, so the keyboard has one place for good. (reach and split mode)
function KbdPlace.lift()
    local ok, WinTitleBar = pcall(require, "apps/kos/wintitlebar")
    if not ok or not WinTitleBar.atBottom() or not require("apps/kos/winstyle").enabled() then return 0 end
    local ok_nav, NavBar = pcall(require, "apps/kos/navbar")
    local taskbar = ok_nav and NavBar.enabled() and NavBar.height() or 0
    return WinTitleBar.heightFor() + taskbar
end

--- The space a dialog leaves for the keyboard, measured from the lower edge of the screen, with some distance above it.
function KbdPlace.room(keyboard)
    local r, mode = keyboard.placement_rect, KbdPlace.slot and "slot" or KbdPlace.mode()
    if not r or mode == "floating" or mode == "slot" then return keyboard.dimen end
    local h = keyboard.dimen.h
    if mode ~= "docked" then h = math.max(0, require("device").screen:getHeight() - r.y) end
    return require("ui/geometry"):new{ w = keyboard.dimen.w, h = h + require("ui/size").padding.default }
end

--- Is the keyboard drawn over the windows (so ui/dock.lua must not give it a strip)?
function KbdPlace.overlays()
    if KbdPlace.slot ~= nil then return true end
    local m = KbdPlace.mode()
    return m == "floating" or m == "split" or m == "reach"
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

--- pure: the rectangles that hold keys, for a place as get() returns it. Things that lay themselves out
-- flow around them (apps/kos/flowaround.lua). Empty when closed or docked with its own strip.
function KbdPlace.keyRects(place)
    local r, g = place.rect, place.gap
    if not (place.visible and r) or place.mode == "docked" then return {} end
    if place.mode ~= "split" or not g then return { { x = r.x, y = r.y, w = r.w, h = r.h } } end
    return { { x = r.x, y = r.y, w = g.x - r.x, h = r.h }, { x = g.x + g.w, y = r.y, w = r.x + r.w - g.x - g.w, h = r.h } }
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
