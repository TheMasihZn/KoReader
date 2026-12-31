-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local P = dofile("frontend/apps/kos/phase.lua")
local function near(a, b) return math.abs(a - b) < 1e-9 end
-- the construct
assert(tostring(P.NOW) == "t₋₀" and P.isNow(P.NOW) and P.isNow("-0") and not P.isNow(0) and not P.isNow(-1))
-- indexing: 5 records, t0..t4 forward, t-1..t-5 backward, t-0 = now
assert(P.resolve(0, 5) == 1 and P.resolve(4, 5) == 5 and P.resolve(-1, 5) == 5 and P.resolve(-5, 5) == 1)
assert(P.resolve("-0", 5) == P.NOW and P.resolve(P.NOW, 5) == P.NOW, "t-0 is now, not the last record")
assert(P.resolve(5, 5) == nil and P.resolve(-6, 5) == nil and P.resolve(1.5, 5) == nil)
assert(P.label(1, 5) == "t₀ = t₋₅" and P.label(5, 5) == "t₄ = t₋₁" and P.label(P.NOW, 5) == "t₋₀")
-- phase on [t0, t-0]
assert(P.ofTime(100, 100, 200) == 0 and near(P.ofTime(150, 100, 200), 0.5) and P.ofTime(200, 100, 200) == 1)
assert(P.ofTime(1, 100, 100) == 0, "no span yet")
-- times are UTC whatever the machine's zone
assert(P.parseTime("1970-01-01") == 0 and P.parseTime("1970-01-02T00:01Z") == 86460 and P.parseTime("x") == nil)
local j = "# Change journal\n\n- 2026-11-17 `5ddd9dc` restore point\n- 2026-11-17T09:36Z `5ddd9dc` journal added (branch kosNine)\n- 2026-11-30T16:40Z `e095d51` 0.6.0 (branch kosUpdate)\n"
local r = P.recordsFromJournal(j)
assert(#r == 3 and r[1].time < r[2].time and r[3].label:find("0.6.0") and not r[3].label:find("`"))
local c = "# log\n\n## 0.6.0 (2026-11-30)\n- a\n## 0.5.0 (2026-11-17)\n"
r = P.recordsFromChangelog(c); assert(#r == 2 and r[1].label == "0.5.0" and r[2].label == "0.6.0")
-- zoom, ring
local d, z = P.zoom(250); assert(d == 2 and near(z, math.log(2.5) / math.log(10)))
d, z = P.zoom(1000); assert(d == 3 and z == 0, "a power of ten starts a new cycle")
assert(P.zoom(0) == nil)
assert(P.ring(0, 5) == "t₀ ●──── t₋₀" and P.ring(1, 5) == "t₀ ────● t₋₀")
assert(P.describe(0.6) == "φ = 0.60")
print("phase ok")
