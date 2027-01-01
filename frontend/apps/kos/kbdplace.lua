-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
    apart     split, but each half where the person put it (masih 2026-12-26: the two halves move
              separately). Drag a half by its top strip (the grip ⠿); dragging a half of a split
              keyboard makes it apart. Setting keyboard_apart = { left = {fx, fy}, right = {fx, fy} },
              top-left corners as fractions of the screen. The halves never come closer than
              APART_MIN_PX (the lens needs a gap between them). get().halves = { left, right }.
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

Settings: keyboard_mode ("docked"/"split"/"apart"/"floating"/"reach", unset = docked, or split when wide), keyboard_float = {x, y, w} as
fractions of the screen, so a fold or rotation keeps the place.

The functions marked pure carry no device code (tools/corridor/kbdplace_test.lua).
]]

local KbdPlace = {
    MODES = { docked = true, split = true, apart = true, floating = true, reach = true },
    APART_MIN_PX = 24,   -- the closest two apart halves come (apps/kos/lens.lua bends nothing when they touch)
    SNAP_PX = 48,        -- drop a floating keyboard this close to the bottom: it docks
    FLOAT_W = 0.72,      -- default floating width, share of the screen width
    FLOAT_MIN_W = 0.40,
    SPLIT_GAP = 0.30,    -- share of the width left empty between the two halves
    SPLIT_GAP_NARROW = 0.10, -- the same on a phone
    HAND_DP = 440,       -- as wide is a keyboard for one hand on a wide screen
    WIDE_DP = 600,       -- this wide (dp) or more: an unset mode means split
    last_gap = nil,      -- the free middle of a split keyboard (screen pixels), or nil
    last_halves = nil,   -- { left = rect, right = rect } of a split or apart keyboard, or nil
    last_seam = nil,     -- px at the top of rect where nothing is painted (the lens joins page and gap there)
    SEAM = 0.04,         -- share of a half's height left empty above the halves (34 of 906 px in the lens demo)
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
-- hand = "right", "left" or "both" (apps/kos/ui/focus.lua), or nil: both hands have a half each, one hand has all keys.
function KbdPlace.effectiveMode(saved, w_px, dpi, hand)
    if KbdPlace.MODES[saved] then return saved end
    if hand then return hand == "both" and "split" or "docked" end
    local dp = (w_px or 0) / (((dpi and dpi > 0) and dpi or 160) / 160)
    return dp >= KbdPlace.WIDE_DP and "split" or "docked"
end

function KbdPlace.isWide(w, dpi) return w / (((dpi and dpi > 0) and dpi or 160) / 160) >= KbdPlace.WIDE_DP end

--- pure: the width left empty between the halves; a narrow screen needs its width for the keys.
function KbdPlace.splitGap(w, dpi)
    return math.floor(w * (KbdPlace.isWide(w, dpi) and KbdPlace.SPLIT_GAP or KbdPlace.SPLIT_GAP_NARROW))
end

--- pure: the width of a docked keyboard for one hand. On a wide screen the keys lie together on the side of that hand.
function KbdPlace.handWidth(w, dpi, hand)
    local dp = ((dpi and dpi > 0) and dpi or 160) / 160
    return (hand == "both" or not hand or w / dp < KbdPlace.WIDE_DP) and w or math.floor(KbdPlace.HAND_DP * dp)
end

--- pure: the free middle of a split keyboard: between the halves, as tall as they are.
function KbdPlace.gapRect(sw, sh, left_w, right_w, kh)
    local w = sw - left_w - right_w
    if w <= 0 then return nil end
    return { x = left_w, y = sh - kh, w = w, h = kh }
end

--- pure: the next mode for the handle's mode button: docked -> split -> floating -> reach -> docked.
-- apart is reached by dragging a half; its mode key goes on to floating.
function KbdPlace.nextMode(mode)
    if mode == "docked" then return "split" end
    if mode == "split" or mode == "apart" then return "floating" end
    if mode == "floating" then return "reach" end
    return "docked"
end

--- pure: the area the thumb reaches, in screen pixels, for reach mode. saved = keyboard_reach_area:
-- { kind = "polygon", points = { {fx, fy}, ... } } or { kind = "circle", cx, cy, r } or
-- { kind = "rect", x, y, w, h }, in fractions of the screen's width (x) and height (y; r of the
-- width), so a fold or rotation keeps it. Default: a quarter disc at the bottom right corner with
-- the radius a thumb reaches (68 mm: 65 and room for the stick and the button beside it, at most 95% of the width and 45% of the height).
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
    local r = math.min(68 / 25.4 * ((dpi and dpi > 0) and dpi or 160), sw * 0.95, (screen_h or sh) * 0.45)
    local pts = { { sw, sh } }
    for i = 0, 12 do
        local a = math.pi + i / 12 * (math.pi / 2) -- from the left (180°) up to straight up (270°)
        pts[#pts + 1] = { sw + r * math.cos(a), sh + r * math.sin(a) }
    end
    return { kind = "polygon", points = pts }
end

--- pure: do two rectangles come closer than `min` px to each other (or overlap)?
function KbdPlace.tooClose(a, b, min)
    min = min or 0
    return a.x < b.x + b.w + min and b.x < a.x + a.w + min and a.y < b.y + b.h + min and b.y < a.y + a.h + min
end

--- pure: `moving` (a half being dragged) kept on screen and at least `min` px away from `other`: pushed out
-- sideways on the side its centre is on, or up/down when that's shorter and fits.
function KbdPlace.keepApart(moving, other, sw, sh, min)
    min = min or KbdPlace.APART_MIN_PX
    local m = { x = KbdPlace.clamp(moving.x, 0, sw - moving.w), y = KbdPlace.clamp(moving.y, 0, sh - moving.h),
        w = moving.w, h = moving.h }
    if not other or not KbdPlace.tooClose(m, other, min) then return m end
    local options = {
        { x = other.x - min - m.w, y = m.y }, { x = other.x + other.w + min, y = m.y },
        { x = m.x, y = other.y - min - m.h }, { x = m.x, y = other.y + other.h + min },
    }
    local best, best_d
    for _, o in ipairs(options) do
        if o.x >= 0 and o.y >= 0 and o.x + m.w <= sw and o.y + m.h <= sh then
            local d = math.abs(o.x - m.x) + math.abs(o.y - m.y)
            if not best_d or d < best_d then best, best_d = o, d end
        end
    end
    if best then m.x, m.y = best.x, best.y end
    return m
end

--- pure: where the two halves go. lsize/rsize = { w, h } of the halves; saved = keyboard_apart or nil;
-- rest = the y where a half rests by default (the screen's height less KbdPlace.lift()). A dragged half may go down
-- to the screen's edge (masih 2026-12-26: keys down to the edge, no empty strip under them).
-- No saved place: the bottom corners, as in split. The right half gives way when they come too close.
function KbdPlace.apartRects(sw, sh, lsize, rsize, saved, rest)
    rest = rest or sh
    local function place(size, frac, default_x)
        local x, y = default_x, rest - size.h
        if type(frac) == "table" and frac[1] and frac[2] then
            x, y = math.floor(frac[1] * sw + 0.5), math.floor(frac[2] * sh + 0.5)
        end
        return { x = KbdPlace.clamp(x, 0, sw - size.w), y = KbdPlace.clamp(y, 0, sh - size.h), w = size.w, h = size.h }
    end
    saved = type(saved) == "table" and saved or {}
    local left = place(lsize, saved.left, 0)
    local right = place(rsize, saved.right, sw - rsize.w)
    right = KbdPlace.keepApart(right, left, sw, sh)
    if KbdPlace.tooClose(left, right, KbdPlace.APART_MIN_PX) then -- no room at all: back to the corners
        left = place(lsize, nil, 0)
        right = place(rsize, nil, sw - rsize.w)
    end
    return left, right
end

--- pure: the free rectangle between two halves side by side (for the touchpad), or nil when one is not
-- beside the other.
function KbdPlace.apartGap(left, right)
    local a, b = left, right
    if b.x < a.x then a, b = b, a end
    local x, w = a.x + a.w, b.x - (a.x + a.w)
    if w <= 0 then return nil end
    local y = math.max(a.y, b.y)
    local h = math.min(a.y + a.h, b.y + b.h) - y
    if h <= 0 then return nil end
    return { x = x, y = y, w = w, h = h }
end

--- pure: the fractions to save for the halves
function KbdPlace.apartFrac(left, right, sw, sh)
    return { left = { left.x / sw, left.y / sh }, right = { right.x / sw, right.y / sh } }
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
    return KbdPlace.effectiveMode(setting("keyboard_mode", nil), w, dpi, require("apps/kos/ui/focus").hand())
end

--- How many pixels at the bottom a keyboard over the windows leaves free, so that it doesn't cover the bar of the
-- window under it (masih, 2026-12-26). Always the same, so the keyboard has one place for good. (reach and split mode)
function KbdPlace.lift()
    local ok, WinTitleBar = pcall(require, "apps/kos/wintitlebar")
    -- a keyboard that is always there has the windows above it, with their bars (apps/kos/restkeyboard.lua)
    if require("apps/kos/restkeyboard").enabled() then return KbdPlace.barHeight() end
    if not ok or not WinTitleBar.atBottom() or not require("apps/kos/winstyle").enabled() then return 0 end
    return WinTitleBar.heightFor() + KbdPlace.barHeight()
end

--- The bar with Back and Home, where every window draws its own: a docked keyboard stands above it, as it does above the
-- one bar for the whole screen on Android.
function KbdPlace.barHeight()
    local ok, NavBar = pcall(require, "apps/kos/navbar")
    return ok and require("apps/kos/winstyle").enabled() and NavBar.enabled() and NavBar.height() or 0
end

--- The space a dialog leaves for the keyboard, measured from the lower edge of the screen, with some distance above it.
function KbdPlace.room(keyboard)
    local r, mode = keyboard.placement_rect, KbdPlace.slot and "slot" or KbdPlace.mode()
    if not r or mode == "floating" or mode == "slot" then return keyboard.dimen end
    local _w, whole = require("ui/dock").size()
    if whole > require("device").screen:getHeight() then -- a keyboard is docked already: the screen ends above it
        return require("ui/geometry"):new{ w = keyboard.dimen.w, h = 0 }
    end
    local h = keyboard.dimen.h
    if mode ~= "docked" or KbdPlace.barHeight() > 0 then h = math.max(0, require("device").screen:getHeight() - r.y) end
    return require("ui/geometry"):new{ w = keyboard.dimen.w, h = h + require("ui/size").padding.default }
end

--- Is the keyboard drawn over the windows (so ui/dock.lua must not give it a strip)?
function KbdPlace.overlays()
    if KbdPlace.slot ~= nil then return true end
    local m = KbdPlace.mode()
    return m == "floating" or m == "split" or m == "apart" or m == "reach"
end

function KbdPlace.floatFrac()
    return setting("keyboard_float", nil)
end

function KbdPlace.saveFloat(rect, sw, sh)
    save("keyboard_float", KbdPlace.toFrac(rect, sw, sh))
end

function KbdPlace.saveApart(left, right, sw, sh)
    save("keyboard_apart", KbdPlace.apartFrac(left, right, sw, sh))
end

function KbdPlace.apartFracSaved()
    return setting("keyboard_apart", nil)
end

function KbdPlace.get()
    local kb = KbdPlace.keyboard
    local h = KbdPlace.last_halves
    return {
        mode = KbdPlace.slot and "slot" or KbdPlace.mode(),
        rect = KbdPlace.last_rect,
        gap = KbdPlace.last_gap,
        halves = h and { left = h.left, right = h.right } or nil,
        seam = KbdPlace.last_seam,
        visible = kb ~= nil and kb.visible == true,
    }
end

--- pure: the rectangles that hold keys, for a place as get() returns it. Things that lay themselves out
-- flow around them (apps/kos/flowaround.lua). Empty when closed or docked with its own strip.
function KbdPlace.keyRects(place)
    local r, g = place.rect, place.gap
    if not (place.visible and r) or place.mode == "docked" then return {} end
    if place.halves and place.halves.left and place.halves.right then
        local l, rr = place.halves.left, place.halves.right
        return { { x = l.x, y = l.y, w = l.w, h = l.h }, { x = rr.x, y = rr.y, w = rr.w, h = rr.h } }
    end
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

KbdPlace.relayout = relayout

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
--- pure: the empty strip above split or apart halves of height kh (at least 8 px)
function KbdPlace.seamFor(kh)
    return math.max(8, math.floor(kh * KbdPlace.SEAM + 0.5))
end

function KbdPlace.announce(keyboard, rect, gap, halves, seam)
    keyboard.place = { rect, gap, halves, seam }
    -- one that is only being made doesn't take the place of the one on the screen
    local now = KbdPlace.keyboard
    if now and now ~= keyboard and now.visible and not keyboard.visible then return end
    KbdPlace.keyboard = keyboard
    KbdPlace.last_rect = rect
    KbdPlace.last_gap = gap
    KbdPlace.last_halves = halves
    KbdPlace.last_seam = seam
    local ok, UIManager = pcall(require, "ui/uimanager")
    local ok_e, Event = pcall(require, "ui/event")
    if ok and ok_e and UIManager.broadcastEvent then
        UIManager:broadcastEvent(Event:new("KeyboardPlacementChanged", KbdPlace.get()))
        local screen = require("device").screen
        require("apps/kos/actions").keys(KbdPlace.get(), screen:getHeight(), (screen.full_bb or screen.bb):getHeight())
    end
end

--- Called when the keyboard opens or closes: the layout manager reserves its space only while it is up.
function KbdPlace.visibilityChanged(keyboard)
    local place = keyboard.place or { KbdPlace.last_rect, KbdPlace.last_gap, KbdPlace.last_halves, KbdPlace.last_seam }
    KbdPlace.announce(keyboard, place[1], place[2], place[3], place[4])
end

function KbdPlace.forget(keyboard)
    if KbdPlace.keyboard == keyboard then
        KbdPlace.announce(keyboard, KbdPlace.last_rect, KbdPlace.last_gap, KbdPlace.last_halves, KbdPlace.last_seam) -- visible = false now
        KbdPlace.keyboard = nil
    end
end

return KbdPlace
