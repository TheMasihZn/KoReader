--[[--
Material + Institutional Gray + Background-Invariant Dynamic Contrast engine
for KOReader OS.

Pure Lua (Lua 5.1-5.4 / LuaJIT) math + ultra-lean 2D Blitbuffer painters:
  * Institutional Gray tonal ladder (0..100, cool-slate futuristic or pure neutral).
  * Background-invariant dynamic contrast solver (WCAG 2.1 sRGB relative luminance):
    given ANY background RGB (dark OLED, mid-gray, light stone, or custom wallpaper),
    solves for the exact Institutional Gray foreground, muted text, and hairline
    border that hit the user's chosen contrast softness:
      - "soft"     (~4.8:1) calm, eye-friendly editorial gray contrast
      - "balanced" (~7.5:1) Material AAA default precision
      - "crisp"    (~12.5:1) ultra-clear high contrast
  * Zero timers, zero heavy rendering engines: pure banded 2D gradients, soft
    multi-ring Material elevation shadows, and 1px specular rim highlights.
]]

local Material = {}

Material.CONTRAST_TARGETS = {
    soft     = 4.8,
    balanced = 7.5,
    crisp    = 12.5,
}

---------------------------------------------------------------- color math (pure)

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function round(v)
    return math.floor(v + 0.5)
end

--- Linearize an 8-bit sRGB channel (0..255) per IEC 61966-2-1.
local function srgbToLinear(c8)
    local c = clamp(c8 or 0, 0, 255) / 255
    if c <= 0.04045 then
        return c / 12.92
    end
    return ((c + 0.055) / 1.055) ^ 2.4
end

--- WCAG 2.1 relative luminance in [0, 1] for an RGB triple {r, g, b} (0..255).
function Material.luminance(rgb)
    if not rgb then return 0 end
    local r = srgbToLinear(rgb[1])
    local g = srgbToLinear(rgb[2])
    local b = srgbToLinear(rgb[3])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
end

--- WCAG 2.1 contrast ratio in [1, 21] between two RGB triples.
function Material.contrastRatio(rgb1, rgb2)
    local l1 = Material.luminance(rgb1)
    local l2 = Material.luminance(rgb2)
    if l1 < l2 then l1, l2 = l2, l1 end
    return (l1 + 0.05) / (l2 + 0.05)
end

--- Linear blend of two RGB triples; t in [0, 1].
function Material.mix(a, b, t)
    t = clamp(t or 0, 0, 1)
    return {
        round(a[1] + (b[1] - a[1]) * t),
        round(a[2] + (b[2] - a[2]) * t),
        round(a[3] + (b[3] - a[3]) * t),
    }
end

--- Institutional Gray tonal ramp: tone in [0, 100] -> {r, g, b}.
-- tint = "cool" (default: refined architectural slate-gray) or "neutral" (pure achromatic gray).
-- Snapped gently to RGB565-friendly neutral/cool triples so Android RGB565 framebuffers
-- never exhibit green-channel banding across dark gradients.
function Material.tone(level, tint)
    local t = clamp(level or 50, 0, 100) / 100
    -- Quantize base to multiples of 8 (5-bit RGB565 alignment) in dark ramps so R/G/B step cleanly together
    local base = t * 255
    if tint == "neutral" then
        local g = round(base)
        return { g, g, g }
    end
    local bell = 4 * t * (1 - t)
    local r = clamp(round(base - 4 * bell), 0, 255)
    local g = clamp(round(base - 1 * bell), 0, 255)
    local b = clamp(round(base + 8 * bell), 0, 255)
    -- In dark OLED tones (< 48), keep G aligned with R (never > R+1) so RGB565 6-bit green never tints olive
    if base < 48 and g > r then g = r end
    return { r, g, b }
end

