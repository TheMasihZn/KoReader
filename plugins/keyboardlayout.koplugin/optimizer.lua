-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Keyboard layout optimizer: rearranges the 30-key letter block of QWERTY so the
estimated finger travel time for a text is as small as possible.

Pure Lua (5.1-5.4, LuaJIT), no KOReader dependency, so it runs the same inside
KOReader, on a desktop `lua`, or in Termux. Ported from LaTeX/keyboard/optimize.lua
(same cost model, same PARAMS, same search), turned into a module:

    local Optimizer = require("optimizer")
    local result = Optimizer.run{ text = "...", iters = 100000, restarts = 6, seed = 42, fix = ",./;" }
    print(Optimizer.report(result))

Cost model (rough milliseconds):
  * each keypress: Fitts' law B * log2(1 + distance from the finger's home key),
    scaled by finger weakness (pinky slowest, index fastest); home row = 0
  * each bigram: same finger, other key = big penalty + travel; same hand =
    small penalty + per row crossed (inward roll on one row = small bonus);
    other hand = free
Search: simulated annealing over key swaps, then a greedy pass over every pair.
]]

local Optimizer = {}

local function log2(x) return math.log(x) / math.log(2) end

Optimizer.PARAMS = {
    fittsB       = 100,  -- ms per bit of reach difficulty
    sfb          = 80,   -- extra ms when one finger types two different keys in a row
    sameHand     = 15,   -- ms for consecutive keys on the same hand (other finger)
    rowJump      = 20,   -- ms per row crossed inside the same hand
    inwardRoll   = -10,  -- bonus for pinky->index style rolls on one row
    -- L pinky, L ring, L middle, L index, R index, R middle, R ring, R pinky
    fingerWeight = { 1.6, 1.3, 1.1, 1.0, 1.0, 1.1, 1.3, 1.6 },
}

Optimizer.FINGER_NAMES = { "L pinky", "L ring", "L middle", "L index",
                           "R index", "R middle", "R ring", "R pinky" }

local QWERTY = "qwertyuiopasdfghjkl;zxcvbnm,./"
local N = #QWERTY
Optimizer.QWERTY = QWERTY

local STAGGER     = { [0] = 0, 0.25, 0.75 }                   -- top, home, bottom
local COL_FINGER  = { [0] = 1, 2, 3, 4, 4, 5, 5, 6, 7, 8 }    -- column -> finger
local FINGER_HOME = { 0, 1, 2, 3, 6, 7, 8, 9 }                -- finger -> home column

local keys = {}
for i = 1, N do
    local row, col = math.floor((i - 1) / 10), (i - 1) % 10
    local f = COL_FINGER[col]
    keys[i] = { row = row, col = col, x = col + STAGGER[row], y = row,
                finger = f, hand = (f <= 4) and 1 or 2 }
end
Optimizer.keys = keys

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- KC[k]: cost of pressing key k. PC[i][j]: extra cost of key i followed by key j.
local function buildCosts(P)
    local homeKey = {}
    for f = 1, 8 do homeKey[f] = keys[10 + FINGER_HOME[f] + 1] end
    local KC, PC = {}, {}
    for i = 1, N do
        local k = keys[i]
        KC[i] = P.fingerWeight[k.finger] * P.fittsB * log2(1 + dist(k, homeKey[k.finger]))
    end
    for i = 1, N do
        PC[i] = {}
        for j = 1, N do
            local a, b, c = keys[i], keys[j], 0
            if i ~= j then
                if a.finger == b.finger then
                    c = P.sfb + P.fingerWeight[a.finger] * P.fittsB * log2(1 + dist(a, b))
                elseif a.hand == b.hand then
                    c = P.sameHand + P.rowJump * math.abs(a.row - b.row)
                    local inward = (a.hand == 1 and b.finger > a.finger) or (a.hand == 2 and b.finger < a.finger)
                    if inward and a.row == b.row then c = c + P.inwardRoll end
                end
            end
            PC[i][j] = c
        end
    end
    return KC, PC
