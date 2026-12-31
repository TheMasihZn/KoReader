-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A sentence, spoken or written in any language, to QUI commands (apps/kos/qui.lua).
Pure Lua: the caller sends the request (plugins/qui.koplugin) and shows the commands before they run.

    local lines, how = QuiSentence.known(sentence, qui)       -- without a model: "learned" or "words"; or nil
    local request = QuiSentence.request(sentence, qui)        -- else: the body for the model's server
    local lines, why = QuiSentence.read(answer, qui, sentence)   -- the commands in its answer, or nil + why
    QuiSentence.explain(lines, qui)                           -- what to show before running them
    qui:script(table.concat(lines, "\n"), sentence)           -- run; the log keeps sentence and commands together

Three steps, the surest first: a sentence that was confirmed before (read from the log), a plain sentence
whose every word is known (apps/kos/quiwords.lua), and the local model for the rest.
The model only proposes. A grammar goes with the request, so the server lets it write nothing but QUI
commands and names that exist now; read() checks every line again, because another server may ignore it.
Behaviour and cases: functions/quiSentence.function.
]]
local QuiWords = require("apps/kos/quiwords")
local normalize = require("apps/kos/voicecommands").normalize

local QuiSentence = {}

QuiSentence.MAX_LINES = 4
QuiSentence.MAX_SENTENCE = 500 -- bytes
QuiSentence.MAX_NAMES = 80
QuiSentence.MAX_LEARNED = 4 -- sentences of the person that go along as examples

local PROMPT = [[
You turn what a person says, in any language, into commands of a phone's window system.
Write only commands, one per line, and only what the person asked for. If they ask for something else, write: none

panel open <name>            open or show a window
panel open <name> <place>    place: left, right, bottom, float, tile
panel close <name>           close or hide a window
delta <name> + <text>        write a line into a list
delta <name> - <number>      take a line out of a list
show <name>                  read a list
snapshot                     save this moment
back                         undo the last thing
back <snapshot>              return to a saved moment
sync                         send to and fetch from the other devices
resume                       open here what is open on the other device

Names, with what they are called:
]]

-- LIST is a list that exists; without one, the examples with it are left out.
local EXAMPLES = {
    { "open the terminal on the right", "panel open terminal right" },
    { "یک خط به LIST اضافه کن: قرار ساعت پنج", "delta LIST + قرار ساعت پنج" },
    { "تنظیمات رو باز کن", "panel open settings" },
    { "write call Anna in LIST", "delta LIST + call Anna" },
    { "chiudi la cronologia e apri i file", "panel close history\npanel open files" },
    { "خط سوم LIST رو بردار", "delta LIST - 3" },
    { "take a snapshot", "snapshot" },
    { "what is the capital of France?", "none" },
    { "کاری که الان کردی رو پس بگیر", "back" },
    { "what is in LIST?", "show LIST" },
    { "sync everything", "sync" },
    { "یک شعر بنویس", "none" },
    { "bring over what was open on the other phone", "resume" },
    { "mach das Fenster mit dem Wörterbuch zu", "panel close dictionary" },
}

