-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests of the optimized keyboard in KOReader's own keyboard (no device):
--   lua tools/corridor/keyboard_test.lua        (from the repository root)
package.path = "frontend/?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local KeyInject = require("ui/data/keyinject")

-- parse: both report formats, JSON, bare strings; rejects junk
local qapp = "layout string (row by row): /ky,.bfwcxeoiadhntrsjqgu;lmpvz\nseed: 1\n"
check(KeyInject.parse(qapp) == "/ky,.bfwcxeoiadhntrsjqgu;lmpvz", "Q app report")
check(KeyInject.parse("estimated travel time saved: 46 %\nlayout string (row by row): bcplmqiujksrtnhdoae;zvwfxyg,./")
    == "bcplmqiujksrtnhdoae;zvwfxyg,./", "plugin report")
check(KeyInject.parse('{"qwerty": {"keys": "qwertyuiopasdfghjkl;zxcvbnm,./"}, "optimized": {"name": "x", "keys": "bcplmqiujksrtnhdoae;zvwfxyg,./", "costPerChar": 58}}')
    == "bcplmqiujksrtnhdoae;zvwfxyg,./", "optimize.lua JSON")
check(KeyInject.parse("  QWERTYUIOPASDFGHJKL;ZXCVBNM,./ ") == KeyInject.QWERTY, "bare, upper case")
check(KeyInject.parse("hello world") == nil, "junk")
check(KeyInject.parse("qwertyuiopasdfghjkl;zxcvbnm,.q") == nil, "duplicate key")

-- letterMap: all 26 letters, a permutation
local function isPermutation(map)
    local seen, n = {}, 0
    for q, v in pairs(map) do
        if not q:match("^%a$") or not v:match("^%a$") or seen[v] then return false end
        seen[v] = true; n = n + 1
    end
    return n == 26
end
check(isPermutation(KeyInject.letterMap(KeyInject.QWERTY)), "identity permutation")
for q, v in pairs(KeyInject.letterMap(KeyInject.QWERTY)) do check(q == v, "identity " .. q) end
local m = KeyInject.letterMap(KeyInject.DEFAULT)
check(isPermutation(m), "default permutation")
check(m.q == "b" and m.a == "s" and m.f == "n" and m.z == "z", "default positions")
-- punctuation moved by the optimizer: the letters land where punctuation went, in reading order
local moved = KeyInject.letterMap("/ky,.bfwcxeoiadhntrsjqgu;lmpvz")
check(isPermutation(moved), "moved punctuation permutation")
check(moved.w == "k" and moved.e == "y" and moved.f == "a", "moved: letters on letter keys stay")
check(moved.q == "s" and moved.r == "p" and moved.t == "v" and moved.b == "z", "moved: homeless letters fill the freed letter keys in order")
check(KeyInject.preview(KeyInject.DEFAULT) == "BCPLMQIUJK\nSRTNHDOAE\nZVWFXYG", "preview")

-- the KOReader layout module, with a fake settings store
local settings = { keyboard_qk_layout = KeyInject.DEFAULT }
_G.G_reader_settings = { readSetting = function(_, k) return settings[k] end }
local ok, layout = pcall(dofile, "frontend/ui/data/keyboardlayouts/qk_keyboard.lua")
check(ok, "qk_keyboard loads: " .. tostring(layout))
if ok then
    local row2, row3, row4 = layout.keys[2], layout.keys[3], layout.keys[4]
    check(row2[1][2][1] == "b" and row2[1][1][1] == "B", "first letter key is b/B")
    check(row3[1][2][1] == "s" and row4[2][2][1] == "z", "home row starts with s, bottom with z")
    check(row2[1][3] ~= nil and row2[1][4] == "?", "symbol layers stay")
    local letters = {}
    for _, row in ipairs(layout.keys) do
        for _, key in ipairs(row) do
            local c = type(key[2]) == "table" and key[2][1]
            if c and c:match("^%l$") then letters[#letters + 1] = c end
        end
    end
    table.sort(letters)
    check(table.concat(letters) == "abcdefghijklmnopqrstuvwxyz", "26 letters, each once: " .. table.concat(letters))
    local en = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
    check(en.keys[2][1][2][1] == "q", "English keyboard untouched")
end

print(("%d checks, %d failures"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
