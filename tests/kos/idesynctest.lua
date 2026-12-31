-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/idesync.lua: which files travel, and two phones with IntelliJ and one Q, with the real journals.
-- In the folder of an unpacked koreader-linux with this source over it:  ./luajit <repository>/tests/kos/idesynctest.lua <empty folder>
require("setupkoenv")
package.path = "frontend/?.lua;" .. package.path
local OUT = assert(arg[1], "an empty folder")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local lfs = require("libs/libkoreader-lfs")
local I = require("apps/kos/idesync")
local F = arg[0]:gsub("tests/kos/[^/]*$", "") .. "functions/ideSettings.function/ideSettings."
local wants = io.lines(F .. "output")
for l in io.lines(F .. "input") do
    local path = l:match('^"(.*)"$')
    check(tostring(I.travels(path)) == wants(), "case " .. l)
end
check(I.fit("<a/>") and not I.fit('<option name="proxyPassword" value="x"/>') and not I.fit("a\0b") and not I.fit(("x"):rep(300000)), "the text")

local util = require("util")
local function put(p, text) util.makePath(p:match("^(.*)/")) local f = assert(io.open(p, "wb")) f:write(text) f:close() end
local function get(p) local f = io.open(p, "rb") if not f then return end local s = f:read("*a") f:close() return s end
local Q = OUT .. "/Q"
--- One start of UniOS on a phone, as plugins/qsettings.koplugin does it.
local function start(name, running, first)
    for _, m in ipairs{ "luasettings", "apps/kos/qsettings", "apps/kos/idesync" } do package.loaded[m] = nil end
    local data = OUT .. "/" .. name
    util.makePath(data .. "/settings")
    package.loaded.datastorage = { getSettingsDir = function() return data .. "/settings" end, getDataDir = function() return data end }
    local LuaSettings, S = require("luasettings"), require("apps/kos/qsettings")
    G_reader_settings = LuaSettings:open(data .. "/settings.reader.lua")
    S.hook(LuaSettings, data, G_reader_settings)
    S.start(Q, name, require("logger"))
    local Ide = require("apps/kos/idesync")
    Ide._folder, Ide._running = OUT .. "/" .. name .. "/ide", running or false
    local a, w = Ide.run(first)
    S.applyRemote()
    local b, x = Ide.run()
    return a + b, w or x
end
local A, B = OUT .. "/fold/ide/", OUT .. "/tab/ide/"
put(A .. "options/editor.xml", "<fold/>") put(A .. "keymaps/masih.xml", "<keys/>") put(A .. "options/window.state.xml", "<here/>") put(A .. "c.kdbx", "passwords")
put(B .. "options/editor.xml", "<fresh/>") put(B .. "options/ui.lnf.xml", "<tab/>")
start("tab")
check(not (get(Q .. "/.q/settings/tab.qset") or ""):find("intellij", 1, true), "a fresh IntelliJ gives nothing before one device was chosen")
start("fold", false, true)
start("tab")
check(get(B .. "keymaps/masih.xml") == "<keys/>" and get(B .. "options/editor.xml") == "<fold/>", "a new device takes what the others have")
check(not get(B .. "options/window.state.xml") and not get(B .. "c.kdbx"), "windows and passwords stay")
check(not (get(Q .. "/.q/settings/fold.qset") or ""):find("passwords", 1, true), "no password in the journal")
check((get(Q .. "/.q/settings/tab.qset") or ""):find("<fresh/>", 1, true), "what it had is kept in the journal")
start("fold")
check(not get(A .. "options/ui.lnf.xml"), "what a joining device had alone stays its own")
put(B .. "options/ui.lnf.xml", "<tab 2/>")
start("tab") start("fold")
check(get(A .. "options/ui.lnf.xml") == "<tab 2/>" and get(A .. "options/editor.xml") == "<fold/>", "until it changes")
put(B .. "options/editor.xml", "<edited/>")
start("tab")
local _, why = start("fold", true)
check(why == "running" and get(A .. "options/editor.xml") == "<fold/>", "not under a running IntelliJ")
start("fold")
check(get(A .. "options/editor.xml") == "<edited/>", "after it was closed")
os.remove(A .. "keymaps/masih.xml")
start("fold") start("tab")
check(get(A .. "keymaps/masih.xml") and get(B .. "keymaps/masih.xml"), "nothing is lost by deleting it on one device")
local size = lfs.attributes(Q .. "/.q/settings/fold.qset", "size") + lfs.attributes(Q .. "/.q/settings/tab.qset", "size")
start("fold") start("tab") start("fold")
check(lfs.attributes(Q .. "/.q/settings/fold.qset", "size") + lfs.attributes(Q .. "/.q/settings/tab.qset", "size") == size, "at rest nothing is written")
-- a journal that names a file outside the settings
put(Q .. "/.q/settings/bad.qset", "99999999999999\t1\tbad\t../../evil.lua\tx\tset\t\"y\"\n99999999999999\t2\tbad\tsettings/../../evil2.lua\tx\tset\t\"y\"\n")
start("fold")
check(not lfs.attributes(OUT .. "/evil.lua") and not lfs.attributes(OUT .. "/evil2.lua") and not lfs.attributes("../evil.lua"), "a journal reaches only the settings")
print(("%d checks, %d failures"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
