-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Where a charger's energy goes, sums of jobs, optimizations as one number: luajit tests/kos/energytest.lua
package.path = "frontend/?.lua;" .. package.path
local Energy = require("apps/kos/energy")
local n = 0
local function check(ok, what) n = n + 1 assert(ok, what) end
local function near(a, b, by, what) check(math.abs(a - b) <= by, what .. ": " .. a .. " instead of " .. b) end

-- the account closes for every setting and at every moment, and nothing runs backwards
for _i, share in ipairs{ 0.3, 0.54, 0.7, 1 } do for _j, work in ipairs{ 0, 2, 9 } do for _k, from in ipairs{ 0, 0.5, 1 } do for _l, dt in ipairs{ 60, 600 } do
    local e = Energy.new{ share = share, work_w = work, from = from, idle = 3 }
    for _ = 1, 24 * 3600 / dt do
        local wall, outside = e.wall, e.outside
        e:advance(dt)
        local a = e:account()
        near(a.open, 0, 1e-3, "every joule is explained")
        near(a.wall, a.stored + a.lost + a.work + a.waiting, 1e-3, "and by its cause")
        check(e.wall >= wall and e.outside >= outside and e.battery >= 0 and e.battery <= e.capacity and a.work >= 0, "nothing below empty or above full")
    end
end end end end
local e = Energy.new{ from = 0, idle = 0 }
for _ = 1, 600 do e:advance(60) end
local a = e:account()
near(a.stored / Energy.WH, 19.25, 1e-6, "5000 mAh at 3.85 V")
near(a.wall / Energy.WH, 19.25 / Energy.SHARES.wireless, 1e-6, "what the wall gave")
near(a.loss, 1 - Energy.SHARES.wireless, 1e-9, "the loss")
check(e.full_at and a.by_time > a.loss, "time alone says more than is lost: a charger slows down at the end")
near(a.by_time, 1 - e.capacity / (12 * e.full_at), 1e-6, "the time after it is full does not count")
near(Energy.new{ idle = 10 }.idle, 10, 0, "settings are taken")

local s = Energy.sum({ { device = "a", joules = 1.8e6, measured = true }, { device = "b", watts = 500, seconds = 3600 }, { device = "a" } }, 0.3)
near(s.euros, 0.3, 1e-12, "one kWh") near(s.measured, 1.8e6, 0, "the measured part") check(s.unknown == 1 and s.devices.b == 1.8e6, "nothing is guessed")

near(Energy.left{ { share = 1, left = { 0.7, 0.8 } } }, 0.56, 1e-12, "on the same work they multiply")
near(Energy.left{ { share = 0.6, left = { 0.5 } }, { share = 0.2, left = { 0 } } }, 0.5, 1e-12, "separate work adds up by its share")
check(not pcall(Energy.left, { { share = 0.7, left = {} }, { share = 0.7, left = {} } }), "more than the whole is refused")

near(Energy.BIT, 2.805e-21, 1e-23, "Landauer at 20 °C")
local d = Energy.between({ at = 0, uah = 2000000, volts = 4, plugged = "wireless" }, { at = 3600, uah = 3000000, volts = 4, plugged = "wireless" })
near(d.watts, 4, 1e-9, "1 Ah at 4 V in an hour is 4 W")
print("energy ok, " .. n .. " checks")