end

Optimizer.SAMPLE = [[
The speed of a keyboard layout depends on how often each finger has to leave
its home key. When we type ordinary English, a small group of letters shows up
again and again: e, t, a, o, i, n, s, h and r make up most of what we write.
If those letters sit under the strongest fingers on the home row, the hands
barely move and typing feels calm and steady. If they are scattered over the
top and bottom rows, every word turns into a chain of small jumps, and over a
long working day those jumps add up to real time and real strain.

Writing a thesis, a report or a letter is mostly a matter of thinking, but the
hands still carry out thousands of movements for every page. The words that
appear most often are short ones such as the, and, of, to, in, that, with, for,
this, which and there. Their letters should be easy to reach, and the pairs of
letters inside them should be split between the two hands whenever possible,
so that one hand can prepare the next key while the other one is still typing.

Typing the same finger twice in a row is the slowest pattern of all. The finger
has to lift, travel to a different key and press again, while the other nine
fingers simply wait. Good layouts try to keep common pairs like th, he, in, er,
an, re, on, at, en, nd, ti, es, or, te, of, ed, is, it, al, ar, st, to, nt and
ng on separate fingers. Rolling from the outer fingers toward the index finger
on a single row is pleasant, while jumping from the top row to the bottom row
with the same hand feels awkward and should be rare.

Mathematics adds its own vocabulary: equation, function, matrix, vector,
integral, derivative, limit, theorem, proof, lemma, definition, therefore,
because, since, given, assume, suppose, consider, follows, implies, exists,
every, value, point, space, set, group, field, order, sequence, series and
convergence. A layout tuned for technical writing should handle these words
just as gracefully as everyday prose. The goal is not a perfect arrangement,
which does not exist, but one that wastes less motion than the old typewriter
order that was designed for mechanical reasons long before anybody measured
finger travel. Quickly, quietly, the joyful zebra jumped over the lazy fox and
vexed the buzzing wasps; a quiet breeze moved the waxy kelp. Yes, perhaps.
]]

local charId = {}
for c = 1, N do charId[QWERTY:sub(c, c)] = c end
local SHIFTED = { [":"] = ";", ["<"] = ",", [">"] = ".", ["?"] = "/" }

--- Counts unigrams and bigrams of the 30 letter-block keys in `text`.
function Optimizer.count(text)
    local uni, bi = {}, {}
    for a = 1, N do
        uni[a] = 0; bi[a] = {}
        for b = 1, N do bi[a][b] = 0 end
    end
    local totalChars, totalBigrams = 0, 0
    local prev
    for ch in text:lower():gmatch(".") do
        local id = charId[SHIFTED[ch] or ch]
        if id then
            uni[id] = uni[id] + 1
            totalChars = totalChars + 1
            if prev then bi[prev][id] = bi[prev][id] + 1; totalBigrams = totalBigrams + 1 end
        end
        prev = id   -- spaces, digits, etc. break the bigram chain
    end
    return { uni = uni, bi = bi, chars = totalChars, bigrams = totalBigrams }
end

local function copy(t) local r = {} for i = 1, #t do r[i] = t[i] end return r end

