-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The pieces of the bar that shows how long UniOS is busy (device/android/workbar.lua): painted in time, by day and night, in the line
-- above the taskbar. The thread that puts them together: tests/kos/touchguardtest.lua. Puts them together here too, for a picture.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local ffi = require("ffi")
require("apps/kos/scaling").install(Device)
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local got, expected
local Guard = { bar = function(t) got = t got.copy = ffi.new("uint32_t[?]", t.stride * t.h) ffi.copy(got.copy, t.pieces, t.stride * t.h * 4) end, expect = function(ms) expected = ms end }
local file = os.tmpname()
local f = io.open(file, "w") f:write("2027-01-01 10:00:00\t13.0\t2\tHome\tpainting 12.5\n") f:close()
local real = package.loaded["ui/uimanager"] -- installed while the device is still loading: the UI must not be asked for there (97.5 did not start)
package.loaded["ui/uimanager"], package.preload["ui/uimanager"] = nil, function() error("the UI was asked for while the device loads") end
local ok, why = pcall(require("device/android/workbar").install, Guard, file)
package.loaded["ui/uimanager"], package.preload["ui/uimanager"] = real, nil
check(ok, "can be installed before the UI is there: " .. tostring(why))
os.remove(file)
local function look(night)
    got = nil
    Guard.before()
    check(got, "painted " .. night)
    if not got then return end
    local d = require("apps/kos/wintaskbar").current.dimen
    check(got.x == d.x and got.y == d.y and got.w == d.w and got.h >= 12, "in the line above the taskbar")
    local BB = require("ffi/blitbuffer")
    local all = BB.new(got.stride, got.h, BB.TYPE_BBRGB32, got.copy, got.stride * 4, got.stride)
    for i = 1, 13 do
        local ground, ink = got.copy[0], 0
        for y = 0, got.h - 1 do for x = got.px[i], got.px[i] + got.pw[i] - 1 do if got.copy[y * got.stride + x] ~= ground then ink = ink + 1 end end end
        check(got.pw[i] > 0 and ink > 3, "piece " .. i .. " can be read: " .. ink)
    end
    check(got.copy[got.px[14]] ~= got.copy[got.px[14] + 1], "the filled line differs from the empty one")
    all:writePNG(os.getenv("OUT") .. "/pieces-" .. night .. ".png")
    local before = got
    got = nil
    Guard.before()
    check(got == nil, "not again while nothing changes")
    return before
end
UIManager:scheduleIn(3, function()
    look("first")
    Device.screen:toggleNightMode()
    UIManager:setDirty("all", "full")
    UIManager:forceRePaint()
    look("turned")
    UIManager:setDirty("all", "full")
    UIManager:scheduleIn(0.5, function()
        check(expected ~= nil, "each piece of work says how long it will take")
        UIManager.begins("painting")
        check(expected == 12500, "painting took 12.5 s the last time")
        log(n .. " checks, " .. failed .. " failed")
        UIManager:quit(failed == 0 and 0 or 1)
    end)
end)
