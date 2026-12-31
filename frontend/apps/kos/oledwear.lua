-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
OledWear: non-black Ambient Home vs Lock Screen & Equal Pixel-Wear Law
("all pixels dying at the same time") for UniOS.

Design rules:
  1. Home Screen is NEVER total dead blackness (#000000): it keeps a living
     Institutional Gray ambient field (tone 7..12) plus a contextual awareness
     constellation (time, entangled Q nodes, AI cluster node, battery/ping-pong)
     that orbits slowly so the user always knows the live state of their cluster.
  2. Lock Screen owns total blackness (#000000) OR touch-locked live status mode:
     when locked, normal taps/swipes are absorbed until unlocked by double-tapping
     the unlock zone (or pressing Back/Power).
  3. Equal Pixel-Wear Law ("all pixels dying at the same time"):
     Active elements orbit via a 2D quasi-random Halton(2, 3) + slow Lissajous
     phase sequence AND steer toward minimum-exposure grid cells so cumulative
     luminous exposure converges to uniform wear across the panel (variance -> 0).
]]

local OledWear = {}

local TWO_PI = 2 * math.pi

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

--- Van der Corput / Halton radical-inverse sequence in (0, 1) for base `b` (2 or 3).
function OledWear.halton(index, base)
    index = math.max(1, math.floor(index or 1))
    base = math.max(2, math.floor(base or 2))
    local result = 0
    local f = 1 / base
    local i = index
    while i > 0 do
        result = result + f * (i % base)
        i = math.floor(i / base)
        f = f / base
    end
    return result
end

--- Computes a smooth, full-coverage orbital position `{ x, y, step }` for an ambient
-- status widget of size `item_w x item_h` inside a safe area `area_w x area_h`.
-- Combines quasi-uniform Halton anchors with continuous cosine interpolation so
-- the widget glides imperceptibly while visiting every screen region uniformly.
function OledWear.orbitPosition(epoch_s, area_w, area_h, item_w, item_h, period_s)
    period_s = math.max(10, period_s or 45)
    local max_x = math.max(0, (area_w or 0) - (item_w or 0))
    local max_y = math.max(0, (area_h or 0) - (item_h or 0))
    local phase = math.max(0, epoch_s or 0) / period_s
    local k = math.floor(phase) + 1
    local frac = phase - math.floor(phase)
    -- Smooth C^1 cosine blend between quasi-uniform Halton waypoints k and k+1
    local s = 0.5 - 0.5 * math.cos( math.pi * frac )
    local ux = (1 - s) * OledWear.halton(k, 2) + s * OledWear.halton(k + 1, 2)
    local uy = (1 - s) * OledWear.halton(k, 3) + s * OledWear.halton(k + 1, 3)
    return {
        x = math.floor(ux * max_x + 0.5),
        y = math.floor(uy * max_y + 0.5),
        u = ux,
        v = uy,
        waypoint = k,
    }
end

--- Equal-Wear Accumulator: tracks cumulative luminance exposure across an `nx x ny`
-- grid of panel zones and always selects the least-aged zone for the next active highlight!
function OledWear.newWearTracker(nx, ny)
    nx = math.max(2, math.floor(nx or 6))
    ny = math.max(2, math.floor(ny or 8))
    local cells = {}
    for i = 1, nx * ny do cells[i] = 0 end
    return { nx = nx, ny = ny, cells = cells, total_ticks = 0 }
end

--- Picks the minimum-exposure zone `{ gx, gy, index }` and records `dose` luminous wear there.
function OledWear.allocateLeastWornZone(tracker, dose)
    dose = math.max(0.001, dose or 1.0)
    local min_v = math.huge
    local best_i = 1
    for i = 1, #tracker.cells do
        if tracker.cells[i] < min_v then
            min_v = tracker.cells[i]
            best_i = i
        end
    end
    tracker.cells[best_i] = tracker.cells[best_i] + dose
    tracker.total_ticks = tracker.total_ticks + 1
    local gy = math.floor((best_i - 1) / tracker.nx)
    local gx = (best_i - 1) % tracker.nx
    return { gx = gx, gy = gy, index = best_i, exposure = tracker.cells[best_i] }
end

--- Computes normalized wear uniformity in [0, 1] (1.0 == all pixels/zones aged identically!).
function OledWear.uniformity(tracker)
    local n = #tracker.cells
    if n == 0 then return 1 end
    local sum = 0
    for i = 1, n do sum = sum + tracker.cells[i] end
    local mean = sum / n
    if mean <= 1e-12 then return 1 end
    local var = 0
    for i = 1, n do
        local d = tracker.cells[i] - mean
        var = var + d * d
    end
    local cv = math.sqrt(var / n) / mean
    return clamp(1 - cv, 0, 1)
end

--- Ambient Home vs Lock Screen state machine.
-- lock_mode: "unlocked" (living non-black ambient Home) | "black_lock" (100% #000000) | "ambient_lock" (touch-locked updating status)
function OledWear.newScreenState()
    return {
        mode = "unlocked",
        tracker = OledWear.newWearTracker(6, 8),
        last_tap_ts = 0,
    }
end

OledWear.state = OledWear.newScreenState()

--- Guaranteed non-black Ambient Home tone vs pure-black Lock Screen tone.
function OledWear.backdropTone(st, phase_s)
    st = st or OledWear.state
    if st.mode == "black_lock" then
        return 0, 0 -- total blackness ONLY on pure-black lock screen!
    end
    -- Living Institutional Gray breath (tones 7..12, never 0!) with slow phase drift so pixels share load
    local breath = 0.5 + 0.5 * math.sin(((phase_s or 0) / 37) * TWO_PI)
    local top_tone = 6.5 + 1.5 * breath
    local bot_tone = 11.5 - 1.5 * breath
    return top_tone, bot_tone
end

--- Builds the compact contextual awareness line rotated across the Ambient Home / Ambient Lock screen.
function OledWear.contextLine(info)
    info = info or {}
    local parts = {}
    parts[#parts + 1] = info.time_str or os.date("%H:%M")
    if info.nodes then
        parts[#parts + 1] = string.format("Q:%d nodes", tonumber(info.nodes) or 1)
    end
    if info.ai_env and info.ai_env ~= "" then
        parts[#parts + 1] = "AI:" .. tostring(info.ai_env)
    end
    if info.battery then
        parts[#parts + 1] = tostring(info.battery) .. "%"
    end
    if info.locked then
        parts[#parts + 1] = "🔒 Double-tap top-right to unlock"
    end
    return table.concat(parts, "  ·  ")
end

return OledWear
