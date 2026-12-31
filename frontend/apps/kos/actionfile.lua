-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
`.action`: what an LLM (or a person) did, step by step (stated by Masih, 2026-12-19).

"Went back two Q's, then typed this, then waited, the output was this."
Every thing the OS's LLM does from now on is written as an action.

  * A `.action` file is JSON lines: a header, then one step per line:
        {"type":"action","title":"rebuild tip calculator","thread":"main","chat":"<ref>"}
        {"n":1,"do":"go","address":"....Apps","from":"Q.Notes.Old","to":"Q.Apps"}
        {"n":2,"do":"type","text":"…"}
        {"n":3,"do":"wait","seconds":2}
        {"n":4,"do":"output","value":"…"}
        {"n":5,"do":"stop","trail":"…"}
  * A `.chat` resolves into several `.action`s: one per command (a turn and its reply).
  * Actions combine (merged by time) and replay: the steps are the differences
    𝛛(Φ), replaying them from the initial state integrates them back into the state.
  * Threads, like git: a main thread, branches from a step of their origin, and
    every branch merges back into its own origin. `graph()` draws the tree.
  * One thought = one file: its name is the command's title, its content the
    chat that made the command.
]]

local DotPath = require("apps/kos/dotpath")

local Action = {}
Action.__index = Action

---------------------------------------------------------------- tiny JSON (flat values)
local function jsonString(s)
    s = tostring(s):gsub('[%c"\\]', function(c)
        local map = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
        return map[c] or string.format("\\u%04x", c:byte())
    end)
    return '"' .. s .. '"'
end

local ORDER = { "type", "n", "t", "do", "title", "thread", "parent", "chat", "address", "from", "to",
                "selected", "text", "seconds", "value", "trail", "kind", "content" }

