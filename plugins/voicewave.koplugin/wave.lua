-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Voice wave, the pure part: from microphone loudness to what the strip shows. No screen, no
KOReader: tested on a desktop Lua (tools/corridor/voicewave_test.lua).

    local Wave = require("wave")
    local st = Wave.new()
    Wave.step(st, level_db, bands, dt)   -- level in dBFS (-90..0), bands {low, mid, high} 0..1 or nil
    st.amp      -- 0..1, how strongly to animate (smoothed)
    st.talking  -- the voice is above the room's noise right now
    st.active   -- talking, or stopped less than HOLD seconds ago (the animation stays up)
    Wave.bars(st, t)    -- four heights 0..1 (Gemini Live style pills), t = seconds
    Wave.glow(st)       -- 0..1, the glow rising from the bottom edge

The noise floor follows the room: it drops at once to anything quieter and creeps up slowly, so a
fan or traffic does not count as talking, but a voice 9 dB above it does.
]]

local Wave = {
    HOLD = 1.2,          -- seconds the animation stays after the voice stops
    TALK_DB = 9,         -- dB above the noise floor that count as talking
    FULL_DB = 30,        -- dB above the floor that move the pills all the way
    FLOOR_RISE = 1.5,    -- dB per second the floor creeps up (a louder room)
    START_FLOOR = -60,
}

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function Wave.new()
    return { floor = Wave.START_FLOOR, amp = 0, talking = false, active = false, quiet = math.huge,
             bands = { 0.5, 0.5, 0.5 }, level = -90 }
end

--- Advances the state by dt seconds with a new measurement. level_db nil = microphone off.
function Wave.step(st, level_db, bands, dt)
    dt = clamp(dt or 0.066, 0.001, 1)
    if level_db == nil then
        st.amp, st.talking, st.active, st.quiet = 0, false, false, math.huge
        return st
    end
    level_db = clamp(level_db, -90, 0)
    st.level = level_db
    if level_db < st.floor then
        st.floor = st.floor + (level_db - st.floor) * 0.5
    else
        st.floor = math.min(level_db, st.floor + Wave.FLOOR_RISE * dt)
    end
    local above = level_db - st.floor
    st.talking = above >= Wave.TALK_DB
    local target = clamp((above - Wave.TALK_DB * 0.5) / Wave.FULL_DB, 0, 1)
    if not st.talking then target = target * 0.3 end
    -- fast attack, slower release, independent of the frame rate
    local k = target > st.amp and (1 - math.exp(-dt / 0.05)) or (1 - math.exp(-dt / 0.25))
    st.amp = st.amp + (target - st.amp) * k
    if st.talking then st.quiet = 0 else st.quiet = st.quiet + dt end
    st.active = st.quiet < Wave.HOLD
    if bands then
        for i = 1, 3 do
            local b = clamp(bands[i] or 0.5, 0, 1)
            st.bands[i] = st.bands[i] + (b - st.bands[i]) * (1 - math.exp(-dt / 0.1))
        end
    end
    return st
end

-- Four pills: each has its own speed and phase, and leans on one band (low, mid, mid, high),
-- so a deep voice and a hiss move them differently.
local PILLS = {
    { speed = 7.1, phase = 0.0, band = 1 },
    { speed = 9.3, phase = 1.7, band = 2 },
    { speed = 8.2, phase = 3.1, band = 2 },
    { speed = 10.6, phase = 4.4, band = 3 },
}

--- Heights 0..1 of the four pills at time t. Silent: all 0 (round dots).
function Wave.bars(st, t)
    local out = {}
    for i, p in ipairs(PILLS) do
        local wobble = 0.55 + 0.45 * math.sin(t * p.speed + p.phase)
        local lean = 0.6 + 0.8 * (st.bands[p.band] or 0.5)
        out[i] = clamp(st.amp * wobble * lean, 0, 1)
    end
    return out
end

function Wave.glow(st)
    return clamp(st.amp * 1.2, 0, 1)
end

--- Pure geometry: the four pills in a strip of w x h px, from their heights 0..1.
-- Each pill is { x, y, w, h }; a height of 0 is a round dot of the pill's width.
function Wave.layout(w, h, heights, pill_w, gap)
    pill_w = math.max(2, math.floor(pill_w))
    gap = math.max(1, math.floor(gap))
    local total = 4 * pill_w + 3 * gap
    local x0 = math.floor((w - total) / 2)
    local max_h = math.max(pill_w, h - 2 * math.floor(h * 0.18))
    local rects = {}
    for i = 1, 4 do
        local ph = math.floor(pill_w + (max_h - pill_w) * clamp(heights[i] or 0, 0, 1) + 0.5)
        rects[i] = { x = x0 + (i - 1) * (pill_w + gap), y = math.floor((h - ph) / 2), w = pill_w, h = ph }
    end
    return rects
end

--- Pure: horizontal inset of row `row` (0-based) of a pill w wide and h tall, for round ends.
function Wave.pillInset(row, w, h)
    local r = w / 2
    local dy
    if row < r then dy = r - row - 0.5
    elseif row >= h - r then dy = row - (h - r) + 0.5
    else return 0 end
    if dy >= r then return math.floor(r) end
    return math.floor(r - math.sqrt(r * r - dy * dy) + 0.5)
end

return Wave
