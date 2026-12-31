-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
QState: one active state, saved only as its changes. Pure Lua (5.1-5.4, LuaJIT); the file
system is passed in, so KOReader, a PC script and the tests run the same code.
Spec and design: doc/qui.md.

    State(n) = State(n − 1) + 𝛛(n)          State(n − 1) = State(n) − 𝛛(n)

A change stores the old value beside the new one, which is what makes the minus possible.

Files:  Q/.q/state/<stream>/<instance>.jsonl    one JSON object per line, append-only

    {"phi":7,"by":"fold","cmd":6,"op":"set","path":"panel.notes.open","old":false,"new":true,"t":1766246400000}
    {"phi":8,"by":"fold","cmd":8,"op":"splice","path":"speech.words","at":3,"old":["cat"],"new":["dog"]}
    {"phi":9,"by":"fold","cmd":9,"op":"start"}                        a new, empty state begins
    {"phi":10,"by":"fold","cmd":10,"op":"mark","path":"0000","new":{"fold":9}}      a snapshot

  phi   the order. One more than the largest phi this device has seen (a Lamport counter), so an
        effect is always after its cause without comparing clocks. Equal phi: ordered by instance.
  by    the instance that wrote the line. Each instance writes only its own file, so no transport
        can make a conflict; the state is the sum of all files in (phi, by) order, the same on
        every device whatever order the files arrived in.
  cmd   phi of the first change of the same command: undo works on whole commands.
  old   absent = the path did not exist. new absent = the path is removed.
  at    splice only: 0-based place in the list; old is what is taken out, new what is put in.
  t     wall clock in ms, a label only, never used for order.
  Any other field is a free label: kept, returned, ignored here.

A snapshot is a place in the log (the last phi seen per instance), not a copy.
Undo appends the opposite change; nothing is ever edited or removed.
]]

local QState = {}
QState.__index = QState

QState.FIELDS = { "phi", "by", "cmd", "op", "path", "at", "old", "new", "t" }
local OPS = { set = true, splice = true, start = true, mark = true }
local RESERVED = {}
for _, k in ipairs(QState.FIELDS) do RESERVED[k] = true end

---------------------------------------------------------------- JSON (values: string, number, boolean, list, map)

local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function str(s)
    return '"' .. s:gsub('[%c"\\]', function(c) return ESC[c] or string.format("\\u%04x", c:byte()) end) .. '"'
end

