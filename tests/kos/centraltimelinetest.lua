-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/centraltimelinetest.lua     The chats here are made up.
package.path = "frontend/?.lua;" .. package.path
local T = require("apps/kos/centraltimeline")

local function at(b) return table.concat({ T.clock(b.t) }, " ") end
local function timed(c) local out = {} for _, b in ipairs(c.blocks) do if b.t then out[#out + 1] = b end end return out end

-- a snapshot with clock times, answers below them, and lists without a time
local a = T.read("0101.snapshot", [[
snapshot: "0101"
follows: ["0100"]
writtenBy: Claude, a made-up chat "tea" (voice)
time: 2026-12-09T02:12+01:00

01:23 Masih: "is the tea ready?"
  -> Claude: in four minutes
     the water is still warm

01:30-01:40 kettle bought
  - blue one

open (Masih decides):
1. sugar or not
]])
assert(a.number == "0101" and a.title == "0101  tea" and a.follows[1] == "0100" and a.by == "Claude")
local m = timed(a)
assert(#m == 3 and at(m[1]) == "2026-12-09 01:23" and m[1].who == "Masih" and m[1].text == '"is the tea ready?"')
assert(m[2].who == "Claude" and m[2].t == m[1].t and m[2].text:find("still warm", 1, true))
assert(m[3].to - m[3].t == 10 and m[3].text:find("blue one", 1, true))
assert(a.blocks[#a.blocks].text == "open (Masih decides):\n1. sugar or not" and not a.blocks[#a.blocks].t)

-- a merged timeline: UTC, "when | who | what | where"
local b = T.read("0102.snapshot", [[
snapshot: "0102"
follows: ["0101"]
time: 2026-12-09T05:58+01:00
note: All times below are UTC

timeline:
  # ---------- 2026-12-09 ----------
  - "2026-12-09T00:25 | Gemini | cups counted | kitchen"
  - "2026-12-09 ~04:14 | Masih (voice) | one cup is broken"
]])
m = timed(b)
assert(#m == 2 and at(m[1]) == "2026-12-09 01:25" and m[1].who == "Gemini" and m[1].text == "cups counted | kitchen" and at(m[2]) == "2026-12-09 05:14")

-- questions and answers like subtitles
m = timed(T.read("log.snapshot", "A log\n\n1\n2026.12.12.14.00.00.000 --> 2026.12.12.14.01.00.000\n[INPUT] what is 9 x 9\n[OUTPUT] 81\n\n2\n2026.12.12.14.02.00.000 --> 2026.12.12.14.03.00.000\n[INPUT] and\n[OUTPUT] no\n"))
assert(#m == 4 and m[1].who == "Masih" and m[1].text == "what is 9 x 9" and m[2].who == "Gemini" and at(m[2]) == "2026-12-12 14:01" and m[4].text == "no")

-- a table, with commas, quotes and lines inside
local c = T.read("0103.input.csv", '\239\187\191line,time,speaker,channel,status,text\n1,2026-12-09T01:26+01:00,masih,voice,verbatim,"cups, ""all"" of\nthem"\n2,2026-12-09T01:23+01:00,Masih,voice,verbatim,is the tea ready?\n')
m = timed(c)
assert(#m == 2 and m[1].who == "Masih" and m[1].text == 'cups, "all" of\nthem')
assert(T.read("x.csv", "a,b\n1,2\n") == nil)

-- one of our chats; a time inside an answer begins nothing
local d = T.read("tea.md", "# Make tea\n\n2026-12-09\n\n## masih · 2026-12-09 00:24\n\nhello\n\n10:15 is a time\n\n## Claude · 2026-12-09 00:27\n\nyes\n")
m = timed(d)
assert(d.title == "Make tea" and #m == 2 and at(m[1]) == "2026-12-09 01:24" and m[1].text == "hello\n\n10:15 is a time")
assert(T.read("README.md", "# Something else\n2026-12-09\n") == nil)

-- only a date; a snapshot without any message is one itself; summer time
m = timed(T.read("0104.snapshot", 'snapshot: "0104"\ntime: 2026-12-10 22:16 Europe/Rome\ndone:\n- all\n'))
assert(#m == 1 and m[1].exact and at(m[1]) == "2026-12-10 22:16")
m = timed(T.read("0105.snapshot", 'snapshot: "0105"\n\n2026-07-01 10:00 Masih: warm\n2026-07-02 a day\n12-24 09:00 cold\n'))
assert(m[1].t % 1440 == 480 and m[2].exact == false and at(m[3]) == "2026-12-24 09:00")

-- joined: tied when it follows or is followed; the same words at the same time only once
local line = T.join{ a, b, c, d }
assert(line.by["0101.snapshot"].state == "tied" and line.by["0102.snapshot"].state == "tied" and line.by["tea.md"].state == "loose")
assert(#line.order == 5 and #line.all == 9)
line = T.join({ a, b, c, d }, { ["0103.input.csv"] = "tied", ["tea.md"] = "tied", ["0102.snapshot"] = "pruned" })
assert(#line.order == 6 and line.order[1].also[1].id == "0103.input.csv")
for i = 2, #line.order do assert(line.order[i - 1].t <= line.order[i].t) end
local g = T.together(line.order)
assert(#g == 1 and g[1].from == 1 and g[1].to == 5 and g[1].chats == 3)

-- stretches of two chats as one conversation; written, it reads the same
local talk = T.talk(line, { { chat = "0101.snapshot", from = 1, to = 3 }, { chat = "tea.md", from = 1, to = 9 } })
assert(#talk == 4 and talk[2].who == "Claude" and talk[3].id == "tea.md")
local again = timed(T.read("0106.snapshot", T.write(talk, { number = "0106", time = "2026-12-10T10:00+01:00" })))
assert(#again == #talk)
for i, x in ipairs(talk) do
    assert(again[i].t == x.t and again[i].who == x.who and again[i].text == x.text, i)
end
assert(again[3].chat == "tea.md")
assert(T.join{ a, b, T.read("0106.snapshot", T.write(talk, { number = "0106" })) }.by["0106.snapshot"].state == "loose")

-- the state
local state = T.stateRead(T.stateWrite{ ["a b.md"] = "tied", x = "pruned" })
assert(state["a b.md"] == "tied" and state.x == "pruned" and next(T.stateRead("nonsense\n")) == nil)

-- the shape: strands begin and end on the trunk, loose ones never touch it; the two ends miss each other, less with everything tied
line = T.join{ a, b, c, d }
local s = assert(T.shape(line))
local function r(x, y) return math.sqrt(x * x + y * y) end
local function miss(shape) local p = shape.trunk[5] return r(p[1] - p[#p - 1], p[2] - p[#p]) end
for _, e in ipairs(s.strands) do
    for i = 1, #e.points, 2 do assert(r(e.points[i], e.points[i + 1]) > (e.loose and 1.35 or 1)) end
    if not e.loose then assert(math.abs(r(e.points[1], e.points[2]) - 1.22) < 0.05) end
end
assert(s.inner > 1 and s.outer < 1.6 and s.open == 0.5)
local whole = assert(T.shape(T.join({ a, b, c, d }, { ["0103.input.csv"] = "tied", ["tea.md"] = "tied" })))
assert(whole.open == 0 and miss(whole) > 0.05)
local k = s.strands[1].knots[1]
local hit = T.hit(s, k.x + 0.001, k.y, 0.05)
assert(hit.knot == k and hit.strand == s.strands[1] and hit.distance < 0.002 and T.hit(s, 0, 0, 0.5) == nil)
assert(#T.shape(T.join{}).strands == 0)
local none, why = T.shape(line, nil, "step = 1\nangle = u\nfibre = nothing\n")
assert(none == nil and why:find("fibre"))
-- the examples of functions/centralTimeline.function
local function together(list, minutes)
    local chats, by = {}, {}
    for i, m in ipairs(list) do
        if not by[m[1]] then by[m[1]] = { id = m[1], follows = {}, blocks = {}, first = 0 } chats[#chats + 1] = by[m[1]] end
        local blocks = by[m[1]].blocks
        blocks[#blocks + 1] = { id = m[1], n = i, t = m[2], to = m[3], text = m[4], exact = true }
    end
    local state = {}
    for id in pairs(by) do state[id] = "tied" end
    local l, out = T.join(chats, state), {}
    for i, m in ipairs(l.order) do out[i] = m.id .. " " .. m.text end
    for _, x in ipairs(T.together(l.order, minutes)) do out[#out + 1] = x.from .. " " .. x.to .. " " .. x.chats end
    return table.concat(out, ", ")
end
assert(together({ { "b", 12, 12, "two" }, { "a", 10, 10, "one" }, { "a", 40, 40, "three" } }, 5) == "a one, b two, a three, 1 2 2")
assert(together({ { "a", 10, 10, "one" }, { "b", 10, 10, "one" }, { "b", 20, 20, "two" } }, 5) == "a one, b two")
assert(together({ { "a", 10, 30, "long" }, { "b", 28, 28, "in it" }, { "c", 31, 31, "after" } }, 5) == "a long, b in it, c after, 1 2 2")
print("central timeline: all fine")
