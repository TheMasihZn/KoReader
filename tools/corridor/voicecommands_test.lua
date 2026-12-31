-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/voicecommands_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local VC = dofile("frontend/apps/kos/voicecommands.lua")
local JsonPretty = dofile("frontend/apps/kos/jsonpretty.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

-- normalize
check("lower+punct", VC.normalize("  Jar,  OPEN! ") == "jar open")
check("arabic yeh/kaf fold", VC.normalize("كي") == "کی")
check("persian marks", VC.normalize("جَر") == "جر")
check("italian accent", VC.normalize("Per carità") == "per carita")
check("zwnj", VC.normalize("می\u{200C}خواهم") == "میخواهم")

local cmds = {
    { say = { "jar", "جر" }, ["do"] = "builtin:dictation", prefix = true },
    { say = { "per carita dimmi", "پر کاریتا" }, ["do"] = "builtin:learn" },
    { say = { "nim" }, ["do"] = "app:com.example", prefix = false },
}

-- matching
local c, rest = VC.match(cmds, "Jar")
check("exact latin", c == cmds[1] and rest == "")
c = VC.match(cmds, "Jarred")
check("latin prefix (jarred)", c == cmds[1])
c = VC.match(cmds, "jared please")
check("latin prefix (jared)", c == cmds[1])
c = VC.match(cmds, "جر")
check("exact persian", c == cmds[1])
c = VC.match(cmds, "جرأت داری")
check("no persian prefix collision", c == nil)
c = VC.match(cmds, "I said jar")
check("only at the start", c == nil)
c, rest = VC.match(cmds, "per carità dimmi cosa è un integrale")
check("multi-word italian", c == cmds[2] and rest == "cosa e un integrale")
c = VC.match(cmds, "پر کاریتا بگو")
check("italian as heard in persian", c == cmds[2])
c = VC.match(cmds, "nimble")
check("prefix off", c == nil)
c = VC.match(cmds, "")
check("empty", c == nil)

-- learning
local st = {}
local list = {}
VC.startLearning(st, "dispatcher:show_search", "Search")
check("learn 1", VC.learnStep(st, list, "Zork") == "more")
check("learn 2", VC.learnStep(st, list, "zork!") == "more")
local r, new = VC.learnStep(st, list, "Zorc")
check("learn done", r == "done" and new and #new.say == 2 and #list == 1 and st.learning == nil)
check("learned word works", VC.match(list, "zorc") == new)
VC.startLearning(st, "dispatcher:show_search", "Search")
VC.learnStep(st, list, "zirk"); VC.learnStep(st, list, "zirk"); VC.learnStep(st, list, "zirk")
check("same action adds spellings", #list == 1 and #list[1].say == 3)

-- json round trip
local back = VC.decode(VC.encode(cmds), JsonPretty)
check("roundtrip count", #back == 3)
check("roundtrip say", back[2].say[2] == "پر کاریتا")
check("roundtrip do", back[3]["do"] == "app:com.example")
check("roundtrip prefix false", back[3].prefix == false)
check("roundtrip still matches", VC.match(back, "jarred") == back[1])
check("defaults", #VC.DEFAULTS >= 1 and VC.DEFAULTS[1]["do"] == "builtin:learn")

print(string.format("voicecommands_test: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
