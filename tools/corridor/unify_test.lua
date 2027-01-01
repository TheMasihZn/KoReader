-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One KOReader (koreaderunify.lua) on real folders. Needs lfs, so run it with KOReader's own LuaJIT from the repo root:
  <koreader>/luajit tools/corridor/unify_test.lua <koreader>/libs/libkoreader-lfs.so
]]
local pass, fail = 0, 0
local function check(ok, what)
    if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end
local lfs = arg[1] and assert(package.loadlib(arg[1], "luaopen_lfs"))() or require("lfs")
local U = dofile("koreaderunify.lua")

local root = os.tmpname(); os.remove(root); lfs.mkdir(root)
local function w(rel, s, t)
    local acc = root
    for part in rel:match("^(.*)/[^/]*$"):gmatch("[^/]+") do acc = acc .. "/" .. part; lfs.mkdir(acc) end
    local f = assert(io.open(root .. "/" .. rel, "wb")); f:write(s); f:close()
    if t then lfs.touch(root .. "/" .. rel, t, t) end
end
local function r(rel) local f = io.open(root .. "/" .. rel, "rb"); if not f then return end local s = f:read("*a"); f:close(); return s end
local function snap(dir)
    local out = {}
    for n in lfs.dir(dir) do if n ~= "." and n ~= ".." then
        local p = dir .. "/" .. n
        if lfs.attributes(p, "mode") == "directory" then out[#out + 1] = p .. "{" .. snap(p) .. "}"
        else local f = io.open(p, "rb"); out[#out + 1] = p .. "=" .. f:read("*a"):sub(1, 200) .. lfs.attributes(p, "modification"); f:close() end
    end end
    table.sort(out)
    return table.concat(out, "\n")
end

local OLD = "Q/apps/koreadersecondinstance/"
w("koreader/settings.reader.lua", 'return { ["font"] = 22, ["plugins_disabled"] = { ["opds"] = true }, ["extra_plugin_paths"] = { "' .. root .. '/koreader/plugins/" } }', 1000)
w("koreader/history.lua", 'return { { ["time"] = 50, ["file"] = "/a" }, { ["time"] = 10, ["file"] = "/b" } }')
w("koreader/settings/gestures.lua", 'return { ["gesture_fm"] = { ["hold_top_left_corner"] = { ["history"] = true } } }')
w("koreader/settings/collection.lua", 'return { ["favorites"] = { { ["file"] = "/a", ["order"] = 1 } } }')
w("koreader/settings/broken.lua", 'return { oops')
w("koreader/settings/statistics.sqlite3", "MAIN")
w("koreader/plugins/x.koplugin/main.lua", "main x")
w("koreader/Q-note.txt", "mine")
w(OLD .. "settings.reader.lua", 'return { ["font"] = 30, ["kos_win_look"] = true, ["neg"] = -math.huge, ["wall"] = "/sdcard' .. "/" .. OLD .. 'pic.png", ["dir"] = "' .. root .. "/" .. OLD:sub(1, -2) .. '", ["extra_plugin_paths"] = { "old" }, ["gestures_alm_hold_corners"] = true, ["text"] = "a\\nb\\\\ فارسی" }', 2000)
w(OLD .. "settings.reader.lua.old", "return {}")
w(OLD .. "history.lua", 'return { { ["time"] = 99, ["file"] = "/b" }, { ["time"] = 70, ["file"] = "/c" } }')
w(OLD .. "settings/gestures.lua", 'return { ["gesture_fm"] = {}, ["custom_multiswipes"] = { ["m"] = true } }')
w(OLD .. "settings/collection.lua", 'return { ["favorites"] = { { ["file"] = "/a", ["order"] = 1 }, { ["file"] = "/z", ["order"] = 2 } }, ["work"] = { { ["file"] = "/w" } } }')
w(OLD .. "settings/broken.lua", 'return { ["k"] = 1 }')
w(OLD .. "settings/onlyhere.lua", 'return { ["k"] = 1 }', 3000)
w(OLD .. "settings/statistics.sqlite3", "SECOND"); w(OLD .. "settings/statistics.sqlite3-wal", "SECONDWAL")
w(OLD .. "settings/new.sqlite3", "NEWDB"); w(OLD .. "settings/new.sqlite3-wal", "NEWWAL")
w(OLD .. "plugins/x.koplugin/main.lua", "second x"); w(OLD .. "plugins/x.koplugin/extra.lua", "second extra")
w(OLD .. "plugins/y.koplugin/lib/a.lua", "second y")
w(OLD .. "docsettings/b.sdr/metadata.epub.lua", "sidecar")
w(OLD .. "cache/c", "cache"); w(OLD .. "crash.log", "log"); w(OLD .. "Q/n.md", "inner Q")
w(OLD .. "data/dict/big.dict", ("x"):rep(U.BIG + 1)); w(OLD .. "data/dict/small.ifo", "ifo")
w("koreadersecondinstance/settings.reader.lua", 'return { ["font"] = 40, ["kos_win_look"] = false, ["oldest"] = 1 }')

local sources = { root .. "/Q/apps/koreader", root .. "/Q/apps/koreadersecondinstance", root .. "/koreadersecondinstance" }
local before = snap(root .. "/Q") .. snap(root .. "/koreadersecondinstance")
local target = root .. "/koreader"
local state, did = U.run(target, sources, lfs, { { "/sdcard", root } })
check(did, "sources read")
check(snap(root .. "/Q") .. snap(root .. "/koreadersecondinstance") == before, "old folders untouched")
local s = dofile(target .. "/settings.reader.lua")
check(s.font == 22 and s.plugins_disabled.opds, "the main folder's settings win")
check(s.kos_win_look == true and s.oldest == 1, "missing keys come in, the newer second instance first")
check(s.neg == -math.huge and s.text == "a\nb\\ فارسی", "values survive")
check(s.wall == target .. "/pic.png" and s.dir == target, "paths point into the one folder")
check(s.extra_plugin_paths[1] == target .. "/plugins/" and s.gestures_alm_hold_corners == nil, "folder-bound keys stay")
check(r("koreader/settings.reader.lua.before-unify"):find('22', 1, true), "backup of the main settings")
local h = dofile(target .. "/history.lua")
check(#h == 3 and h[1].file == "/b" and h[1].time == 99 and h[2].file == "/c" and h[3].file == "/a", "history joined, newest first")
local g = dofile(target .. "/settings/gestures.lua")
check(g.gesture_fm.hold_top_left_corner.history and g.custom_multiswipes.m, "gestures: main wins, rest added")
local c = dofile(target .. "/settings/collection.lua")
check(#c.favorites == 2 and c.favorites[2].file == "/z" and c.favorites[2].order == 2 and #c.work == 1, "collections joined")
check(r("koreader/settings/broken.lua") == "return { oops", "unreadable file left alone")
check(dofile(target .. "/settings/onlyhere.lua").k == 1 and state.mtimes["settings/onlyhere.lua"] == 3000
    and state.mtimes["settings.reader.lua"] == 1000, "original times remembered")
check(r("koreader/settings/statistics.sqlite3") == "MAIN" and not r("koreader/settings/statistics.sqlite3-wal"), "database not mixed")
check(r("koreader/settings/new.sqlite3-wal") == "NEWWAL", "new database comes with its journal")
check(r("koreader/plugins/x.koplugin/main.lua") == "main x" and not r("koreader/plugins/x.koplugin/extra.lua"), "plugin versions not mixed")
check(r("koreader/plugins/y.koplugin/lib/a.lua") == "second y", "missing plugin copied whole")
check(r("koreader/docsettings/b.sdr/metadata.epub.lua") == "sidecar", "book sidecar copied")
check(not r("koreader/cache/c") and not r("koreader/crash.log") and not r("koreader/Q/n.md")
    and not r("koreader/settings.reader.lua.old"), "caches, logs, .old and inner Q stay out")
check(#state.pending == 1 and not r("koreader/data/dict/big.dict") and r("koreader/data/dict/small.ifo") == "ifo", "big file waits")
check(U.finish(target, lfs) == 1 and #r("koreader/data/dict/big.dict") == U.BIG + 1 and #U.load(target).pending == 0, "big file copied later")

w("koreader/settings.reader.lua", 'return { ["font"] = 23 }')
local _, again = U.run(target, sources, lfs)
check(not again and dofile(target .. "/settings.reader.lua").kos_win_look == nil, "second start reads nothing again")

-- a phone without a main KOReader: everything comes over
local t2 = root .. "/fresh"
U.run(t2, sources, lfs)
check(dofile(t2 .. "/settings.reader.lua").font == 30 and lfs.attributes(t2 .. "/plugins/x.koplugin/extra.lua"), "empty main folder gets it all")
-- a lot of small files: the start does not wait for all of them
local at_start = U.AT_START
U.AT_START = 2
w("many/data/a", "xx"); w("many/data/b", "yy"); w("many/data/c", "zz")
local st = U.run(root .. "/slow", { root .. "/many" }, lfs)
U.AT_START = at_start
check(r("slow/data/a") == "xx" and #st.pending == 2, "the rest waits for the background")
check(U.finish(root .. "/slow", lfs) == 2 and r("slow/data/c") == "zz", "and comes over then")
-- nothing anywhere: nothing is made
local _, none = U.run(root .. "/none", { root .. "/nowhere" }, lfs)
check(not none and not lfs.attributes(root .. "/none"), "fresh phone: nothing to do")
-- datastorage.lua as on the phone: always <storage>/Q/koreader, apart from the KOReader of the internet
w("phone/Q/apps/koreadersecondinstance/settings.reader.lua", 'return { ["font"] = 30 }')
package.loaded["android"] = { prop = { name = "koReaderSecondInstance" }, getExternalStoragePath = function() return root .. "/phone" end,
    LOGW = function(m) check(false, m) end }
package.loaded["libs/libkoreader-lfs"], package.loaded["koreaderunify"] = lfs, U
local DataStorage = dofile("datastorage.lua")
check(DataStorage:getDataDir() == root .. "/phone/Q/koreader", "the phone uses the folder in Q")
check(dofile(root .. "/phone/Q/koreader/settings.reader.lua").font == 30, "and the old settings are there at once")
check(r("phone/Q/apps/koreadersecondinstance/settings.reader.lua"), "and still in the old folder")

-- a phone with UniOS 95 and the KOReader of the internet: both used <storage>/koreader until now
w("two/Q/.q/x", "q")
w("two/koreader/settings.reader.lua", 'return { ["font"] = 25, ["home_dir"] = "' .. root .. '/two/koreader/books" }')
w("two/koreader/settings/statistics.sqlite3", "db")
w("two/koreader/history.lua", 'return { { ["time"] = 5, ["file"] = "/b.epub" } }')
w("two/koreader/unified.lua", "return {}")
w("two/Q/apps/koreader/settings.reader.lua", 'return { ["deleted_since"] = 1 }')
local before = snap(root .. "/two/koreader")
local function start(phone)
    package.loaded.android.getExternalStoragePath = function() return root .. "/" .. phone end
    return dofile("datastorage.lua"):getDataDir()
end
check(start("two") == root .. "/two/Q/koreader", "UniOS goes to Q")
local moved = dofile(root .. "/two/Q/koreader/settings.reader.lua")
check(moved.font == 25 and moved.home_dir == root .. "/two/Q/koreader/books" and moved.deleted_since == nil, "with its settings, and no older ones")
check(r("two/Q/koreader/settings/statistics.sqlite3") == "db" and dofile(root .. "/two/Q/koreader/history.lua")[1].file == "/b.epub", "statistics and history")
check(snap(root .. "/two/koreader") == before, "nothing in the old folder changed")
w("two/koreader/settings.reader.lua", 'return { ["font"] = 99, ["new"] = 1 }') -- the other KOReader goes on
start("two")
moved = dofile(root .. "/two/Q/koreader/settings.reader.lua")
check(moved.font == 25 and moved.new == nil, "what the other KOReader does later stays there")
w("old/koreader/Q/.q/x", "q")
check(start("old") == root .. "/old/koreader/Q/koreader", "a device with its Q inside keeps that Q")
check(start("fresh") == root .. "/fresh/Q/koreader" and not lfs.attributes(root .. "/fresh/koreader"), "a fresh phone: only Q")

-- UniOS ended while it saved its settings: only the copy beside them is left
w("cut/koreader/settings.reader.lua.old", 'return { ["font"] = 26 }')
check(start("cut") == root .. "/cut/Q/koreader" and dofile(root .. "/cut/Q/koreader/settings.reader.lua").font == 26, "settings from the copy beside them")

-- a slow storage (time is up at once): settings, history and corridors' own settings do not wait, the program's files do
w("late/koreader/data/x", "x")
w("late/koreader/truth.state", "t")
w("late/koreader/settings/filePermissions.tsv", "p")
w("late/koreader/held/list.tsv", "h")
w("late/koreader/corridors/c/settings/theme.json", "j")
w("late/koreader/corridors/c/Q/docs/a.md", "a")
w("late/koreader/settings.reader.lua", 'return { ["font"] = 27 }')
w("late/koreader/settings/gestures.lua", 'return { ["g"] = 1 }')
w("late/koreader/corridors/c/settings.reader.lua", 'return { ["font"] = 12 }')
w("late/koreader/corridors/c/settings/a.lua", 'return { ["a"] = 1 }')
w("late/koreader/source/plugins/p.koplugin/main.lua", "main")
local at_time = U.AT_TIME
U.AT_TIME = -1
start("late")
local late = root .. "/late/Q/koreader"
check(dofile(late .. "/settings.reader.lua").font == 27 and dofile(late .. "/settings/gestures.lua").g == 1
    and dofile(late .. "/corridors/c/settings.reader.lua").font == 12 and dofile(late .. "/corridors/c/settings/a.lua").a == 1, "slow storage: all settings at once")
check(r("late/Q/koreader/truth.state") == "t" and r("late/Q/koreader/settings/filePermissions.tsv") == "p" and r("late/Q/koreader/held/list.tsv") == "h"
    and r("late/Q/koreader/corridors/c/settings/theme.json") == "j", "and all that UniOS would make anew")
check(not r("late/Q/koreader/source/plugins/p.koplugin/main.lua") and not r("late/Q/koreader/corridors/c/Q/docs/a.md") and not r("late/Q/koreader/data/x"), "the rest later")
check(U.finish(late, lfs) == 3 and r("late/Q/koreader/source/plugins/p.koplugin/main.lua") == "main" and r("late/Q/koreader/data/x") == "x", "also a whole folder")
U.AT_TIME = at_time

-- UniOS ended in the middle of the copy, at every single file: the settings are the first thing there, and the next start ends the work
w("mid/koreader/aaa/x", "x")
w("mid/koreader/history.lua", 'return { { ["time"] = 5, ["file"] = "/b.epub" } }')
w("mid/koreader/settings.reader.lua", 'return { ["font"] = 28 }')
w("mid/koreader/settings/gestures.lua", 'return { ["g"] = 1 }')
w("mid/koreader/zzz.sdr/y", "y")
local rename, all_right, cuts = os.rename, true, 0
for at = 1, 20 do
    local n = 0
    os.rename = function(a, b)
        n = n + 1
        if n == at then error("ended") end
        return rename(a, b)
    end
    local made = pcall(U.run, root .. "/mid/Q/koreader", { root .. "/mid/koreader" }, lfs)
    os.rename = rename
    if made then break end
    cuts = cuts + 1
    if at > 1 and not r("mid/Q/koreader/settings.reader.lua") then all_right = false end
    all_right = all_right and start("mid") == root .. "/mid/Q/koreader"
        and dofile(root .. "/mid/Q/koreader/settings.reader.lua").font == 28 and dofile(root .. "/mid/Q/koreader/settings/gestures.lua").g == 1
        and dofile(root .. "/mid/Q/koreader/history.lua")[1].file == "/b.epub" and r("mid/Q/koreader/aaa/x") == "x" and r("mid/Q/koreader/zzz.sdr/y") == "y"
    os.execute('rm -rf "' .. root .. '/mid/Q"')
end
check(cuts == 7 and all_right, "ended at any moment: the next start has everything (" .. cuts .. " moments)")

-- the settings can't be written (a full storage): the old folder once more, and no other settings in Q
w("full/koreader/settings.reader.lua", 'return { ["font"] = 29 }')
os.rename = function(a, b) if b:match("Q/koreader/settings%.reader%.lua$") then return nil, "full" end return rename(a, b) end
check(start("full") == root .. "/full/koreader", "a full storage: the old folder once more")
os.rename = rename
check(start("full") == root .. "/full/Q/koreader" and dofile(root .. "/full/Q/koreader/settings.reader.lua").font == 29, "and Q as soon as there is room")
os.remove(root .. "/full/Q/koreader/settings.reader.lua")
check(start("full") == root .. "/full/Q/koreader", "from then on always Q")

local function leftovers(dir)
    for n in lfs.dir(dir) do if n ~= "." and n ~= ".." then
        if n:find("unifypart") then return true end
        if lfs.attributes(dir .. "/" .. n, "mode") == "directory" and leftovers(dir .. "/" .. n) then return true end
    end end
end
check(not leftovers(root), "no half-written files")

os.execute('rm -rf "' .. root .. '"')
print(string.format("unify_test: %d checks, %d failures", pass + fail, fail))
if fail > 0 then os.exit(1) end
