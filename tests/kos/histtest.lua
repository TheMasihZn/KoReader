-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local H = dofile("frontend/apps/kos/inputhistory.lua")
local l = {}
for i = 1, 205 do H.add(l, "line " .. i, i) end
assert(#l == 200 and l[1].text == "line 6", "keeps the last 200")
H.add(l, "   "); assert(#l == 200, "blank lines are not kept")
H.add(l, "open gemma", 300)
local r = H.recent(l, 3); assert(#r == 3 and r[1].text == "open gemma" and r[2].text == "line 205")
r = H.recent(l, 5, "GEMMA"); assert(#r == 1)
assert(H.isWhen("when") and select(2, H.isWhen("When gemma")) == "gemma" and H.isWhen("کی"))
assert(select(2, H.isWhen("کی جما")) == "جما")
assert(not H.isWhen("whenever") and not H.isWhen("open when"))
print("input history ok")