local function sorted(set)
    local out = {}
    for k in pairs(set) do out[#out + 1] = k end
    table.sort(out)
    return out
end

--- What the commands can name now: names (sorted list of { id, title, list }), snapshots (sorted list).
function QuiSentence.names(qui)
    local corridors, names = qui:corridors(), {}
    local own, apps = {}, {}
    for id, title in pairs(qui.apps and qui.apps() or {}) do
        if type(id) == "string" and qui.isId(id) then apps[id] = title end
    end
    for id, c in pairs(corridors) do own[id] = c; apps[id] = nil end
    for _, id in ipairs(sorted(own)) do
        names[#names + 1] = { id = id, title = own[id].title or id, list = own[id].target == "panel" }
    end
    for _, id in ipairs(sorted(apps)) do names[#names + 1] = { id = id, title = tostring(apps[id]) } end
    while #names > QuiSentence.MAX_NAMES do table.remove(names) end
    local snapshots = {}
    for _, m in ipairs(qui.store:marks()) do snapshots[m.path] = true end
    return names, sorted(snapshots)
end

-- One word of the grammar (GBNF): the text exactly.
local function literal(s)
    return '"' .. s:gsub('[\\"]', "\\%0"):gsub("%c", "") .. '"'
end

local function any(list) return "(" .. table.concat(list, " | ") .. ")" end

--- The grammar that allows only commands on what exists.
function QuiSentence.grammar(names, snapshots)
    local ids, lists, marks = {}, {}, {}
    for _, n in ipairs(names) do
        ids[#ids + 1] = literal(n.id)
        if n.list then lists[#lists + 1] = literal(n.id) end
    end
    for _, s in ipairs(snapshots) do marks[#marks + 1] = literal(s) end
    local line = { '"snapshot"', '"back"', '"sync"', '"resume"' }
    local rules = {}
    if #ids > 0 then
        table.insert(line, 1, '"panel open " id (" " place)?')
        table.insert(line, 2, '"panel close " id')
        rules[#rules + 1] = "id ::= " .. any(ids)
        rules[#rules + 1] = 'place ::= ("left" | "right" | "bottom" | "float" | "tile")'
    end
    if #lists > 0 then
        line[#line + 1] = '"delta " list " + " [^ \\n] [^\\n]{0,200}'
        line[#line + 1] = '"delta " list " - " [1-9] [0-9]?'
        line[#line + 1] = '"show " list'
        rules[#rules + 1] = "list ::= " .. any(lists)
    end
    if #marks > 0 then line[#line + 1] = '"back " ' .. any(marks) end
    table.insert(rules, 1, ('root ::= "none" | line ("\\n" line){0,%d}'):format(QuiSentence.MAX_LINES - 1))
    table.insert(rules, 2, "line ::= " .. table.concat(line, " | "))
    return table.concat(rules, "\n") .. "\n"
end

---------------------------------------------------------------- reading commands

local function counts(names, qui)
    local out = {}
    for _, n in ipairs(names) do if n.list then out[n.id] = #qui:lines(n.id) end end
    return out
end

--- One command with the names that exist, or nil + why. Only what the sentence says goes into a list or out of it.
local function check(line, names, snapshots, qui, sentence)
    local by_id = {}
    for _, n in ipairs(names) do by_id[n.id] = n end
    if line == "back" or line == "snapshot" or line == "sync" or line == "resume" then return line end
    local id, place = line:match("^panel open (%S+) ?(%S*)$")
    if id then
        if by_id[id] and (place == "" or qui.PLACES[place]) then return line end
        return nil, "no such window: " .. line
    end
    id = line:match("^panel close (%S+)$") or line:match("^show (%S+)$")
    if id then
        if by_id[id] and (by_id[id].list or line:sub(1, 5) == "panel") then return line end
        return nil, "no such window: " .. line
    end
    local list, sign, rest = line:match("^delta (%S+) ([%+%-]) (.+)$")
    if list then
        if not (by_id[list] and by_id[list].list) then return nil, "no such list: " .. list end
        if sign == "+" then
            if QuiWords.contains(sentence, rest) then return line end
            return nil, "not in the sentence: " .. rest
        end
        local n, size = tonumber(rest:match("^%d+$")), #qui:lines(list)
        if not n or n < 1 or n > size then return nil, ("%s has %d lines"):format(list, size) end
        if QuiWords.says(sentence, n) or (n == size and QuiWords.saysLast(sentence)) then return line end
        return nil, "the sentence does not say which line"
    end
    local mark = line:match("^back (.+)$")
    for _, s in ipairs(snapshots) do
        if s == mark and QuiWords.contains(sentence, s) then return line end
    end
    return nil, "not a command: " .. line
end

--- The commands in a model's answer, or nil + why. All or nothing.
function QuiSentence.read(answer, qui, sentence)
    local names, snapshots = QuiSentence.names(qui)
    local out = {}
    for line in tostring(answer):gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then
            if line == "none" then return nil, "none" end
            local ok, why = check(line, names, snapshots, qui, sentence)
            if not ok then return nil, why end
            for _, earlier in ipairs(out) do -- a model that goes round in circles
                if earlier == ok and ok:sub(1, 6) ~= "delta " then return nil, "said twice: " .. ok end
            end
            out[#out + 1] = ok
        end
    end
    if #out == 0 then return nil, "none" end
    if #out > QuiSentence.MAX_LINES then return nil, "too many commands" end
    return out
end

---------------------------------------------------------------- what the person confirmed before

--- Sentences and the commands they became, newest first, without those that were taken back.
function QuiSentence.learned(qui)
    local hist, undone, seen, out = qui.store.hist, {}, {}, {}
    for i = #hist, 1, -1 do
        local r = hist[i]
        local id = string.format("%.0f/", r.cmd) .. r.by
        if type(r.undoes) == "string" and not undone[id] then undone[r.undoes] = true end
        if type(r.sentence) == "string" and type(r.commands) == "string" and not undone[id] then
            local key = normalize(r.sentence)
            if key ~= "" and not seen[key] then
                seen[key] = true
                out[#out + 1] = { sentence = r.sentence, commands = r.commands, key = key }
            end
        end
    end
    return out
end

--- Commands without a model, and how they were found; nil when it needs one. "not" = the sentence says not to.
function QuiSentence.known(sentence, qui)
    local key = normalize(sentence)
    for _, l in ipairs(QuiSentence.learned(qui)) do
        if l.key == key then
            local lines = QuiSentence.read(l.commands, qui, sentence)
            if lines then return lines, "learned" end
        end
    end
    local names, snapshots = QuiSentence.names(qui)
    local lines, no = QuiWords.read(sentence, names, snapshots, counts(names, qui))
    if lines then return lines, "words" end
    return nil, no and "not" or nil
end

-- The learned sentences that share most words with this one, the closest last.
local function closest(sentence, qui)
    local words = {}
    for w in normalize(sentence):gmatch("%S+") do words[w] = true end
    local out = {}
    for age, l in ipairs(QuiSentence.learned(qui)) do
        local shared, all = 0, 0
        for w in l.key:gmatch("%S+") do
            all = all + 1
            if words[w] then shared = shared + 1 end
        end
        if shared > 0 and QuiSentence.read(l.commands, qui, l.sentence) then
            out[#out + 1] = { l.sentence, l.commands, score = shared / all, age = age }
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.age < b.age
    end)
    local best = {}
    for i = math.min(#out, QuiSentence.MAX_LEARNED), 1, -1 do best[#best + 1] = out[i] end
    return best
end

---------------------------------------------------------------- the model

--- The request for an OpenAI-style chat server (llama.cpp reads `grammar`, others ignore it).
function QuiSentence.request(sentence, qui)
    sentence = sentence:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if sentence == "" then return nil, "no sentence" end
    if #sentence > QuiSentence.MAX_SENTENCE then return nil, "the sentence is too long" end
    local names, snapshots = QuiSentence.names(qui)
    local out = {}
    for i, n in ipairs(names) do out[i] = n.id .. ": " .. n.title .. (n.list and " (list)" or "") end
    local system = PROMPT .. table.concat(out, "\n")
    if #snapshots > 0 then system = system .. "\n\nSnapshots: " .. table.concat(snapshots, ", ") end
    local messages = { { role = "system", content = system } }
    local list
    for _, n in ipairs(names) do if n.list then list = n.id break end end
    for _, e in ipairs(EXAMPLES) do
        if list or not e[2]:find("LIST", 1, true) then
            for i, role in ipairs({ "user", "assistant" }) do
                messages[#messages + 1] = { role = role, content = (e[i]:gsub("LIST", function() return list end)) }
            end
        end
    end
    for _, e in ipairs(closest(sentence, qui)) do
        messages[#messages + 1] = { role = "user", content = e[1] }
        messages[#messages + 1] = { role = "assistant", content = e[2] }
    end
    messages[#messages + 1] = { role = "user", content = sentence }
    return { messages = messages, grammar = QuiSentence.grammar(names, snapshots), temperature = 0, max_tokens = 120, stream = false }
end

-- A name the small model can guess from the id needs no title.
local function compactName(n)
    local function key(s) return (tostring(s):lower():gsub("[%s%p]+", "")) end
    return key(n.id) == key(n.title) and n.id or n.id .. "=" .. n.title
end

--- The short request for our own small model, which was taught exactly this form (tools/commandModel/generate.py: prompt).
-- It needs no explanation of the commands and no examples; read() checks its answer like any other.
function QuiSentence.compact(sentence, qui)
    sentence = sentence:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if sentence == "" then return nil, "no sentence" end
    if #sentence > QuiSentence.MAX_SENTENCE then return nil, "the sentence is too long" end
    local names, snapshots = QuiSentence.names(qui)
    local grammar = QuiSentence.grammar(names, snapshots)
    table.sort(names, function(a, b) return a.id < b.id end)
    local apps, lists = {}, {}
    for _, n in ipairs(names) do
        if n.list then
            lists[#lists + 1] = ("%s=%s (%d)"):format(n.id, n.title, #qui:lines(n.id))
        else
            apps[#apps + 1] = compactName(n)
        end
    end
    local prompt = ("apps: %s\nlists: %s\nsnapshots: %s\nsay: %s"):format(table.concat(apps, ", "),
        table.concat(lists, ", "), table.concat(snapshots, ", "), sentence)
    return { messages = { { role = "user", content = prompt } }, grammar = grammar,
        temperature = 0, max_tokens = 120, stream = false }
end

--- The commands as shown to the person: a line that goes out of a list is shown with its text.
function QuiSentence.explain(lines, qui)
    local out = {}
    for i, line in ipairs(lines) do
        local list, n = line:match("^delta (%S+) %- (%d+)$")
        local text = list and qui:lines(list)[tonumber(n)]
        out[i] = line .. (text and "   (" .. tostring(text) .. ")" or "")
    end
    return table.concat(out, "\n")
end

return QuiSentence
