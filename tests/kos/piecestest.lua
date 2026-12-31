-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/pieces.lua and drive.lua without a network: names, which pieces are offered, what belongs together, Google's key file,
-- and that no secret leaves with the settings.  luajit tests/kos/piecestest.lua
package.path = "frontend/?.lua;" .. package.path
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local J = require("apps/kos/qstate")
package.loaded.json = { decode = setmetatable({ simple = {} }, { __call = function(_, s) return J.decode(s) end }) }
G_reader_settings = { readSetting = function() end, isTrue = function() return false end }

local P = require("apps/kos/pieces")
for name, want in pairs{ ["UniOS-music-83.qap"] = "music 83 qap", ["UniOS-base-93.apk"] = "base 93 apk", ["UniOS-home-92.2.qap"] = "home 92.2 qap",
    ["UniOS-Home-92.qap"] = "", ["UniOS-home-92..2.qap"] = "", ["UniOS-home-92.qap.qpart"] = "", ["UniOS-djai-82.bin"] = "", ["../UniOS-a-1.qap"] = "", ["UniOS-a-1.qap/x"] = "" } do
    local p = P.parse(name)
    check((p and p.id .. " " .. p.version .. " " .. p.kind or "") == want, name)
end
check(P.compare("83", "83.1") < 0 and P.compare("83.10", "83.9") > 0 and P.compare("100", "84") > 0 and P.compare("83", "83.0") == 0, "versions")

local function file(name, about) return { id = "x" .. name, name = name, size = 100, md5 = "m", about = about or "" } end
local mine = { { state = "base", id = "base", version = "92" }, { state = "used", id = "home", version = "92.1" }, { state = "bad", id = "dice", version = "92.3" }, { state = "data", id = "voice", version = "78" } }
local function merged(files, skipped, have, there, paused)
    local out = {}
    for _, p in ipairs(P.merge(files, mine, skipped or {}, function(x) return have and have[x] end, function(x) return there and there[x] or false end, paused)) do out[#out + 1] = p.id .. " " .. p.version .. " " .. p.state end
    return table.concat(out, ", ")
end
check(merged{ file"UniOS-home-92.1.qap", file"UniOS-home-92.2.qap", file"UniOS-home-92.10.qap" } == "home 92.10 offer", "only the newest")
check(merged{ file"UniOS-home-92.1.qap", file"UniOS-music-91.qap", file"UniOS-dice-92.3.qap", file"notes.txt" } == "", "what is there, inside the base, left out before, or something else")
check(merged({ file"UniOS-dice-92.4.qap", file"UniOS-music-92.3.qap" }, { dice = "92.4", music = "92.2" }) == "dice 92.4 skip, music 92.3 offer", "skipped until the next version")
check(merged({ file"UniOS-music-92.3.qap" }, nil, { ["UniOS-music-92.3.qap"] = 40 }) == "music 92.3 pause", "half of it is there")
check(merged({ file"UniOS-music-92.3.qap" }, nil, nil, nil, { ["UniOS-music-92.3.qap"] = true }) == "music 92.3 pause", "paused before its first byte")
check(merged({ file"UniOS-music-92.3.qap" }, nil, nil, { ["UniOS-music-92.3.qap"] = true }) == "", "it lies in the folder")
check(merged{ file("UniOS-music-93.1.qap", '{"title":"Music","base":"93"}'), file"UniOS-base-93.apk", file"UniOS-door-5.apk" } == "base 93 offer, door 5 offer, music 93.1 needbase", "bases and apps")

local function piece(id, state, needs) return { id = id, version = "93.2", state = state, needs = needs or {} } end
local function ids(t) local o = {} for i, p in ipairs(t) do o[i] = p.id end return table.concat(o, " ") end
local a, b, c = piece("a", "held", { b = "93.2" }), piece("b", "run", { a = "93.2" }), piece("c", "held", { gone = "93.2" })
check(ids(P.ready{ a, b, c }) == "c", "half of a change waits; what is not on Drive is here already")
b.state = "held"
check(ids(P.ready{ a, b, c }) == "a b c", "two that need each other come together")
check(ids(P.with({ a, b, c }, a)) == "b a", "what it needs starts with it")

local D = require("apps/kos/drive")
local key = D.readKey('{"installed":{"client_id":"12-ab.apps.googleusercontent.com","project_id":"u","client_secret":"GOCSPX-a_b"}}')
check(key and key.client_id == "12-ab.apps.googleusercontent.com" and key.client_secret == "GOCSPX-a_b", "Google's key file")
check(not D.readKey('{"web":{"client_id":"1","client_secret":"2"}}'), "a key for a web page is of no use here")

local S = require("apps/kos/qsettings")
for _, k in ipairs{ "kos_drive", "kos_drive_pieces", "colab_ai_token", "colab_ai_api_key", "zorin_remote_token", "kosync" } do check(S.isLocalKey(k), k .. " stays here") end
check(not S.isLocalKey("keyboard_layout") and not S.isLocalKey("kos_motion"), "the rest travels")
local changes = S.diff({}, { servers = { { url = "x", password = "p" } }, other = { { url = "x", password = "" } } })
check(#changes == 1 and changes[1].key == "other", "a list with a password inside stays here")
local function line(k, v) return S.line{ t = 1, seq = 1, instance = "i", file = "settings.reader.lua", key = k, op = "set", value = v } end
check(S.shareable(table.concat({ line("a", 1), line("colab_ai_token", "t"), line("s", { password = "p" }) }, "\n") .. "\n") == line("a", 1) .. "\n", "older lines with a key stay here too")
-- the cases of functions/pieces.function
local answers = io.open("functions/pieces.function/pieces.output")
for case in io.lines("functions/pieces.function/pieces.input") do
    local c = J.decode(case)
    local has, files, out = { { state = "base", id = "base", version = c.base } }, {}, {}
    for id, v in pairs(c.mine) do has[#has + 1] = { state = "used", id = id, version = v } end
    for i, f in ipairs(c.files) do files[i] = file(f.name, f.base and '{"base":"' .. f.base .. '"}') end
    for _, p in ipairs(P.merge(files, has, c.skipped or {}, function() end, function() return false end)) do out[#out + 1] = '"' .. p.id .. " " .. p.version .. " " .. p.state .. '"' end
    check("[" .. table.concat(out, ",") .. "]" == answers:read("*l"), case)
end
print(n .. " checks, " .. failed .. " failures")
os.exit(failed == 0 and 0 or 1)