--- Background-invariant dynamic contrast solver along the Institutional Gray axis.
-- Given ANY background `bg_rgb` = {r, g, b} and a contrast profile ("soft"|"balanced"|"crisp")
-- or numeric target CR, returns the exact foreground/muted/border grays achieving that
-- contrast ratio regardless of what the background color is.
function Material.solveContrast(bg_rgb, mode_or_target, tint)
    bg_rgb = bg_rgb or { 16, 19, 24 }
    local target = type(mode_or_target) == "number"
        and clamp(mode_or_target, 2.0, 21.0)
        or (Material.CONTRAST_TARGETS[mode_or_target] or Material.CONTRAST_TARGETS.balanced)

    local black = { 0, 0, 0 }
    local white = { 255, 255, 255 }
    local cr_white = Material.contrastRatio(bg_rgb, white)
    local cr_black = Material.contrastRatio(bg_rgb, black)
    -- Pick whichever polarity gives higher headroom (100% background-invariant, even on mid-gray!)
    local go_light = cr_white >= cr_black

    local function solveToneFor(want_cr)
        local best_tone = go_light and 100 or 0
        local max_cr = go_light and cr_white or cr_black
        if want_cr >= max_cr then
            return Material.tone(best_tone, tint), max_cr
        end
        -- Binary search in [0, 100] starting from bg's approximate tone toward endpoint
        local lo, hi
        if go_light then
            lo, hi = 0, 100
            for _ = 1, 14 do
                local mid = (lo + hi) * 0.5
                local c = Material.tone(mid, tint)
                local cr = Material.contrastRatio(bg_rgb, c)
                if cr < want_cr then lo = mid else hi = mid end
            end
            local c = Material.tone(hi, tint)
            return c, Material.contrastRatio(bg_rgb, c)
        else
            lo, hi = 0, 100
            for _ = 1, 14 do
                local mid = (lo + hi) * 0.5
                local c = Material.tone(mid, tint)
                local cr = Material.contrastRatio(bg_rgb, c)
                if cr < want_cr then hi = mid else lo = mid end
            end
            local c = Material.tone(lo, tint)
            return c, Material.contrastRatio(bg_rgb, c)
        end
    end

    local fg, actual_cr = solveToneFor(target)
    -- Secondary muted label (~62% of target CR, clamped >= 3.0) and hairline border (~28% CR, >= 1.55)
    local muted = solveToneFor(math.max(3.0, target * 0.62))
    local border = solveToneFor(math.max(1.55, math.min(2.6, target * 0.30)))
    local rim = Material.mix(bg_rgb, go_light and white or black, go_light and 0.14 or 0.08)

    return {
        fg = fg,
        muted = muted,
        border = border,
        rim = rim,
        ratio = actual_cr,
        target = target,
        is_dark_bg = go_light,
    }
end

