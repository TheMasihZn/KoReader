-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Settings that come from other devices (apps/kos/qsettings.lua): the same values as when every journal is read whole each time, and a
-- journal that has not grown is not read at all.  KO_RUN=<run folder> <run folder>/luajit tests/kos/qsettingstest.lua
local RUN = assert(os.getenv("KO_RUN"))
package.path = "frontend/?.lua;" .. RUN .. "/?.lua;" .. package.path
package.cpath = RUN .. "/?.so;" .. RUN .. "/libs/?.so;" .. package.cpath
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local dir = os.tmpname() os.remove(dir) lfs.mkdir(dir) lfs.mkdir(dir .. "/data") lfs.mkdir(dir .. "/data/settings") lfs.mkdir(dir .. "/Q")
local Settings = {}
Settings.__index = Settings
function Settings:open(path) return setmetatable({ file = path, data = {} }, Settings) end
function Settings:flush() return self end
G_reader_settings = nil
local Q = require("apps/kos/qsettings")
local main = Settings:open(dir .. "/data/settings.reader.lua")
Q.hook(Settings, dir .. "/data", main)
local function journal(name, mode, ...) local f = assert(io.open(dir .. "/Q/.q/settings/" .. name .. ".qset", mode)) f:write(...) f:close() end
local t = os.time() * 1000 + 5000
local function line(who, seq, key, value) return Q.line{ t = t + seq, seq = seq, instance = who, file = "settings.reader.lua", key = key, op = value == nil and "del" or "set", value = value } .. "\n" end
assert(Q.start(dir .. "/Q", "me"))
journal("other", "wb", line("other", 1, "font_size", 20), line("other", 2, "font_size", 22), line("other", 3, "list", { 1, { a = "b" } }))
check(Q.applyRemote() == 2 and main.data.font_size == 22 and main.data.list[2].a == "b", "what came is there")
local opened, open = 0, io.open
io.open = function(path, mode) if path:match("%.qset$") and mode == "rb" then opened = opened + 1 end return open(path, mode) end
check(Q.applyRemote() == 0 and opened == 0, "nothing new: no journal is opened, " .. opened)
journal("other", "ab", line("other", 4, "font_size", 24))
check(Q.applyRemote() == 1 and main.data.font_size == 24 and opened == 1, "one line more")
local half = line("other", 5, "theme", "blue")
journal("other", "ab", half:sub(1, 20))
check(Q.applyRemote() == 0 and main.data.theme == nil, "half a line says nothing")
journal("other", "ab", half:sub(21))
check(Q.applyRemote() == 1 and main.data.theme == "blue", "the line is whole")
journal("third", "wb", line("third", 2, "font_size", 99), line("third", 9, "margin", 7))
check(Q.applyRemote() == 1 and main.data.font_size == 24 and main.data.margin == 7, "a new device: older things don't win")
journal("other", "wb", line("other", 20, "margin", 8)) -- written anew, shorter
check(Q.applyRemote() == 1 and main.data.margin == 8, "a journal written anew is read whole")
journal("other", "ab", line("other", 21, "theme", nil))
check(Q.applyRemote() == 1 and main.data.theme == nil, "taken away")
main.data.font_size = 30 main:flush()
journal("other", "ab", line("other", 22, "font_size", 31)) -- my change was later than any seen so far
check(Q.applyRemote() == 0 and main.data.font_size == 30, "what I changed afterwards stays")
local function mine() local t = {} for l in open(dir .. "/Q/.q/settings/me.qset", "rb"):lines() do local e = Q.parseLine(l) t[#t + 1] = e.op .. " " .. e.key .. (e.op == "set" and "=" .. Q.serialize(e.value) or "") end return t end
local before = #mine()
main:flush()
check(#mine() == before, "nothing changed: nothing is written")
main.data.list[2].a = "c" main.data.margin = nil main.data.new = { 1.5, x = true } main.data.my_api_key = "s" main.data.login = { password = "p" }
main:flush()
check(table.concat(mine(), ";", before + 1) == 'set list={[1]=1,[2]={["a"]="c"}};del margin;set new={[1]=1.5,["x"]=true}', "only what changed, also deep inside, and no secret: " .. table.concat(mine(), ";", before + 1))
main.data.margin = 8
check(Q.isLocalKey("a\tb") and not Q.isLocalKey("font_size") and Q.isLocalKey(3) and not Q.isLocalKey("font_size"), "keys")
main.data.big = 1 main.flush = function() error("disk") end
journal("other", "ab", line("other", 90000, "margin", 9))
check(Q.applyRemote() == 0, "could not be stored") main.flush = nil
check(Q.applyRemote() == 1 and main.data.margin == 9, "tried again")
io.open = open
-- KOReader's own settings file: written only when something changed
package.loaded.gettext = setmetatable({}, { __call = function(_, t) return t end }) package.loaded["ffi/utf8proc"] = {}
package.loaded.logger = { warn = print, dbg = function() end, info = print }
local util = require("util")
local Lua = require("luasettings")
local file, write, wrote = dir .. "/own.lua", util.writeToFile, 0
util.writeToFile = function(...) wrote = wrote + 1 return write(...) end
local own = Lua:open(file)
own:saveSetting("b", { 2, x = "y" }) own:saveSetting("a", 1)
local back, same = own:flush()
check(wrote == 1 and back == own and not same, "new: written")
back, same = own:flush()
check(wrote == 1 and back == own and same, "unchanged: not written")
check(select(2, Lua:open(file):flush()) and wrote == 1, "opened anew and unchanged: not written")
own:saveSetting("a", 2) own:flush()
check(wrote == 2 and Lua:open(file):readSetting("a") == 2, "changed: written")
os.remove(file) own:flush()
check(wrote == 3 and Lua:open(file):readSetting("b").x == "y", "the file is gone: written")
os.execute("rm -r '" .. dir .. "'")
print(("qsettings: %d checks, %d failed"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
