-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/animatortest.lua
package.path = "frontend/?.lua;" .. package.path
local A = require("apps/kos/animator")
local formula = require("apps/kos/animations")[1]
local function level(v) return math.min(3, math.floor(v * formula.bright / 256)) end
for _, n in ipairs{ 16, 32, 48 } do
    for _, heat in ipairs{ 1, 5, 9 } do
        local fire = A.fire(n, heat)
        assert(#fire == 2 * n and fire.from == 1 and fire.id == "fire")
        local frames = {}
        A.burn(n, heat, formula, function(k, u) frames[k] = { unpack(u) } end) -- the next frame is made in the same table
        local p = A.play(fire)
        for k = 1, #fire + n do -- the changes give the frames back, and after the last one it goes on without a seam
            p:step()
            local at = k <= #fire and k or k - 2 * n
            assert(p.k == at)
            for i = 1, n * n do assert(p.level[i] == level(frames[at][i])) end
        end
        assert(p.change == fire[p.k])
        -- it repeats exactly: burning twice as long before gives the same frames
        local rounds = A.ROUNDS
        A.ROUNDS = 2 * rounds
        A.burn(n, heat, formula, function(k, u) for i = 1, n * n do assert(u[i] == frames[k][i], "not in its circle") end end)
        A.ROUNDS = rounds
        local count = p:state()
        assert(count[1] + count[2] + count[3] + count[4] == n * n and (heat == 1 or count[1] < n * n))
        A.apply(p.level, p.change) -- once more takes it back
        for i = 1, n * n do assert(p.level[i] == level(frames[p.k - 1][i])) end
        -- every pixel at most once, and all of them at the end
        local seen, w, h = 0, 201, 77
        A.show(p, w, h, 4, function(x, y, pw, ph, heat)
            assert(x >= 0 and y >= 0 and pw > 0 and ph > 0 and x + pw <= w and y + ph <= h and heat >= 0 and heat <= A.SHADES)
            seen = seen + pw * ph
        end)
        assert(seen == w * h)
    end
end
do -- any frame, forward and back
    local fire = A.fire(16, 9)
    local p = A.play(fire)
    for _, k in ipairs{ 20, 3, 32, 31, 0, 7 } do
        local q = A.play(fire)
        for _ = 1, k do q:step() end
        p:go(k)
        assert(p.k == k and p.change == (fire[k] or "") and table.concat(p.level) == table.concat(q.level))
    end
end
do -- between two frames, also over the seam
    local fire = A.fire(16, 9)
    local p, q = A.play(fire), A.play(fire)
    for _ = 1, #fire + 2 do
        p:step()
        q:go(p.k == #fire and 1 or p.k + 1)
        p:between(0.25)
        for i, v in ipairs(p.level) do assert(math.abs(p.seen[i] - (0.75 * v + 0.25 * q.level[i])) < 1e-9) end
        p:between(0)
        assert(not p.seen)
        p:between(0.9)
    end
    p:step()
    assert(not p.seen)
end
-- pack and apply
assert(A.pack({ 0, 0, 0, 0, 3 }, { 0, 1, 1, 0, 0 }) == ".2a.c")
assert(A.pack({ 1, 2 }, { 1, 2 }) == "" and A.pack({ 0, 0, 0 }, { 3, 0, 0 }) == "c")
-- the record: a second text costs one line, the same text nothing, half a fire doesn't count
local five, three = A.fire(16, 5), A.fire(16, 3)
local r = A.add("", five, "one\ntwo \\n three")
local size = #r
assert(A.add(r, five, "one\ntwo \\n three") == "")
local fire, text = A.read(r)
assert(text == "one\ntwo \\n three" and #fire == #five and fire.back == five.back and fire[20] == five[20] and fire.from == 1)
r = r .. A.add(r, five, "سلام")
assert(#r - size < 50 and select(2, A.read(r)) == "سلام")
local half = A.add(r, three, "x")
fire, text = A.read(r .. half:sub(1, 300))
assert(fire.heat == 5 and text == "سلام")
fire, text = A.read(r .. half)
assert(fire.heat == 3 and text == "x")
local kind
r = r .. half .. A.add(r .. half, three, "l\t6\t1\tM 0 0\n", "letters")
fire, text, kind = A.read(r)
assert(kind == "letters" and text == "l\t6\t1\tM 0 0\n" and fire.heat == 3)
-- another formula as data, and what Fourier's equation does with one spark: it spreads the same to all sides and only gets less
local still = { id = "still", weights = { 0, 1, 0, 1, 4, 1, 0, 1, 0 }, up = 0, keep = 255, spark = 0, sparks = 0, bright = 14, frames = 1 }
local dark = A.fire(16, 5, still)
for k = 1, #dark do assert(dark[k] == "") end
assert(A.read("nothing") == nil)
print("animatortest: ok")
