-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/triggers_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local T = dofile("frontend/apps/kos/triggers.lua")
local JsonPretty = dofile("frontend/apps/kos/jsonpretty.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end
local function eq(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

-- patterns
check("repeat ×", eq(T.parsePattern("blink×3"), { "blink", "blink", "blink" }))
check("repeat *", eq(T.parsePattern("tap*2 long"), { "tap", "tap", "long" }))
check("repeat x after word", eq(T.parsePattern("shake x2"), { "shake", "shake" }))
check("words", eq(T.parsePattern("ta ti ta"), { "ta", "ti", "ta" }))
check("numbers stay numbers", eq(T.parsePattern("1 0 2"), { 1, 0, 2 }))
check("table copied", eq(T.parsePattern({ "a", "b" }), { "a", "b" }))

-- any base
check("base 2", eq(T.toDigits(5, 2), { 1, 0, 1 }))
check("base 10 padded", eq(T.toDigits(42, 10, 4), { 0, 0, 4, 2 }))
check("base 3000", eq(T.toDigits(4242, 3000), { 1, 1242 }))
check("base 20 round trip", T.fromDigits(T.toDigits(137, 20), 20) == 137)
check("base 3000 round trip", T.fromDigits(T.toDigits(8999999, 3000), 3000) == 8999999)
check("code pattern", eq(T.parsePattern({ base = 20, code = 137, len = 3 }), { 0, 6, 17 }))

-- stream: three blinks vs one blink (the longer one waits for the pause)
local ran = {}
local s = T.Stream.new({
    { modality = "camera", pattern = "blink", ["do"] = "one" },
    { modality = "camera", pattern = "blink×3", ["do"] = "three" },
    { modality = "motion", pattern = "shake shake", ["do"] = "shake2" },
    { modality = "camera", base = 3000, code = 4242, ["do"] = "code3000" },
}, function(t) ran[#ran + 1] = t["do"] end)

s:emit("camera", "blink", 0.0)
check("single blink waits (blink×3 could follow)", #ran == 0)
s:emit("camera", "blink", 0.3)
s:emit("camera", "blink", 0.6)
check("three blinks fire at once (nothing longer)", ran[1] == "three" and #ran == 1)
s:emit("camera", "blink", 5.0)
check("one blink not yet", #ran == 1)
s:tick(7.0)
check("one blink fires after the pause", ran[2] == "one")

s:emit("motion", "shake", 10.0)
s:emit("camera", "blink", 10.1) -- other modality does not break the shake sequence
s:emit("motion", "shake", 10.5)
check("modalities are separate streams", ran[3] == "shake2")

s:emit("motion", "shake", 20.0)
s:emit("motion", "shake", 25.0) -- too slow: two separate sequences
check("pause breaks a sequence", ran[4] ~= "shake2" or #ran == 3)

-- a code in base 3000: two symbols 1, 1242
s:tick(39.0) -- the stray blink at 10.1 fires its pending single-blink trigger here
local n = #ran
s:emit("camera", 1, 40.0)
s:emit("camera", 1242, 40.5)
check("base-3000 code fires", ran[n + 1] == "code3000")

-- noise before a pattern is dropped
local ran2 = {}
local s2 = T.Stream.new({ { modality = "voice", pattern = "ta ti ta", ["do"] = "x" } },
    function(t) ran2[#ran2 + 1] = t["do"] end)
for i, w in ipairs({ "hello", "ta", "ti", "ta" }) do s2:emit("voice", w, i * 0.2) end
check("leading noise dropped", ran2[1] == "x")

-- adapters
local got = {}
local emit = function(m, sym, t) got[#got + 1] = m .. ":" .. tostring(sym) end
local cam = T.adapters.camera(emit)
cam.feedEye(false, 1.0); cam.feedEye(true, 1.2)
cam.feedEye(false, 2.0); cam.feedEye(true, 3.5)
check("camera blink / eyes_closed", got[1] == "camera:blink" and got[2] == "camera:eyes_closed")
local mot = T.adapters.motion(emit)
mot.feedAccel(2.0, 5.0); mot.feedAccel(2.0, 5.1); mot.feedAccel(0.2, 5.2); mot.feedAccel(1.8, 6.0)
check("motion shake debounced", got[3] == "motion:shake" and got[4] == "motion:shake" and #got == 4)
local voice = T.adapters.voice(emit)
voice.feedWords("Ta  TI ta", 7.0)
check("voice words", got[5] == "voice:ta" and got[6] == "voice:ti" and got[7] == "voice:ta")

-- loading Q/triggers.json
local root = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/")
local f = io.open(root .. "/triggers.json", "wb")
f:write('[ {"modality":"camera","pattern":"blink×3","do":"dispatcher:show_search"},\n'
    .. '  {"modality":"camera","base":20,"code":137,"len":2,"do":"event:Home"},\n'
    .. '  {"modality":"motion","pattern":"shake"} ]')
f:close()
local list = T.load(root, JsonPretty)
os.remove(root .. "/triggers.json")
check("load keeps triggers with do", #list == 2)
check("load pattern", list[1] and list[1].pattern == "blink×3")
check("load code", list[2] and list[2].base == 20 and list[2].code == 137)
check("compiled code", eq(T.compile(list[2]).seq, { 6, 17 }))

print(string.format("triggers_test: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
