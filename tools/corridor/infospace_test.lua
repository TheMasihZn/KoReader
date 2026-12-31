-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- What a sign tells, in bits (apps/kos/infospace.lua).   luajit tools/corridor/infospace_test.lua ]]
package.path = "frontend/?.lua;" .. package.path
local I = require("apps/kos/infospace")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local function near(a, b) return math.abs(a - b) < 1e-9 end
check(near(I.entropy{ 1, 1, 1, 1 }, 2) and near(I.entropy{ 1, 0 }, 0) and near(I.entropy{ 2, 2 }, 1), "entropy")
local far = 1e6
check(near(I.told({ 0, far, far, far }, 1), 2), "unlike all others: everything, log2 N")
check(near(I.told({ 0, 0, far, far }, 1), 1), "the same as one other of four: one bit is left open")
check(near(I.told({ 0, 0, 0, 0 }, 1), 0), "all alike: nothing")
local last = -1
for d = 0, 40, 4 do local b = I.told({ 0, d, d, d }, 1) check(b > last, "more different, more told: " .. d) last = b end
local _, other, chance = I.told({ 0, 9, 1 }, 1)
check(other == 3 and chance > 0.3, "what it is taken for")
check(near(I.known(0), 0.5) and I.known(8) == 0.9, "known")
local w = I.compare({ 0, far }, { 0, 0 }, 1, 1, 1)
check(near(w.icon, 1) and near(w.word, 0) and near(w.both, 1), "the word is cut to the same letters: the icon tells")
w = I.compare({ 0, far }, { 0, far }, 1, 0.5, 1)
check(near(w.icon, 0.5) and near(w.word, 1) and near(w.both, 1), "an icon never seen tells half")
check(I.best{ { "both", 1.9, 90 }, { "word", 2, 80 }, { "icon", 1, 20 } } == "word" and I.best{ { "both", 2, 90 }, { "icon", 1.98, 20 } } == "icon", "most bits, then the least room")
check(I.guessed("P", "Paste", { "play", "paste", "pause", "open" }) == 1 / 3 and I.guessed("Pas", "Paste", { "play", "paste" }) == 1 and I.guessed("", "Paste", {}) == 0, "a word that is cut")
local a, b = { w = 2, h = 1, 1, 0 }, { w = 1, h = 2, 1, 1 }
check(I.distance(a, a) == 0 and I.distance(a, b) == 1 and I.distance(b, a) == 1, "distance")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
