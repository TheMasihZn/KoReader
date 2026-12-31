-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
InfiniFrame: perceptual-smoothness & strategic pixel-alignment engine for UniOS.

Goal: make UI motion look continuously smooth ("infinite FPS") while emitting the
FEWEST actual frames possible (true 0 Hz at rest, velocity-adaptive bursts only
during active motion) using mathematical & optical techniques [KNOWN SIGNAL PROCESSING]:

  1. Closed-form critically damped spring kinematics (zero overshoot, dt-invariant).
  2. Velocity-adaptive minimum-frame-budget pacing:
       dt = clamp(step_px / max(|v|, eps), min_dt, max_dt)
     Moves 1-2 aligned pixels per frame during slow drift (10-15 Hz, visually identical
     to 120 Hz), bursts to 60 Hz during rapid motion, and drops to 0 Hz at rest.
  3. Sub-pixel boundary coverage (optical anti-aliasing):
     A moving edge at fractional pixel y = floor(y) + frac paints a single fractional
     coverage pixel at alpha = 1 - frac (blended between fg and bg), giving <0.1 px
     perceived spatial resolution even at low frame counts.
  4. Harmonic mutual pixel-grid alignment:
     Snaps gaps, margins, card pads, and pill edges to one shared integer unit so
     adjacent elements sit closely and mutually aligned with zero visual seam/jitter.
]]

local InfiniFrame = {}

InfiniFrame.MIN_DT = 1 / 60    -- 60 Hz ceiling during fast motion bursts
InfiniFrame.MAX_DT = 1 / 10    -- 10 Hz floor during gentle slow drift
InfiniFrame.REST_EPS = 0.25    -- sub-quarter-pixel settle threshold -> true 0 Hz

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

--- Analytical closed-form critically damped spring step (unconditionally stable for any dt).
-- Returns: next_pos, next_vel, is_settled
function InfiniFrame.stepSpring(pos, vel, target, dt, omega)
    dt = math.max(0, dt or 0)
    omega = math.max(1, omega or 18) -- rad/s (18 rad/s ~= 160ms snappy Material settle)
    local x0 = (pos or 0) - (target or 0)
    local v0 = vel or 0
    if dt == 0 then
        local settled = math.abs(x0) < InfiniFrame.REST_EPS and math.abs(v0) < InfiniFrame.REST_EPS
        return pos, vel, settled
    end
    local e = math.exp(-omega * dt)
    local c2 = v0 + omega * x0
    local x = (x0 + c2 * dt) * e
    local v = (v0 - omega * c2 * dt) * e
    if math.abs(x) < InfiniFrame.REST_EPS and math.abs(v) < 1.0 then
        return target, 0, true
    end
    return target + x, v, false
end

--- Minimum-frame-budget adaptive frame interval (seconds) from peak edge velocity (px/s).
-- Returns `nil` when settled (signaling true 0 Hz idle: unschedule timer!).
-- step_px: max perceived pixel jump allowed per rendered frame (default 1.75 px).
function InfiniFrame.nextInterval(velocity_px_s, opts)
    opts = opts or {}
    local v = math.abs(velocity_px_s or 0)
    local rest_v = opts.rest_velocity or 1.5
    if v < rest_v then
        return nil -- true 0 Hz: zero frames needed!
    end
    local step_px = opts.step_px or 1.75
    local min_dt = opts.min_dt or InfiniFrame.MIN_DT
    local max_dt = opts.max_dt or InfiniFrame.MAX_DT
    return clamp(step_px / v, min_dt, max_dt)
end

--- Sub-pixel optical edge decomposition for a 1D interval [y_start, y_end] in fractional pixels.
-- Returns:
--   top_row    (int)   fractional leading pixel row (or nil if exact integer)
--   top_alpha  (0..1)  coverage of top_row
--   solid_y    (int)   first fully covered integer row
--   solid_h    (int)   count of fully covered interior rows
--   bot_row    (int)   fractional trailing pixel row (or nil if exact integer)
--   bot_alpha  (0..1)  coverage of bot_row
function InfiniFrame.subpixelSpan(y_start, y_end)
    if not y_start or not y_end or y_end <= y_start then
        return nil, 0, 0, 0, nil, 0
    end
    local y0_i = math.floor(y_start)
    local y1_i = math.floor(y_end)
    local f0 = y_start - y0_i
    local f1 = y_end - y1_i

    -- Entire span falls inside a single pixel row
    if y0_i == y1_i then
        return y0_i, clamp(y_end - y_start, 0, 1), y0_i, 0, nil, 0
    end

    local top_row, top_alpha, solid_y
    if f0 > 0.02 then
        top_row = y0_i
        top_alpha = 1 - f0
        solid_y = y0_i + 1
    else
        top_row = nil
        top_alpha = 0
        solid_y = y0_i
    end

    local bot_row, bot_alpha
    if f1 > 0.02 then
        bot_row = y1_i
        bot_alpha = f1
    else
        bot_row = nil
        bot_alpha = 0
    end

    local solid_h = math.max(0, y1_i - solid_y)
    return top_row, top_alpha, solid_y, solid_h, bot_row, bot_alpha
