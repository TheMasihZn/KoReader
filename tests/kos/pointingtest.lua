-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Pointing and speaking: where the pointer was, the sentences, what the reader reads and is asked for.
package.path = "frontend/?.lua;" .. package.path
package.preload["gettext"] = package.preload["gettext"] or function() return setmetatable({}, { __call = function(_s, t) return t end }) end
package.preload["ffi/util"] = function() return { template = function(s) return s end } end
local Trail, P, Eye, Text = require("apps/kos/pointertrail"), require("apps/kos/pointing"), require("apps/kos/screeneye"), require("apps/kos/screentext")

---- the trail: only changes, and where it rested
Trail.moved(100, 100, "stick", 1000) Trail.moved(100, 100, "stick", 1500) Trail.moved(105, 103, "stick", 2000)
Trail.moved(400, 700, "stick", 3000) Trail.moved(600, 900, "stick", 3100)
assert(#Trail.changes(0, 9999) == 4, "standing still is no change")
assert(Trail.at(2999).x == 105 and Trail.at(999) == nil and Trail.at(99999).x == 600)
assert(Trail.rest(1200, 3050).x == 105, "a trembling thumb rests")
assert(Trail.rest(3050, 5000).x == 600)
local text, places = Trail.say({ { "move", 1000, 1400 }, { "this", 1500, 1900 }, { "here", 3200, 3500 } }, function(p) return p.x > 500 and "Save" or nil end)
assert(text == "move ⟨1⟩ this here ⟨2⟩" and places == "⟨1⟩ x=100 y=100\n⟨2⟩ x=600 y=900: Save", text .. places)

---- the sentences
local function say(s, from, known)
    local words, at = {}, from or 0
    for w in s:gmatch("%S+") do words[#words + 1] = { w, at, at + 300 } at = at + 400 end
    local out = {}
    for _i, p in ipairs(P.split(words, known)) do out[#out + 1] = p.id and "<" .. p.id .. (p.already and "!" or "") .. ">" or p.text end
    return table.concat(out, " ")
end
local function is(a, b) assert(a == b, a .. "  instead of  " .. b) end
is(say("از اینجا شروع کن سلکت کردن"), "<point.from>")
is(say("از اینجا تا اینجا غلطه، عوضش کن"), "<point.from> <point.to> غلطه، عوضش کن")
is(say("تا این‌جا"), "<point.to>") -- with a half space
is(say("Start selecting here."), "<point.from>")
is(say("Up to here, this is wrong."), "<point.to> this is wrong.")
is(say("It is far from here"), "It is far from here")
is(say("Bis hierher bitte"), "<point.to>")
is(say("never mind"), "<point.cancel>")
is(say("I never mind the noise"), "I never mind the noise")
is(say("copy"), "<point.copy>")
is(say("copy the file"), "copy the file")
-- done for its sound already: the written words are not done again, and what follows is a comment
is(say("from here up to here nice", 0, { { id = "point.from", from = 0, to = 700 }, { id = "point.to", from = 800, to = 1900 } }), "<point.from!> <point.to!> nice")
-- the written words came a little late: the sound ends before the last one, which still is no comment
is(say("up to here nice", 0, { { id = "point.to", from = -600, to = 300 } }), "<point.to!> nice")
-- a sentence of one's own, in words nobody listed
is(say("banana split", 0, { { id = "app.formulas", from = 0, to = 700 } }), "<app.formulas!>")
assert(P.time("1970-01-02T00:00:01.250Z") == 86401250 and P.time("2026-12-23T04:05:06Z") == 1797998706000, P.time("2026-12-23T04:05:06Z"))
assert(P.time("2026-12-23T04:05:06+03:30") == P.time("2026-12-23T00:35:06Z"))
local w = P.wordsOf{ text = "a b", start = "1970-01-01T00:00:01.000Z", ts = "1970-01-01T00:00:03.000Z" }
assert(w[2][2] == 2000 and w[2][3] == 3000 and #P.wordsOf{ text = "a" } == 0)

---- what stands on the screen
local list = { w = 1000, h = 2000,
    { text = "Save", kind = "button", x = 10, y = 10, w = 100, h = 40, window = 1, button = { x = 0, y = 0, w = 300, h = 60 } },
    { text = "Save as", kind = "button", x = 10, y = 110, w = 100, h = 40, window = 1 },
    { text = "Really delete it?", kind = "text", x = 10, y = 210, w = 500, h = 40, window = 1 },
    { icon = "appbar.search", kind = "icon", x = 900, y = 10, w = 40, h = 40, window = 1 },
    { text = "Name", kind = "text", x = 10, y = 310, w = 100, h = 40, window = 1 },
    { text = "", kind = "field", x = 10, y = 360, w = 500, h = 40, window = 1 },
    { kind = "field", password = true, x = 10, y = 460, w = 500, h = 40, window = 1 },
}
assert(Text.named(list, "save") == list[1] and Text.named(list, "save as") == list[2] and Text.named(list, "Search") == list[4])
assert(Text.under(list, 250, 30) == list[1] and Text.under(list, 700, 230) == list[3] and Text.under(list, 5, 1500) == nil)
local twice, both = Text.named({ { text = "Open", kind = "button", window = 1 }, { text = "Open", kind = "button", window = 1 } }, "open")
assert(twice == nil and #both == 2)
local mid = Text.between(list, { x = 0, y = 130 }, { x = 999, y = 330 })
assert(#mid == 3 and mid[1] == list[2] and mid[3] == list[5], #mid)

---- the reader
local new, seen = Eye.news(list, {})
assert(#new == #list and #Eye.news(list, seen) == 0)
assert(#Eye.steps(new) == #list)
local lines = {}
for i = 1, 10 do lines[i] = { text = ("x"):rep(60), kind = "book", x = 50, y = i * 40, w = 700, h = 38 } end
local s = Eye.steps(lines)
assert(#s == 3 and s[1].h == 158 and s[1].seconds == 0.6)
local e, why = Eye.attention(list, {}) assert(e == list[3] and why == "question")
e, why = Eye.attention(list, { "Name" }) assert(e == list[5] and why == "watch")
assert(Eye.attention(list, {}, seen) == nil)
assert(Eye.isFinal("Delete all") and Eye.isFinal("حذف کن") and not Eye.isFinal("Save"))
local function order(t) local a, b, c = Eye.order(t) return tostring(a) .. "|" .. tostring(b) .. "|" .. tostring(c) end
is(order("Press Save."), "tap|save|nil") is(order("بزن روی ذخیره"), "tap|ذخیره|nil") is(order("Drag the picture to Trash"), "drag|the picture|trash")
is(order("Type Hello World into Name"), "type|name|hello world") is(order("Drück auf Speichern"), "tap|speichern|nil") is(order("we press on regardless of it now"), "nil|nil|nil")
is(Eye.asSaid("Type Hello World into Name", "hello world"), "Hello World")
assert(Eye.field(list, "name") == list[6])
---- the cases of the two functions
local function cases(name, run)
    local dir = "functions/" .. name .. ".function/" .. name
    local want = {}
    for l in io.lines(dir .. ".output") do want[#want + 1] = l end
    local n = 0
    for l in io.lines(dir .. ".input") do n = n + 1 is(run(l), want[n]) end
    assert(n == #want and n > 0)
end
cases("pointAndSpeak", function(l)
    Trail.clear()
    local known, said, out = {}, {}, {}
    for c in (l .. "; "):gmatch("(.-); ") do
        local at, x, y = c:match("^pointer (%d+) (%d+) (%d+)$")
        if at then Trail.moved(tonumber(x), tonumber(y), "stick", tonumber(at)) end
        local id, from, to = c:match("^sound (%S+) (%d+) (%d+)$")
        if id then known[#known + 1] = { id = id, from = tonumber(from), to = tonumber(to) } end
        local start, words = c:match("^say (%d+) (.+)$")
        if start then
            local list = {}
            for w in words:gmatch("%S+") do list[#list + 1] = { w, start + #list * 400, start + #list * 400 + 300 } end
            said[#said + 1] = list
        end
    end
    for _i, list in ipairs(said) do
        for _j, p in ipairs(P.split(list, known)) do
            local here = p.id and Trail.rest(p.from, p.to)
            out[#out + 1] = p.already and "done " .. p.id or p.id and p.id:gsub("^point%.", "") .. (here and " " .. here.x .. " " .. here.y or "") or "text " .. p.text
        end
    end
    return table.concat(out, "; ")
end)
cases("screenReader", function(l)
    local watch = {}
    for w in (l:match("^watch (.-);") or ""):gmatch("[^|]+") do watch[#watch + 1] = w end
    local screen = l:match("screen (.+)$")
    if screen then
        local shown = {}
        for t in (screen .. " | "):gmatch("(.-) | ") do shown[#shown + 1] = { text = t, kind = "text", x = 0, y = 0, w = 1, h = 1 } end
        local found, reason = Eye.attention(shown, watch)
        for i, one in ipairs(shown) do if one == found then return i .. " " .. reason end end
        return "nothing"
    end
    if l:find("^final ") then return Eye.isFinal(l:sub(7)) and "final" or "not final" end
    local kind, a, b = Eye.order(l:sub(5))
    if not kind then return "nothing" end
    if kind == "type" then return "type " .. Eye.asSaid(l:sub(5), b) .. " > " .. a end
    return kind .. " " .. a .. (b and " > " .. b or "")
end)
print("pointing: ok")
