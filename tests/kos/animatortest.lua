-- luajit tests/kos/animatortest.lua
package.path = "frontend/?.lua;" .. package.path
local A = require("apps/kos/animator")
for _, n in ipairs{ 16, 32, 48 } do
    for height = 1, 9 do
        local fire = A.fire(n, height)
        assert(#fire == 4 * n - 1 and fire.from == 2 * n)
        local frames = {}
        A.burn(n, height, function(k, F) frames[k] = F end)
        local p, top = A.play(fire), false
        for k = 1, #fire + 2 * n do -- the changes give the frames back, and after the last one it goes on without a seam
            p:step()
            local at = k <= #fire and k or k - 2 * n
            assert(p.k == at)
            for i = 1, n * n do assert(p.level[i] == math.floor(frames[at][i] / 64)) end
            if k == 2 * n then for i = 1, n * n do assert(p.seen[i], "the whole text is there before it goes round") end end
            if k > 2 * n and p.level[1] > 0 then top = true end
        end
        assert(p.change == fire[p.k])
        -- frame 4n, computed and not repeated, is frame 2n: the fire repeats exactly
        local count = p:state()
        assert(count[1] + count[2] + count[3] + count[4] == n * n and count[1] < n * n)
        A.apply(p.level, p.change) -- once more takes it back
        for i = 1, n * n do assert(p.level[i] == math.floor(frames[p.k - 1][i] / 64)) end
        -- every pixel at most once, and all of them at the end
        local seen, w, h = 0, 201, 77
        A.show(p, w, h, 4, function(x, y, pw, ph, heat)
            assert(x >= 0 and y >= 0 and pw > 0 and ph > 0 and x + pw <= w and y + ph <= h and heat >= 0 and heat <= A.SHADES)
            seen = seen + pw * ph
        end)
        assert(seen == w * h)
    end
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
assert(text == "one\ntwo \\n three" and #fire == #five and fire.back == five.back and fire[40] == five[40] and fire.from == 32)
r = r .. A.add(r, five, "سلام")
assert(#r - size < 50 and select(2, A.read(r)) == "سلام")
local half = A.add(r, three, "x")
fire, text = A.read(r .. half:sub(1, 300))
assert(fire.height == 5 and text == "سلام")
fire, text = A.read(r .. half)
assert(fire.height == 3 and text == "x")
assert(A.read("nothing") == nil)
print("animatortest: ok")
