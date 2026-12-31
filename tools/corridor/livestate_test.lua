-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/livestate_test.lua   (run from the koreader root)
package.path = "frontend/?.lua;" .. package.path
local S = dofile("frontend/apps/kos/livestate.lua")

local checks, failures = 0, 0
local function check(name, cond, got)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name .. (got and ("  got: " .. tostring(got)) or "")) end
end

local function run(...)
    local L = S.new()
    local last
    for _, s in ipairs({ ... }) do last = L:hear(s) end
    return L, last
end
local function is(name, want, ...)
    local L = run(...)
    check(name, L:text() == want, L:text())
end

-- instructions, English
is("go back and replace", "hello small world", "hello big world", "go back two words and replace it with small")
is("no, first", "hello small world", "hello big world", "no, go back 2 words and replace that with small")
is("said mid-sentence", "one two four", "one two three no replace three with four")
is("replace X with Y", "I like tea", "I like green coffee", "replace green coffee with tea")
is("instead of", "meet at six", "meet at five", "instead of five say six")
is("delete last two words", "hello", "hello big world", "delete the last two words")
is("last word", "hello big", "hello big world", "delete the last word")
is("delete X", "hello world", "hello big world", "delete big")
is("undo", "hello big world", "hello big world", "delete big", "undo")
is("undo twice", "hello", "hello", "big world", "delete big", "undo", "undo")
-- instructions, Persian
is("fa: back and replace", "سلام دنیای کوچک من", "سلام دنیای بزرگ من", "نه برو ۲ کلمه قبل رو با کوچک عوض کن")
is("fa: the verb between count and back", "سلام دنیای کوچک من", "سلام دنیای بزرگ من", "دو کلمه برو عقب و با کوچک عوضش کن")
is("fa: برگرد alone", "سلام دنیای کوچک من", "سلام دنیای بزرگ من", "برگرد دو کلمه و با کوچک عوضش کن")
is("fa: count, برگرد", "سلام دنیای من", "سلام دنیای بزرگ من", "دو کلمه برگرد و پاکش کن")
is("fa: still speech", "دو کلمه برو حرف بزن", "دو کلمه برو حرف بزن")
is("fa: number word", "سلام دنیای کوچک من", "سلام دنیای بزرگ من", "برو دو کلمه‌ی قبلی و با کوچک جایگزین بکن")
is("fa: X رو با Y", "سلام دنیای کوچک", "سلام دنیای بزرگ", "بزرگ رو با کوچک عوض کن")
is("fa: به جای", "ساعت شش بیا", "ساعت پنج بیا", "به جای پنج بگو شش")
is("fa: delete last", "سلام", "سلام دنیای بزرگ", "۲ کلمه آخر رو پاک کن")
is("fa: delete X", "سلام بزرگ", "سلام دنیای بزرگ", "دنیای رو حذف کن")
is("fa: undo", "سلام دنیا", "سلام دنیا", "دنیا رو پاک کن", "برگردون")

-- run
local L, f = run("please open gemini now", "go back three words and run that")
check("run: from there to the end", f[1].kind == "run" and f[1].run == "open gemini now", f[1].run)
check("run leaves the state", L:text() == "please open gemini now")
L, f = run("جمینای رو باز کن", "نه مثلا برو ۳ کلمه قبلی فلان رو اجرا بکن")
check("fa: run that", f[1].kind == "run" and f[1].run == "رو باز کن", f[1].run)
L, f = run("سلام", "برو یک کلمه قبل تنظیمات رو اجرا کن")
check("fa: run a named thing", f[1].run == "تنظیمات", f[1].run)

