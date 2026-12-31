-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Phase and the t₋₀ construct (Masih notation, 30 Nov 2026).

Records are indexed like a sequence in programming:

    t₀, t₁, t₂, …      the first record, the second, … (counting forward from the start)
    t₋₁, t₋₂, …        the last record, the one before it, … (counting back from the end)
    t₋₀                NOW: the placeholder of the record that has not happened yet but is active.
                       ∂_t between the last record and now is 0 at the moment of reading, so t₋₀ is the present.

t₋₀ is its own construct, not the number −0: in most languages −0 == 0, so it must never be stored as a
number. Here it is Phase.NOW (prints as "t₋₀"). The span of everything recorded is [t₀, t₋₀]; where a record
sits on it is one number:

    phase(record) = (time(record) − time(t₀)) · 1/(time(t₋₀) − time(t₀))      0 at t₀, 1 at t₋₀

    Phase.NOW                                  the construct
    Phase.isNow(x)                             true for Phase.NOW and the text "-0" / "t₋₀"
    Phase.resolve(i, n)  -> index 1..n, or Phase.NOW      i = 0..n-1 forward, -1..-n backward, NOW/"-0" = now
    Phase.label(k, n)    -> "t₂ = t₋₃"          both names of the k-th record (1-based), and "t₋₀" for now
    Phase.ofTime(t, t_first, t_now)            the phase above
    Phase.recordsFromJournal(text) / Phase.recordsFromChangelog(text) -> { { time =, label = }, ... } oldest first
    Phase.zoom(scale)  -> decade, phase        every power of ten is one cycle (zoom level of a simulation)
    Phase.ring(phase, cells)  -> "t₀ ─────●───── t₋₀"
    Phase.describe(phase)     -> "φ = 0.60"
]]

local Phase = {}

Phase.NOW = setmetatable({}, { __tostring = function() return "t₋₀" end })

function Phase.isNow(x)
    return x == Phase.NOW or x == "-0" or x == "t₋₀" or x == "t-0"
end

local SUB = { ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄", ["5"] = "₅", ["6"] = "₆",
    ["7"] = "₇", ["8"] = "₈", ["9"] = "₉", ["-"] = "₋" }
local function t(i) return "t" .. (tostring(i):gsub(".", SUB)) end

--- Index i (forward from 0, or backward from -1) of n records -> 1-based position, or Phase.NOW.
function Phase.resolve(i, n)
    if Phase.isNow(i) then return Phase.NOW end
    i, n = tonumber(i), tonumber(n) or 0
    if not i or i ~= math.floor(i) then return nil end
    local k = i >= 0 and (i + 1) or (n + i + 1)
    if k < 1 or k > n then return nil end
    return k
end

function Phase.label(k, n)
    if Phase.isNow(k) then return "t₋₀" end
    return t(k - 1) .. " = " .. t(-(n - k + 1))
end

function Phase.ofTime(tm, t_first, t_now)
    tm, t_first, t_now = tonumber(tm), tonumber(t_first), tonumber(t_now)
    if not tm or not t_first or not t_now or t_now <= t_first then return 0 end
    local p = (tm - t_first) * (1 / (t_now - t_first))
    return math.max(0, math.min(1, p))
end

--- "2026-11-17", "2026-11-17T09:36Z", "2026-11-17T09:36:05Z" -> seconds (UTC), comparable with os.time().
function Phase.parseTime(s)
    local y, mo, d, h, mi, se = tostring(s or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T?(%d*):?(%d*):?(%d*)")
    if not y then return nil end
    local utc = { year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h) or 0, min = tonumber(mi) or 0, sec = tonumber(se) or 0, isdst = false }
    -- os.time reads local time; correct by the offset of this machine so the result is UTC.
    local loc = os.time(utc)
    local back = os.date("!*t", loc)
    back.isdst = false
    return loc + (loc - os.time(back))
end

function Phase.recordsFromJournal(text)
    local out = {}
    for stamp, rest in (text or ""):gmatch("\n%- (%d%d%d%d%-%d%d%-%d%dT?[%d:]*Z?) ([^\n]*)") do
        local tm = Phase.parseTime(stamp)
        if tm then out[#out + 1] = { time = tm, label = rest:gsub("`", "") } end
    end
    table.sort(out, function(a, b) return a.time < b.time end)
    return out
end

function Phase.recordsFromChangelog(text)
    local out = {}
    for v, date in ("\n" .. (text or "")):gmatch("\n##%s+(%d+%.%d+%.?%d*)%s*%((%d%d%d%d%-%d%d%-%d%d)%)") do
        out[#out + 1] = { time = Phase.parseTime(date), label = v }
    end
    table.sort(out, function(a, b) return a.time < b.time end)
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
    local r = {}
    for i = 1, cells do r[i] = (i == at) and "●" or "─" end
    return "t₀ " .. table.concat(r) .. " t₋₀"
end

function Phase.describe(p)
    return string.format("φ = %.2f", p)
end

return Phase
