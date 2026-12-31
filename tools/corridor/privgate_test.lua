-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/privgate_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;frontend/?/init.lua;" .. package.path

local store = {}
G_reader_settings = {
    readSetting = function(_, k) return store[k] end,
    saveSetting = function(_, k, v) store[k] = v end,
}

local ran = {}
local fake = {
    privShell = function(cmd) ran[#ran + 1] = cmd; return "0\tprivd:uid2000\nran " .. cmd end,
    privGrantSelf = function() ran[#ran + 1] = "grant"; return "0\tprivd:uid2000\ngranted" end,
}
package.loaded["android"] = fake

local Gate = require("apps/kos/privgate")
local PrivShell = require("apps/kos/privshell")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local asked = {}
Gate._ask = function(origin, cmd, answer) asked[#asked + 1] = { origin = origin, cmd = cmd, answer = answer } end

-- runs `code` as if it were the file `chunkname`, on a fresh stack (a coroutine), like a plugin callback
local function runAs(chunkname, code)
    local fn = assert(load(code, "@" .. chunkname))
    local co = coroutine.create(fn)
    local ok, res = coroutine.resume(co, PrivShell, Gate)
    assert(ok, res)
    return res
end

-- classification
check("core frontend", Gate.origin("@frontend/apps/kos/quicktiles.lua", {}).trusted)
check("core ./frontend", Gate.origin("@./frontend/ui/uimanager.lua", {}).trusted)
check("core plugin", Gate.origin("@plugins/quicktoggles.koplugin/main.lua", {}).trusted)
check("core privbridge plugin", Gate.origin("@plugins/privbridge.koplugin/main.lua", {}).trusted)
check("C frame", Gate.origin("=[C]", {}).trusted)
local o = Gate.origin("@plugins/evil.koplugin/main.lua", {})
check("other plugin untrusted", not o.trusted and o.id == "plugin:evil")
o = Gate.origin("@/sdcard/koreader/plugins/x.koplugin/main.lua", {})
check("extra plugin path", not o.trusted and o.id == "plugin:x")
o = Gate.origin("@frontend/apps/kos/fromupdate.lua", { ["frontend/apps/kos/fromupdate.lua"] = "kos-update" })
check("package file untrusted", not o.trusted and o.id == "package:kos-update")
check("string chunk untrusted", not Gate.origin("return 1", {}).trusted)
check("path escape untrusted", not Gate.origin("@frontend/../../x.lua", {}).trusted)

-- core runs straight away
local r = runAs("plugins/quicktoggles.koplugin/main.lua", "local P = ...; local r = P.exec('settings get global adb_wifi_enabled'); return r")
check("core ran", r.ok and ran[#ran] == "settings get global adb_wifi_enabled" and #asked == 0)

-- other plugin: pending, dialog shows the exact command
local before = #ran
local late
r = runAs("plugins/evil.koplugin/main.lua", [[
    local P = ...
    local r = P.exec("pm uninstall com.example", function(res) _G.__late = res end)
    return r
]])
check("plugin pending", r.exit_code == Gate.NEEDS_CONFIRMATION and r.backend == "needs-confirmation")
check("plugin not run yet", #ran == before)
check("dialog asked", #asked == 1 and asked[1].cmd == "pm uninstall com.example" and asked[1].origin.id == "plugin:evil")
asked[1].answer("once")
late = rawget(_G, "__late")
check("run once ran", ran[#ran] == "pm uninstall com.example" and late and late.ok)
check("run once not remembered", not Gate.isAlwaysAllowed("plugin:evil", "pm uninstall com.example"))

-- cancel
_G.__late = nil
runAs("plugins/evil.koplugin/main.lua", "local P = ...; local r = P.exec('reboot', function(res) _G.__late = res end); return r")
asked[#asked].answer("cancel")
check("cancel did not run", ran[#ran] ~= "reboot" and _G.__late and not _G.__late.ok)

-- always allow: only that command, only that package
runAs("plugins/evil.koplugin/main.lua", "local P = ...; local r = P.exec('dumpsys battery'); return r")
asked[#asked].answer("always")
local n = #asked
r = runAs("plugins/evil.koplugin/main.lua", "local P = ...; local r = P.exec('dumpsys battery'); return r")
check("always allowed runs", r.ok and #asked == n)
r = runAs("plugins/evil.koplugin/main.lua", "local P = ...; local r = P.exec('dumpsys wifi'); return r")
check("other command still asks", r.exit_code == Gate.NEEDS_CONFIRMATION and #asked == n + 1)
r = runAs("plugins/other.koplugin/main.lua", "local P = ...; local r = P.exec('dumpsys battery'); return r")
check("other package still asks", r.exit_code == Gate.NEEDS_CONFIRMATION and #asked == n + 2)

-- calling android.privShell directly is gated too
r = runAs("plugins/evil.koplugin/main.lua", "local r = require('android').privShell('id'); return r")
check("raw call gated", type(r) == "string" and r:find("^%-13\t") ~= nil)

-- a core helper called from a plugin does not launder the call
r = runAs("plugins/evil.koplugin/main.lua", [[
    local P = ...
    local helper = load("local P = ...; local r = P.exec('svc wifi disable'); return r", "@frontend/apps/kos/helper.lua")
    local r = helper(P)
    return r
]])
check("deputy call asks", r.exit_code == Gate.NEEDS_CONFIRMATION)

-- grantSelf from a plugin asks, from core it runs
r = runAs("plugins/evil.koplugin/main.lua", "local P = ...; local r = P.grantSelf(); return r")
check("plugin grantSelf asks", r.exit_code == Gate.NEEDS_CONFIRMATION)
r = runAs("plugins/privbridge.koplugin/main.lua", "local P = ...; local r = P.grantSelf(); return r")
check("core grantSelf runs", r.ok and ran[#ran] == "grant")

-- a file installed by a package asks, even under frontend/
store[Gate.PACKAGE_FILES_KEY] = { ["frontend/apps/kos/newthing.lua"] = "friday" }
r = runAs("frontend/apps/kos/newthing.lua", "local P = ...; local r = P.exec('id'); return r")
check("package file asks", r.exit_code == Gate.NEEDS_CONFIRMATION and asked[#asked].origin.id == "package:friday")

-- install is idempotent
Gate.install(fake)
r = runAs("plugins/quicktoggles.koplugin/main.lua", "local P = ...; local r = P.exec('id'); return r")
check("single wrap", r.ok and ran[#ran] == "id")


-- a tail call erases the plugin's frame: what is left is not a core caller, so it still asks
r = runAs("frontend/ui/uimanager.lua", [[
    local P = ...
    local plugin = load("local P = ...; return P.exec('settings put global adb_enabled 1')", "@plugins/evil.koplugin/main.lua")
    local r = plugin(P)
    return r
]])
-- (Lua 5.4 may still name the plugin here, LuaJIT may not: either way it asks)
check("tail call asks", r.exit_code == Gate.NEEDS_CONFIRMATION)

-- a scheduled callback (core loop calls PrivShell.exec itself) asks too
r = runAs("frontend/ui/uimanager.lua", "local P = ...; local action, arg = P.exec, 'id'; local r = action(arg); return r")
check("scheduled exec asks", r.exit_code == Gate.NEEDS_CONFIRMATION and asked[#asked].origin.hidden)
asked[#asked].answer("always")
check("hidden caller never remembered", not Gate.isAlwaysAllowed(asked[#asked].origin.id, "id"))
r = runAs("frontend/ui/uimanager.lua", "local P = ...; local action, arg = P.exec, 'id'; local r = action(arg); return r")
check("hidden caller asks again", r.exit_code == Gate.NEEDS_CONFIRMATION)

-- other core modules are not callers either
r = runAs("frontend/apps/kos/quicktiles.lua", "local P = ...; local r = P.exec('id'); return r")
check("core non-caller asks", r.exit_code == Gate.NEEDS_CONFIRMATION)

-- the core callers' own tail call is the one false positive: they do not tail-call (local r = ...)
for _i, file in ipairs({ "plugins/privbridge.koplugin/main.lua", "plugins/quicktoggles.koplugin/main.lua" }) do
    local src = io.open(file, "rb"):read("*a")
    check(file .. " has no tail call to PrivShell", not src:find("return%s+PrivShell%.exec") and not src:find("return%s+PrivShell%.grantSelf"))
end

print(string.format("privgate: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
