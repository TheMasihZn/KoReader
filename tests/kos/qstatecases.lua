-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Runs the cases of the function qState (functions/qState.function) on qstate.lua.
A case is a list of steps; its result is the list of their answers. The steps are described in
qState.functionality; tests/kos/qcoretest.lua runs the same cases on the Rust kernel.
]]
package.path = "frontend/?.lua;" .. package.path
local QState = require("apps/kos/qstate")
local Cases = { DIR = "functions/qState.function/qState" }

function Cases.lines(path)
    local out = {}
    for l in assert(io.open(path, "rb")):lines() do out[#out + 1] = l end
    return out
end

--- The newest snapshot with this name, this device's own first.
local function findMark(st, name)
    local mark
    for _, m in ipairs(st:marks()) do
        if m.path == name and (not mark or m.by == st.instance or mark.by ~= st.instance) then mark = m end
    end
    return mark
end

local function written(recs)
    local out = {}
    for i, r in ipairs(recs) do out[i] = QState.line(r) .. "\n" end
    return table.concat(out)
end

--- Returns the answers as one JSON line.
function Cases.runLua(steps)
    local files, fed, answers = {}, 0, {}
    local fs = {
        read = function(p, from) return (files[p] or ""):sub(from + 1) end,
        append = function(p, s) files[p] = (files[p] or "") .. s end,
        size = function(p) return files[p] and #files[p] end,
        mkdir = function() end,
        list = function()
            local out = {}
            for p in pairs(files) do out[#out + 1] = p:match("[^/]+$") end
            table.sort(out)
            return out
        end,
    }
    local st = QState.open(fs, { dir = "/s", instance = "x" })
    local function as(by, t)
        if not by:match("^[%w%.%-_]+$") then error("instance: letters, digits, . - _ only", 0) end
        st.instance, st.file = by, "/s/" .. by .. ".jsonl"
        st.clock = t and t >= 0 and function() return t end or nil
    end
    local run = {
        feed = function(text)
            fed = fed + 1
            local name = "fed " .. fed .. ".jsonl"
            files["/s/" .. name] = text
            local fresh = #st:refresh()
            return { fresh, st.offsets[name] or 0, st.damaged }
        end,
        commit = function(by, changes, labels, t) as(by, t) return written(st:commit(changes, labels)) end,
        undo = function(by, id, labels, t)
            as(by, t)
            local recs, why = st:undo(id ~= "" and id or nil, labels)
            if not recs then error(why, 0) end
            return written(recs)
        end,
        restore = function(by, name, labels, t)
            as(by, t)
            local mark = findMark(st, name)
            if not mark then error("no snapshot " .. name, 0) end
            return written(st:restore(mark, labels))
        end,
        state = function(n) return (not n or n < 0) and st.state or st:at(n) end,
    }
    for i, s in ipairs(steps) do
        local ok, res = pcall(run[s[1]], s[2], s[3], s[4], s[5])
        answers[i] = QState.encode(ok and res or { error = (tostring(res):gsub("^[^:]*%.lua:%d+: ", "")) })
    end
    return "[" .. table.concat(answers, ",") .. "]"
end

--- Compares a runner with the saved answers. Returns the number of cases.
function Cases.check(run, who)
    local inputs, outputs = Cases.lines(Cases.DIR .. ".input"), Cases.lines(Cases.DIR .. ".output")
    assert(#inputs == #outputs, "one answer line per case")
    for i, line in ipairs(inputs) do
        local got = run(assert(QState.decode(line)))
        assert(got == outputs[i], ("%s, case %d\n in: %s\nout: %s\nnot: %s"):format(who, i, line, outputs[i], got))
    end
    return #inputs
end

return Cases
