-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The rules of the lock screen, with the examples the phone's Kotlin answers too (IntellijCommunityAndroid,
-- functions/lockFace.function; tests/kos/lockface is a copy). luajit tests/kos/lockfacetest.lua, from the root.
package.path = "frontend/?.lua;" .. package.path
local Face = require("apps/kos/face")

local checks, failed = 0, 0
local function same(got, want, what)
    checks = checks + 1
    if got ~= want then failed = failed + 1 print("FAIL " .. what .. ": " .. tostring(got) .. " instead of " .. tostring(want)) end
end
local function numbers(s) local t = {} for n in s:gmatch("%S+") do t[#t + 1] = tonumber(n) end return t end

local answer = {
    text = function(at, known, text)
        local t = {} for n in at:gmatch("%d+") do t[#t + 1] = tonumber(n) end
        return Face.fill(text, os.date("*t", os.time{ year = t[1], month = t[2], day = t[3], hour = t[4], min = t[5], sec = t[6] }), function(k) return known:match(k .. "=(%S+)") end)
    end,
    place = function(box, screen)
        local b, s = numbers(box), numbers(screen)
        return table.concat({ Face.place({ x = b[1], y = b[2], w = b[3], h = b[4] }, s[1], s[2]) }, " ")
    end,
    size = function(box, rows, wide) local b = numbers(box) return ("%.0f"):format(Face.size(b[1], b[2], tonumber(rows), tonumber(wide))) end,
    rows = function(template, filled) return tostring(Face.rows(template, filled)) end,
    -- shift and watch are for screens that shine
}
local told = {}
for l in io.lines("tests/kos/lockface/lockFace.output") do told[#told + 1] = l end
local i = 0
for l in io.lines("tests/kos/lockface/lockFace.input") do
    i = i + 1
    local a = {} for p in (l .. "\t"):gmatch("(.-)\t") do a[#a + 1] = p end
    local f = answer[a[1]]
    if f then same(f(a[2], a[3], a[4]), told[i], l) end
end

same(Face.check("x"), nil, "no face")
same(#Face.check{ layers = { { kind = "text", x = 0, y = 0, w = 1, h = 1 }, { kind = "text", x = 0 }, { kind = "rocket", x = 0, y = 0, w = 1, h = 1 }, { kind = "box", x = 0, y = 0, w = 0, h = 1 }, 5 } }.layers, 1, "what is broken is left out")
same(Face.names(1072, 1448)[1], "face-1072x1448.json", "the face for exactly this screen comes first")
same(table.concat({ Face.color("#80FF0010") }, " "), "255 0 16 128", "a colour with alpha")
same(table.concat({ Face.color("red") }, " "), "255 255 255 255", "no colour is white")
same(Face.dark("#0A1020"), true, "night blue is dark")
same(table.concat({ Face.ink(255, 255, 255) }, " ") .. " " .. table.concat({ Face.ink(200, 100, 0) }, " "), "0 0 0 255 155 55", "white becomes black, orange a lighter orange")
same(Face.wait({ hour = 12, min = 7, sec = 20 }, 10), 160, "drawn anew at 12:10")
same(Face.wait({ hour = 12, min = 9, sec = 50 }, 10), 610, "too close: the one after")
same(Face.wait({ hour = 23, min = 59, sec = 0 }, 1), 60, "every minute")

print(checks .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