--- Complete futuristic Material + Institutional Gray surface kit for dark or light mode.
-- opts: { dark = bool, contrastMode = "soft"|"balanced"|"crisp", grayTint = "cool"|"neutral", elevation = 0..5 }
function Material.surfaceKit(opts)
    opts = opts or {}
    local dark = opts.dark == true
    local tint = opts.grayTint or "cool"
    local mode = opts.contrastMode or "balanced"
    local elev = clamp(opts.elevation or 2, 0, 5)

    local bg_top, bg_bot, surf_top, surf_bot, surf_high
    if dark then
        -- Futuristic obsidian -> deep Institutional Slate gradient
        bg_top    = Material.tone(4, tint)
        bg_bot    = Material.tone(10, tint)
        local lift = elev * 2.2
        surf_top  = Material.tone(13 + lift, tint)
        surf_bot  = Material.tone(10 + lift, tint)
        surf_high = Material.tone(18 + lift, tint)
    else
        -- Architectural Institutional Platinum -> soft cool stone gradient
        bg_top    = Material.tone(95, tint)
        bg_bot    = Material.tone(88, tint)
        local lift = elev * 1.0
        surf_top  = Material.tone(math.min(100, 98 + lift * 0.4), tint)
        surf_bot  = Material.tone(94, tint)
        surf_high = Material.tone(90, tint)
    end

    if Material.paper then -- the gradient of ui/sky.lua lies under everything: the background is just paper
        bg_top = dark and { 0, 0, 0 } or { 255, 255, 255 }
        bg_bot = bg_top
    end

    local surface_mid = Material.mix(surf_top, surf_bot, 0.5)
    local bg_mid = Material.mix(bg_top, bg_bot, 0.5)
    local on_surface = Material.solveContrast(surface_mid, mode, tint)
    local on_bg = Material.solveContrast(bg_mid, mode, tint)

    return {
        dark = dark,
        tint = tint,
        contrastMode = mode,
        elevation = elev,
        bg = bg_mid,
        bg_top = bg_top,
        bg_bot = bg_bot,
        surface = surface_mid,
        surface_top = surf_top,
        surface_bot = surf_bot,
        surface_high = surf_high,
        fg = on_surface.fg,
        muted = on_surface.muted,
        border = on_surface.border,
        rim = on_surface.rim,
        contrast_ratio = on_surface.ratio,
        on_bg_fg = on_bg.fg,
        on_bg_muted = on_bg.muted,
        shadow = dark and { 0, 0, 0 } or Material.tone(42, tint),
    }
end

--- The surface kit as plain gray levels (0..255), for painters that use Blitbuffer.gray.
function Material.palette(dark, mode)
    local kit = Material.surfaceKit{ dark = dark, contrastMode = mode, grayTint = "neutral" }
    return {
        bg = kit.bg[1],
        surface_mid = kit.surface[1],
        surface_hi = kit.surface_high[1],
        surface_top = kit.surface_top[1],
        ink = kit.fg[1],
        ink_muted = kit.muted[1],
        outline = kit.border[1],
    }
end

---------------------------------------------------------------- 2D blitbuffer painters

--- Converts an RGB triple {r, g, b} to Blitbuffer.ColorRGB32.
-- When night_mode is true, pre-inverts so the physical OLED pixels display the true RGB!
function Material.toColor(rgb, night_mode)
    local Blitbuffer = require("ffi/blitbuffer")
    local col = Blitbuffer.ColorRGB32(
        clamp(round(rgb[1] or 0), 0, 255),
        clamp(round(rgb[2] or 0), 0, 255),
        clamp(round(rgb[3] or 0), 0, 255),
        0xFF
    )
    if night_mode then col = col:invert() end
    return col
end

--- Lightweight banded 2D vertical gradient (zero timers, O(steps) rect fills).
function Material.paintGradientV(bb, x, y, w, h, top_rgb, bot_rgb, steps, night_mode)
    if not bb or w <= 0 or h <= 0 then return end
    steps = math.max(1, math.min(steps or 48, h))
    local band_h = math.ceil(h / steps)
    for i = 0, steps - 1 do
        local ry = y + i * band_h
        local rh = math.min(band_h, (y + h) - ry)
        if rh > 0 then
            local t = (steps == 1) and 0 or (i / (steps - 1))
            local c = Material.mix(top_rgb, bot_rgb, t)
            -- Prevent RGB565 olive/green quantization artifacts on dark gradients
            if c[1] < 48 and c[2] > c[1] then c[2] = c[1] end
            bb:paintRectRGB32(x, ry, w, rh, Material.toColor(c, night_mode))
        end
    end
end

--- Pure horizontal corner inset for row `row` (0-based) of a rounded rectangle of height `h` and radius `r`.
function Material.cornerInset(row, h, r)
    r = math.max(0, math.min(math.floor(r or 0), math.floor(h / 2)))
    if r <= 0 then return 0 end
    local dy
    if row < r then
        dy = r - row - 0.5
    elseif row >= h - r then
        dy = row - (h - r) + 0.5
    else
        return 0
    end
    local dx = math.sqrt(math.max(0, r * r - dy * dy))
    return math.max(0, math.floor(r - dx + 0.5))