--- Equal values always give equal text (map keys sorted; an empty table is []).
local function encode(v, depth)
    depth = depth or 0
    if depth > 40 then error("value is nested too deeply") end
    local t = type(v)
    if t == "string" then return str(v) end
    if t == "boolean" then return tostring(v) end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then error("not a finite number") end
        if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%.0f", v) end
        return string.format("%.17g", v)
    end
    if t ~= "table" then error("cannot save a " .. t) end
    local count = 0
    for _ in pairs(v) do count = count + 1 end
    local out = {}
    if count == #v then
        for i, item in ipairs(v) do out[i] = encode(item, depth + 1) end
        return "[" .. table.concat(out, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do
        if type(k) ~= "string" then error("a map needs text keys") end
        keys[#keys + 1] = k
    end
    table.sort(keys)
    for i, k in ipairs(keys) do out[i] = str(k) .. ":" .. encode(v[k], depth + 1) end
    return "{" .. table.concat(out, ",") .. "}"
end
QState.encode = encode

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

local UNESC = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }

--- Reads one JSON value. It is data only: nothing from a synced file is ever executed.
-- Returns value, or nil + message.
function QState.decode(s)
    local i = 1
    local value
    local function fail(m) error({ json = m .. " at " .. i }) end
    local function skip() i = s:find("[^ \t\r\n]", i) or #s + 1 end
    local function text()
        i = i + 1
        local out = {}
        while true do
            local j = s:find('[%c"\\]', i)
            if not j then fail("open string") end
            out[#out + 1] = s:sub(i, j - 1)
            local c = s:sub(j, j)
            i = j + 1
            if c == '"' then return table.concat(out) end
            if c ~= "\\" then fail("control character") end
            local e = s:sub(i, i)
            if e == "u" then
                local n = tonumber(s:match("^%x%x%x%x", i + 1) or fail("bad \\u"), 16)
                i = i + 5
                local low = n >= 0xD800 and n < 0xDC00 and s:match("^\\u([dD][c-fC-F]%x%x)", i)
                if low then
                    n = 0x10000 + (n - 0xD800) * 1024 + tonumber(low, 16) - 0xDC00
                    i = i + 6
                end
                out[#out + 1] = utf8char(n)
            else
                out[#out + 1] = UNESC[e] or fail("bad escape")
                i = i + 1
            end
        end
    end
    function value(depth)
        if depth > 40 then fail("too deep") end
        skip()
        local c = s:sub(i, i)
        if c == '"' then return text() end
        if c == "{" or c == "[" then
            local map, out = c == "{", {}
            local close = map and "}" or "]"
            i = i + 1
            skip()
            if s:sub(i, i) == close then i = i + 1 return out end
            while true do
                local k = #out + 1
                if map then
                    skip()
                    if s:sub(i, i) ~= '"' then fail("key expected") end
                    k = text()
                    skip()
                    if s:sub(i, i) ~= ":" then fail("':' expected") end
                    i = i + 1
                end
                local v = value(depth + 1)
                if v == nil and not map then fail("null in a list") end
                out[k] = v
                skip()
                local d = s:sub(i, i)
                i = i + 1
                if d == close then return out end
                if d ~= "," then fail("',' expected") end
            end
        end
        for word, v in pairs({ ["true"] = true, ["false"] = false }) do
            if s:sub(i, i + #word - 1) == word then i = i + #word return v end
        end
        if s:sub(i, i + 3) == "null" then i = i + 4 return nil end
        local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
        local n = num and tonumber(num)
        if not n or n == math.huge or n == -math.huge then fail("value expected") end
        i = i + #num
        return n
    end
    local ok, res = pcall(function()
        local v = value(0)
        skip()
        if i <= #s then fail("text after the value") end
        return v
    end)
    if ok then return res end
    return nil, type(res) == "table" and res.json or tostring(res)
end

---------------------------------------------------------------- lines

--- One change as one line (without the newline).
function QState.line(rec)
    local out, labels = {}, {}
    for _, k in ipairs(QState.FIELDS) do
        if rec[k] ~= nil then out[#out + 1] = str(k) .. ":" .. encode(rec[k]) end
    end
    for k in pairs(rec) do
        if type(k) == "string" and not RESERVED[k] and k:sub(1, 1) ~= "_" then labels[#labels + 1] = k end
    end
    table.sort(labels)
    for _, k in ipairs(labels) do out[#out + 1] = str(k) .. ":" .. encode(rec[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

local function whole(n) return type(n) == "number" and n >= 0 and n == math.floor(n) and n < 2 ^ 53 end

--- Reads one line. Returns the change, or nil when it is damaged or of an unknown kind.
function QState.parseLine(s)
    local r = QState.decode(s)
    if type(r) ~= "table" or not whole(r.phi) or type(r.by) ~= "string" or not OPS[r.op] then return nil end
    for k in pairs(r) do if type(k) ~= "string" or k:sub(1, 1) == "_" then return nil end end
    if r.cmd == nil then r.cmd = r.phi end
    if not whole(r.cmd) then return nil end
    if r.op ~= "start" and (type(r.path) ~= "string" or r.path == "") then return nil end
    if r.op == "splice" and not (whole(r.at) and type(r.old) == "table" and type(r.new) == "table") then return nil end
    if r.op == "mark" and type(r.new) ~= "table" then return nil end
    return r
end

--- Changes in `text` from byte `offset` (0-based) on. Returns changes, next offset, damaged lines.
-- A last line without its newline is still being written, so it is left for the next call.
function QState.readFrom(text, offset)
    local out, bad, pos = {}, 0, (offset or 0) + 1
    while true do
        local nl = text:find("\n", pos, true)
        if not nl then return out, pos - 1, bad end
        local l = text:sub(pos, nl - 1)
        pos = nl + 1
        if l:find("%S") then
            local r = QState.parseLine(l)
            if r then out[#out + 1] = r else bad = bad + 1 end
        end
    end
end

---------------------------------------------------------------- the state

function QState.new()
    return setmetatable({ state = {}, hist = {}, phi = 0, seen = {}, known = {} }, QState)
end

local function before(a, b)
    if a.phi ~= b.phi then return a.phi < b.phi end
    return a.by < b.by
end

-- Values in the state are never changed in place, only replaced; so a saved old value stays true.
local function splice(list, at, remove, put)
    local out, gone = {}, {}
    list = type(list) == "table" and list or {}
    at = math.min(at, #list)
    for i = 1, at do out[i] = list[i] end
    for i = at + 1, math.min(at + remove, #list) do gone[#gone + 1] = list[i] end
    for _, v in ipairs(put) do out[#out + 1] = v end
    for i = at + #gone + 1, #list do out[#out + 1] = list[i] end
    return out, gone
end

-- State + 𝛛. What was really there is remembered (_old): with two writers it can differ from rec.old.
local function plus(self, rec)
    if rec.op == "set" then
        rec._old = self.state[rec.path]
        self.state[rec.path] = rec.new
    elseif rec.op == "splice" then
        rec._old = self.state[rec.path]
        self.state[rec.path] = splice(rec._old, rec.at, #rec.old, rec.new)
    elseif rec.op == "start" then
        rec._old = self.state
        self.state = {}
    end
end

-- State − 𝛛
local function minus(self, rec)
    if rec.op == "start" then
        self.state = rec._old
    elseif rec.op ~= "mark" then
        self.state[rec.path] = rec._old
    end
    rec._old = nil
end

--- Adds one change at its place in the order. A late change from another device is put in by
-- stepping back, adding it and stepping forward again. Returns false if it was already known.
function QState:add(rec)
    local id = string.format("%.0f/", rec.phi) .. rec.by
    if self.known[id] then return false end
    self.known[id] = true
    local n = #self.hist
    local k = n
    while k > 0 and before(rec, self.hist[k]) do
        minus(self, self.hist[k])
        k = k - 1
    end
    table.insert(self.hist, k + 1, rec)
    for i = k + 1, n + 1 do plus(self, self.hist[i]) end
    self.phi = math.max(self.phi, rec.phi)
    self.seen[rec.by] = math.max(self.seen[rec.by] or 0, rec.phi)
    return true
end

function QState:get(path) return self.state[path] end

--- Paths below `prefix` ("panel.notes" gives "panel.notes.open", ...), sorted.
function QState:paths(prefix)
    local out = {}
    for p in pairs(self.state) do
        if not prefix or p:sub(1, #prefix + 1) == prefix .. "." then out[#out + 1] = p end
    end
    table.sort(out)
    return out
end

--- The state as it was after the first n changes. The live state is not touched.
function QState:at(n)
    local s = { state = {} }
    for i = 1, math.min(n, #self.hist) do
        local r = self.hist[i]
        plus(s, { op = r.op, path = r.path, at = r.at, old = r.old, new = r.new })
    end
    return s.state
end

--- The state a device had seen: seen = { [instance] = phi }.
function QState:atSeen(seen)
    local s = { state = {} }
    for _, r in ipairs(self.hist) do
        if seen[r.by] and r.phi <= seen[r.by] then
            plus(s, { op = r.op, path = r.path, at = r.at, old = r.old, new = r.new })
        end
    end
    return s.state
end

--- The changes that turn state `from` into state `to`.
function QState.diff(from, to)
    local paths, out = {}, {}
    for p in pairs(from) do paths[p] = true end
    for p in pairs(to) do paths[p] = true end
    for p in pairs(paths) do
        local a, b = from[p], to[p]
        if (a == nil) ~= (b == nil) or (a ~= nil and encode(a) ~= encode(b)) then
            out[#out + 1] = { op = "set", path = p, new = b }
        end
    end
    table.sort(out, function(x, y) return x.path < y.path end)
    return out
end

--- Snapshots, oldest first.
function QState:marks()
    local out = {}
    for _, r in ipairs(self.hist) do if r.op == "mark" then out[#out + 1] = r end end
    return out
end

---------------------------------------------------------------- one device's store

--[[--
Opens a stream. fs: { read(path, offset) -> text from byte offset on, append(path, text), mkdir(path), list(dir) -> names, size(path) }.
opts: { dir = <Q>/.q/state/<stream>, instance = , clock = function() -> ms (optional) }
]]
function QState.open(fs, opts)
    if not tostring(opts.instance):match("^[%w%.%-_]+$") then error("instance: letters, digits, . - _ only") end
    local st = QState.new()
    st.fs, st.dir, st.instance, st.clock = fs, opts.dir, opts.instance, opts.clock
    st.file = opts.dir .. "/" .. opts.instance .. ".jsonl"
    st.offsets, st.damaged = {}, 0
    st:refresh()
    return st
end

--- Reads what was added to any file of the stream since the last call. Returns the new changes.
function QState:refresh()
    local fresh = {}
    for _, name in ipairs(self.fs.list(self.dir) or {}) do
        if name:match("%.jsonl$") then
            local path = self.dir .. "/" .. name
            local size, from = self.fs.size(path) or 0, self.offsets[name] or 0
            if size < from then from = 0 end -- an older copy came back; known changes are skipped
            if size > from then
                local recs, used, bad = QState.readFrom(self.fs.read(path, from) or "", 0)
                self.offsets[name] = from + used
                self.damaged = self.damaged + bad
                for _, r in ipairs(recs) do
                    if self:add(r) then fresh[#fresh + 1] = r end
                end
            end
        end
    end
    return fresh
end

--[[--
Writes one command. changes: list of
    { op = "set", path =, new = }     { op = "splice", path =, at =, remove = n, new = {…} }
    { op = "start" }                  { op = "mark", path = name }
labels: free fields put on every line of the command. Changes that change nothing are left out.
The whole command is one append. Returns the written changes (empty if there was nothing to do).
]]
function QState:commit(changes, labels)
    self.fs.mkdir(self.dir)
    self:refresh()
    -- After a power cut the last line can lack its end: close it, so it is read (if whole) or skipped
    -- (if cut short) before the next phi is chosen.
    if (self.fs.size(self.file) or 0) > (self.offsets[self.instance .. ".jsonl"] or 0) then
        self.fs.append(self.file, "\n")
        self:refresh()
    end
    for k in pairs(labels or {}) do
        if RESERVED[k] or k:sub(1, 1) == "_" then error("reserved field: " .. k) end
    end
    local recs, lines, first = {}, {}, self.phi + 1
    local s = { state = setmetatable({}, { __index = self.state }) } -- this command, not yet written
    local removed = {}
    local function now(p)
        if removed[p] then return nil end
        return s.state[p]
    end
    for _, c in ipairs(changes) do
        local r = { phi = first + #recs, by = self.instance, cmd = first, op = c.op, path = c.path }
        local keep = true
        if c.op ~= "start" and (type(c.path) ~= "string" or c.path == "" or c.path:find("%c")) then
            error("bad path")
        end
        if c.op == "set" then
            r.old, r.new = now(c.path), c.new
            keep = (r.old == nil) ~= (r.new == nil) or (r.old ~= nil and encode(r.old) ~= encode(r.new))
            removed[c.path], s.state[c.path] = c.new == nil or nil, c.new
        elseif c.op == "splice" then
            local list = now(c.path)
            local size = type(list) == "table" and #list or 0
            r.at, r.new = math.max(0, math.min(c.at or size, size)), c.new or {}
            s.state[c.path], r.old = splice(list, r.at, c.remove or 0, r.new)
            removed[c.path] = nil
            keep = encode(r.old) ~= encode(r.new)
        elseif c.op == "start" then
            if #changes > 1 and c ~= changes[1] then error("start must come first") end
            s.state = {}
        elseif c.op == "mark" then
            r.new = {}
            for by, phi in pairs(self.seen) do r.new[by] = phi end
            if #recs > 0 then r.new[self.instance] = r.phi - 1 end
        else
            error("unknown op: " .. tostring(c.op))
        end
        if keep then
            r.t = self.clock and math.floor(self.clock()) or nil
            for k, v in pairs(labels or {}) do r[k] = v end
            recs[#recs + 1] = r
            lines[#lines + 1] = QState.line(r) .. "\n"
        end
    end
    if #recs == 0 then return recs end
    self.fs.append(self.file, table.concat(lines))
    self:refresh()
    return recs
end

-- Commands of this store, oldest first: { { cmd, by, recs, undoes = "cmd/by" } }.
local function commands(self)
    local out, by_id = {}, {}
    for _, r in ipairs(self.hist) do
        local id = string.format("%.0f/", r.cmd) .. r.by
        local g = by_id[id]
        if not g then
            g = { id = id, cmd = r.cmd, by = r.by, recs = {}, undoes = type(r.undoes) == "string" and r.undoes or nil }
            by_id[id] = g
            out[#out + 1] = g
        end
        g.recs[#g.recs + 1] = r
    end
    return out, by_id
end

--- Is this command undone (by an undo that was not itself undone)?
local function undoneSet(list)
    local undone = {}
    for i = #list, 1, -1 do -- a later undo decides about an earlier one
        local g = list[i]
        if g.undoes and not undone[g.id] then undone[g.undoes] = true end
    end
    return undone
end

--[[--
Undo a command: appends the opposite of its changes. id = "<cmd>/<by>"; without it, the last
command of this device that is not undone yet. Undoing an undo brings the change back.
Refuses when something later changed the same place. Returns the written changes, or nil + message.
]]
function QState:undo(id, labels)
    self:refresh()
    local list, by_id = commands(self)
    local undone = undoneSet(list)
    local g = id and by_id[id]
    if id and not g then return nil, "no such step: " .. id end
    if not g then
        for i = #list, 1, -1 do
            local c = list[i]
            if c.by == self.instance and not c.undoes and not undone[c.id] and c.recs[1].op ~= "mark" then g = c break end
        end
        if not g then return nil, "nothing to undo" end
    end
    if undone[g.id] then return nil, "already undone" end
    local before_g, after_g = { state = {} }, nil
    local first, last = g.recs[1], g.recs[#g.recs]
    for _, r in ipairs(self.hist) do
        if r == first then
            before_g.copy = {}
            for p, v in pairs(before_g.state) do before_g.copy[p] = v end
        end
        plus(before_g, { op = r.op, path = r.path, at = r.at, old = r.old, new = r.new })
        if r == last then
            after_g = {}
            for p, v in pairs(before_g.state) do after_g[p] = v end
            break
        end
    end
    -- Only the places this command touched: a change another device made in between stays.
    local own, all = {}, false
    for _, r in ipairs(g.recs) do
        if r.op == "start" then all = true elseif r.path then own[r.path] = true end
    end
    local back = {}
    for _, c in ipairs(QState.diff(after_g, before_g.copy)) do
        if all or own[c.path] then back[#back + 1] = c end
    end
    for _, c in ipairs(back) do
        local a, b = self.state[c.path], after_g[c.path]
        if (a == nil) ~= (b == nil) or (a ~= nil and encode(a) ~= encode(b)) then
            return nil, c.path .. " was changed again after that step; undo the later step first"
        end
    end
    if #back == 0 then return nil, "that step changed nothing" end
    local l = { undoes = g.id }
    for k, v in pairs(labels or {}) do l[k] = v end
    return self:commit(back, l)
end

--- Saves a snapshot: the place in the log, under a name.
function QState:mark(name, labels) return self:commit({ { op = "mark", path = name } }, labels) end

--- Goes back to a snapshot by appending the difference, so the way back is in the log too.
function QState:restore(mark, labels)
    self:refresh()
    return self:commit(QState.diff(self.state, self:atSeen(mark.new)), labels)
end

return QState
