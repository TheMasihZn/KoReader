-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The model and the shell (apps/kos/shellguard.lua, shellagent.lua) on the cases of functions/shellAgent.function.
    luajit tests/kos/shellagenttest.lua [write]      write: makes the .output again; read the difference before you keep it
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")
local ShellAgent = require("apps/kos/shellagent")
local ShellGuard = require("apps/kos/shellguard")
local base = "functions/shellAgent.function/shellAgent"

local function answer(case)
    if case.reads then
        local run, sign = ShellGuard.reads(case.reads)
        return run and { run = run } or { asks = sign }
    elseif case.told then
        return { invented = ShellAgent.invented(case.told, case.seen) or false }
    elseif case.short then
        return { short = ShellAgent.short(case.short:rep(case.times or 1)) }
    end
    local log, model, shell, person = {}, case.model, case.shell or {}, case.person or {}
    local function note(...) log[#log + 1] = { ... } end
    ShellAgent.run(case.sentence, {
        ask = function(request, answered)
            local a = table.remove(model, 1)
            if not a then error("asked too often: " .. case.sentence) end
            if not request.grammar:find("run:", 1, true) then note("only an answer now") end
            answered(a)
        end,
        confirm = function(command, sign, decided)
            note("confirm", command, sign)
            decided(table.remove(person, 1) or nil)
        end,
        shell = function(_command, run, ended)
            note("shell", run)
            local r = table.remove(shell, 1) or { 0, "" }
            ended(r[1] or nil, r[2])
        end,
        record = function(command, allowed) note("record", ShellGuard.program(command), allowed) end,
        done = function(text, ok) note("done", text or "", ok) end,
    })
    return log
end

local out = {}
for line in io.lines(base .. ".input") do out[#out + 1] = JSON.encode(answer(JSON.decode(line))) end
local made = table.concat(out, "\n") .. "\n"
if arg[1] == "write" then
    local f = assert(io.open(base .. ".output", "wb"))
    f:write(made)
    f:close()
else
    local f = assert(io.open(base .. ".output", "rb"))
    local want = f:read("*a")
    f:close()
    if want ~= made then
        local i = 0
        for line in want:gmatch("[^\n]*") do if line ~= "" then i = i + 1 if line ~= out[i] then print("FAIL " .. i, line, out[i]) end end end
        os.exit(1)
    end
end
print("shellagent ok, " .. #out .. " cases")
