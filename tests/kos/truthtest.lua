-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/truth.lua: the code, paths, lists; then حق and two phones as processes of their own on this computer.
-- In the folder of an unpacked koreader-linux with this source over it:  ./luajit <repository>/tests/kos/truthtest.lua <empty folder>
require("setupkoenv")
package.path = "frontend/?.lua;" .. package.path
G_reader_settings = { readSetting = function() end, isTrue = function() return false end, nilOrTrue = function() return true end }
local lfs = require("libs/libkoreader-lfs")
local util, buffer = require("ffi/util"), require("string.buffer")
local T = require("apps/kos/truth")
local OUT = assert(arg[1], "an empty folder")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if os.getenv("V") then io.stderr:write(what, "\n") end if not ok then failed = failed + 1 print("FAIL " .. what) end end

local code = T.newCode("\0\1\2\3\4\5\6\7\8\9")
check(#code == 19 and T.readCode(code) == code, "a code can be read again")
check(T.newCode(("\255"):rep(10)) == "9999-9999-9999-9999", "80 bits, 16 letters")
check(T.readCode(" abcd efgh-jklm npqr ") == "ABCD-EFGH-JKLM-NPQR", "typed carelessly")
local c, a = T.readCode("ABCD-EFGH-JKLM-NPQR 192.168.1.7")
check(c == "ABCD-EFGH-JKLM-NPQR" and a == "192.168.1.7", "with an address")
check(not T.readCode("ABCD-EFGH-JKLM-NPQ") and not T.readCode("ABCD-EFGH-JKLM-NPQ0") and not T.readCode(nil), "not a code")
for p, want in pairs{ ["a/b.txt"] = true, ["../x"] = false, ["a/../../x"] = false, ["/etc/x"] = false, ["a//b"] = false, ["a/./b"] = false, [""] = false, ["..a/b"] = true, ["فیلم/۱.mp4"] = true, ["a/"] = false } do
    check(T.fine(p) == want, "path " .. p)
end
local e = T.read(T.line{ sha = ("a"):rep(64), size = 5e9, time = 12, path = "a\tb\n%41.txt", at = "p/x" })
check(e and e.path == "a\tb\n%41.txt" and e.size == 5e9 and e.at == "p/x", "a line of the list")
check(not T.read(("a"):rep(64) .. "\t1\t1\t../x\t"), "a line that leads outside")
check(T.folderName("../My: Fold/7 ") == "My Fold 7", "name of a folder")

local LONG = T.LONG
for _, long in ipairs{ LONG, 1 } do -- through the shell, and beside this process
    T.LONG = long
    for _, name in ipairs{ "plain", "it's (1) $x `a`", "فیلم ۱", "-n" } do
        local p, text = OUT .. "/" .. name, ("abc"):rep(100000)
        local f = io.open(p, "wb") f:write(text) f:close()
        local sha, size = T.sum(p)
        check(sha == require("ffi/sha2").sha256(text) and size == #text, "sum of " .. name)
        os.remove(p)
    end
end
T.LONG = 5000000 -- the films below take the long way
check(T.sum(OUT .. "/none") == nil, "no sum of nothing")
local F = arg[0]:gsub("tests/kos/[^/]*$", "") .. "functions/sourceOfTruth.function/sourceOfTruth."
local wants = io.lines(F .. "output")
for l in io.lines(F .. "input") do
    local kind, v = l:match('^{"(%w+)":"(.*)"}$')
    local got
    if kind == "code" then got = T.readCode(v) and '"' .. T.readCode(v) .. '"' or "null" else got = tostring((kind == "path" and T.fine or T.private)(v)) end
    check(got == wants(), "case " .. l)
end
local apps = T.apps("package:/data/app/~~a==/org.x-b==/base.apk=org.x\npackage:/data/app/y/base.apk=y\nerror\n")
check(#apps == 2 and apps[1].id == "org.x" and apps[1].apk == "/data/app/~~a==/org.x-b==/base.apk", "the list of apps")
check(T.private("Android/data") and T.private("Android/obb/x") and not T.private("Android/media/com.whatsapp"), "private folders")
check(T.key("IntelliJ/Home/.ssh/id") and T.key("Home/.git-credentials") and not T.key("Home/.sshx/id"), "keys stay")
local split = T.parts("package:/data/app/~~a==/org.x-b==/base.apk\npackage:/data/app/~~a==/org.x-b==/split_config.fa.apk\n")
check(#split == 2 and split[2]:find("split_config.fa.apk", 1, true), "an app in parts")
check(T.safe('a:b/c?*"<>|\\d. /فیلم ۱.jpg') == "a_b/c_______d. /فیلم ۱.jpg", "names the shared storage takes: " .. T.safe('a:b/c?*"<>|\\d. /فیلم ۱.jpg'))
local function put(p, text, time) util.makePath = nil require("util").makePath(p:match("^(.*)/")) local f = assert(io.open(p, "wb")) f:write(text) f:close() if time then lfs.touch(p, time) end end
local function get(p) local f = io.open(p, "rb") if not f then return end local s = f:read("*a") f:close() return s end
local A, B, H, N = OUT .. "/a", OUT .. "/b", OUT .. "/truth/Truth", OUT .. "/new"
for _, d in ipairs{ A, B, N } do require("util").makePath(d) end
local big = {}
local rnd = io.open("/dev/urandom", "rb")
big = rnd:read(9000000)
rnd:close()
put(A .. "/DCIM/film.mp4", big, 1600000000)
put(A .. "/DCIM/فیلم ۱.jpg", "picture")
put(A .. "/empty.txt", "")
put(A .. "/tab\tand%name", "odd")
put(A .. "/Truth/old/x", "the only copy") put(A .. "/Truth/.part-1", "half")
put(B .. "/Other/same film.mp4", big)
put(B .. "/DCIM/فیلم ۱.jpg", "another picture")
local PORT = 20000 + (os.time() % 20000)
local function server()
    return util.runInSubProcess(function() T.SPARE = 0 T.serve{ root = H, code = code, name = "حق", port = PORT, state = OUT .. "/h.state" } end)
end
local pid = server()
util.sleep(1)
local idA, idB = ("a1"):rep(16), ("b2"):rep(16)
local function o(home, id, name, more)
    local t = { home = home, id = id, name = name, code = code, address = "127.0.0.1", port = PORT, tries = 3, state = OUT .. "/" .. name .. ".state" }
    for k, v in pairs(more or {}) do t[k] = v end
    return t
end

-- a wrong code gets nothing and leaves nothing
local r, why = T.send(o(A, idA, "A", { code = T.newCode("0123456789") }))
check(r == nil and why == "code" and not lfs.attributes(H .. "/A.files"), "a wrong code: " .. tostring(why))
-- plain text to the port: حق goes on
local s = require("socket").connect("127.0.0.1", PORT) s:send("GET / HTTP/1.1\r\n\r\n") s:close()

r, why = T.send(o(A, idA, "A"))
check(r and T.whole(r) and r.files == 5 and #r.late == 0, "the first phone is whole: " .. tostring(why))
check(get(H .. "/A/DCIM/film.mp4") == big and get(H .. "/A/tab_and%name") == "odd" and get(H .. "/A/empty.txt") == "", "its bytes")
check(lfs.attributes(H .. "/A/DCIM/film.mp4", "modification") == 1600000000, "its time")
check(get(H .. "/A/Truth/old/x") == "the only copy" and not lfs.attributes(H .. "/A/Truth/.part-1"), "this phone was حق once: what it holds comes too")
r = T.send(o(B, idB, "A"))
check(r and T.whole(r) and get(H .. "/A 2/DCIM/فیلم ۱.jpg") == "another picture", "a second phone with the same name gets its own folder")
check(not lfs.attributes(H .. "/A 2/Other/same film.mp4"), "an equal film lies there once")

-- a change here keeps the old one there
put(A .. "/DCIM/فیلم ۱.jpg", "picture, edited")
put(A .. "/new.txt", "new")
r = T.send(o(A, idA, "A"))
check(r and T.whole(r) and r.files == 6, "sent again")
check(get(H .. "/A/DCIM/فیلم ۱.jpg") == "picture", "the old one stays")
-- a file that rots on حق is noticed and sent anew
put(H .. "/A/new.txt", "nEw")
r = T.send(o(A, idA, "A"))
check(r and T.whole(r), "whole again after damage on حق")
-- the film stands for both phones; it rots, A sends it again, and B points to the new one
put(H .. "/A/DCIM/film.mp4", ("y"):rep(#big))
r = T.send(o(A, idA, "A", { extra = function() return { closed = { "x" } } end }))
check(r and r.checked and not T.whole(r), "a closed folder inside UniOS is said")
local st = T.store(H)
check(st.phones[idB].files["Other/same film.mp4"].at == st.phones[idA].files["DCIM/film.mp4"].at and get(H .. "/" .. st.phones[idB].files["Other/same film.mp4"].at) == big and not next(st.phones[idB].broken), "every phone points to the good copy")
st:damaged(st.phones[idB].files["Other/same film.mp4"].sha, st.phones[idB].files["Other/same film.mp4"].at)
st = T.store(H)
check(next(st.phones[idB].broken) and not st.sums[(next(st.phones[idB].broken))], "damage is remembered for the phone that is away")
util.terminateSubProcess(pid)
util.isSubProcessDone(pid, true)
pid = server()
util.sleep(1)
-- other content, same size, same second: the bytes decide
put(A .. "/twin.txt", "one", 1600000000)
r = T.send(o(A, idA, "A"))
put(A .. "/twin.txt", "two", 1600000000)
r = T.send(o(A, idA, "A"))
check(r and T.whole(r) and get(H .. "/" .. T.store(H).phones[idA].files["twin.txt"].at) == "two", "same size and time, other content")
os.remove(A .. "/twin.txt")
-- nothing seen is nothing proven
require("util").makePath(OUT .. "/void/folder")
r = T.send(o(OUT .. "/void", ("c3"):rep(16), "V"))
check(r and r.here == 0 and not T.whole(r), "no file at all is not whole")
r = T.send(o(OUT .. "/void", ("c3"):rep(16), "V", { extra = function() return { { path = "Apps of this phone/x/base.apk", real = A .. "/new.txt" } } end }))
check(r and r.files == 1 and not T.whole(r), "nor when only something from elsewhere came")
-- links and pipes are counted
require("util").makePath(OUT .. "/links")
put(OUT .. "/links/f", "f")
os.execute("cd '" .. OUT .. "/links' && ln -s f l && ln -s /nowhere d && mkfifo p")
r = T.send(o(OUT .. "/links", ("d4"):rep(16), "L"))
check(r and T.whole(r) and r.files == 1 and #r.odd == 3, "links and pipes are left out and counted")
-- an error other than "no such file" is not a deleted file
do
    local attributes, look = lfs.attributes, lfs.symlinkattributes
    local when
    lfs.attributes = function(path, ...) if when and (path == OUT .. "/links/f" or path == OUT .. "/links/h") then return nil, "Input/output error", 5 end return attributes(path, ...) end
    when = true
    r = T.send(o(OUT .. "/links", ("d4"):rep(16), "L"))
    check(r and not T.whole(r) and r.unread[1] == "f", "a file with unreadable attributes is unread")
    when = nil
    put(OUT .. "/links/g", "good")
    T.send(o(OUT .. "/links", ("d4"):rep(16), "L"))
    local function kept() return H .. "/" .. T.store(H).phones[("d4"):rep(16)].files.g.at end
    put(kept(), "baad")
    put(OUT .. "/links/h", "never copied")
    when = true
    r = T.send(o(OUT .. "/links", ("d4"):rep(16), "L"))
    check(r and #r.unread == 2 and #r.missing == 0 and get(kept()) == "good", "a copy is mended, and each unread file is counted once")
    os.remove(OUT .. "/links/g") os.remove(OUT .. "/links/h")
    r = T.send(o(A, idA, "A", { extra = function() return { { path = "x", real = OUT .. "/links/f" } } end }))
    check(r and not T.whole(r) and r.closed[1] == "x", "also one from elsewhere")
    lfs.attributes, when = attributes, nil
    lfs.symlinkattributes = function(path, ...) if path == OUT .. "/links/f" then return nil, "Input/output error", 5 end return look(path, ...) end
    r = T.send(o(OUT .. "/links", ("d4"):rep(16), "L"))
    check(r and not T.whole(r) and r.closed[1] == "f", "also in the walk")
    lfs.symlinkattributes = look
end
-- a file here that can't be read (root reads everything, so a folder in its place)
r = T.send(o(A, idA, "A", { extra = function() return { { path = "Apps of this phone/x/base.apk", real = A .. "/new.txt" }, { path = "gone", real = A .. "/none" } } end }))
check(r and T.whole(r) and r.files == 7, "files from elsewhere come too")

local P = OUT .. "/private"
put(P .. "/app_apps/IntelliJ/Projects/x/main.kt", "k") put(P .. "/app_apps/IntelliJ/Caches/big", "c") put(P .. "/app_apps/IntelliJ/Home/.ssh/id", "secret")
put(P .. "/files/songs/a.wav", "s") put(P .. "/files/matrix.csv", "m") put(P .. "/files/frontend/x.lua", "program")
local inside = {}
for _, x in ipairs(T.inside(P)) do inside[#inside + 1] = x.path end
check(table.concat(inside, " ") == "Inside UniOS/app_apps/IntelliJ/Projects/x/main.kt Inside UniOS/files/songs/a.wav Inside UniOS/files/matrix.csv", "what lies inside UniOS: " .. table.concat(inside, " "))
check(select(4, T.inside(P)) == 1, "a key that stays is counted")
check(T.store(H).phones[idA].checked, "حق knows when it was read back")

-- the line breaks in the middle: حق is stopped, half a file lies there, and it goes on from it
local more = big:reverse()
put(A .. "/big2.bin", more)
util.terminateSubProcess(pid)
util.isSubProcessDone(pid, true)
local sum = T.sum(A .. "/big2.bin")
put(H .. "/.part-" .. sum, more:sub(1, 5000000))
pid = server()
util.sleep(1)
r = T.send(o(A, idA, "A"))
check(r and T.whole(r) and get(H .. "/A/big2.bin") == more and not lfs.attributes(H .. "/.part-" .. sum), "goes on where it stopped")
put(A .. "/big3.bin", more .. "3")
sum = T.sum(A .. "/big3.bin")
put(H .. "/.part-" .. sum, ("x"):rep(1000))
r = T.send(o(A, idA, "A"))
check(r and T.whole(r) and get(H .. "/A/big3.bin") == more .. "3", "a wrong half is thrown away")

-- a phone after its reset
local list = T.phones(o(N, idA, "new"))
check(#list == 4 and list[1].name == "A" and list[1].files == 10 and list[2].name == "A 2", "the phones on حق")
put(N .. "/new.txt", "made after the reset")
r = T.back(o(N, idA, "new", { from = list[1] }))
check(r and #r.failed == 0 and r.beside == 1 and r.files == 10, "everything came back")
check(get(N .. "/DCIM/فیلم ۱.jpg") == "picture, edited" and get(N .. "/DCIM/film.mp4") == big and lfs.attributes(N .. "/DCIM/film.mp4", "modification") == 1600000000, "the newest, with its time")
check(get(N .. "/new.txt") == "made after the reset" and get(N .. "/Truth-back/A/new.txt") == "new", "what is there stays")
r = T.back(o(N, idA, "new", { from = list[1] }))
check(r and r.bytes == 0 and #r.failed == 0, "a second time brings nothing")
r = T.back(o(N, idA, "new", { from = list[2] }))
check(r and get(N .. "/Other/same film.mp4") == big, "the film that lies there once comes for the other phone too")

-- a file that is written all the time
do
    local grows = OUT .. "/grows"
    put(grows, ("1234567\n"):rep(200000))
    local first = T.sum(grows)
    local open, ask, attributes = io.open, io.popen, lfs.attributes
    local function more() local f = open(grows, "ab") f:write("more") f:close() end
    io.popen = function(c, ...) if c:find("^sha256sum") then more() end return ask(c, ...) end
    lfs.attributes = function(p, what) local a = attributes(p, what) if p == grows then more() end return a end
    local sum, size = T.sum(grows)
    lfs.attributes = attributes
    check(sum == first and size == 1600000, "a big file that grows: the sum of its beginning")
    io.popen = function() end
    lfs.attributes = function(p, what) local a = attributes(p, what) if p == grows then more() end return a end
    sum, size = T.sum(grows)
    io.popen, lfs.attributes = ask, attributes
    local f = open(grows, "rb") local start = f:read(size) f:close()
    put(OUT .. "/start", start)
    check(sum == T.sum(OUT .. "/start"), "the same in Lua")
end
-- what UniOS itself writes for every file read is no file of the user
put(A .. "/held/children.tsv", "x")
r = T.send(o(A, idA, "A", { gate = A .. "/held/children.tsv" }))
check(r and T.whole(r) and not T.store(H).phones[idA].files["held/children.tsv"], "UniOS's own notes are left out")
os.remove(A .. "/held/children.tsv")
local writer = util.runInSubProcess(function() for i = 1, 400 do local f = io.open(A .. "/log", "ab") f:write(i, "\n") f:close() util.usleep(50000) end end)
r = T.send(o(A, idA, "A"))
check(r and T.whole(r), "a log that grows does not stop it")
util.terminateSubProcess(writer)
util.isSubProcessDone(writer, true)
-- no room on حق
util.terminateSubProcess(pid)
util.isSubProcessDone(pid, true)
pid = util.runInSubProcess(function() T.SPARE = 1e18 T.serve{ root = H, code = code, name = "حق", port = PORT } end)
util.sleep(1)
put(A .. "/last", "last")
r, why = T.send(o(A, idA, "A"))
check(r == nil and why == "full", "no room is said: " .. tostring(why))
util.terminateSubProcess(pid)
util.isSubProcessDone(pid, true)
check(not T.whole(nil) and not T.whole{ checked = true, unread = { "x" }, missing = {}, closed = {} }, "not whole")
print(("%d checks, %d failures"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
