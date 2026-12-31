-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
local function dev(born, stored, chosen, size) return { born = born, stored = stored, chosen = chosen or false, size = size } end
check(not S.elect(dev(1, 0), dev(2, 0)) and S.elect(dev(2, 0), dev(1, 0)), "who has UniOS for longer is حق")
check(S.elect(dev(1, 0), dev(2, 0, true)) and not S.elect(dev(2, 0, true), dev(1, 0)), "the person's choice counts more")
check(not S.elect(dev(2, 3), dev(1, 0)) and S.elect(dev(1, 0), dev(2, 1)), "of the same size: who keeps files of others stays حق")
check(S.elect(dev(1, 3, false, 256), dev(2, 0, false, 1000)) and not S.elect(dev(2, 0, false, 1000), dev(1, 3, false, 256)), "the larger storage is حق, also when it comes later")
check(not S.elect(dev(1, 0, false, 250), dev(2, 0, false, 256)), "nearly the same size: the older one")
check(not S.elect(dev(2, 1), dev(1, 1)), "two stores: the one that shows the code")
check(S.beside("a/x.jpg", "Fold 7", function() return false end) == "a/x (Fold 7).jpg" and S.beside("a/x", "B", function(p) return p == "a/x (B)" end) == "a/x (B 2)", "a name beside")

local F = arg[0]:gsub("tests/kos/[^/]*$", "") .. "functions/fileSync.function/fileSync."
local wants = io.lines(F .. "output")
for l in io.lines(F .. "input") do
    local path = l:match('^{"path":"(.*)"}$')
    local a, b, c, g, d, e, f, h = l:match('"here":%[(%d+),(%d+),(%d),(%d+)%],"there":%[(%d+),(%d+),(%d),(%d+)%]')
    local got
    if path then got = S.shared(path) else got = S.elect(dev(tonumber(a), tonumber(b), c == "1", tonumber(g)), dev(tonumber(d), tonumber(e), f == "1", tonumber(h))) end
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

-- both change the same file again and again: one file beside it, not one more each time
s = mem({ "A", { "x.txt", "a0" }, { "x.txt", "a1" } }, { "B", { "x.txt", "a0" }, { "x.txt", "b1" } })
for i = 2, 4 do
    for d, other in pairs{ d1 = "d2", d2 = "d1" } do
        for _, e in ipairs(S.plan(s, d)) do
            local to = e.act == "beside" and S.beside(e.path, s.phones[other].name, function(p) return s.phones[d].files[p] end) or e.path
            s:learn(s.phones[d], { path = to, sha = e.sha, time = i, size = 1, at = "x" })
        end
    end
    s:learn(s.phones.d1, { path = "x.txt", sha = "a" .. i, time = i, size = 1, at = "x" })
    s:learn(s.phones.d2, { path = "x.txt", sha = "b" .. i, time = i, size = 1, at = "x" })
end
do
    local count = 0
    for _, p in pairs(s.phones) do for _ in pairs(p.files) do count = count + 1 end end
    check(count == 4, "changed four times on both: two files on each, not " .. count)
end

