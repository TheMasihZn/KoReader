-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The short request that our own model is taught must be the one UniOS sends: the cases of functions/commandModel.function,
which tools/commandModel/test.py compares with the training side.
    luajit tests/kos/commandmodeltest.lua
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")
local QuiSentence = require("apps/kos/quisentence")

local base = "functions/commandModel.function/commandModel."
local wanted = io.lines(base .. "output")
local n = 0
for line in io.lines(base .. "input") do
    n = n + 1
    local case = JSON.decode(line)
    local corridors, marks = {}, {}
    for id, l in pairs(case.lists) do corridors[id] = { target = "panel", title = l[1] } end
    for _, s in ipairs(case.snapshots) do marks[#marks + 1] = { path = s } end
    local qui = {
        apps = function() return case.apps end,
        isId = function() return true end,
        corridors = function() return corridors end,
        lines = function(_, id) local out = {} for i = 1, case.lists[id][2] do out[i] = "x" end return out end,
        store = { hist = {}, marks = function() return marks end },
    }
    local got = QuiSentence.compact(case.say, qui).messages[1].content
    local want = JSON.decode(wanted())
    assert(got == want, ("case %d\n%s\n---\n%s"):format(n, got, want))
end
assert(n > 0 and not wanted())
print("commandmodel ok, " .. n .. " cases")
