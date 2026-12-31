-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Run from the repository root: luajit tools/corridor/localmodel_cases.lua
-- Every line of functions/localModel.function/localModel.input must give the same line of .output.
package.path = "frontend/?.lua;" .. package.path
package.loaded.gettext = function(s) return s end
package.loaded["ffi/util"] = { template = function(t, ...)
    local a = { ... }
    return (t:gsub("%%(%d)", function(n) return tostring(a[tonumber(n)]) end))
end }
local LocalModel = require("apps/kos/localmodel")

local function text(s) return s and '"' .. s:gsub('[\\"]', "\\%0") .. '"' or "null" end

local base = "functions/localModel.function/localModel"
local answers = arg[1] ~= "--print" and io.lines(base .. ".output")
local count, failed = 0, 0
for line in io.lines(base .. ".input") do
    count = count + 1
    local status = line:match('^"(.*)"$')
    LocalModel._device = { status = function() return status end }
    local state, detail = LocalModel.state()
    local got = string.format('{"state":%s,"detail":%s,"wait":%s}', text(state), text(detail), text(LocalModel.waitText()))
    if arg[1] == "--print" then -- to write new cases; read them before keeping them
        print(got)
    else
        local want = answers()
        if got ~= want then
            failed = failed + 1
            print(string.format("line %d: %s\n  expected %s\n  got      %s", count, line, tostring(want), got))
        end
    end
end
if arg[1] ~= "--print" then print(string.format("localModel: %d cases, %d failed", count, failed)) end
os.exit(failed == 0 and 0 or 1)
