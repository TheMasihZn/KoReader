-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- run from the repository root:  luajit tools/corridor/errorinbox_test.lua
package.path = (arg[1] or ".") .. "/frontend/?.lua;" .. package.path
local E = require("apps/kos/errorinbox")
local S = require("apps/kos/services")
local root = os.tmpname(); os.remove(root); os.execute("mkdir -p " .. root)
local fails = 0
local function check(c, m) if not c then fails = fails + 1; print("FAIL", m) end end
-- encode/decode round trip with tricky text
local t = { type = "error", n = 3, time = "x", source = 'a"b', text = "line1\nline2\t\"q\" \\ ünï ß" }
local d = E.decode(E.encode(t))
check(d.n == 3 and d.text == t.text and d.source == t.source, "roundtrip " .. tostring(d.text))
-- add / pending / deliver
check(E.add({ source = "s1", text = "boom" }, root) == 1, "first n")
check(E.add({ source = "s1", text = "boom" }, root) == 2, "second n")
check(E.add({ source = "s2", text = "other" }, root) == 3, "third n")
local p = E.pending(root); check(#p == 3, "pending 3")
local prompt = E.prompt(p); check(prompt:find("3 %(2 distinct%)") ~= nil, "grouping")
check(prompt:find("2 times") ~= nil, "times")
E.markDelivered(3, root); check(#E.pending(root) == 0, "delivered")
E.add({ source = "s3", text = "new" }, root); p = E.pending(root)
check(#p == 1 and p[1].n == 4, "after delivery numbering")
-- shared import
os.execute("mkdir -p " .. E.sharedDir(root))
local f = io.open(E.sharedDir(root) .. "/a.log", "w"); f:write("shared text"); f:close()
check(E.importShared(root, { "a.log", "shot.png" }) == 2, "import 2")
check(E.importShared(root, { "a.log", "shot.png" }) == 0, "import once")
p = E.pending(root); check(p[2].text == "shared text" and p[3].text:find("kept as is"), "shared contents")
-- crash.log
local cl = root .. "/crash.log"; f = io.open(cl, "w"); f:write("old\n"); f:close()
local st = {}; check(E.importCrashLog(cl, st, root) ~= nil, "crash first")
check(E.importCrashLog(cl, st, root) == nil, "crash nothing new")
f = io.open(cl, "a"); f:write("NEW ERROR\n"); f:close()
local n = E.importCrashLog(cl, st, root); local last = E.pending(root); last = last[#last]
check(n and last.text == "NEW ERROR\n", "crash delta")
-- services
local store = {}
local read = function(k) return store[k] end
check(S.enabled("mic", read) == true, "mic default on")
check(S.enabled("wireless_debug", read) == false, "wd default off")
store["kos_service_mic"] = false; check(S.enabled("mic", read) == false, "mic off")
check(#S.tiles() == 6, "6 tiles")
S.register{ id = "x", title = "X" }; check(#S.tiles() == 7 and S.enabled("x", read), "register")
print(fails == 0 and "ALL OK" or (fails .. " failed"))
os.exit(fails == 0 and 0 or 1)
