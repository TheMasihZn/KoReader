-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/swipetype_test.lua [path/to/en.tsv]   (run from the koreader root)
package.path = "frontend/?.lua;" .. package.path
local S = dofile("frontend/apps/kos/swipetype.lua")
local checks, failures = 0, 0
local function check(name, cond) checks = checks + 1; if not cond then failures = failures + 1; print("FAIL " .. name) end end

local function qwerty()
    local keys = {}
    for r, row in ipairs({ "qwertyuiop", "asdfghjkl", "zxcvbnm" }) do
        for i = 1, #row do keys[row:sub(i, i)] = { x = 100 * (i - 0.5 + (r - 1) * 0.5), y = 100 * (r - 0.5), w = 100 } end
    end
    return keys
end
local seed = 1
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
local function swipe(keys, word)
    local pts, cs = {}, S.chars(word)
    for i = 1, #cs - 1 do
        local a, b = keys[cs[i]], keys[cs[i + 1]]
        for s = 0, 7 do
            local t = s / 8
            pts[#pts + 1] = { x = a.x + t * (b.x - a.x) + (rnd() - 0.5) * 30, y = a.y + t * (b.y - a.y) + (rnd() - 0.5) * 30 }
        end
    end
    local last = keys[cs[#cs]]
    pts[#pts + 1] = { x = last.x, y = last.y }
    return pts
end

-- the same lists the phone keyboard uses
local f = io.open(arg[1] or "/tmp/swt/en.tsv", "rb")
if f then
    local m = S.Model.new(nil)
    m:loadBaseText(f:read("*a")); f:close()
    local keys = qwerty()
    for _, w in ipairs({ "hello", "world", "keyboard", "think", "because", "phone" }) do
        local got = S.decode(keys, swipe(keys, w), m)
        check("swipe " .. w .. " -> " .. tostring(got[1]), got[1] == w)
    end
    -- learning
    local events = os.tmpname()
    m.events = events
    for _ = 1, 3 do m:used("corridor") end
    check("learnt word wins", S.decode(keys, swipe(keys, "corridor"), m)[1] == "corridor")
    local m2 = S.Model.new(nil)
    local ef = io.open(events, "rb"); m2:loadEventsText(ef:read("*a")); ef:close()
    check("events replay", m2:weightOf("corridor") == 3)
    m2:corrected("corridor", "corrido")
    check("correction costs more than a use", m2:weightOf("corridor") == 0 and m2:weightOf("corrido") == 2)
    os.remove(events)
else
    print("(no en.tsv: skipping the word list checks)")
end

-- Persian, and the same event format as the phone keyboard
local fa = { ["س"] = { x = 50, y = 150, w = 100 }, ["ل"] = { x = 650, y = 150, w = 100 }, ["ا"] = { x = 350, y = 150, w = 100 },
             ["م"] = { x = 850, y = 150, w = 100 }, ["ب"] = { x = 450, y = 150, w = 100 } }
local mf = S.Model.new(nil)
mf:loadBaseText("سلام\t100\nسال\t90\nسم\t10\n")
check("persian", S.decode(fa, swipe(fa, "سلام"), mf)[1] == "سلام")
mf:loadEventsText("+\tسلام\n-\tسال\tسلام\n")
check("phone keyboard events", math.abs(mf:weightOf("سلام") - (S.baseWeight(100) + 3)) < 1e-9)

-- completions, letters, tap vs swipe
local mc = S.Model.new(nil); mc:loadBaseText("the\t100\nthey\t50\nthere\t70\n")
local c = mc:complete("the")
check("complete", c[1] == "there" and c[2] == "they" and #c == 2)
check("Complete keeps case-insensitive", mc:complete("The")[1] == "there")
check("letters", S.isLetter("a") and S.isLetter("ب") and not S.isLetter("،") and not S.isLetter("1") and not S.isLetter(" "))
check("tap is not a swipe", not S.isSwipe(qwerty(), { { x = 10, y = 10 }, { x = 40, y = 30 } }))

-- speech
local ms = S.Model.new(nil); ms:loadBaseText("salaam\t1\n")
ms:learnFromTranscript('{"ts":"x","text":"salaam salaam, hi"}\n')
check("speech counts known words", math.abs(ms:weightOf("salaam") - (S.baseWeight(1) + 2)) < 1e-9)

print(string.format("swipetype: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
