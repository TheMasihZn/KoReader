-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/formulafieldtest.lua
package.path = "frontend/?.lua;" .. package.path
local A, F = require("apps/kos/animator"), require("apps/kos/formulafield")
-- UniOS's own fire written as a formula is the same fire, bit by bit
local FIRE = [[
# Fire
ξ = if(noise(1) < heat/1000, 255, 0)
s = min(255, last(u) + ξ)
u = floor((24·s + 4·laplace(s))·246/6144)
light = floor(u·14/256)/4
]]
local fire = assert(F.read(FIRE))
assert(fire.usesHeat and fire.title == "Fire" and #fire.inputs == 0)
for _, n in ipairs{ 16, 32, 48 } do
    for _, heat in ipairs{ 1, 5, 9 } do
        local a, b = A.fire(n, heat), A.fire(n, heat, fire)
        assert(#a == #b and a.back == b.back and b.jump == 0)
        for k = 1, #a do assert(a[k] == b[k]) end
    end
end
local function frames(text, n, values)
    local f = assert(F.read(text)):with(values)
    local out, player = {}, A.play(A.fire(n, 5, f))
    for k = 1, #player.fire do
        player:step()
        out[k] = table.concat(player.level)
    end
    return out, player.fire, f
end
-- places: x to the right, y down, near(u, right, down), all sides joined
assert(frames("light = if(x < 0.25, 1, 0)", 4)[1] == "3000300030003000")
assert(frames("light = if(y < 0.25, 1, 0)", 4)[1] == "3333000000000000")
assert(frames("p = if(x < 0.25, if(y < 0.25, 1, 0), 0)\nlight = near(p, −1, 0)", 4)[1] == "0300000000000000")
assert(frames("p = if(x < 0.25, if(y < 0.25, 1, 0), 0)\nlight = near(p, 0, 1)", 4)[1] == "0000000000003000")
-- time: t from 0, k from 1, frames
local out, made = frames("frames = 5\nlight = t + 0.01", 4)
assert(#made == 5 and out[1]:sub(1, 1) .. out[2]:sub(1, 1) .. out[3]:sub(1, 1) .. out[5]:sub(1, 1) == "0013")
assert(#frames("light = 0", 4) == 8)
-- last: a glider of Conway's life is after 4 frames one cell further on the slant
local glider = "c = floor(4·0 + x·8)\nr = floor(y·8)\nframes = 32\n" .. [[
start = if(abs(r·8 + c − 1) < 0.5, 1, if(abs(r·8 + c − 10) < 0.5, 1, if(abs(r·8 + c − 17) < 1.5, 1, 0)))
a = near(last(life), −1, −1) + near(last(life), 0, −1) + near(last(life), 1, −1) + near(last(life), −1, 0)
b = near(last(life), 1, 0) + near(last(life), −1, 1) + near(last(life), 0, 1) + near(last(life), 1, 1)
next = if(abs(a + b − 3) < 0.5, 1, if(abs(a + b − 2) < 0.5, last(life), 0))
life = if(k < 2, start, next)
light = life]]
out = frames(glider, 8)
assert(select(2, out[1]:gsub("3", "")) == 5)
for y = 0, 7 do for x = 0, 7 do
    local to = (y + 1) % 8 * 8 + (x + 1) % 8 + 1
    assert(out[1]:sub(y * 8 + x + 1, y * 8 + x + 1) == out[5]:sub(to, to))
end end
-- what doesn't close is told: one cell more each frame would never come back
local _, _, f = frames("light = 1", 4)
assert(f.inputs[1].name == "light" or #f.inputs == 0)
_, made = frames("u = mod(last(u) + 0.3, 1)\nlight = u", 4)
assert(made.jump == 16)
assert(select(2, frames("light = 0.5 + 0.5·sin(2·π·(x + 2·t))", 16)).jump == 0 and select(2, frames("light = noise(1)", 16)).jump == 0)
assert(select(2, frames("light = 0.5 + 0.5·sin(2·π·(x + 2.5·t))", 16)).jump > 100)
-- inputs: another value is another fire with another name
local text = "a = 2\nlight = x·a/4"
local one, _, f1 = frames(text, 4)
local two, _, f2 = frames(text, 4, { a = 4 })
assert(one[1] ~= two[1] and f1.id ~= f2.id and f1.id == F.read(text).id and f1.id:find("^%w+$"))
assert(f1.inputs[1].name == "a" and f1.inputs[1].min == 0 and f1.inputs[1].max == 4 and f1.inputs[1].step == 0.1)
-- numbers that are none are dark, not an error
assert(frames("light = 0/0 + x", 4)[1] == ("0"):rep(16))
-- mistakes name their line; what is no animation has none
for wrong, line in pairs{ ["light = foo"] = 1, ["a = 1\n\nlight = near(3, 1, 1)"] = 3, ["light = )"] = 1, ["x = 3\nlight = x"] = 1, ["light = u\nu = light"] = 1,
    ["light = noise(12)"] = 1, ["light = 1\nlight = 2"] = 2, ["light = sin(1, 2)"] = 1, ["light = os(1)"] = 1, ["light"] = 1,
    ["light = " .. ("("):rep(500) .. "1" .. (")"):rep(500) .. "+x"] = 1 } do
    local none, errors = F.read(wrong)
    assert(none == nil and errors[1].line == line and errors[1].text ~= "", wrong)
end
local none, errors = F.read("a = 2\nb = a·3")
assert(none == nil and #errors == 0)
-- too much to compute ends
F.SECONDS = 0
local ok, why = pcall(A.fire, 48, 5, fire)
assert(not ok and why.text:find("too much"))
print("formulafieldtest: ok")
