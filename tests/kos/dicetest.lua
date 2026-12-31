-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- Dice (apps/kos/dice.lua): is it honest about chance?   luajit tests/kos/dicetest.lua ]]
package.path = "frontend/?.lua;" .. package.path
local Dice = require("apps/kos/dice")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
-- chi² with five free faces: from tables
for x, p in pairs{ [1.610] = 0.90, [4.351] = 0.50, [9.236] = 0.10, [11.070] = 0.05, [15.086] = 0.01, [20.515] = 0.001 } do
    check(math.abs(Dice.tail(x) - p) < 2e-4 * math.max(1, p * 5), "chi² " .. x .. ": " .. Dice.tail(x))
end
local d = Dice.new{ die = "own", rolls = { 1, 1, 6, 2, 6, 6 } }
check(d:window(2).share[6] == 1 and d:window(4).count[2] == 1 and d:window(99).n == 6, "windows")
check(math.abs(d:window(6).chi2 - ((2 - 1) ^ 2 + 0 + 1 + 1 + 1 + 4)) < 1e-12, "chi² by hand: " .. d:window(6).chi2)
check(Dice.new():forecast()[1] - 1 / 6 < 1e-12, "nothing known: 1/6")

-- many fair dice: z is normal, p is even, nothing is won
local z1, z2, low, bits, money, rolls, sure = 0, 0, 0, 0, 0, 0, 0
local DICE, ROLLS = 300, 1000
for seed = 1, DICE do
    local f = Dice.new{ seed = seed * 7919 }
    f:roll(ROLLS)
    local w = f:window(ROLLS)
    z1, z2, low = z1 + w.z[6], z2 + w.z[6] ^ 2, low + (w.p < 0.1 and 1 or 0)
    bits, money, rolls = bits + f.score.bits, money + f.score.money, rolls + f.score.n
    local _, _, not_fair = f:forecast()
    if not_fair > 0.5 then sure = sure + 1 end
end
check(math.abs(z1 / DICE) < 0.2 and math.abs(z2 / DICE - 1) < 0.25, ("z is normal: middle %.3f, spread² %.3f"):format(z1 / DICE, z2 / DICE))
check(math.abs(low / DICE - 0.1) < 0.06, "p below 0.1 in a tenth of the cases: " .. low / DICE)
check(bits <= 0.05 * DICE, "a fair die is not foretold: " .. bits / DICE .. " bits each")
check(math.abs(money / rolls) < 4 * math.sqrt(5 / rolls), ("a fair die: %.4f coins for each roll"):format(money / rolls))
check(sure <= DICE * 0.05, "fair dice that are called unfair: " .. sure)
print(("fair:   %.4f coins for each roll, %.3f bits in %d rolls, %d of %d called unfair"):format(money / rolls, bits / DICE, ROLLS, sure, DICE))
for _, die in ipairs{ "loaded", "sticky" } do
    local all, found, coins = 0, 0, 0
    for seed = 1, 60 do
        local f = Dice.new{ die = die, seed = seed * 104729, bias = 0.3 }
        f:roll(ROLLS)
        local _, _, not_fair = f:forecast()
        all, coins, found = all + f.score.bits, coins + f.score.money, found + (not_fair > 0.99 and 1 or 0)
    end
    check(found == 60 and all / 60 > 100, die .. " is found: " .. found .. ", " .. all / 60 .. " bits")
    check(coins / 60 / ROLLS > 1, die .. ": coins " .. coins / 60 / ROLLS)
    print(("%s: %.2f coins for each roll, %.0f bits in %d rolls, found %d of 60"):format(die, coins / 60 / ROLLS, all / 60, ROLLS, found))
end
-- 30,000 rolls: shares come near 1/6, windows are asked quickly
local clock, big = os.clock(), Dice.new{ seed = 5 }
big:roll(30000)
for i = 1, 6 do check(math.abs(big:window(30000).share[i] - 1 / 6) < 0.01, "share of " .. i) end
local a, b = Dice.new{ seed = 5 }, Dice.new{ seed = 5 }
a:roll(50) b:roll(50)
for i = 1, 50 do if a.rolls[i] ~= b.rolls[i] then check(false, "the same seed") break end end
print(("30000 rolls: %.0f ms"):format((os.clock() - clock) * 1000))
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
