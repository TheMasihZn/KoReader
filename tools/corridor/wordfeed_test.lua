-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/wordfeed_test.lua  (from KoReader's root)
package.path = "frontend/?.lua;" .. package.path
local F = require("apps/kos/wordfeed")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. what) end end

-- three keys in a row, 100 px wide
local keys = { a = { x = 50, y = 50, w = 100 }, b = { x = 150, y = 50, w = 100 }, c = { x = 250, y = 150, w = 100 } }
local norm, aspect, path = F.shape("Abba!", keys)
check(aspect == 1.5, "box 300 x 200")
check(norm.a[1] == 0.167 and norm.a[2] == 0.25, "a's centre in the box")
check(#path == 4, "four letters, ! has no key")
check(path[2][1] == path[3][1] and path[2][2] == path[3][2], "a doubled letter twice at the same point")
check(path[1][1] == norm.a[1], "capital A found as a")
local _, _, none = F.shape("x", {})
check(#none == 0, "no keys: no path")

-- listeners (the launcher is replaced: it hands over one phone word)
local calls, pending = {}, "dog\ten\t0\t3.4\td:0.3,0.5;o:0.8,0.17;g:0.45,0.5"
F._device = { listen = function(on) calls[#calls + 1] = on end, take = function() local p = pending pending = "" return p end }
local got
local id = F.subscribe(function(e) got = e end)
check(got and got.word == "dog" and got.source == "phone" and #got.path == 3, "phone words taken when listening starts")
F.emit{ word = "ab", path = path }
check(got and got.word == "ab", "listener hears a word")
check(calls[1] == true, "the first listener starts the phone's words")
pending = "cat\ten\t1\t3.4\tc:0.6,0.8;a:0.1,0.5;t:0.4,0.17"
F.wake()
check(got.word == "cat" and got.swiped, "phone words taken on a wake")
check(not F.poll(), "nothing new")
got = nil
F.emit{ word = "" }
check(got == nil, "no empty words")
F.unsubscribe(id)
F.emit{ word = "cd" }
check(got == nil, "unsubscribed")
local id2 = F.subscribe(function() error("boom") end)
F.emit{ word = "safe" }
check(true, "a failing listener does not stop the keyboard")
F.unsubscribe(id2)
check(calls[#calls] == false, "the last listener gone: the phone's words stop")

-- from the phone keyboard
local e = F.parsePhone("سلام\tfa_IR\t1\t2.6\tس:0.1,0.5;ل:0.8,0.5;ا:0.4,0.2;م:0.9,0.8")
check(e and e.word == "سلام" and e.lang == "fa" and e.swiped and e.aspect == 2.6, "phone line read")
check(#e.path == 4 and e.path[2][1] == 0.8, "phone path from its keys")
check(F.parsePhone("broken") == nil, "a broken line is ignored")

print(string.format("wordfeed: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