local function encode(t)
    local parts, seen = {}, {}
    local function put(k, v)
        if v == nil then return end
        local val = type(v) == "number" and tostring(v) or type(v) == "boolean" and tostring(v) or jsonString(v)
        parts[#parts + 1] = jsonString(k) .. ":" .. val
        seen[k] = true
    end
    for _, k in ipairs(ORDER) do put(k, t[k]) end
    local rest = {}
    for k in pairs(t) do if not seen[k] then rest[#rest + 1] = k end end
    table.sort(rest)
    for _, k in ipairs(rest) do put(k, t[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function decode(line)
    local t = {}
    local i, n = 1, #line
    local function skip() while i <= n and line:sub(i, i):match("[%s,{}:]") do i = i + 1 end end
    local function readString()
        i = i + 1
        local out = {}
        while i <= n do
            local c = line:sub(i, i)
            if c == "\\" then
                local e = line:sub(i + 1, i + 1)
                local map = { n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
                if e == "u" then
                    out[#out + 1] = string.char(tonumber(line:sub(i + 2, i + 5), 16) % 256)
                    i = i + 6
                else
                    out[#out + 1] = map[e] or e
                    i = i + 2
                end
            elseif c == '"' then
                i = i + 1
                return table.concat(out)
            else
                out[#out + 1] = c
                i = i + 1
            end
        end
        return table.concat(out)
    end
    while true do
        skip()
        if i > n or line:sub(i, i) ~= '"' then break end
        local key = readString()
        skip()
        local value
        if line:sub(i, i) == '"' then
            value = readString()
        else
            local raw = line:match("^[^,}]+", i)
            i = i + #raw
            raw = raw:gsub("%s+$", "")
            value = (raw == "true") or (raw ~= "false" and (tonumber(raw) or raw))
            if raw == "false" then value = false end
        end
        t[key] = value
    end
    return t
end
Action._encode, Action._decode = encode, decode

---------------------------------------------------------------- one action file
function Action.new(header)
    local h = { type = "action" }
    for k, v in pairs(header or {}) do h[k] = v end
    return setmetatable({ header = h, steps = {} }, Action)
end

function Action:add(step)
    local s = { n = #self.steps + 1 }
    for k, v in pairs(step) do s[k] = v end
    self.steps[#self.steps + 1] = s
    return s
end

function Action:serialize()
    local lines = { encode(self.header) }
    for _, s in ipairs(self.steps) do lines[#lines + 1] = encode(s) end
    return table.concat(lines, "\n") .. "\n"
end

function Action.parse(text)
    local a
    for line in tostring(text or ""):gmatch("[^\n]+") do
        local t = decode(line)
        if not a then
            a = Action.new(t)
        else
            a.steps[#a.steps + 1] = t
        end
    end
    return a
end

--- File name for a thought: its order key, then the command's title in camelCase (no underscores).
function Action.fileName(order, title)
    local words = {}
    for w in tostring(title or "action"):gmatch("[%w]+") do words[#words + 1] = w:lower() end
    for i = 2, #words do words[i] = words[i]:sub(1, 1):upper() .. words[i]:sub(2) end
    local name = table.concat(words)
    if name == "" then name = "action" end
    return tostring(order) .. "." .. name:sub(1, 60) .. ".action"
end

--- Replays the cursor steps (go / stop) from the initial state: the state is the sum of the steps.
function Action:replayCursor(default)
    local c = DotPath.cursor(default)
    for _, s in ipairs(self.steps) do
        if s["do"] == "go" and s.address then c:go(s.address) end
    end
    return c
end

--- Several actions into one, merged by time (steps without a time keep their order).
function Action.combine(actions, header)
    local all, k = {}, 0
    for ai, a in ipairs(actions) do
        for si, s in ipairs(a.steps) do
            k = k + 1
            all[#all + 1] = { step = s, t = tonumber(s.t), key = k, source = a.header.title or tostring(ai) }
        end
    end
    table.sort(all, function(x, y)
        if x.t and y.t and x.t ~= y.t then return x.t < y.t end
        return x.key < y.key
    end)
    local out = Action.new(header or { title = "combined" })
    for _, e in ipairs(all) do
        local s = {}
        for kk, v in pairs(e.step) do s[kk] = v end
        s.n, s.fromAction = nil, e.source
        out:add(s)
    end
    return out
end

---------------------------------------------------------------- .chat → actions
local SPEAKERS = {
    user = { "user", "h", "human", "you", "me", "masih" },
    reply = { "assistant", "a", "claude", "chatgpt", "gemini", "ai", "model" },
}

local function speakerOf(line)
    local name = line:match("^%s*([%w ]+)%s*:")
    if not name then return nil end
    name = name:lower():gsub("%s+", "")
    for role, list in pairs(SPEAKERS) do
        for _, s in ipairs(list) do if name == s then return role end end
    end
end

--- Splits a chat into turns, then makes one action per command (a user turn + the reply to it).
-- Each action's title is the command's first line; its content is the part of the chat that made it.
function Action.fromChat(chat_text, chat_ref)
    local turns, current = {}, nil
    for line in (tostring(chat_text or "") .. "\n"):gmatch("(.-)\n") do
        local role = speakerOf(line)
        if role then
            current = { role = role, lines = { (line:gsub("^%s*[%w ]+%s*:%s*", "", 1)) } }
            turns[#turns + 1] = current
        elseif current then
            current.lines[#current.lines + 1] = line
        end
    end
    local actions = {}
    for i, turn in ipairs(turns) do
        if turn.role == "user" then
            local text = table.concat(turn.lines, "\n"):gsub("%s+$", "")
            local title = text:match("[^\n]+") or "command"
            local a = Action.new{ title = title:sub(1, 80), chat = chat_ref, turn = i }
            a:add{ ["do"] = "type", text = text }
            local reply = turns[i + 1]
            if reply and reply.role == "reply" then
                a:add{ ["do"] = "output", value = (table.concat(reply.lines, "\n"):gsub("%s+$", "")) }
            end
            actions[#actions + 1] = a
        end
    end
    return actions
end

---------------------------------------------------------------- threads (like git)
local Threads = {}
Threads.__index = Threads
Action.Threads = Threads

function Threads.new()
    local self = setmetatable({ list = {}, events = {} }, Threads)
    self.list.main = { name = "main", steps = 0, open = true }
    return self
end

function Threads:step(name, title, content)
    local th = assert(self.list[name], "no thread " .. tostring(name))
    assert(th.open, "thread " .. name .. " was merged already")
    th.steps = th.steps + 1
    self.events[#self.events + 1] = { kind = "step", thread = name, title = title, n = th.steps, content = content }
    return th.steps
end

--- A branch starts from its origin's latest step.
function Threads:branch(origin, name, title)
    local parent = assert(self.list[origin], "no thread " .. tostring(origin))
    assert(not self.list[name], "thread exists: " .. name)
    self.list[name] = { name = name, parent = origin, fromStep = parent.steps, steps = 0, open = true }
    self.events[#self.events + 1] = { kind = "branch", thread = name, parent = origin, title = title }
    return self.list[name]
end

--- Every branch goes back to its own origin, never somewhere else.
function Threads:merge(name, title)
    local th = assert(self.list[name], "no thread " .. tostring(name))
    assert(th.parent, "main is not merged into anything")
    assert(th.open, "already merged")
    for _, other in pairs(self.list) do
        assert(not (other.parent == name and other.open), "merge " .. tostring(other.name) .. " into " .. name .. " first")
    end
    th.open = false
    self.events[#self.events + 1] = { kind = "merge", thread = name, parent = th.parent, title = title }
end

--- The thread events as JSON lines (Q/threads/<name>.threads.jsonl), the input of
-- tools/corridor/threadsToGit.py, which turns them into a real git history so
-- IntelliJ's own Git log shows the threads of thought.
function Threads:serialize()
    local lines = {}
    for i, e in ipairs(self.events) do
        lines[#lines + 1] = encode{ n = i, kind = e.kind, thread = e.thread, parent = e.parent,
                                   title = e.title, content = e.content }
    end
    return table.concat(lines, "\n") .. "\n"
end

--- The tree as text, newest at the bottom, one column per open thread (like `git log --graph`).
function Threads:graph()
    local columns, lines = { "main" }, {}
    local function col(name) for i, c in ipairs(columns) do if c == name then return i end end end
    local function row(mark_at, mark, text)
        local cells = {}
        for i = 1, #columns do cells[i] = (i == mark_at) and mark or "|" end
        lines[#lines + 1] = table.concat(cells, " ") .. "  " .. text
    end
    for _, e in ipairs(self.events) do
        if e.kind == "step" then
            row(col(e.thread), "*", string.format("%s #%d %s", e.thread, e.n, e.title or ""))
        elseif e.kind == "branch" then
            columns[#columns + 1] = e.thread
            row(#columns, "\\", string.format("%s branches from %s", e.thread, e.parent))
        elseif e.kind == "merge" then
            local at = col(e.thread)
            row(at, "/", string.format("%s merges back into %s%s", e.thread, e.parent, e.title and (": " .. e.title) or ""))
            table.remove(columns, at)
        end
    end
    return table.concat(lines, "\n")
end

return Action
