-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
N bodies that pull each other (functions/nBody.function): two, three or more masses in a plane, without any formula for the
path, because there is none for three. Pure: no screen, tested by tests/kos/nbodytest.lua.

    local s = NBody.start("eight")            -- or triangle, burrau, planets, cloud
    s:advance(dt)                             -- the time goes on by dt, in as many small steps as it needs
    s.t, s.x[i], s.y[i], s:energy(), s:formulas()

Each small step is Yoshida's of fourth order (three leapfrogs). Its length follows the two bodies that are nearest for their
mass: ETA * sqrt(r³ / G(m + m')), so that a close pass is walked in tiny steps. The error of the energy tells how right it is.
]]

local NBody = {}
NBody.__index = NBody

NBody.ETA = 0.003
NBody.MOST = 20000 -- small steps in one advance: a phone must answer. What is left of the time is left out and t says so

local C = 2 ^ (1 / 3)
local W1, W0 = 1 / (2 - C), -C / (2 - C)
local DRIFT = { W1 / 2, (W0 + W1) / 2, (W0 + W1) / 2, W1 / 2 }
local KICK = { W1, W0, W1 }

---------------------------------------------------------------- the beginnings

local function rows(list, o)
    local s = { n = #list, m = {}, x = {}, y = {}, vx = {}, vy = {}, t = 0, G = 1, unit = "" }
    for i, r in ipairs(list) do s.m[i], s.x[i], s.y[i], s.vx[i], s.vy[i] = r[1], r[2], r[3], r[4], r[5] end
    for k, v in pairs(o or {}) do s[k] = v end
    return s
end

NBody.STARTS = {}

--- Three equal masses that follow each other on one figure of eight (Chenciner and Montgomery, 2000).
function NBody.STARTS.eight()
    local x, y, u, v = 0.97000436, -0.24308753, 0.93240737, 0.86473146
    return rows({ { 1, x, y, u / 2, v / 2 }, { 1, -x, -y, u / 2, v / 2 }, { 1, 0, 0, -u, -v } }, { pace = 0.03, period = 6.32591398 })
end

--- Lagrange's triangle: three masses at the corners turn about their middle. Not stable for equal masses: it breaks up by itself.
function NBody.STARTS.triangle()
    local v, list = 3 ^ -0.25, {}
    for i = 1, 3 do
        local a = 2 * math.pi * i / 3 + 0.3
        list[i] = { 1, math.cos(a), math.sin(a), -v * math.sin(a), v * math.cos(a) }
    end
    return rows(list, { pace = 0.05, period = 2 * math.pi / v })
end

--- Burrau's problem of 1913: masses 3, 4, 5 at rest at the corners of the triangle 3-4-5. The lightest is thrown out in the end.
function NBody.STARTS.burrau()
    return rows({ { 3, 1, 3, 0, 0 }, { 4, -2, -1, 0, 0 }, { 5, 1, -1, 0, 0 } }, { pace = 0.05 })
end

--- The sun and its inner planets, on circles: astronomical units, years, masses of the sun.
function NBody.STARTS.planets()
    local list = { { 1, 0, 0, 0, 0 } }
    for i, p in ipairs{ { 0.387, 1.66e-7 }, { 0.723, 2.45e-6 }, { 1, 3.0e-6 }, { 1.524, 3.2e-7 } } do
        local a, v = i * 1.7, 2 * math.pi / math.sqrt(p[1])
        list[i + 1] = { p[2], p[1] * math.cos(a), p[1] * math.sin(a), -v * math.sin(a), v * math.cos(a) }
    end
    return rows(list, { G = 4 * math.pi ^ 2, pace = 0.01, unit = "yr" })
end

--- n equal masses, thrown by a seed: the same number gives the same cloud on every device.
function NBody.STARTS.cloud(n, seed)
    local r = seed or 7
    local function rnd() r = (r * 16807) % 2147483647 return r / 2147483647 end
    for _ = 1, 5 do rnd() end
    local list = {}
    for i = 1, n or 5 do
        local a, d = 2 * math.pi * (i + 0.6 * rnd()) / (n or 5), 0.6 + 0.8 * rnd()
        local v = 0.55 / math.sqrt(d)
        list[i] = { 1 / (n or 5), d * math.cos(a), d * math.sin(a), -v * math.sin(a), v * math.cos(a) }
    end
    return rows(list, { pace = 0.05 })
end

--- @param o optional: n (cloud), seed, heavy (the first mass times this), fast (all speeds times this)
function NBody.start(name, o)
    o = o or {}
    local s = NBody.STARTS[name](o.n, o.seed)
    for i = 1, s.n do s.vx[i], s.vy[i] = s.vx[i] * (o.fast or 1), s.vy[i] * (o.fast or 1) end
    s.m[1] = s.m[1] * (o.heavy or 1)
    -- the middle of all mass rests at 0, 0
    local M, sx, sy, px, py = 0, 0, 0, 0, 0
    for i = 1, s.n do
        local m = s.m[i]
        M, sx, sy, px, py = M + m, sx + m * s.x[i], sy + m * s.y[i], px + m * s.vx[i], py + m * s.vy[i]
    end
    s.M, s.name, s.steps, s.reach, s.ax, s.ay = M, name, 0, 0, {}, {}
    for i = 1, s.n do
        s.x[i], s.y[i], s.vx[i], s.vy[i] = s.x[i] - sx / M, s.y[i] - sy / M, s.vx[i] - px / M, s.vy[i] - py / M
        s.reach = math.max(s.reach, math.sqrt(s.x[i] ^ 2 + s.y[i] ^ 2))
    end
    setmetatable(s, NBody)
    s.E0 = s:energy()
    return s
end

---------------------------------------------------------------- the movement

--- Newton's pull on every body. Also the shortest time in which two of them change much.
function NBody:pull()
    local n, G, m, x, y, ax, ay = self.n, self.G, self.m, self.x, self.y, self.ax, self.ay
    local quick = 0
    for i = 1, n do ax[i], ay[i] = 0, 0 end
    for i = 1, n - 1 do
        for j = i + 1, n do
            local dx, dy = x[j] - x[i], y[j] - y[i]
            local r2 = dx * dx + dy * dy
            local k = G / (r2 * math.sqrt(r2))
            ax[i], ay[i] = ax[i] + k * m[j] * dx, ay[i] + k * m[j] * dy
            ax[j], ay[j] = ax[j] - k * m[i] * dx, ay[j] - k * m[i] * dy
            quick = math.max(quick, k * (m[i] + m[j]))
        end
    end
    return 1 / math.sqrt(quick)
end

function NBody:step(dt)
    local n, x, y, vx, vy, ax, ay = self.n, self.x, self.y, self.vx, self.vy, self.ax, self.ay
    for k = 1, 4 do
        local d = DRIFT[k] * dt
        for i = 1, n do x[i], y[i] = x[i] + d * vx[i], y[i] + d * vy[i] end
        if k < 4 then
            self:pull()
            local v = KICK[k] * dt
            for i = 1, n do vx[i], vy[i] = vx[i] + v * ax[i], vy[i] + v * ay[i] end
        end
    end
    self.t, self.steps = self.t + dt, self.steps + 1
end

--- The time goes on by dt. Returns false when a pass was so close that not all of it could be walked.
function NBody:advance(dt)
    local stop = self.t + dt
    for _ = 1, NBody.MOST do
        local left = stop - self.t
        if left <= 1e-14 * math.max(1, stop) then return true end
        self:step(math.min(left, NBody.ETA * self:pull()))
    end
    return false
end

---------------------------------------------------------------- what can be read

function NBody:energy()
    local T, V = 0, 0
    for i = 1, self.n do
        T = T + self.m[i] * (self.vx[i] ^ 2 + self.vy[i] ^ 2) / 2
        for j = i + 1, self.n do
            V = V - self.G * self.m[i] * self.m[j] / math.sqrt((self.x[i] - self.x[j]) ^ 2 + (self.y[i] - self.y[j]) ^ 2)
        end
    end
    return T + V
end

--- The turning of all together. It never changes either.
function NBody:spin()
    local L = 0
    for i = 1, self.n do L = L + self.m[i] * (self.x[i] * self.vy[i] - self.y[i] * self.vx[i]) end
    return L
end

--- The two bodies nearest to each other, and how far apart they are.
function NBody:nearest()
    local a, b, least = 1, 2, math.huge
    for i = 1, self.n do
        for j = i + 1, self.n do
            local r = math.sqrt((self.x[i] - self.x[j]) ^ 2 + (self.y[i] - self.y[j]) ^ 2)
            if r < least then a, b, least = i, j, r end
        end
    end
    return a, b, least
end

function NBody:formulas()
    local E = self:energy()
    local a, b, r = self:nearest()
    local f = {
        ("t = %.2f%s, \\quad E = %.5g, \\quad \\Delta E/E = %.0e"):format(self.t, self.unit ~= "" and "\\,\\mathrm{" .. self.unit .. "}" or "", E, math.abs((E - self.E0) / self.E0)),
        "\\ddot{r}_i = G \\sum_j m_j (r_j - r_i) / |r_j - r_i|^3",
        ("L = %.5g, \\quad |r_%d - r_%d| = %.3g"):format(math.abs(self:spin()) < 1e-12 and 0 or self:spin(), a, b, r),
    }
    for i = 1, math.min(self.n, 3) do
        f[#f + 1] = ("m_%d = %.3g, \\quad r_%d = (%.3f, %.3f)"):format(i, self.m[i], i, self.x[i], self.y[i])
    end
    return f
end

return NBody
