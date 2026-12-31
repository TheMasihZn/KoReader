-- apps/kos/truthsync.lua: who is حق, which version is the newer one, and then حق and two phones as processes of their own.
-- In the folder of an unpacked koreader-linux with this source over it:  ./luajit <repository>/tests/kos/truthsynctest.lua <empty folder>
require("setupkoenv")
package.path = "frontend/?.lua;" .. package.path
G_reader_settings = { readSetting = function() end, isTrue = function() return false end, nilOrTrue = function() return true end }
local lfs, util = require("libs/libkoreader-lfs"), require("ffi/util")
local T, S = require("apps/kos/truth"), require("apps/kos/truthsync")
local OUT = assert(arg[1], "an empty folder")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if os.getenv("V") then io.stderr:write(what, "\n") end if not ok then failed = failed + 1 print("FAIL " .. what) end end

---------------------------------------------------------------- pure
for p, want in pairs{ ["DCIM/a.jpg"] = true, ["Documents/x/y.pdf"] = true, ["Android/media/com.whatsapp/x"] = false, ["Q/a"] = false, ["koreader/settings.reader.lua"] = false,
    ["DCIM/.thumbnails/1"] = false, [".hidden"] = false, ["Truth/A/x"] = false, ["Truth-back/x"] = false, ["Download/UniOS-home-95.1.qap"] = true, ["Download/SandboxMemory/x"] = false,
    ["Inside UniOS/x"] = false, ["film.crdownload"] = false, ["Androids/x"] = true } do check(S.shared(p) == want, "shared " .. p) end
local function dev(born, stored, chosen) return { born = born, stored = stored, chosen = chosen or false } end
check(not S.elect(dev(1, 0), dev(2, 0)) and S.elect(dev(2, 0), dev(1, 0)), "who has UniOS for longer is حق")
check(S.elect(dev(1, 0), dev(2, 0, true)) and not S.elect(dev(2, 0, true), dev(1, 0)), "the person's choice counts more")
check(not S.elect(dev(2, 3), dev(1, 0, true)) and S.elect(dev(1, 0, true), dev(2, 1)), "who keeps files of others stays حق")
check(not S.elect(dev(2, 1), dev(1, 1)), "two stores: the one that shows the code")
check(S.beside("a/x.jpg", "Fold 7", function() return false end) == "a/x (Fold 7).jpg" and S.beside("a/x", "B", function(p) return p == "a/x (B)" end) == "a/x (B 2)", "a name beside")

local F = arg[0]:gsub("tests/kos/[^/]*$", "") .. "functions/fileSync.function/fileSync."
local wants = io.lines(F .. "output")
for l in io.lines(F .. "input") do
    local path = l:match('^{"path":"(.*)"}$')
    local a, b, c, d, e, f = l:match('"here":%[(%d+),(%d+),(%d)%],"there":%[(%d+),(%d+),(%d)%]')
    local got
    if path then got = S.shared(path) else got = S.elect(dev(tonumber(a), tonumber(b), c == "1"), dev(tonumber(d), tonumber(e), f == "1")) end
    check(tostring(got) == wants(), "case " .. l)
end

--- A store in memory; lists: { name, { path, sum, time }, … , gone = { path } }
local function mem(...)
    local s = { phones = {}, sums = {}, later = {}, known = {} }
    setmetatable(s, { __index = T.inner.Store })
    for i, l in ipairs{ ... } do
        local p = { id = "d" .. i, name = l[1], files = {}, broken = {}, had = {}, gone = {}, struck = {} }
        s.phones[p.id] = p
        for j = 2, #l do s:learn(p, { path = l[j][1], sha = l[j][2], time = l[j][3] or 1, size = l[j][4] or 1, at = "x" }) end
        for _, g in ipairs(l.gone or {}) do p.gone[g] = true end
    end
    return s
