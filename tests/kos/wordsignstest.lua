-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A character for every typed word: the glide over the keys, its Fourier series, what may be changed, how it is found again.
package.path = "frontend/?.lua;" .. package.path
local WS, MC = require("apps/kos/wordsigns"), require("apps/kos/magiccharset")

local keys = {} -- a keyboard of three rows
for r, row in ipairs{ "qwertyuiop", "asdfghjkl", "zxcvbnm" } do
    for i = 1, #row do keys[row:sub(i, i)] = { (i - 0.5 + (r - 1) * 0.5) / 10, (r - 0.5) / 3 } end
end
local function entry(word)
    local path = {}
    for c in word:lower():gmatch("%a") do path[#path + 1] = keys[c] end
    return { word = word, lang = "en", layout = "en", aspect = 2.6, keys = keys, path = path }
end
local function series(word) local e = entry(word) return WS.series((WS.glide(e.path, e.aspect, e.keys))) end

---- the line runs over the keys, and the series alone draws it
for _, word in ipairs{ "hello", "to", "keyboard", "international", "minimum" } do
    local e = entry(word)
    local line = WS.glide(e.path, e.aspect, e.keys)
    assert(math.abs(line[1][1] - e.path[1][1] * 2.6) < 1e-9 and math.abs(line[#line][2] - e.path[#e.path][2]) < 1e-9, "from the first to the last key")
    local series = WS.series(line)
    assert(#series == WS.TERMS)
    local short = WS.least(series, {})
    assert(#short <= 26 and WS.compare(short, series) <= WS.ENOUGH, word .. " needs " .. #short)
    local form = WS.toForm(short)
    assert(WS.compare(WS.fromForm(form), short) < 0.002 and #form == 3 + 8 * #short)
    assert(WS.svg(short):match("^<svg.+</svg>$"))
end
assert(WS.glide(entry("a").path, 2.6, keys) == nil and WS.glide(entry("aa").path, 2.6, keys) == nil, "one key is no line")
assert(WS.fromForm("s1:00") == nil and WS.fromForm("f1:zz") == nil)

---- the same at any place and size; an angle is told, not lost
local hello = WS.least(series("hello"), {})
local other = {}
for i, q in ipairs(WS.draw(hello, 90)) do
    local a = math.rad(25)
    other[i] = { 900 + 33 * (q[1] * math.cos(a) - q[2] * math.sin(a)), 40 + 33 * (q[1] * math.sin(a) + q[2] * math.cos(a)) }
end
local off, angle = WS.compare(WS.series(other), WS.even(hello))
assert(off < 0.04 and math.abs(math.deg(angle) - 25) < 2, off .. " " .. math.deg(angle))
assert(WS.distance(WS.series(other), hello) > off)

---- words on one line stay apart, whichever came first
local S = WS.new(nil)
for word in ("to too we wee as ass ad op of off top tip pot pit were re er quit qit it ti"):gmatch("%a+") do assert(S:typed(entry(word)), word) end
for _, r in ipairs(S:list()) do
    local d = WS.nearest(r.even, S:_others(r.word))
    assert(d > 0.08, r.word .. " is like another word: " .. d)
end

---- what the terms change
local full = series("hello")
local function bend(s) -- the sharpest corner
    local p, most = WS.draw(s, 200), 0
    for i = 2, 199 do
        local a, b = math.atan2(p[i][2] - p[i - 1][2], p[i][1] - p[i - 1][1]), math.atan2(p[i + 1][2] - p[i][2], p[i + 1][1] - p[i][1])
        most = math.max(most, math.abs((b - a + math.pi) % (2 * math.pi) - math.pi))
    end
    return most
end
assert(MC.distance(WS.glyph(WS.changed(full, WS.readHow(""))), WS.glyph(full)) == 0, "unchanged")
local turned = WS.glyph(WS.changed(full, { angle = 90 }))
assert(MC.distance(turned, MC.turn(WS.glyph(full))) < 0.01, "turned by 90 degrees")
assert(MC.distance(WS.glyph(WS.changed(full, { terms = 1 })), WS.glyph(full)) > 0.02)
local one = WS.draw(WS.changed(full, { terms = 1 }), 9) -- a single term is a straight line
assert(math.abs((one[9][1] - one[1][1]) * (one[3][2] - one[1][2]) - (one[9][2] - one[1][2]) * (one[3][1] - one[1][1])) < 1e-9)
local soft = series("keyboard")
assert(bend(WS.changed(soft, { corners = 100 })) < bend(soft), "rounder corners")
local how = WS.readHow("angle=-30 corners=20 3=150")
assert(how.angle == -30 and how.corners == 20 and how.strength[3] == 150 and how.terms == WS.TERMS)

---- the file
local path = os.tmpname()
local W = WS.new(path, { device = "test" })
assert(W:typed(entry("Hello")) and not W:typed(entry("hello")) and W:typed(entry("too")) and W:typed(entry("to")))
assert(not W:typed(entry("a")) and #W:list() == 3 and W:list()[1].word == "to", "the newest first")
assert(W:change("hello", { angle = 40, strength = { [2] = 60 } }))
assert(W:list()[3].word == "Hello", "a change keeps its place")
assert(W:drawn("to", { { 0, 0 }, { 10, 30 }, { 40, 0 }, { 60, 50 } }))
assert(W:forget("too") and not W:typed(entry("too")) and not W:typed(entry("to")), "never over what the user did")
local own = W:get("to").form
local R = WS.new(path)
assert(#R:list() == 2 and R:get("to").form == own and R:get("to").own and not R:get("too") and not R:typed(entry("too")))
local r = R:get("hello")
assert(WS.readHow(r.how).angle == 40 and WS.readHow(r.how).strength[2] == 60 and r.base)
R:change("hello", WS.readHow("")) -- back to the first line
assert(R:get("hello").form == r.base)
os.remove(path)

---- an icon for a word that nobody typed: it stays the same, and is in the list only once the word is typed
W = WS.new(path)
assert(W:icon("water") == nil, "no keys known yet")
W:typed(entry("letter"))
local icon = W:icon("water")
assert(icon and #W:list() == 1 and W:icon("Water") == icon and W:icon("a") == nil and W:icon("آب") == nil)
R = WS.new(path)
assert(R:icon("water").form == icon.form and #R:list() == 1 and R:typed(entry("water")) and R:list()[1].word == "water")
assert(R:get("water").form == icon.form and WS.new(path):list()[1].word == "water" and R:icon("butter"), "keys are kept")
os.remove(path)

---- drawn again by a hand: other size, other place, a little off
math.randomseed(3)
local words, F = {}, WS.new(nil)
for w in ([[the you that have what this with your know just not are all for was get there will like here want about they out come one
    right think now back good see going time how can really look say need tell yes take well okay why something make where some
    would could should from them then when who did been mean please little people maybe never sorry house friend school water]]):gmatch("%a+") do
    if F:typed(entry(w)) then words[#words + 1] = w end
end
local first, four = 0, 0
for _, w in ipairs(words) do -- the character with a hand's wobble, some place, size and angle
    local p, wob, a = WS.draw(F:get(w).series, 100), {}, math.rad(math.random(-10, 10))
    for m = 0, 4 do wob[m] = { (math.random() - 0.5) * 0.05, (math.random() - 0.5) * 0.05 } end
    for i, q in ipairs(p) do
        local x, y = q[1], q[2]
        for m = 0, 4 do local c = math.cos(math.pi * m * i / 100) x, y = x + wob[m][1] * c, y + wob[m][2] * c end
        q[1], q[2] = 40 + 70 * (x * math.cos(a) - y * math.sin(a)), 900 + 70 * (x * math.sin(a) + y * math.cos(a))
    end
    for k, hit in ipairs(F:find(p, 4)) do
        if hit.word == w then four = four + 1 if k == 1 then first = first + 1 end end
    end
end
print(string.format("%d words drawn: first %d, among four %d", #words, first, four))
assert(first >= 0.85 * #words and four >= 0.95 * #words)
print("word signs ok")
