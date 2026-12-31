-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Settings in Q (frontend/apps/kos/qsettings.lua): the pure parts, and two Qs exchanging changes.
Run from the repo root:  lua tools/corridor/qsettings_test.lua
]]
local pass, fail = 0, 0
local function check(ok, what)
    if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end

package.path = "frontend/?.lua;" .. package.path
local Q = dofile("frontend/apps/kos/qsettings.lua")

-- serialize / parse: one line, stable, round trip
local v = { b = 2, a = { "x", "y\nz", 3.5 }, ["k\tx"] = true, n = -7 }
local s = Q.serialize(v)
check(not s:find("\n"), "serialized value is one line: " .. s)
check(s == Q.serialize({ n = -7, ["k\tx"] = true, a = { "x", "y\nz", 3.5 }, b = 2 }), "same value, same text (keys sorted)")
local back, ok = Q.parse(s)
check(ok and back.a[2] == "y\nz" and back.a[3] == 3.5 and back.n == -7 and back["k\tx"] == true, "round trip keeps every value")
local _, bad = Q.parse("os.exit(1)")
check(not bad, "parse runs in an empty environment (no os)")

-- local keys and files never travel
check(Q.isLocalKey("q_instance_id") and Q.isLocalKey("screen_dpi") and Q.isLocalKey("lastfile")
      and Q.isLocalKey("device_id") and Q.isLocalKey("q_settings_sync"), "device-local keys stay")
check(not Q.isLocalKey("language") and not Q.isLocalKey("latex_everywhere"), "ordinary settings travel")
check(Q.relFile("/sdcard/Q/apps/ko/settings.reader.lua", "/sdcard/Q/apps/ko") == "settings.reader.lua", "main settings file")
check(Q.relFile("C:\\Q\\apps\\ko\\settings\\gestures.lua", "C:\\Q\\apps\\ko\\") == "settings/gestures.lua", "plugin settings (Windows path)")
check(Q.relFile("/q/apps/ko/settings/q_hashcache.lua", "/q/apps/ko") == nil, "hash cache stays")
check(Q.relFile("/q/apps/ko/settings/gestures.lua.old", "/q/apps/ko") == nil, "backup stays")
check(Q.relFile("/q/apps/ko/history.lua", "/q/apps/ko") == nil, "other files stay")
check(Q.relFile("/elsewhere/settings.reader.lua", "/q/apps/ko") == nil, "outside the data dir stays")

-- diff: changed, added, deleted; local keys skipped
local d = Q.diff({ a = 1, b = { 1, 2 }, c = "x", q_root = "/a" }, { a = 1, b = { 1, 3 }, d = false, q_root = "/b" })
check(#d == 3 and d[1].key == "b" and d[1].op == "set" and d[2].key == "c" and d[2].op == "del"
      and d[3].key == "d" and d[3].value == false, "diff: b changed, c deleted, d added, q_root ignored")

-- line / parseLine
local e = { t = 1700000000, seq = 4, instance = "SM-F946B-ko-abc123", file = "settings/gestures.lua",
            key = "gesture_fm", op = "set", value = { hold_top_left_corner = { alm_ask = true } } }
local pe = Q.parseLine(Q.line(e))
check(pe and pe.t == e.t and pe.seq == 4 and pe.instance == e.instance and pe.file == e.file
      and pe.value.hold_top_left_corner.alm_ask == true, "journal line round trip")
local pd = Q.parseLine(Q.line({ t = 5, seq = 1, instance = "i", file = "settings.reader.lua", key = "k", op = "del" }))
check(pd and pd.op == "del" and pd.value == nil, "delete line round trip")
check(Q.parseLine("garbage") == nil and Q.parseLine("1\t1\ti\tf\tk\tset\t{{{") == nil, "bad lines are skipped")

-- merge: newest wins per (file, key); ties by seq, then instance
local function L(t, seq, inst, key, val) return Q.line({ t = t, seq = seq, instance = inst, file = "settings.reader.lua", key = key, op = "set", value = val }) end
local w = Q.merge({ L(10, 1, "foldA", "font", "A"), L(12, 1, "foldB", "font", "B"), L(11, 9, "foldA", "font", "A2"),
                    L(10, 1, "foldA", "lang", "en"), L(10, 2, "foldB", "lang", "fa") })
check(w["settings.reader.lua\0font"].value == "B", "newest time wins")
check(w["settings.reader.lua\0lang"].value == "fa", "same second: higher seq wins")

-- the former second instance was merged into the one KOReader: its newer journal does not win again
local wr = Q.merge({ L(10, 1, "SM-F946B-koreader-aaaaaa", "font", "main"), L(99, 1, "SM-F946B-koreadersecondinstance-aaaaaa", "font", "second") })
check(wr["settings.reader.lua\0font"].value == "main", "retired second instance is not replayed")

-- two identical phones (same model, different tag) exchange changes
local A, B = "SM-F946B-koreader-aaaaaa", "SM-F946B-koreader-bbbbbb"
local journalA = { L(100, 1, A, "font", "serif"), L(105, 2, A, "latex_everywhere", true) }
local journalB = { L(103, 1, B, "font", "sans"), L(90, 2, B, "language", "fa") }
local all = {}
for _, l in ipairs(journalA) do all[#all + 1] = l end
for _, l in ipairs(journalB) do all[#all + 1] = l end
local winners = Q.merge(all)
local appliedA = { ["settings.reader.lua\0font"] = Q.stamp(Q.parseLine(journalA[1])),
                   ["settings.reader.lua\0latex_everywhere"] = Q.stamp(Q.parseLine(journalA[2])) }
local toA = Q.pending(winners, appliedA, A)
check(#toA == 2 and toA[1].key == "language" and toA[2].key == "font" and toA[2].value == "sans",
      "A gets B's newer font and B's language, oldest first")
local appliedB = { ["settings.reader.lua\0font"] = Q.stamp(Q.parseLine(journalB[1])),
                   ["settings.reader.lua\0language"] = Q.stamp(Q.parseLine(journalB[2])) }
local toB = Q.pending(winners, appliedB, B)
check(#toB == 1 and toB[1].key == "latex_everywhere", "B keeps its newer font and gets A's latex switch")
for _, x in ipairs(toA) do appliedA[x.file .. "\0" .. x.key] = Q.stamp(x) end
check(#Q.pending(winners, appliedA, A) == 0, "after applying, nothing is pending")
check(#Q.pending(winners, {}, "SM-S711B-koreader-cccccc") == 3, "a new Q gets every setting")

print(string.format("qsettings_test: %d checks, %d failures", pass + fail, fail))
if fail > 0 then os.exit(1) end
