-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS Privileged Shell Bridge client (`apps/kos/privshell.lua`).

Talks to `:privbridge` (`zn.masih.privbridge.PrivShellManager`) inside the all-in-one APK via JNI
(`android.privShell`, `android.privStatus`, `android.privGrantSelf`, `android.openShellBridge`):
  - Persistent `uid 2000` (`shell`) abstract Unix-socket daemon (`unios_privd`), surviving Wi-Fi off.
  - Automatic fallback to local Android 11+ Wireless Debugging (`_adb-tls-connect._tcp`) over TLS 1.3.
  - Self-granting `android.permission.WRITE_SECURE_SETTINGS` so Quick Settings tiles work natively.

Pure wire parsers (`parseWireResult`, `parseStatusWire`) and `_mock` hooks allow deterministic unit tests
outside Android without an attached phone.
]]

local PrivShell = {}

-- Optional test hook: `{ status = fn, exec = fn, grant = fn, open = fn }`
PrivShell._mock = nil

local function getAndroid()
    local ok, a = pcall(require, "android")
    if ok and type(a) == "table" then
        -- only core modules run shell commands without a yes on screen (apps/kos/privgate.lua)
        pcall(function() require("apps/kos/privgate").install(a) end)
        return a
    end
    return nil
end

--- Parse `<exitCode>\t<backend>\n<output>` returned by `PrivShellManager.ShellResult.toLuaWire()`.
function PrivShell.parseWireResult(wire)
    if type(wire) ~= "string" or wire == "" then
        return { ok = false, exit_code = -1, backend = "none", output = "" }
    end
    local first, rest = wire:match("^([^\r\n]*)\r?\n?(.*)$")
    first = first or wire
    rest = rest or ""
    local code_s, backend = first:match("^([%-]?%d+)\t(.*)$")
    if not code_s then
        return { ok = false, exit_code = -1, backend = "raw", output = wire }
    end
    local code = tonumber(code_s) or -1
    return {
        ok = (code == 0),
        exit_code = code,
        backend = backend ~= "" and backend or "unknown",
        output = rest,
    }
end

--- Parse semicolon-separated `k=v` status string returned by `PrivShellManager.BridgeStatus.toLuaWire()`.
function PrivShell.parseStatusWire(wire)
    local st = {
        daemon = false,
        daemon_info = "not running",
        paired = false,
        connect_port = -1,
        pairing_port = -1,
        write_secure_settings = false,
        usb_script = "/sdcard/Q/apps/unios/privd-start.sh",
    }
    if type(wire) ~= "string" or wire == "" then return st end
    for item in (wire .. ";"):gmatch("([^;]*);") do
        local k, v = item:match("^([%w_]+)=(.*)$")
        if k == "daemon" then
            st.daemon = (v == "1" or v == "true")
        elseif k == "daemon_info" then
            st.daemon_info = v
        elseif k == "paired" then
            st.paired = (v == "1" or v == "true")
        elseif k == "connect_port" then
            st.connect_port = tonumber(v) or -1
        elseif k == "pairing_port" then
            st.pairing_port = tonumber(v) or -1
        elseif k == "write_secure_settings" then
            st.write_secure_settings = (v == "1" or v == "true")
        elseif k == "usb_script" and v ~= "" then
            st.usb_script = v
        end
    end
    return st
end

function PrivShell.packageName()
    if PrivShell._mock and PrivShell._mock.package_name then
        return PrivShell._mock.package_name
    end
    local a = getAndroid()
    if a and type(a.getPackageName) == "function" then
        local ok, pkg = pcall(a.getPackageName)
        if ok and type(pkg) == "string" and pkg ~= "" then return pkg end
    end
    return "zn.masih.intellijcommunityandroid"
end

function PrivShell.isBridgeAvailable()
    if PrivShell._mock then return true end
    local a = getAndroid()
    return a ~= nil and type(a.privShell) == "function"
end

function PrivShell.status()
    if PrivShell._mock and PrivShell._mock.status then
        local raw = PrivShell._mock.status()
        if type(raw) == "table" then return raw end
        return PrivShell.parseStatusWire(raw)
    end
    local a = getAndroid()
    if a and type(a.privStatus) == "function" then
        local ok, wire = pcall(a.privStatus)
        if ok then return PrivShell.parseStatusWire(wire) end
    end
    return PrivShell.parseStatusWire("")
end

--- Run `cmd` as `uid 2000` (`shell`) through `unios_privd` or Wireless Debugging TLS ADB.
-- Callers outside core UniOS get exit_code -13 (backend "needs-confirmation") while a dialog
-- asks; `on_done(result)`, when given, gets the real result once someone answers.
function PrivShell.exec(cmd, on_done)
    if type(cmd) ~= "string" or cmd == "" then
        return { ok = false, exit_code = -1, backend = "none", output = "empty command" }
    end
    if PrivShell._mock and PrivShell._mock.exec then
        local raw = PrivShell._mock.exec(cmd)
        if type(raw) == "table" then return raw end
        return PrivShell.parseWireResult(raw)
    end
    local a = getAndroid()
    if a and type(a.privShell) == "function" then
        local done = type(on_done) == "function"
            and function(w) on_done(PrivShell.parseWireResult(w)) end or nil
        local ok, wire = pcall(a.privShell, cmd, done)
        if ok then return PrivShell.parseWireResult(wire) end
        return { ok = false, exit_code = -1, backend = "jni-error", output = tostring(wire) }
    end
    return {
        ok = false,
        exit_code = -1,
        backend = "unavailable",
        output = "UniOS Shell Bridge JNI binding is only active inside the Android APK.",
    }
end

--- Bootstrap `unios_privd` (if paired) and self-grant `WRITE_SECURE_SETTINGS` + `DUMP` + `READ_LOGS`.
function PrivShell.grantSelf(on_done)
    if PrivShell._mock and PrivShell._mock.grant then
        local raw = PrivShell._mock.grant()
        if type(raw) == "table" then return raw end
        return PrivShell.parseWireResult(raw)
    end
    local a = getAndroid()
    if a and type(a.privGrantSelf) == "function" then
        local done = type(on_done) == "function"
            and function(w) on_done(PrivShell.parseWireResult(w)) end or nil
        local ok, wire = pcall(a.privGrantSelf, nil, done)
        if ok then return PrivShell.parseWireResult(wire) end
        return { ok = false, exit_code = -1, backend = "jni-error", output = tostring(wire) }
    end
    return { ok = false, exit_code = -1, backend = "unavailable", output = "Not running on Android." }
end

--- Open `zn.masih.privbridge.ShellBridgeActivity` (on-device wireless pairing + uid-2000 console).
function PrivShell.openBridge()
    if PrivShell._mock and PrivShell._mock.open then
        PrivShell._mock.open()
        return true
    end
    local a = getAndroid()
    if a and type(a.openShellBridge) == "function" then
        local ok = pcall(a.openShellBridge)
        return ok
    end
    return false
end

return PrivShell