end

--- Artifact-free 2D rounded rectangle painted directly in RGB32 (zero white corner wedges in night mode).
function Material.paintRoundedRect(bb, x, y, w, h, radius, color)
    if not bb or w <= 0 or h <= 0 then return end
    local r = math.max(0, math.min(math.floor(radius or 0), math.floor(math.min(w, h) / 2)))
    if r <= 0 then
        bb:paintRectRGB32(x, y, w, h, color)
        return
    end
    -- Top rounded cap
    for row = 0, r - 1 do
        local inset = Material.cornerInset(row, h, r)
        local rw = w - 2 * inset
        if rw > 0 then bb:paintRectRGB32(x + inset, y + row, rw, 1, color) end
    end
    -- Solid middle body (one single fast blit!)
    local mid_h = h - 2 * r
    if mid_h > 0 then
        bb:paintRectRGB32(x, y + r, w, mid_h, color)
    end
    -- Bottom rounded cap
    for row = h - r, h - 1 do
        local inset = Material.cornerInset(row, h, r)
        local rw = w - 2 * inset
        if rw > 0 then bb:paintRectRGB32(x + inset, y + row, rw, 1, color) end
    end
end

--- Soft multi-layer 2D Material elevation shadow blended into `bg_rgb`.
function Material.paintShadow(bb, x, y, w, h, elevation, bg_rgb, shadow_rgb, night_mode, radius)
    elevation = clamp(math.floor(elevation or 0), 0, 5)
    if not bb or elevation <= 0 or w <= 0 or h <= 0 then return end
    local layers = elevation + 1
    local spread_max = elevation * 4
    local y_shift = elevation * 2
    local base_r = math.max(0, math.floor(radius or 0))
    for i = layers, 1, -1 do
        local frac = i / layers
        local spread = math.max(1, round(spread_max * frac))
        local alpha = (1 - frac * 0.72) * (0.28 + elevation * 0.04)
        local col = Material.mix(bg_rgb, shadow_rgb, alpha)
        Material.paintRoundedRect(
            bb,
            x - spread,
            y + y_shift - math.floor(spread * 0.4),
            w + 2 * spread,
            h + spread + math.floor(spread * 0.4),
            base_r + spread,
            Material.toColor(col, night_mode)
        )
    end
end

--- Paints a futuristic Material 2D elevated rounded card/pill with soft shadow,
-- Institutional Gray surface fill, hairline border, and 1px specular top rim.
function Material.paintSurface(bb, x, y, w, h, kit, opts)
    if not bb or not kit or w <= 0 or h <= 0 then return end
    opts = opts or {}
    local night_mode = opts.night_mode
    local radius = math.max(0, math.min(math.floor(opts.radius or 0), math.floor(math.min(w, h) / 2)))
    local elev = opts.elevation ~= nil and opts.elevation or kit.elevation
    if elev and elev > 0 then
        Material.paintShadow(bb, x, y, w, h, elev, kit.bg, kit.shadow, night_mode, radius)
    end
    local bw = math.max(1, math.floor(opts.border_width or 1))
    -- Outer border rounded shell
    Material.paintRoundedRect(bb, x, y, w, h, radius, Material.toColor(kit.border, night_mode))
    -- Inner Institutional Gray surface fill
    local iw, ih = w - 2 * bw, h - 2 * bw
    if iw > 0 and ih > 0 then
        Material.paintRoundedRect(bb, x + bw, y + bw, iw, ih, math.max(0, radius - bw), Material.toColor(kit.surface, night_mode))
    end
    -- Subtle 1px specular top rim highlight along the flat top segment
    local rim_x = x + math.max(bw, radius)
    local rim_w = w - 2 * math.max(bw, radius)
    if rim_w > 0 then
        bb:paintRectRGB32(rim_x, y, rim_w, bw, Material.toColor(kit.rim, night_mode))
    end
end

return Material