-- the essential first, and no device fuller than حق
check(S.rank("a/main.kt") == 1 and S.rank("DCIM/a.JPG") == 2 and S.rank("x.opus") == 3 and S.rank("f.mp4") == 4 and S.rank("x.bin") == 5 and S.rank("UniOS-base-95.apk") == 6, "what is essential")
s = mem({ "A", { "f.mp4", "1", 9, 50 }, { "a.kt", "2", 1, 10 }, { "b.jpg", "3", 1, 30 } }, { "B" })
local go, later, bytes = S.spread(S.plan(s, "d2"), 10, 100, 0.5)
check(#go == 2 and go[1].path == "a.kt" and go[2].path == "b.jpg" and later == 1 and bytes == 50, "up to the level of حق, the source code first")
go, later = S.spread(S.plan(s, "d2"), 60, 100, 0.5)
check(#go == 0 and later == 3, "a device that is fuller takes nothing")
check(#S.spread({ { act = "replace", size = 10 } }, 60, 100, 0.5) == 1, "but newer versions of what it has")

-- what may go when room is needed
local function old(...) local l = {} for _, p in ipairs{ ... } do l[#l + 1] = { path = p, size = 1, time = 1 } end local o = {} for _, e in ipairs(S.old(l)) do o[#o + 1] = e.path end return table.concat(o, " ") end
check(old("D/UniOS-home-94.9.qap", "D/UniOS-home-94.10.qap", "D/UniOS-home-94.2.qap", "D/UniOS-home-95.1.qap") == "D/UniOS-home-94.2.qap", "two versions stay, for each base")
check(old("D/a-1.0.apk", "D/a-1.1.apk", "E/a-1.2.apk") == "", "other folders don't count")
check(old("p/build.gradle", "p/build/x.class", "p/build/gen/R.java", "p/src/build/tool.lua", "q/build/photo.jpg") == "p/build/x.class", "a build goes, never source code, and only beside a project")
check(old("report-1.0.pdf", "report-2.0.pdf", "report-3.0.pdf", "UniOS_78_part2of5.apk", "gson-1.jar", "gson-2.jar", "gson-3.jar") == "", "documents, parts and libraries stay")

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
        T.SPARE, S.AGAIN = more and more.spare or 0, again
        T.usage = function() return 1e15, 1e15 end -- as if حق were full: no limit for the others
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
T.usage = function() return 1, 1e15 end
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

-- changed on حق only, and the others did not touch it: it is replaced, twice in a row, and the older ones are safe
put(H .. "/srt", "first") sync(A, idA, "A") sync(B, idB, "B")
for i, words in ipairs{ "other", "third version" } do -- "other" has the same size as "first"
    put(H .. "/srt", words, 1600000100 + i)
    r = sync(A, idA, "A")
    check(r.replaced == 1 and r.beside == 0 and get(A .. "/srt") == words and not get(A .. "/srt (حق)"), "changed on حق only: it is replaced on the other device, " .. i)
end
do
    local f = io.popen("cat '" .. H .. "/Truth/A/'srt*") local all = f:read("*a") f:close()
    check(all:find("first") and all:find("other"), "both older versions lie in Truth")
end
r = sync(B, idB, "B")
check(r.replaced == 1 and get(B .. "/srt") == "third version", "also on one that missed a version")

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

-- every device knows every file, and a file comes from the device that has it, also when حق is away
r = sync(A, idA, "A", { all = OUT .. "/a.all" })
sync(B, idB, "B")
put(B .. "/only b.txt", "of b only") sync(B, idB, "B")
r = sync(A, idA, "A", { all = OUT .. "/a.all" })
local every, where = S.everything(OUT .. "/a.all")
local hit
for _, e in ipairs(every) do if e.path == "only b.txt" then hit = e end end
check(hit and table.concat(hit.names, " "):find("B") and where.B == "127.0.0.1", "A knows where the file is")
os.remove(A .. "/only b.txt")
local fo = o(A, idA, "A", { last = "127.0.0.1", at = where })
check(S.fetch(fo, hit) == "only b.txt" and get(A .. "/only b.txt") == "of b only", "it comes from حق")

-- room: two devices have old versions; what nobody else has stays
for i = 1, 4 do put(A .. "/Download/UniOS-home-95." .. i .. ".qap", "module " .. i) end
sync(A, idA, "A")
put(A .. "/Download/UniOS-home-95.0.qap", "never sent")
local c = S.clean(o(A, idA, "A"))
check(c and #c.files == 2 and c.files[1].path == "Download/UniOS-home-95.1.qap" and get(A .. "/Download/UniOS-home-95.1.qap"), "it only shows what may go")
put(H .. "/Truth/A/Download/UniOS-home-95.2.qap", "MODULE 2") -- damaged on حق, with the same size
c = S.clean(o(A, idA, "A", { go = c.files }))
check(c and #c.files == 1 and c.stayed == 1 and not get(A .. "/Download/UniOS-home-95.1.qap") and get(A .. "/Download/UniOS-home-95.2.qap") == "module 2", "only what حق reads back rightly goes")
check(get(A .. "/Download/UniOS-home-95.0.qap") and get(A .. "/Download/UniOS-home-95.4.qap") and get(A .. "/Download/UniOS-home-95.3.qap"), "the rest stays")
sync(A, idA, "A")
check(not get(A .. "/Download/UniOS-home-95.1.qap"), "and it does not come back")
sync(A, idA, "A")
c = S.clean(o(A, idA, "A", { go = c.files and { { path = "Download/UniOS-home-95.2.qap", sha = T.sum(A .. "/Download/UniOS-home-95.2.qap"), size = 8, time = 1600000000 } } }))
check(c and #c.files == 1, "the damaged copy was sent again, now the file may go")

-- a full حق: the only copy stays on the device, the others know where it is
stop(pid)
pid = server{ spare = 1e18 }
put(B .. "/no room.txt", "still on b")
r = sync(B, idB, "B")
check(r.alone == 1 and r.failed == 0, "حق is full: it goes on, and says so " .. (r.alone or "?") .. " " .. (r.failed or "?"))
local before = lfs.attributes(H .. "/Truth/B.files", "size")
sync(B, idB, "B")
check(lfs.attributes(H .. "/Truth/B.files", "size") == before, "and its list does not grow each time")
sync(A, idA, "A", { all = OUT .. "/a.all" })
every, where = S.everything(OUT .. "/a.all")
hit = nil
for _, e in ipairs(every) do if e.path == "no room.txt" then hit = e end end
fo.at = where
check(hit and not S.fetch(fo, hit), "nobody can give it now")
local dpid = util.runInSubProcess(function() S.door(o(B, idB, "B")) end)
util.sleep(1)
check(S.fetch(fo, hit) == "no room.txt" and get(A .. "/no room.txt") == "still on b", "B gives it at its door")
do -- the door does nothing else, and only with the code
    local conn = T.inner.connect(fo, "127.0.0.1", PORT + 1)
    T.inner.send(conn, "F " .. T.line{ sha = ("a"):rep(64), size = 1, time = 1, path = "x" } .. "\n")
    check(conn:receive("*l") == nil, "it takes no file")
    conn:close()
    local _, why = T.inner.connect(o(A, idA, "A", { code = T.newCode("9876543210") }), "127.0.0.1", PORT + 1)
    check(why == "code", "no other code opens it")
end
-- حق makes room too, when a phone proves that it has the file
for i = 1, 3 do put(H .. "/Download/app-1." .. i .. ".apk", "app " .. i) put(B .. "/Download/app-1." .. i .. ".apk", "app " .. i) end
sync(B, idB, "B")
util.sleep(1)
local ho = o(H, idH, "حق", { store = T.store(H .. "/Truth") })
c = S.clean(ho)
check(#c.files == 1 and c.files[1].path == "Download/app-1.1.apk", "one old version on حق")
os.remove(B .. "/Download/app-1.1.apk")
ho.go = c.files
c = S.clean(ho)
check(#c.files == 0 and get(H .. "/Download/app-1.1.apk"), "gone on the phone meanwhile: it stays")
put(B .. "/Download/app-1.1.apk", "app 1")
c = S.clean(ho)
check(#c.files == 1 and not get(H .. "/Download/app-1.1.apk") and get(H .. "/Download/app-1.2.apk"), "there again: it goes")
stop(dpid)
stop(pid)

-- a larger device comes: everything that حق kept is poured into it, with the order of versions and what was deleted
do
    local N = OUT .. "/large"
    mk(N)
    local kept = 0
    for _, e in ipairs(S.list(H, nil, true)) do if e.path:find("^Truth/") then kept = kept + 1 end end
    pid = server{ root = N .. "/Truth", id = ("ee"):rep(16), size = 1000 }
    local j = S.join(o(H, idH, "Old", { born = 1, stored = 2, size = 100 }))
    check(j and j.answer == "stay", "the larger one is حق")
    r = sync(H, idH, "Old", { pour = true })
    check(r.poured and kept > 10, "poured " .. kept .. " failed " .. r.failed .. " unread " .. r.unread .. " alone " .. r.alone)
    local want, found = {}, {}
    for _, e in ipairs(S.list(H, nil, true)) do want[T.sum(e.real)] = e.path end
    for _, e in ipairs(S.list(N, nil, true)) do found[T.sum(e.real)] = true end
    local lost = 0
    for sha in pairs(want) do if not found[sha] then lost = lost + 1 end end
    check(lost == 0, "every content of the old حق is on the new one: " .. lost)
    r = sync(A, idA, "A")
    check(r.sent == 1 and r.beside == 0 and not get(A .. "/Music/song.mp3") and not get(A .. "/Download/UniOS-home-95.1.qap"), "A sends only the file that the full حق never had, and what it deleted does not come back")
    w = T.send(o(A, idA, "A"))
    check(w and T.whole(w), "and A is whole on the new one")
    r = sync(H, idH, "Old")
    check(r.sent == 0, "poured once")
    stop(pid)
end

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
