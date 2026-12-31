-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
MATLAB's own arithmetic for programs translated from MATLAB (functions/translateProgram.function).
Stored once; every translated program uses this file instead of its own copy.
Only what differs from Lua or is missing there. A vector is a Lua list, first element 1, as in MATLAB.
]]
local Mat = {}

local EPS = 2 ^ -52

function Mat.fix(x) return x < 0 and math.ceil(x) or math.floor(x) end

--- Halves go away from zero: round(-2.5) = -3.
function Mat.round(x)
    local whole = Mat.fix(x)
    if math.abs(x - whole) >= 0.5 then whole = whole + (x < 0 and -1 or 1) end
    return whole
end

function Mat.sign(x) return x > 0 and 1 or x < 0 and -1 or 0 end

--- mod has the sign of y, rem the sign of x; mod(x, 0) = x.
function Mat.mod(x, y) return y == 0 and x or x - math.floor(x / y) * y end
function Mat.rem(x, y) return x - Mat.fix(x / y) * y end

--- a:step:b, the end included; empty when the end lies behind the start.
function Mat.colon(a, step, b)
    local out = {}
    if step == 0 then return out end
    local n = math.floor((b - a) / step * (1 + 3 * EPS) + (a == b and 0 or 3 * EPS))
    for i = 0, n do out[i + 1] = a + i * step end
    if out[1] and ((step > 0 and out[#out] > b) or (step < 0 and out[#out] < b)) then out[#out] = b end
    return out
end

--- n points from a to b, both included exactly; counted from both ends, as GNU Octave does it.
function Mat.linspace(a, b, n)
    local out = { a }
    local step = (b - a) / (n - 1)
    for i = 1, math.floor((n + 1) / 2) - 1 do
        out[i + 1] = a + i * step
        out[n - i] = b - i * step
    end
    if n > 1 and n % 2 == 1 and a == -b then out[(n + 1) / 2] = 0 end
    out[n] = b
    return out
end

function Mat.zeros(n)
    local out = {}
    for i = 1, n do out[i] = 0 end
    return out
end

function Mat.sum(v)
    local s = 0
    for i = 1, #v do s = s + v[i] end
    return s
end
function Mat.mean(v) return Mat.sum(v) / #v end

--- Standard deviation with n - 1 below the line, as std(v).
function Mat.std(v)
    if #v == 1 then return 0 end
    local m, s = Mat.mean(v), 0
    for i = 1, #v do s = s + (v[i] - m) ^ 2 end
    return math.sqrt(s / (#v - 1))
end

--- NaN is left out, as in max(v) and min(v).
function Mat.max(v)
    local best
    for i = 1, #v do if v[i] == v[i] and (not best or v[i] > best) then best = v[i] end end
    return best or 0 / 0
end
function Mat.min(v)
    local best
    for i = 1, #v do if v[i] == v[i] and (not best or v[i] < best) then best = v[i] end end
    return best or 0 / 0
end

return Mat