--[[--
Runs the optimizer. opts: text (default SAMPLE), iters (100000), restarts (6),
seed (os.time()), fix (keys kept in place), params (overrides PARAMS),
random (function(n) / function() like math.random; default seeded math.random),
onRestart (function(r, restarts, msPerChar)).
Returns { qwerty = pos, best = pos, counts = ..., seed = ..., runs = {...} } or nil, error.
]]
function Optimizer.run(opts)
    opts = opts or {}
    local P = {}
    for k, v in pairs(Optimizer.PARAMS) do P[k] = v end
    for k, v in pairs(opts.params or {}) do P[k] = v end
    local KC, PC = buildCosts(P)
    local iters = opts.iters or 100000
    local restarts = opts.restarts or 6
    local seed = opts.seed or os.time()
    local fix = (opts.fix or ""):lower()
    local random = opts.random
    if not random then
        math.randomseed(seed)
        random = math.random
    end

    local counts = Optimizer.count(opts.text or Optimizer.SAMPLE)
    if counts.chars == 0 then return nil, "the text contains no keys from the letter block" end
    local uni, bi = counts.uni, counts.bi

    local function totalCost(pos)
        local s = 0
        for a = 1, N do
            local pa = pos[a]
            s = s + uni[a] * KC[pa]
            local ba, PCa = bi[a], PC[pa]
            for b = 1, N do
                local w = ba[b]
                if w ~= 0 then s = s + w * PCa[pos[b]] end
            end
        end
        return s
    end

    -- every cost term involving character a or b, each exactly once
    local function partial(pos, a, b)
        local pa, pb = pos[a], pos[b]
        local s = uni[a] * KC[pa] + uni[b] * KC[pb]
        local biA, biB, PCa, PCb = bi[a], bi[b], PC[pa], PC[pb]
        for c = 1, N do
            local pc, biC = pos[c], bi[c]
            if c == a then
                s = s + biA[a] * PCa[pa]
            else
                s = s + biA[c] * PCa[pc] + biC[a] * PC[pc][pa]
            end
            if c == b then
                s = s + biB[b] * PCb[pb]
            elseif c ~= a then
                s = s + biB[c] * PCb[pc] + biC[b] * PC[pc][pb]
            end
        end
        return s
    end

    local function swap(pos, a, b)
        local before = partial(pos, a, b)
        pos[a], pos[b] = pos[b], pos[a]
        return partial(pos, a, b) - before
    end

    local movable = {}
    for c = 1, N do
        if not fix:find(QWERTY:sub(c, c), 1, true) then movable[#movable + 1] = c end
    end
    local M = #movable
    if M < 2 then return nil, "nothing to optimize: every key is fixed" end

    local qwertyPos = {}
    for c = 1, N do qwertyPos[c] = c end

    local function shuffled(pos)
        local p = copy(pos)
        for i = M, 2, -1 do
            local j = random(i)
            local a, b = movable[i], movable[j]
            p[a], p[b] = p[b], p[a]
        end
        return p
    end

    local function anneal(start)
        local pos = copy(start)
        local cost = totalCost(pos)
        local best, bestCost = copy(pos), cost
        local sum = 0
        for _ = 1, 200 do
            local a, b = movable[random(M)], movable[random(M)]
            sum = sum + math.abs(swap(pos, a, b))
            swap(pos, a, b)
        end
        local T = math.max(sum / 200, 1e-9)
        local alpha = (1e-3) ^ (1 / iters)
        for _ = 1, iters do
            local a, b = movable[random(M)], movable[random(M)]
            if a ~= b then
                local d = swap(pos, a, b)
                if d <= 0 or random() < math.exp(-d / T) then
                    cost = cost + d
                    if cost < bestCost - 1e-9 then bestCost = cost; best = copy(pos) end
                else
                    swap(pos, a, b)
                end
            end
            T = T * alpha
        end
        return best
    end

    local function polish(pos)
        local improved = true
        while improved do
            improved = false
            for i = 1, M - 1 do
                for j = i + 1, M do
                    local a, b = movable[i], movable[j]
                    if swap(pos, a, b) < -1e-9 then improved = true else swap(pos, a, b) end
                end
            end
        end
        return pos
    end

    local bestPos, bestCost
    local runs = {}
    for r = 1, restarts do
        local start = (r == 1) and qwertyPos or shuffled(qwertyPos)
        local p = polish(anneal(start))
        local c = totalCost(p)
        runs[r] = c / counts.chars
        if opts.onRestart then opts.onRestart(r, restarts, runs[r]) end
        if not bestCost or c < bestCost then bestPos, bestCost = p, c end
    end

    local result = { qwerty = qwertyPos, best = bestPos, counts = counts, seed = seed,
                     runs = runs, fix = fix, iters = iters, restarts = restarts }
    result.totalCost = totalCost
    return result
end

--- Statistics of one layout (pos[c] = key index of character c).
function Optimizer.stats(result, pos)
    local counts = result.counts
    local uni, bi = counts.uni, counts.bi
    local s = { cost = result.totalCost(pos) / counts.chars, load = {}, home = 0, sfb = 0, alt = 0, scissor = 0 }
    for f = 1, 8 do s.load[f] = 0 end
    for c = 1, N do
        local k = keys[pos[c]]
        s.load[k.finger] = s.load[k.finger] + uni[c]
        if k.row == 1 then s.home = s.home + uni[c] end
    end
    for a = 1, N do
        for b = 1, N do
            local w = bi[a][b]
            if w > 0 then
                local ka, kb = keys[pos[a]], keys[pos[b]]
                if a ~= b and ka.finger == kb.finger then s.sfb = s.sfb + w end
                if ka.hand ~= kb.hand then s.alt = s.alt + w
                elseif math.abs(ka.row - kb.row) == 2 then s.scissor = s.scissor + w end
            end
        end
    end
    local pct = function(x, t) return t > 0 and 100 * x / t or 0 end
    for f = 1, 8 do s.load[f] = pct(s.load[f], counts.chars) end
    s.home = pct(s.home, counts.chars)
    s.sfb, s.alt, s.scissor = pct(s.sfb, counts.bigrams), pct(s.alt, counts.bigrams), pct(s.scissor, counts.bigrams)
    return s
end

--- The layout as a 30-character string, row by row (key order of QWERTY).
function Optimizer.layoutString(pos)
    local at = {}
    for c = 1, N do at[pos[c]] = QWERTY:sub(c, c) end
    return table.concat(at)
end

function Optimizer.draw(pos)
    local at = {}
    for c = 1, N do at[pos[c]] = QWERTY:sub(c, c):upper() end
    local lines = {}
    local indent = { [0] = "  ", "   ", "     " }
    for row = 0, 2 do
        local cells = {}
        for col = 0, 9 do
            cells[#cells + 1] = "[" .. at[row * 10 + col + 1] .. "]"
            if col == 4 then cells[#cells + 1] = " " end
        end
        lines[#lines + 1] = indent[row] .. table.concat(cells, " ")
    end
    return table.concat(lines, "\n")
end

--- Full text report, same content as the command line script prints.
function Optimizer.report(result, corpusName)
    local out = {}
    local function p(s) out[#out + 1] = s end
    p(("corpus: %s (%d keys, %d pairs), seed %d"):format(corpusName or "built-in English sample",
        result.counts.chars, result.counts.bigrams, result.seed))
    for r, v in ipairs(result.runs) do p(("  run %d/%d: %.1f ms/char"):format(r, #result.runs, v)) end
    local function section(title, pos)
        local s = Optimizer.stats(result, pos)
        p(("\n== %s ==\n"):format(title))
        p(Optimizer.draw(pos))
        p(("\n  travel time      %7.1f ms/char"):format(s.cost))
        p(("  home row usage   %6.1f %%"):format(s.home))
        p(("  same-finger pairs%6.1f %%"):format(s.sfb))
        p(("  hand alternation %6.1f %%"):format(s.alt))
        p(("  row-skip pairs   %6.1f %%"):format(s.scissor))
        local loads = {}
        for f = 1, 8 do loads[#loads + 1] = ("%s %.1f%%"):format(Optimizer.FINGER_NAMES[f], s.load[f]) end
        p("  finger load      " .. table.concat(loads, ", ", 1, 4))
        p("                   " .. table.concat(loads, ", ", 5, 8))
        return s
    end
    local q = section("QWERTY", result.qwerty)
    local o = section("Optimized", result.best)
    p(("\nestimated travel time saved: %.1f %%"):format(100 * (1 - o.cost / q.cost)))
    p("layout string (row by row): " .. Optimizer.layoutString(result.best))
    return table.concat(out, "\n"), q, o
end

return Optimizer