end
local function plan(s, id)
    local out = {}
    for _, e in ipairs(S.plan(s, id)) do out[#out + 1] = e.act .. " " .. e.path .. " " .. e.sha end
    table.sort(out)
    return table.concat(out, ", ")
end
check(plan(mem({ "A", { "x", "1" } }, { "B" }), "d2") == "new x 1", "what is missing comes")
check(plan(mem({ "A", { "x", "1" } }, { "B", { "y", "1" } }), "d2") == "", "not when it is there under another name")
local s = mem({ "A", { "x", "1", 9 }, { "x", "2", 3 } }, { "B", { "x", "1", 9 } })
check(plan(s, "d2") == "replace x 2" and plan(s, "d1") == "", "the newer version replaces the older one, whatever the clocks say")
s = mem({ "A", { "x", "1" }, { "x", "2", 3 } }, { "B", { "x", "1" }, { "x", "3", 4 } })
check(plan(s, "d1") == "beside x 3" and plan(s, "d2") == "beside x 2", "both changed: both stay, on both devices")
s = mem({ "A", { "x", "2" } }, { "B", { "x", "3" } })
check(plan(s, "d1") == "beside x 3" and plan(s, "d2") == "beside x 2", "nothing known about the order: both stay")
s = mem({ "A", { "x", "1", 1 }, { "x", "2", 2 }, { "x", "1", 3 } }, { "B", { "x", "1", 1 }, { "x", "2", 2 } })
check(plan(s, "d2") == "replace x 1" and plan(s, "d1") == "", "changed there and back")
s = mem({ "A", { "x", "1" } }, { "B", { "x", "1" }, gone = { "x" } })
check(plan(s, "d2") == "" and plan(s, "d1") == "", "deleted here: it does not come back, and stays there")
s = mem({ "A", { "x", "1" }, gone = { "x" } }, { "B" })
check(plan(s, "d2") == "", "what everybody deleted goes to nobody")
s = mem({ "A", { "x", "1" }, { "y", "1" }, gone = { "x" } }, { "B", { "x", "1" } })
check(plan(s, "d2") == "" and plan(s, "d1") == "", "moved to another folder: nothing twice")
s = mem({ "A", { "x", "1" }, { "x", "2" } }, { "B", { "x", "1" }, gone = { "x" } })
check(plan(s, "d2") == "new x 2", "deleted here, changed there: the change comes")
s = mem({ "A", { "x", "1" }, { "x", "2", 5 } }, { "B", { "x", "1" }, { "x", "3", 4 } }, { "C", { "x", "1" } })
check(plan(s, "d3") == "beside x 3, replace x 2", "two versions for a third device")
check(plan(mem({ "A", { "Android/data/x", "1" }, { "Q/x", "2" } }, { "B" }), "d2") == "", "what belongs to one device stays there")
local twice, all, once = S.twice(mem({ "A", { "x", "1", 1, 10 }, { "y", "1", 1, 10 }, { "z", "2", 1, 5 } }, { "B", { "x", "1", 1, 10 } }))
check(#twice == 1 and twice[1].from == "A" and #twice[1].paths == 2 and all == 35 and once == 15, "files that a device has twice")

do -- as many files as a phone has
    local many = mem({ "A" }, { "B" })
    for i = 1, 100000 do
        for d = 1, 2 do many:learn(many.phones["d" .. d], { path = "DCIM/" .. (i + d * 100) .. ".jpg", sha = "s" .. (i + d * 100), time = i, size = 1, at = "x" }) end
    end
    local from = os.clock()
    check(#S.plan(many, "d1") == 100, "the plan for 100000 files")
    if os.getenv("V") then io.stderr:write(("plan of 100000 files: %.1f s\n"):format(os.clock() - from)) end
end

---------------------------------------------------------------- three devices
local PORT = 20000 + (os.time() % 20000) + 7
local code = T.newCode("0\1\2\3\4\5\6\7\8\9")
local function mk(d) require("util").makePath(d) end
local function put(p, text, time) mk(p:match("^(.*)/")) local f = assert(io.open(p, "wb")) f:write(text) f:close() lfs.touch(p, time or 1600000000) end
local function get(p) local f = io.open(p, "rb") if not f then return end local x = f:read("*a") f:close() return x end
local H, A, B = OUT .. "/haqq", OUT .. "/a", OUT .. "/b"
for _, d in ipairs{ H, A, B } do mk(d) end
local idH, idA, idB = ("cc"):rep(16), ("a1"):rep(16), ("b2"):rep(16)
local again = 0
local function server(more)
    local pid = util.runInSubProcess(function()
        T.SPARE, S.AGAIN = 0, again
        local o = { root = H .. "/Truth", code = code, name = "حق", port = PORT, state = OUT .. "/h.state", id = idH, born = 100 }
        for k, v in pairs(more or {}) do o[k] = v end
        local r = T.serve(o)
        if r and r.handover then put(OUT .. "/handover", "yes") end
    end)
    util.sleep(1)
    return pid
end
local function stop(pid) util.terminateSubProcess(pid) util.isSubProcessDone(pid, true) end
T.SPARE = 0
S.AGAIN = 0
local function o(home, id, name, more)
    local t = { home = home, id = id, name = name, code = code, address = "127.0.0.1", port = PORT, tries = 3, state = OUT .. "/" .. name .. ".state", book = OUT .. "/" .. name .. ".book" }
    for k, v in pairs(more or {}) do t[k] = v end
    return t
end
local function sync(home, id, name, more) local r, why = S.sync(o(home, id, name, more)) if not r then print("sync " .. name, why) end return r or {} end

local rnd = io.open("/dev/urandom", "rb")
local film = rnd:read(3000000)
rnd:close()
put(H .. "/DCIM/haqq.jpg", "of haqq")
put(A .. "/DCIM/film.mp4", film, 1500000000)
put(A .. "/DCIM/copy of film.mp4", film)
put(A .. "/Documents/نامه.txt", "one")
put(A .. "/Android/media/x", "not for others")
put(A .. "/koreader/settings.reader.lua", "own")
put(B .. "/Music/song.mp3", "song")
local pid = server()
local r = sync(A, idA, "A")
check(r.sent == 3 and r.got == 1 and get(A .. "/DCIM/haqq.jpg") == "of haqq", "A gives three and gets the one of حق")
check(not lfs.attributes(H .. "/Truth/حق") and get(H .. "/Truth/A/DCIM/copy of film.mp4") == film and not get(H .. "/Truth/A/DCIM/film.mp4"), "حق keeps its own file once")
check(not lfs.attributes(H .. "/Truth/A/Android") and not lfs.attributes(H .. "/Truth/A/koreader"), "what belongs to one device stays")
r = sync(B, idB, "B")
check(r.sent == 1 and r.got == 3 and get(B .. "/Documents/نامه.txt") == "one" and get(B .. "/DCIM/haqq.jpg") == "of haqq", "B gets everything")
check((get(B .. "/DCIM/film.mp4") or get(B .. "/DCIM/copy of film.mp4")) == film and not (get(B .. "/DCIM/film.mp4") and get(B .. "/DCIM/copy of film.mp4")), "the film that A has twice comes once")
r = sync(A, idA, "A")
check(r.got == 1 and r.sent == 0 and get(A .. "/Music/song.mp3") == "song", "and the song reaches A")
r = sync(A, idA, "A")
check(r.got == 0 and r.sent == 0, "then nothing moves")
local d = S.known(H .. "/Truth")
check(d and d.files == 1 and d.extra == #film and d.all > d.once, "the list of duplicates")
check((get(H .. "/Truth/duplicates.tsv") or ""):find("A\t3000000\t%x+\tDCIM/copy of film.mp4\tDCIM/film.mp4\n"), "with both paths")

-- a change goes round, also to the file of حق itself
put(B .. "/Documents/نامه.txt", "two", 1600000100)
put(B .. "/DCIM/haqq.jpg", "changed on B", 1600000100)
r = sync(B, idB, "B")
check(r.sent == 2, "two changes")
r = sync(A, idA, "A")
check(r.replaced == 2 and get(A .. "/Documents/نامه.txt") == "two" and get(A .. "/DCIM/haqq.jpg") == "changed on B", "the newer versions are on A")
check(lfs.attributes(A .. "/Documents/نامه.txt", "modification") == 1600000100, "with their time")
check(get(H .. "/DCIM/haqq.jpg") == "changed on B", "and on حق")
check(get(H .. "/Truth/A/Documents/نامه.txt") == "one", "the older one stays on حق")
local old = false
local st = T.store(H .. "/Truth")
for _, p in pairs(st.phones) do for name in lfs.dir(H .. "/Truth") do if name == p.name then
    local f = io.popen("grep -rlx 'of haqq' '" .. H .. "/Truth'") old = (f:read("*a") or "") ~= "" f:close() end end end
check(old, "also the older one of the file of حق")

-- both change the same file
put(A .. "/Documents/نامه.txt", "of A", 1600000200)
put(B .. "/Documents/نامه.txt", "of B", 1600000300)
sync(A, idA, "A") sync(B, idB, "B") sync(A, idA, "A") sync(B, idB, "B")
check(get(A .. "/Documents/نامه.txt") == "of A" and get(A .. "/Documents/نامه (B).txt") == "of B", "both versions on A")
check(get(B .. "/Documents/نامه.txt") == "of B" and get(B .. "/Documents/نامه (A).txt") == "of A", "both versions on B")
r = sync(A, idA, "A")
check(r.got == 0 and r.sent == 0, "and it does not go on for ever")

-- deleted on one device
os.remove(A .. "/Music/song.mp3")
sync(A, idA, "A") sync(B, idB, "B")
r = sync(A, idA, "A")
check(not get(A .. "/Music/song.mp3") and get(B .. "/Music/song.mp3") == "song" and get(H .. "/Truth/B/Music/song.mp3") == "song", "deleted on A only")

-- changed on A while the newer one comes: the plan is older than the file
put(B .. "/note", "1") sync(B, idB, "B") sync(A, idA, "A")
put(B .. "/note", "2", 1600000400) sync(B, idB, "B")
do
    local rename = os.rename
    local give = T.inner.take
    T.inner.take = function(...) put(A .. "/note", "typed just now", 1600000500) return give(...) end
    r = sync(A, idA, "A")
    T.inner.take, os.rename = give, rename
end
check(get(A .. "/note") == "typed just now" and r.failed == 1, "what is written meanwhile is never replaced")
sync(A, idA, "A")
check(get(A .. "/note") == "typed just now" and get(A .. "/note (B)") == "2", "the next time both are there")

-- no room
put(B .. "/big", ("b"):rep(100000)) sync(B, idB, "B")
T.SPARE = 1e18
r = sync(A, idA, "A")
check(r.kept == 1 and r.kept_bytes == 100000 and not get(A .. "/big"), "no room: it stays on حق and is counted")
T.SPARE = 0
r = sync(A, idA, "A")
check(r.got == 1 and #(get(A .. "/big") or "") == 100000, "room again: it comes")

-- a half file goes on
put(B .. "/film2", film:reverse()) sync(B, idB, "B")
mk(A .. "/.truth")
local sum = T.sum(B .. "/film2")
local f = io.open(A .. "/.truth/" .. sum, "wb") f:write(film:reverse():sub(1, 2000000)) f:close()
sync(A, idA, "A")
check(get(A .. "/film2") == film:reverse() and not lfs.attributes(A .. "/.truth/" .. sum), "a half file goes on where it stopped")

-- before a reset every file must lie in Truth, not only somewhere else on حق
put(H .. "/Documents/only haqq.txt", "only")
sync(A, idA, "A")
check(get(A .. "/Documents/only haqq.txt") == "only", "a file of حق came")
local w = T.send(o(A, idA, "A"))
check(w and T.whole(w), "A is whole")
st = T.store(H .. "/Truth")
local at = st.phones[idA].files["Documents/only haqq.txt"].at
check(at:sub(1, 1) ~= "=" and get(H .. "/Truth/" .. at) == "only", "with a copy of its own in Truth")
os.remove(H .. "/Documents/only haqq.txt")
local list = T.phones(o(OUT .. "/new", idA, "new"))
check(#list == 2, "حق itself is no phone to bring back")
mk(OUT .. "/new")
w = T.back(o(OUT .. "/new", ("e5"):rep(16), "new", { from = list[1] }))
check(w and #w.failed == 0 and get(OUT .. "/new/Documents/only haqq.txt") == "only", "it can be brought back")
-- a new device gets all
mk(OUT .. "/c")
r = sync(OUT .. "/c", ("d4"):rep(16), "C")
check(r.sent == 0 and get(OUT .. "/c/DCIM/haqq.jpg") == "changed on B" and #(get(OUT .. "/c/big") or "") == 100000, "a new, empty device")
stop(pid)

-- a new code: who is حق?
pid = server{ root = OUT .. "/h2/Truth", born = 100 }
local j = S.join(o(B, idB, "B", { born = 200 }))
check(j and j.answer == "stay" and j.address == "127.0.0.1", "the older one stays")
j = S.join(o(B, idB, "B", { born = 50 }))
util.sleep(1)
check(j and j.answer == "you" and get(OUT .. "/handover") == "yes", "the one that is older still becomes حق, and the other one stops")
util.isSubProcessDone(pid, true)
print(("%d checks, %d failures"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
