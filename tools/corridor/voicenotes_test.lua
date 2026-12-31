-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- tools/corridor/voicenotes_test.lua: voice messages like Telegram's (apps/kos/voicenotes.lua)
package.path = "frontend/?.lua;" .. package.path
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1 print("FAIL " .. what) end
end
local V = require("apps/kos/voicenotes")

local n = V.parse('{"ms":7340,"wave":[0,3,31,40],"at":"2026-12-27T03:00:00+01:00","text":"he said \\"hi\\"\\nسلام","lang":"fa"}\n')
check(n and n.ms == 7340 and #n.wave == 4 and n.wave[3] == 31 and n.wave[4] == 31, "ms and wave (bars capped at 31)")
check(n.text == 'he said "hi"\nسلام' and n.lang == "fa" and n.at:sub(1, 4) == "2026", "text unescaped, Persian kept")
local p = V.parse('{"ms":900,"wave":[],"at":"t","text":null,"lang":null}')
check(p and p.text == nil and #p.wave == 0, "text still being written: nil")
check(V.parse('{"ms":1,"wave":[1],"at":"t","text":"","lang":"en"}').text == "", "empty text")
check(V.parse("nonsense") == nil and V.parse(nil) == nil, "not a note")
check(V.parse('{"ms":1,"text":"\\u00e9"}').text == "é", "\\u escapes")

check(V.duration(7340) == "0:07" and V.duration(0) == "0:00" and V.duration(723000) == "12:03", "durations")
check(V.duration(3723000) == "1:02:03", "an hour and more")

-- the microphone button, Telegram's way (6.3 px per mm)
local a, s = V.gesture("touch", 0, 0, "idle")
check(a == "start" and s == "holding", "touch starts")
a, s = V.gesture("pan", -50, 0, "holding")
check(a == nil and s == "holding", "a little to the left: still holding")
a, s = V.gesture("pan", -120, 0, "holding")
check(a == "cancel" and s == "idle", "slide left: thrown away")
a, s = V.gesture("pan", 0, -100, "holding")
check(a == "lock" and s == "locked", "slide up: locked")
a, s = V.gesture("pan_release", 0, -100, "locked")
check(a == nil and s == "locked", "letting go when locked: still recording")
a, s = V.gesture("tap", 0, 0, "locked")
check(a == "keep" and s == "idle", "■ keeps it")
a, s = V.gesture("hold_release", -10, 5, "holding")
check(a == "keep" and s == "idle", "letting go keeps it")
a, s = V.gesture("pan_release", -130, 0, "holding")
check(a == "cancel", "letting go far left throws it away")
a, s = V.gesture("tap", 0, 0, "holding")
check(a == "lock" and s == "locked", "a short tap records until ■")
a, s = V.gesture("pan", 0, 0, "idle")
check(a == nil and s == "idle", "nothing without a touch first")

-- the recorder through the device table
local calls = {}
V._device = { start = function() calls[#calls + 1] = "start" return 2 end, progress = function() return "1500 12" end,
    stop = function() return "/q/voice/notes/x.wav" end, cancel = function() calls[#calls + 1] = "cancel" end }
check(V.start() == 2, "start")
local ms, lv = V.progress()
check(ms == 1500 and lv == 12, "progress")
check(V.stop() == "/q/voice/notes/x.wav", "stop gives the file")
V._device.stop = function() return "" end
check(V.stop() == nil, "too short: nil")
V.cancel()
check(calls[2] == "cancel", "cancel")

-- which notes fit, and scrolling to older ones
local hs = { 10, 10, 10, 10, 10 }
local f, l, k = V.page(hs, 25, 0)
check(f == 4 and l == 5 and k == 0, "newest two fit")
f, l, k = V.page(hs, 25, V.scroll(5, f, l, k, true))
check(f == 3 and l == 4 and k == 1, "one swipe: one note older (the last one stays as a link)")
f, l, k = V.page(hs, 25, 99)
check(f == 1 and l == 2 and k == 3, "never past the oldest page")
check(V.scroll(5, 4, 5, 0, false) == 0, "newest cannot go further")
f, l = V.page({ 50 }, 25, 0)
check(f == 1 and l == 1, "a note taller than the room still shows")
f, l = V.page({}, 25, 0)
check(f > l, "no notes: none")

print(string.format("voicenotes: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
