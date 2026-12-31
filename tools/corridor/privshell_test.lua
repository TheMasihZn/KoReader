-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Unit tests for frontend/apps/kos/privshell.lua
package.path = "frontend/?.lua;frontend/?/init.lua;" .. package.path

local PrivShell = require("apps/kos/privshell")

local passed, failed = 0, 0
local function check(cond, label)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL: " .. tostring(label) .. "\n")
    end
end

-- 1. Wire result parsing
do
    local r = PrivShell.parseWireResult("0\tprivd:uid2000\nuid=2000(shell) gid=2000(shell)\n")
    check(r.ok == true, "parseWireResult ok=true on exit 0")
    check(r.exit_code == 0, "parseWireResult exit_code=0")
    check(r.backend == "privd:uid2000", "parseWireResult backend")
    check(r.output:find("uid=2000", 1, true) ~= nil, "parseWireResult stdout body")

    local e = PrivShell.parseWireResult("-2\tnone\n[stderr] port not found")
    check(e.ok == false, "parseWireResult ok=false on negative exit")
    check(e.exit_code == -2, "parseWireResult exit_code=-2")
    check(e.backend == "none", "parseWireResult error backend")
end

-- 2. Status wire parsing
do
    local st = PrivShell.parseStatusWire(
        "daemon=1;daemon_info=uid=2000 pid=9912;paired=1;connect_port=41555;pairing_port=38123;write_secure_settings=1;usb_script=/sdcard/Q/apps/unios/privd-start.sh"
    )
    check(st.daemon == true, "parseStatusWire daemon=true")
    check(st.daemon_info == "uid=2000 pid=9912", "parseStatusWire daemon_info")
    check(st.paired == true, "parseStatusWire paired=true")
    check(st.connect_port == 41555, "parseStatusWire connect_port")
    check(st.pairing_port == 38123, "parseStatusWire pairing_port")
    check(st.write_secure_settings == true, "parseStatusWire write_secure_settings")
end

-- 3. Mock execution & grant flow
do
    local opened = false
    PrivShell._mock = {
        package_name = "zn.masih.intellijcommunityandroid",
        status = function()
            return "daemon=1;daemon_info=uid=2000;paired=1;connect_port=40001;pairing_port=-1;write_secure_settings=1;usb_script=/sdcard/Q/apps/unios/privd-start.sh"
        end,
        exec = function(cmd)
            return "0\tprivd:uid2000\nran:" .. cmd
        end,
        grant = function()
            return "0\tprivd:uid2000\ngranted"
        end,
        open = function() opened = true end,
    }
    check(PrivShell.isBridgeAvailable() == true, "mock bridge available")
    check(PrivShell.packageName() == "zn.masih.intellijcommunityandroid", "mock packageName")
    local r = PrivShell.exec("id")
    check(r.ok and r.output == "ran:id", "mock exec round-trip")
    local g = PrivShell.grantSelf()
    check(g.ok and g.output == "granted", "mock grantSelf round-trip")
    check(PrivShell.openBridge() == true and opened == true, "mock openBridge")
    PrivShell._mock = nil
end

-- 4. Forbidden brand scan on Lua files
do
    for _, path in ipairs({
        "frontend/apps/kos/privshell.lua",
        "plugins/privbridge.koplugin/_meta.lua",
        "plugins/privbridge.koplugin/main.lua",
    }) do
        local f = assert(io.open(path, "rb"))
        local content = f:read("*a"):lower()
        f:close()
        check(content:find("shizuku", 1, true) == nil, "no forbidden brand in " .. path)
    end
end

print(string.format("privshell_test: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