end

--- Strategic pixel-grid alignment: snaps any length onto a mutual quantum `unit` (default 2 px).
function InfiniFrame.snap(px, unit)
    unit = math.max(1, math.floor(unit or 2))
    return math.floor(((px or 0) + unit * 0.5) / unit) * unit
end

--- Harmonic mutual spacing system for tight, rhythmically coupled UI surfaces.
-- Guarantees adjacent panels (search pill, results card, keyboard, bottom strip)
-- share exact integer multiples of one base unit `u` (no awkward mismatched gaps!).
function InfiniFrame.mutualSpacing(dp_unit)
    local u = math.max(2, InfiniFrame.snap(dp_unit or 4, 2))
    return {
        unit     = u,          -- 1u (~4 dp): hairline internal breathing
        tight    = u,          -- 1u (~4 dp): mutual gap between coupled surfaces (pill <-> results)
        gutter   = u * 2,      -- 2u (~8 dp): screen-edge horizontal gutter & element gap
        card_pad = u * 3,      -- 3u (~12 dp): comfortable interior card horizontal padding
        pill_pad = u * 2,      -- 2u (~8 dp): compact vertical pill padding
    }
end

--- Blends foreground RGB over background RGB by coverage alpha in [0, 1].
function InfiniFrame.blendRgb(fg, bg, alpha)
    alpha = clamp(alpha or 0, 0, 1)
    local inv = 1 - alpha
    return {
        math.floor(fg[1] * alpha + bg[1] * inv + 0.5),
        math.floor(fg[2] * alpha + bg[2] * inv + 0.5),
        math.floor(fg[3] * alpha + bg[3] * inv + 0.5),
    }
end

--- 6th-Power Rule of Elegance: sextic ease-out `1 - (1 - u)^6` for u in [0, 1].
-- Rapid initial response with vanishing high-order jerk (d^k/du^k -> 0 up to 5th order at rest).
function InfiniFrame.easeSixth(u)
    u = clamp(u or 0, 0, 1)
    return 1 - (1 - u) ^ 6
end

--- Symmetric 6th-power smoothstep in [0, 1] with zero derivatives at both endpoints.
function InfiniFrame.smoothSixth(u)
    u = clamp(u or 0, 0, 1)
    if u < 0.5 then
        return 0.5 * ((2 * u) ^ 6)
    end
    return 1 - 0.5 * ((2 * (1 - u)) ^ 6)
end

--- Minimal-Pixel-Update Solver: compares previous integer span `[prev_y0, prev_y1)` with
-- next integer span `[next_y0, next_y1)` and emits ONLY the tiny boundary delta strips
-- (`paint` and `erase`) while leaving all overlapping interior pixels untouched!
function InfiniFrame.minimalPixelDiff(prev_y0, prev_y1, next_y0, next_y1)
    prev_y0 = math.floor(prev_y0 or 0)
    prev_y1 = math.max(prev_y0, math.floor(prev_y1 or prev_y0))
    next_y0 = math.floor(next_y0 or 0)
    next_y1 = math.max(next_y0, math.floor(next_y1 or next_y0))

    local paint, erase = {}, {}
    local function addSpan(list, a, b)
        if b > a then list[#list + 1] = { y = a, h = b - a } end
    end

    -- Disjoint intervals: erase all old, paint all new
    if next_y1 <= prev_y0 or next_y0 >= prev_y1 then
        addSpan(erase, prev_y0, prev_y1)
        addSpan(paint, next_y0, next_y1)
        return { paint = paint, erase = erase, unchanged = 0 }
    end

    -- Overlapping intervals: leave [max(prev_y0,next_y0), min(prev_y1,next_y1)) untouched!
    if next_y0 < prev_y0 then
        addSpan(paint, next_y0, prev_y0)
    elseif next_y0 > prev_y0 then
        addSpan(erase, prev_y0, next_y0)
    end
    if next_y1 > prev_y1 then
        addSpan(paint, prev_y1, next_y1)
    elseif next_y1 < prev_y1 then
        addSpan(erase, next_y1, prev_y1)
    end
    local inter_0 = math.max(prev_y0, next_y0)
    local inter_1 = math.min(prev_y1, next_y1)
    return {
        paint = paint,
        erase = erase,
        unchanged = math.max(0, inter_1 - inter_0),
    }
end

return InfiniFrame
