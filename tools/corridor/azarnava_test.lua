-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/azarnava_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local A = dofile("frontend/apps/kos/azarnava.lua")
package.loaded["apps/kos/azarnava"] = A

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local w, h = 360, 480
local pts, core = A.fuse(w, h)
local function dist(p) return math.max(math.abs(p.x - core.x) / w, math.abs(p.y - core.y) / h) end
check("fuse has points", #pts > 50)
check("fuse starts at the edge", dist(pts[1]) > 0.45)
check("fuse ends at the core", dist(pts[#pts]) < 0.02)
local inside = true
for _, p in ipairs(pts) do if p.x < 0 or p.y < 0 or p.x > w or p.y > h then inside = false end end
check("fuse stays in the window", inside)
-- winds inward: each quarter of the fuse is closer to the core, on average, than the one before
local function avg(a, b) local s = 0 for i = a, b do s = s + dist(pts[i]) end return s / (b - a + 1) end
local q = math.floor(#pts / 4)
check("fuse winds inward", avg(1, q) > avg(q + 1, 2 * q) and avg(q + 1, 2 * q) > avg(2 * q + 1, 3 * q) and avg(2 * q + 1, 3 * q) > avg(3 * q + 1, #pts))
check("core in the middle", core.x == w / 2 and core.y == h / 2 and core.r > 0)

-- the spark burns from the edge to the core; burnt points are gone
local f0 = A.frame(w, h, 0, "idle")
local f1 = A.frame(w, h, 30, "idle")       -- half a minute: half the fuse at idle speed
check("start: spark at the edge", dist(f0.spark) > 0.45 and #f0.unburnt == #pts - 1)
check("idle half way after 30 s", math.abs(f1.progress - 0.5) < 0.01 and #f1.unburnt < #pts / 2 + 2)
check("listening burns faster", A.frame(w, h, 4, "listening").progress > A.frame(w, h, 4, "idle").progress)
check("speaking fastest", A.frame(w, h, 1, "speaking").progress > A.frame(w, h, 1, "listening").progress)
check("only speaking throws sparks", #A.frame(w, h, 1, "speaking").flying == 3 and #f1.flying == 0)
check("core lights at the end", A.frame(w, h, 59.5, "idle").core_lit)
check("unknown state = idle", A.frame(w, h, 30, "shouting").progress == f1.progress)

-- states
A.setState("listening"); check("set listening", A.state == "listening")
A.setState("nonsense"); check("bad state ignored", A.state == "listening")
A.speakingFor(2); check("speaking now", A.state == "speaking")
A.setState("idle")

-- landscape and tiny windows still work
local lp = A.fuse(1600, 400)
check("wide window", #lp > 20)
local tp = A.fuse(40, 40)
check("tiny window", #tp >= 1)

-- Speech: speed and the face
local Speech = dofile("frontend/apps/kos/speech.lua")
local said, rate = {}, 1
Speech._device = {
    speak = function(t) said[#said + 1] = t; return true end,
    rate = function() return rate end,
    setRate = function(r) rate = r; return r end,
    stop = function() end,
}
check("clamp low", Speech.clamp(0.1) == 0.5)
check("clamp high", Speech.clamp(9) == 3)
check("steps of 0.05", math.abs(Speech.clamp(1.234) - 1.25) < 1e-9)
check("fraction ends", Speech.fromFraction(0) == 0.5 and Speech.fromFraction(1) == 3)
check("fraction round trip", math.abs(Speech.toFraction(Speech.fromFraction(0.4)) - 0.4) < 0.02)
check("label", Speech.label(1.5) == "1.5×" and Speech.label(2) == "2×")
check("setRate applies live", Speech.setRate(1.75) == 1.75 and Speech.rate() == 1.75)
check("faster reads quicker", Speech.duration("one two three four", 2) < Speech.duration("one two three four", 1))
check("say hands text to the engine", Speech.say("hello there") and said[1] == "hello there")
check("say shows speaking", A.state == "speaking")
check("blank is not said", not Speech.say("   ") and #said == 1)

-- the Quick settings slider tile
local QT = dofile("frontend/apps/kos/quicktiles.lua")
local tile
for _, t in ipairs(QT.TILES) do if t.id == "voice_speed" then tile = t end end
local store, applied = {}, {}
local ctx = { read = function(k) return store[k] end, save = function(k, v) store[k] = v end,
    apply = function(name, v) applied[#applied + 1] = name; return Speech.setRate(v) end }
check("tile exists", tile and tile.kind == "slider")
check("starts at 1x", QT.state(tile, ctx).value == "1×")
QT.slide(tile, ctx, 1)
check("right edge = 3x, applied live", store.voice_tts_rate == 3 and rate == 3 and applied[1] == "speech")
QT.slide(tile, ctx, 0)
check("left edge = 0.5x", store.voice_tts_rate == 0.5)
local st = QT.slide(tile, ctx, 0.4)
check("bar shows where it is", math.abs(st.fraction - 0.4) < 0.01 and st.value == "1.5×")
QT.toggle(tile, ctx)
check("tap without a position steps up", store.voice_tts_rate > 1.5)

print(string.format("azarnava: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
