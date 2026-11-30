--[[--
Phase: where something stands on one cycle, as a single number.

A cycle runs from t₀ to t₋₀. t₋₀ is the same point as t₀ reached from the other side, so the scale is a circle:
only the middle is shown, and one number says where we are on it.

    phase = frame · 1/frames_in_cycle            (0 at t₀, back to 0 at t₋₀)

Two uses:

  * Versions of the fork (OS updates): every released version is a frame. The cycle ends at a target version
    (setting kos_phase_target, default "1.0.0", the version where the fork is the OS). This is a working
    choice, not something Masih has fixed: he asked where the cycle ends and has not answered yet.

        Phase.ofVersion("0.6.0", "1.0.0")  -> 0.6

  * Zoom level of a simulation: every power of ten is one full cycle, so a zoom shows as a decade plus a phase.

        Phase.zoom(250)  -> 2, 0.398   (10^2, 39.8 % of the way to 10^3)

    Phase.of(frame, total)            -> phase in [0, 1), wrapped
    Phase.versionValue("0.6.0")       -> 0.6   (major + minor·1/10 + patch·1/100)
    Phase.versionsFromChangelog(text) -> { "0.6.0", "0.5.0", ... } newest first
    Phase.ring(phase, cells)          -> "t₀ ─────●───── t₋₀"  text ring for e-ink
    Phase.describe(phase)             -> "φ = 0.60"
]]

local Phase = {}

function Phase.of(frame, total)
    frame, total = tonumber(frame) or 0, tonumber(total) or 0
    if total <= 0 then return 0 end
    local p = (frame / total) % 1
    if p < 0 then p = p + 1 end
    return p
end

function Phase.versionValue(v)
    local a, b, c = tostring(v or ""):match("^%s*v?(%d+)%.?(%d*)%.?(%d*)")
    if not a then return nil end
    return tonumber(a) + (tonumber(b) or 0) * (1 / 10) + (tonumber(c) or 0) * (1 / 100)
end

--- Phase of a version on the cycle that ends at `target`. At the target itself the phase is 0 again (t₋₀ = t₀),
-- and `reached` is true so a screen can say so instead of showing 0.
function Phase.ofVersion(v, target)
    local x, t = Phase.versionValue(v), Phase.versionValue(target or "1.0.0")
    if not x or not t or t <= 0 then return 0, false end
    local p = Phase.of(x, t)
    return p, x >= t
end

function Phase.versionsFromChangelog(text)
    local out = {}
    for v in (text or ""):gmatch("\n##%s+(%d+%.%d+%.?%d*)") do out[#out + 1] = v end
    local first = (text or ""):match("^##%s+(%d+%.%d+%.?%d*)")
    if first then table.insert(out, 1, first) end
    return out
end

--- Zoom as decade and phase: scale 1 is 10^0, phase 0; scale 10 starts the next cycle.
function Phase.zoom(scale)
    scale = tonumber(scale)
    if not scale or scale <= 0 then return nil end
    local l = math.log(scale) / math.log(10)
    local decade = math.floor(l + 1e-9)
    local p = l - decade
    if p < 1e-9 then p = 0 end
    return decade, p
end

function Phase.ring(p, cells)
    cells = math.max(3, math.floor(tonumber(cells) or 21))
    local at = math.floor(p * (cells - 1) + 0.5) + 1
    local t = {}
    for i = 1, cells do t[i] = (i == at) and "●" or "─" end
    return "t₀ " .. table.concat(t) .. " t₋₀"
end

function Phase.describe(p)
    return string.format("φ = %.2f", p)
end

return Phase
