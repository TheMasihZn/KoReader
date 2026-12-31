-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Sentences to QUI commands, without a model: the cases of functions/quiSentence.function, then the log.
    luajit tests/kos/quisentencetest.lua            compare
    luajit tests/kos/quisentencetest.lua --print    print the answers, for new cases
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")
local QUI = require("apps/kos/qui")
local QuiSentence = require("apps/kos/quisentence")

local function device()
    local files = {}
    local fs = {
        read = function(p, o) return files[p] and files[p]:sub((o or 0) + 1) end,
        append = function(p, s) files[p] = (files[p] or "") .. s end,
        size = function(p) return files[p] and #files[p] end,
        mkdir = function() end,
        list = function() return files["/s/fold.jsonl"] and { "fold.jsonl" } or {} end,
    }
    local qui = QUI.new{
        store = JSON.open(fs, { dir = "/s", instance = "fold" }),
        references = function() return { "notes\tpanel\tNotes\nshopping\tpanel\tShopping\nplan\tq:Plans/plan.md\tPlan\n" } end,
        apps = function() return { terminal = "Terminal", settings = "Settings", history = "History", files = "Files",
            dictionary = "Dictionary", texteditor = "Text editor", reminders = "Reminders" } end,
        open = function() return true end,
        close = function() end,
        write = function() return true end,
        counter = function() return "0000" end,
    }
    local _, ok = qui:script("delta notes + one\ndelta notes + two\ndelta notes + three\ndelta shopping + نان\ndelta shopping + ماست\nsnapshot")
    assert(ok)
    return qui, files
end

local qui, files = device()
local ANSWER = {
    known = function(sentence)
        local lines, how = QuiSentence.known(sentence, qui)
        return { lines or false, how or false }
    end,
    read = function(sentence, answer)
        local lines, why = QuiSentence.read(answer, qui, sentence)
        return { lines or false, why == "none" and "none" or not lines and "refused" or false }
    end,
}

local base = "functions/quiSentence.function/quiSentence."
local wanted = {}
if arg[1] ~= "--print" then for line in io.lines(base .. "output") do wanted[#wanted + 1] = line end end
local n = 0
for line in io.lines(base .. "input") do
    n = n + 1
    local case = JSON.decode(line)
    local got = JSON.encode(ANSWER[case[1]](case[2], case[3]))
    if arg[1] == "--print" then print(got) else assert(got == wanted[n], ("case %d: %s\n got %s\nwant %s"):format(n, line, got, tostring(wanted[n]))) end
end
if arg[1] == "--print" then return end

-- the sentence and all its commands stand beside each change
local odd = "وقت کار شده"
assert(not QuiSentence.known(odd, qui))
local _, ok = qui:script("panel open terminal right\npanel open plan", odd)
assert(ok and qui.sentence == nil and files["/s/fold.jsonl"]:find('"sentence":"' .. odd .. '"', 1, true))
local lines, how = QuiSentence.known(odd .. "!", qui)
assert(how == "learned" and #lines == 2, "a confirmed sentence is known")

-- it goes along as an example, and the question stays last
local request = QuiSentence.request("الان وقت کار است", qui)
local m = request.messages
assert(m[#m].content == "الان وقت کار است" and m[#m - 2].content == odd and m[#m - 1].content == "panel open terminal right\npanel open plan")
assert(request.grammar:find('"terminal"', 1, true) and not request.grammar:find('"nowhere"', 1, true))

-- the short request for our own model has the form it was taught
local compact = QuiSentence.compact("  what  is in the shopping list? ", qui)
local lines_of = {}
for l in compact.messages[1].content:gmatch("[^\n]+") do lines_of[#lines_of + 1] = l end
assert(#compact.messages == 1 and compact.grammar == request.grammar)
assert(lines_of[1]:find("^apps: dictionary, files, history, plan, ") and lines_of[2] == "lists: notes=Notes (3), shopping=Shopping (2)", compact.messages[1].content)
assert(lines_of[3] == "snapshots: 0000" and lines_of[4] == "say: what is in the shopping list?" and #lines_of == 4)

-- a change without a sentence has no such label; taken back = no longer learned
qui:script("panel close plan")
assert(not files["/s/fold.jsonl"]:match("[^\n]*\n$"):find('"sentence"', 1, true))
qui:script("back\nback\nback")
assert(not QuiSentence.known(odd, qui), "a sentence that was taken back is forgotten")

assert(QuiSentence.explain({ "delta notes - 2", "sync" }, qui) == "delta notes - 2   (two)\nsync")
print("quisentence ok, " .. n .. " cases")
