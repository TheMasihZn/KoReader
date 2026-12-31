-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Dice: a list of rolls without an end, how far its last N are from pure chance, and what that says about the next roll
(functions/diceForecast.function). Pure, tested by tests/kos/dicetest.lua.

    local d = Dice.new{ die = "fair" | "loaded" | "sticky" | "own", seed = 1, bias = 0.3 }
    d:roll(k)                  -- k more rolls (not for "own"); d:add(face) writes one down
    d:window(N)                -- the last N: count, share and z of each face, chi², p
    d:forecast()               -- the chance of each face to come next, and how sure it is that the die is not fair
    d.score                    -- the forecasts made so far, against always saying 1/6

A window of N rolls of a fair die has N/6 of each face, give or take sqrt(N * 5/36): the normal distribution.
z says how many of these a face is away. chi² takes the six together; p is how often a fair die is at least that far away.

A distance alone is not a forecast: a fair die has one too, and has no memory. So the forecast weighs three explanations by
how well each of them foretold all rolls so far (Bayes):
    fair    every face 1/6, always
    loaded  each face has a share of its own, learnt by counting
    sticky  the share depends on the roll before, learnt by counting pairs
For a fair die the weight goes to "fair" and the forecast to 1/6; for another one the distance turns into a real advantage.
]]

local Dice = {}
Dice.__index = Dice

Dice.WINDOWS = { 2, 6, 10, 20, 100, 1000, 30000 }
Dice.PRIOR = { fair = 0.98, loaded = 0.01, sticky = 0.01 } -- before the first roll
local NAMES = { "fair", "loaded", "sticky" }

local function six(v) return { v, v, v, v, v, v } end

--- The chance that chi² of five free faces is at least x.
function Dice.tail(x)
    if x <= 0 then return 1 end
    -- erfc(sqrt(x/2)) by Numerical Recipes, then the two steps up to five
    local z = math.sqrt(x / 2)
    local t = 1 / (1 + 0.5 * z)
    local erfc = t * math.exp(-z * z - 1.26551223 + t * (1.00002368 + t * (0.37409196 + t * (0.09678418 + t * (-0.18628806 + t * (0.27886807
        + t * (-1.13520398 + t * (1.48851587 + t * (-0.82215223 + t * 0.17087277)))))))))
    return math.min(1, erfc + math.sqrt(2 * x / math.pi) * math.exp(-x / 2) * (1 + x / 3))
end

function Dice.new(o)
    o = o or {}
    local self = setmetatable({ die = o.die or "fair", bias = o.bias or 0.3, seed = (o.seed or 1) % 2147483646 + 1, rolls = {}, seen = {}, n = 0,
        count = six(0), pairs = {}, weight = { fair = Dice.PRIOR.fair, loaded = Dice.PRIOR.loaded, sticky = Dice.PRIOR.sticky },
        score = { n = 0, hits = 0, bits = 0, money = 0 } }, Dice)
    for i = 1, 6 do self.pairs[i], self.seen[i] = six(0), { [0] = 0 } end
    for _ = 1, 10 do self:rnd() end
    for _, face in ipairs(o.rolls or {}) do self:add(face) end
    return self
end

-- MINSTD with a shuffle: the same seed gives the same rolls on every device.
function Dice:rnd()
    self.seed = self.seed * 48271 % 2147483647
    local a = self.seed
    self.seed = self.seed * 48271 % 2147483647
    return (a * 4.656612875245797e-10 + self.seed * 2.168404349e-19) % 1
end

--- What the thrown die really does: the chances of its next roll. The forecast never sees this.
function Dice:truth()
    local p = six(1 / 6)
    if self.die == "loaded" then
        p = six((1 - self.bias) / 6) -- the six is heavier
        p[6] = p[6] + self.bias
    elseif self.die == "sticky" and self.n > 0 then
        p = six((1 - self.bias) / 6) -- it likes to stay as it lies
        p[self.rolls[self.n]] = p[self.rolls[self.n]] + self.bias
    end
    return p
end

function Dice:roll(k)
    for _ = 1, k or 1 do
        local p, u, face = self:truth(), self:rnd(), 6
        for i = 1, 5 do
            u = u - p[i]
            if u < 0 then face = i break end
        end
        self:add(face)
    end
end

--- Each explanation's own chances for the next roll.
function Dice:says()
    local loaded, sticky, last = {}, {}, self.rolls[self.n]
    local from = last and self.pairs[last] or six(0)
    local sum = from[1] + from[2] + from[3] + from[4] + from[5] + from[6]
    for i = 1, 6 do
        loaded[i] = (self.count[i] + 1) / (self.n + 6)
        sticky[i] = (from[i] + 1) / (sum + 6)
    end
    return { fair = six(1 / 6), loaded = loaded, sticky = sticky }
end

--- The chance of each face to come next, the likeliest face, and the weight of "this die is not fair" (0 … 1).
function Dice:forecast()
    local says, p, best = self:says(), six(0), 1
    for i = 1, 6 do
        for _, name in ipairs(NAMES) do p[i] = p[i] + self.weight[name] * says[name][i] end
        if p[i] > p[best] + 1e-12 then best = i end
    end
    return p, best, 1 - self.weight.fair
end

--- Writes a roll down. First the forecast for it is scored, then learnt from: no forecast ever knows its own roll.
function Dice:add(face)
    local says, total = self:says(), 0
    local p, best = self:forecast()
    local s = self.score
    s.n, s.hits = s.n + 1, s.hits + (best == face and 1 or 0)
    s.bits = s.bits + math.log(p[face] * 6) / math.log(2)
    s.money = s.money + (best == face and 5 or -1) -- one coin on the likeliest face, paid as a fair table pays: five for one
    for _, name in ipairs(NAMES) do
        self.weight[name] = math.max(1e-300, self.weight[name] * says[name][face])
        total = total + self.weight[name]
    end
    for _, name in ipairs(NAMES) do self.weight[name] = self.weight[name] / total end
    if self.n > 0 then self.pairs[self.rolls[self.n]][face] = self.pairs[self.rolls[self.n]][face] + 1 end
    self.n = self.n + 1
    self.rolls[self.n], self.count[face] = face, self.count[face] + 1
    for i = 1, 6 do self.seen[i][self.n] = self.count[i] end -- so that any window is asked at once
end

--- The last N rolls (or all, when there are fewer).
function Dice:window(N)
    N = math.min(N, self.n)
    local w = { n = N, count = {}, share = {}, z = {}, chi2 = 0, p = 1 }
    local want, spread = N / 6, math.sqrt(N * 5 / 36)
    for i = 1, 6 do
        local c = self.seen[i][self.n] - self.seen[i][self.n - N]
        w.count[i], w.share[i], w.z[i] = c, N > 0 and c / N or 0, N > 0 and (c - want) / spread or 0
        if N > 0 then w.chi2 = w.chi2 + (c - want) ^ 2 / want end
    end
    if N > 0 then w.p = Dice.tail(w.chi2) end
    return w
end

return Dice
