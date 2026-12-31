-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Reading the words' characters from pixels: the smallest box around each, wherever it lies, and the series laid over it.
package.path = "frontend/?.lua;" .. package.path
local WS, WR = require("apps/kos/wordsigns"), require("apps/kos/wordread")

local keys = {}
for r, row in ipairs{ "qwertyuiop", "asdfghjkl", "zxcvbnm" } do
    for i = 1, #row do keys[row:sub(i, i)] = { (i - 0.5 + (r - 1) * 0.5) / 10, (r - 0.5) / 3 } end
end
local W = WS.new(nil)
for word in ([[we as to too two hello world keyboard house friend coffee better minimum water letter good book finger language
    character the you that what this with your know just not are all for was get there will like here want about]]):gmatch("%a+") do
    local path = {}
    for c in word:gmatch(".") do path[#path + 1] = keys[c] end
    W:typed{ word = word, aspect = 2.6, keys = keys, path = path }
end

local w, h, ink = 900, 420, {}
local function write(word, x0, y0, size, pen, angle)
    local a = math.rad(angle or 0)
    for _, q in ipairs(WS.draw(W:get(word).series, 700)) do
        local x, y = x0 + size * (q[1] * math.cos(a) - q[2] * math.sin(a)), y0 + size * (q[1] * math.sin(a) + q[2] * math.cos(a))
        for dy = -4, 4 do for dx = -4, 4 do
            local X, Y = math.floor(x + dx + 0.5), math.floor(y + dy + 0.5)
            if (X - x) ^ 2 + (Y - y) ^ 2 <= (pen / 2) ^ 2 then ink[Y * w + X] = true end
        end end
    end
end
write("hello", 90, 80, 110, 3) write("world", 330, 85, 90, 4) write("friend", 640, 90, 130, 3, 20)
write("coffee", 820, 330, 90, 3) write("too", 120, 320, 100, 5, -15) write("finger", 420, 320, 150, 6)
local function dark(x, y) return ink[y * w + x] == true end
local got = {}
for i, hit in ipairs(WR.page(W, w, h, dark)) do got[i] = tostring(hit.word) end
assert(table.concat(got, " ") == "hello world friend too finger coffee", table.concat(got, " "))

-- from greys, dark on light and light on dark
for _, look in ipairs{ { 40, 210 }, { 230, 30 } } do
    local steps = 0
    local seen = WR.ink(w, h, function(x, y) return look[dark(x, y) and 1 or 2] + (x + y) % 5 end)
    local text = WR.text(WR.page(W, w, h, seen, function(done, all) steps = steps + 1 assert(done == steps and all == 6) end))
    assert(text == "hello world friend\ntoo finger coffee" and steps == 6, text)
end
assert(#WR.shapes(9, 9, WR.ink(9, 9, function() return 255 end)) == 0, "an empty page")

local shapes = WR.shapes(w, h, dark)
assert(#shapes == 6)
for _, s in ipairs(shapes) do -- the smallest box: ink at each of its sides
    local side = { false, false, false, false }
    for i = 1, s.n do
        local x, y = s.xs[i], s.ys[i]
        side[1], side[2], side[3], side[4] = side[1] or x == s.x0, side[2] or x == s.x1, side[3] or y == s.y0, side[4] or y == s.y1
    end
    assert(side[1] and side[2] and side[3] and side[4])
    local hit = WR.read(W, s, 1)[1]
    local off = WS.compare(WR.series(s, hit.record.series, hit.angle), hit.record.series)
    assert(off < 0.25, hit.word .. ": its terms from the picture are off by " .. off)
end

-- something else is not a word
ink = {}
for y = 100, 200 do for x = 100, 220 do ink[y * w + x] = true end end
assert(WR.page(W, w, h, dark)[1].word == nil, "a filled box is no character")
print("word read ok")