-- ordinary speech stays speech
for _, s in ipairs({ "I will go back home", "we run every day", "the last word was hers", "delete old files tomorrow",
    "من هر روز میدوم", "این کلمه آخر داستان بود", "نه من نمیام", "say it with flowers", "change is good", "please run the program" }) do
    L, f = run("hello there", s)
    check("speech: " .. s, #f == 1 and f[1].kind == "add", f[1].kind)
end
L, f = run("one", "go back five words and delete it")
check("too far back changes nothing", f[1].note == "tooFarBack" and L:text() == "one")

-- append-only, and exactly reversible
L = S.new()
local seen, texts, sums = {}, { [0] = "" }, { [0] = table.concat(L.sum, " ") }
for _, s in ipairs({ "hello big world", "سلام دنیا", "delete big", "go back two words and say hi", "undo", "one two three",
    "replace two with نو", "undo", "undo" }) do
    for _, fr in ipairs(L:hear(s)) do
        seen[#seen + 1] = fr
        L:seek(fr.phi)
        texts[fr.phi], sums[fr.phi] = L:text(), table.concat(L.sum, " ")
    end
    L:seek(#L.frames)
end
L:snapshot("good")
for i, fr in ipairs(seen) do check("frame kept " .. i, L.frames[i] == fr) end
for i = #seen, 0, -1 do
    L:seek(i)
    check("state(" .. i .. ") again", L:text() == texts[i] and table.concat(L.sum, " ") == sums[i], L:text())
end
check("empty state is zero", S.length(L.sum) == 0 and S.unit(L.sum) == nil and S.bloch(L.sum) == nil)
L:hear("more")
check("hearing goes on from the newest", L.pos == #L.frames and L:text():match("more$"))

-- vectors
local function norm(s) return S.tokens(s)[1].n end
local a, b, c = S.embed(norm("replace")), S.embed(norm("replaced")), S.embed(norm("کوچک"))
check("51 numbers", #a == 51)
check("length close to SCALE", math.abs(S.length(a) - S.SCALE) < 5)
check("alike words are near", S.angle(a, b) < 60 and S.angle(a, c) > 60, S.angle(a, b) .. " " .. S.angle(a, c))
check("unit", math.abs(S.length(S.unit(a)) - 1) < 1e-9)
local p = S.to3(a)
check("on the sphere", math.abs(p[1] ^ 2 + p[2] ^ 2 + p[3] ^ 2 - 1) < 1e-9)
-- (1,1,0,…): qubit 0 is |+⟩, pure. (1,0,0,1,0,…): qubit 0 is fully mixed.
local v = {}; for i = 1, 51 do v[i] = 0 end
v[1], v[2] = 1, 1
local bl, r, s = S.bloch(v)
check("bloch pure", math.abs(bl[1] - 1) < 1e-9 and math.abs(r - 1) < 1e-9 and s < 1e-6)
v[2], v[4] = 0, 1
bl, r, s = S.bloch(v)
check("bloch mixed", r < 1e-9 and math.abs(s - 1) < 1e-9)

-- on disk and back, append-only, shared by two devices
local disk = {}
local fs = {
    read = function(p, o) return disk[p] and disk[p]:sub((o or 0) + 1) end,
    append = function(p, t) disk[p] = (disk[p] or "") .. t end,
    size = function(p) return disk[p] and #disk[p] end,
    mkdir = function() end,
    list = function(d)
        local out = {}
        for p in pairs(disk) do if p:sub(1, #d + 1) == d .. "/" then out[#out + 1] = p:sub(#d + 2) end end
        table.sort(out)
        return out
    end,
}
local function open(who) return S.open(fs, { dir = "/s", instance = who, clock = function() return 5 end }) end
local function same(x, y) return x:text() == y:text() and #x.frames == #y.frames and table.concat(x.sum, " ") == table.concat(y.sum, " ") end
local A = open("fold")
A:said('hello "big" world')
A:said("delete big")
local before = disk["/s/fold.jsonl"]
A:undo()
A:said("سلام no go back one word and run that")
A:said("go back one word and run that")
A:said("go back one word and run that")
A:snapshot("other")
check("append-only file", disk["/s/fold.jsonl"]:sub(1, #before) == before)
check("text", A.live:text() == 'hello big world سلام', A.live:text())
local B = open("tablet")
check("read back", same(A.live, B.live) and #A.live.frames == 8, B.live:text() .. " " .. #B.live.frames)
check("fields read back", B.live.frames[3].of == 2 and B.live.frames[5].run == "سلام" and B.live.frames[8].verdict == "other")
B:said("from the tablet")
A:said("last word here")
check("both devices, one state", B:sync() and same(A.live, B.live) and A.live:text():find("tablet last", 1, true), A.live:text())
A:undo(); A:undo()
check("undo crosses devices", A.live:text() == "hello big world سلام", A.live:text())
B:sync()
check("still one state", same(A.live, B.live))
for i = #A.live.frames, 0, -1 do A.live:seek(i); B.live:seek(i); check("frame " .. i, same(A.live, B.live)) end
A:fresh()
check("fresh", A.live:text() == "" and #A.live.frames == 0 and #disk["/s/fold.jsonl"] > #before)
A:said("new"); B:sync()
check("fresh everywhere", B.live:text() == "new", B.live:text())
S.LONGEST = 3
A:said("two three"); A:said("four")
check("starts anew when long", A.live:text() == "four", A.live:text())

do -- vectors from elsewhere: the sum follows, stepping back stays exact, unknown words keep their spelling vector
    local L = S.new()
    L:hear("cat dog"); L:hear("replace dog with xyz")
    local spelled = table.concat(L.sum, ",")
    check("kind: spelling", S.vectorKind() == "spelling")
    local axis = { cat = 1, dog = 2 }
    S.useVectors({ word = function(_, w)
        if not axis[w] then return nil end
        local v = {}
        for i = 1, S.DIM do v[i] = i == axis[w] and 1 or 0 end
        return v
    end })
    check("kind: meaning", S.vectorKind() == "meaning")
    L:seek(1)
    check("sum by the new vectors", L.sum[1] == 1000 and L.sum[2] == 1000 and L.sum[3] == 0, table.concat(L.sum, ","))
    L:seek(0)
    check("back to nothing", S.length(L.sum) == 0)
    check("unknown word: spelling", math.abs(S.length(S.embed("xyz")) - 1000) < 5)
    S.useVectors(nil)
    L:seek(2)
    check("spelling again", table.concat(L.sum, ",") == spelled)
end

print(string.format("livestate: %d passed, %d failed", checks - failures, failures))
os.exit(failures == 0 and 0 or 1)
