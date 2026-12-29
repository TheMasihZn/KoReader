-- luajit tools/corridor/texkeys_test.lua  (from KoReader's root)
package.path = "frontend/?.lua;" .. package.path
local T = require("apps/kos/texkeys")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. what) end end

-- the cursor mark
local text, back = T.split("\\lim_{t \\to \\infty}({cursor})")
check(text == "\\lim_{t \\to \\infty}()" and back == 1, "masih's example: cursor one back, inside the brackets")
text, back = T.split("\\frac{‸}{}")
check(text == "\\frac{}{}" and back == 3, "fraction: cursor in the numerator")
text, back = T.split("\\alpha ")
check(text == "\\alpha " and back == 0, "no mark: cursor after the text")
text, back = T.split("√(‸)²")
check(back == 2, "characters, not bytes, are counted back")

-- the file
local keys = T.parse(T.EXAMPLE .. "sig\tmasih\\nUniOS\nbroken line\n")
check(#keys == 2, "comment and broken line left out")
check(keys[1][1] == "lim t→∞" and keys[1][2] == "\\lim_{t \\to \\infty}(‸)", "example key read")
check(keys[2][2] == "masih\nUniOS", "new line in a text")

-- on a layout: layer 3 of letter and digit keys, in reading order; the rest untouched
local en = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
local all = {}
for _, k in ipairs(keys) do all[#all + 1] = k end
for _, k in ipairs(T.DEFAULT) do all[#all + 1] = k end
local tex = T.apply(en, all)
check(tex ~= en and tex._tex_keys and not en._tex_keys, "a copy; the shared layout untouched")
local first = tex.keys[1][1][3]
check(type(first) == "table" and first.label == "lim t→∞" and first[1]:find("‸"), "first place: masih's own key")
check(tex.keys[1][1][2] == en.keys[1][1][2], "other layers stay")
check(en.keys[1][1][3] == "`", "the original's layer 3 stays")
local shift = tex.keys[4][1]
check(shift == en.keys[4][1], "shift key untouched")
local n = 0
for _, row in ipairs(tex.keys) do for _, c in ipairs(row) do if type(c[3]) == "table" and c[3].label then n = n + 1 end end end
check(n >= 36, "about 37 places filled (" .. n .. ")")
local fa = dofile("frontend/ui/data/keyboardlayouts/fa_keyboard.lua")
local tfa = T.apply(fa, all)
check(tfa._tex_keys, "Persian layout too")

print(string.format("texkeys: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
