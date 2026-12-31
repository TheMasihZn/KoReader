-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local S = dofile("frontend/apps/kos/snapshot.lua")
assert(S.counterName(0) == "0000" and S.counterName(9) == "0009" and S.counterName(9999) == "9999")
assert(S.counterName(10000) == "99990000" and S.counterName(10001) == "99990001" and S.counterName(20000) == "999999990000")
for _, n in ipairs({ 0, 7, 9999, 10000, 15432, 20000, 31234 }) do assert(S.counterValue(S.counterName(n)) == n, n) end
assert(S.counterValue("12345") == nil and S.counterValue("12340000") == nil)
local names = {}
for n = 0, 10001 do names[#names + 1] = S.counterName(n) end
local sorted = {}; for i, v in ipairs(names) do sorted[i] = v end
table.sort(sorted)
for i = 1, #names do assert(sorted[i] == names[i], "names sort in time order") end
assert(S.nextCounter({ "0000.snapshot.md", "0001.snapshot.md", "notes.txt", "settingsTree.snapshot.md" }) == 2)
assert(S.nextCounter({}) == 0 and S.nextCounter({ "9999.snapshot.md" }) == 10000)
local s = S.new{ title = "Majles", saved = "2026-11-30T16:20:00Z", device = "SM-F946B", connected = { "TUF F15", "Fold 5.1" } }
local dir = os.tmpname(); os.remove(dir); os.execute('mkdir -p "' .. dir .. '"')
local p = assert(S.saveNumbered(s, dir, { "0000.snapshot.md", "0001.snapshot.md" }))
assert(p == dir .. "/0002.snapshot.md")
local fh = io.open(p); local text = fh:read("*a"); fh:close()
local b = assert(S.parse(text))
assert(b.counter == "0002" and b.device == "SM-F946B" and #b.connected == 2 and b.connected[2] == "Fold 5.1")
assert(S.toMarkdown(b) == text, "round trip with the new fields")
local old = S.toMarkdown(S.new{ title = "x", saved = "y" })
assert(not old:find("counter:") and not old:find("device:"), "old snapshots unchanged")
os.execute('rm -rf "' .. dir .. '"')
print("numbered snapshots ok")
