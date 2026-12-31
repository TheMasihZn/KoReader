-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The controls on a ball that is held at its middle, in a corner of the screen (masih, 2026-12-31 17:22): a finger turns it, and what was not
under the hand comes under the hand; then it is tapped. A quarter of it is seen, so the table loses less room than to a square.

    points(n)            n places on the unit sphere, as far from each other as whole things are (a spiral of equal areas)
    lift(x, y)           the point of the sphere that is seen at x, y (in radii from its middle, z towards you), or nil beside it
    turn(M, a, b)        M after the turn that brings the point a to b the shortest way: what lies under the finger stays under it
    best(share, thing, W, H, table)  how large it shall be, see below: radius in pixels, places, mean number of steps
    order(P, x, y)       the places by how near they are to x, y when nothing is turned: what is used most lies best
    apply(M, p)          where p is after the turn; z = how large it is seen there, 1 = straight ahead, below 0 = behind

M = { nine numbers }, rows first; it stays a rotation (made straight again after each turn). Pure.
Test: luajit tools/corridor/ball_test.lua. Function: endlessWall.
]]

local Ball = { UNIT = { 1, 0, 0, 0, 1, 0, 0, 0, 1 } }
local sqrt, cos, sin = math.sqrt, math.cos, math.sin

function Ball.points(n)
    local out, golden = {}, math.pi * (3 - sqrt(5))
    for i = 1, n do
        local z = 1 - (2 * i - 1) / n
        local r = sqrt(1 - z * z)
        out[i] = { r * cos(golden * i), r * sin(golden * i), z }
    end
    return out
end

function Ball.lift(x, y)
    local rest = 1 - x * x - y * y
    if rest < 0 then return nil end
    return { x, y, sqrt(rest) }
end

function Ball.apply(M, p)
    return { M[1] * p[1] + M[2] * p[2] + M[3] * p[3], M[4] * p[1] + M[5] * p[2] + M[6] * p[3], M[7] * p[1] + M[8] * p[2] + M[9] * p[3] }
end

local function straight(M) -- rows of length 1 at right angles
    local l = sqrt(M[1] ^ 2 + M[2] ^ 2 + M[3] ^ 2)
    local a, b, c = M[1] / l, M[2] / l, M[3] / l
    local k = a * M[4] + b * M[5] + c * M[6]
    local d, e, f = M[4] - k * a, M[5] - k * b, M[6] - k * c
    l = sqrt(d * d + e * e + f * f)
    d, e, f = d / l, e / l, f / l
    return { a, b, c, d, e, f, b * f - c * e, c * d - a * f, a * e - b * d }
end

function Ball.turn(M, a, b)
    local x, y, z = a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] -- a x b
    local c = a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    if c < -0.999 then return M end
    local k = 1 / (1 + c)
    local R = { c + k * x * x, k * x * y - z, k * x * z + y, k * x * y + z, c + k * y * y, k * y * z - x, k * x * z - y, k * y * z + x, c + k * z * z }
    local out = {}
    for i = 0, 2 do for j = 1, 3 do out[3 * i + j] = R[3 * i + 1] * M[j] + R[3 * i + 2] * M[3 + j] + R[3 * i + 3] * M[6 + j] end end
    return straight(out)
end

function Ball.order(P, x, y)
    local best, out = Ball.lift(x, y), {}
    for i in ipairs(P) do out[i] = i end
    local function far(i) local p = P[i] return (p[1] - best[1]) ^ 2 + (p[2] - best[2]) ^ 2 + (p[3] - best[3]) ^ 2 end
    table.sort(out, function(a, b) local d, e = far(a), far(b) if d ~= e then return d < e end return a < b end)
    return out
end

--- Space and time in one unit (masih, 2026-12-31 17:23: the ball saves room and costs steps; both are to be made best together). The unit is one step
-- of the hand, a tap or a turn. A ball of radius R hides the part a = (pi R^2 / 4) / (W H) of the table: what lies there needs one step more. A
-- control that is not in front needs its turns first. With `onTable` = the part of all taps that are for the table, and share[k] = that of control k:
--
--     J(R) = onTable * a(R) + (1 - onTable) * sum share[k] * turns[k](R)            the R with the least J
--
-- share is sorted, the most used first, and it gets the best places: no other order has fewer steps. Two things are `thing` pixels apart, in whole
-- half quanta of R; a smaller ball has fewer places, so it must be large enough for all.
local AT = { -0.5, -0.5 }          -- where the thumb meets it, seen from its middle
local FRONT, TURN = 0.45, 1        -- seen well from this z on; one turn brings about one radian
function Ball.best(share, thing, W, H, onTable, balls)
    local n, least = #share, nil
    for k = 4, 40 do
        local R = k * thing / 4
        local places = math.floor((3.09 * R / thing) ^ 2)
        if places >= n and R <= math.min(W, H) / 2 then
            local P, J = Ball.points(places), onTable * (balls or 1) * math.pi * R * R / 4 / (W * H)
            for i, at in ipairs(Ball.order(P, AT[1], AT[2])) do
                if i > n then break end
                local t = Ball.turns(P[at], thing / R)
                J = J + (1 - onTable) * share[i] * t
            end
            if not least or J < least.J then least = { R = R, places = places, J = J } end
        end
    end
    if not least then -- more things than any ball in this window has room for: the largest one
        local R = math.min(W, H) / 2
        least = { R = R, places = n, J = 1 }
    end
    return least.R, least.places, least.J
end

--- How many turns until p is in front, whole and inside the quarter.
function Ball.turns(p, width)
    local x, y, z = p[1], p[2], p[3]
    local edge = width / 4
    if z >= FRONT and x <= -edge and y <= -edge then return 0 end
    local a = math.acos(math.max(-1, math.min(1, (x * AT[1] + y * AT[2] + z * sqrt(0.5)))))
    return math.max(1, math.ceil(a / TURN - 0.5))
end

return Ball
