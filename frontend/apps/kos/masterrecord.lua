-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The master record: one line for every file that a program of UniOS makes, changes, moves or deletes
(functions/masterRecord.function). Pure Lua; the file system is passed in. Who wrote, and whether it was allowed, is known to
apps/kos/filegate.lua; apps/kos/filewatch.lua brings both together and is what a running UniOS uses.

    local r = MasterRecord.new{ fs =, dir = Q/masterRecord, instance =, clock = fn() -> ms, threshold = bytes, auto = true }
    while r:load() do end                        -- one part of the record per call
    r:note(path, { program =, size =, at = }, "create", "music")     -- new nil: the file is gone
    r:write()                                    -- memory to permanent storage; true, or nil + message
    r:setThreshold(bytes)                        -- at once, also for the parts that are there already

The state is { [path] = { program = who made it, size =, at = time of the last change } }; a line is one change of it, in the
format of apps/kos/qstate.lua, so State(n − 1) = State(n) − 𝛛(n) holds for files too:

    {"phi":7,"by":"fold","cmd":7,"op":"set","path":"/sdcard/Q/a.music","new":{…},"t":…,"did":"create","program":"music"}

did: create, change, move (from = the old path), remove, found (was there, nobody saw who made it).
A change lives in memory first. Changes of one file by one program that are still only in memory become one line.

Files: <dir>/<instance>-<first phi, 12 digits>.record = a ---record header (apps/kos/recordheader.lua) and the lines. Only this
device writes them. A part that would grow over the threshold ends, and the next one begins.
]]
local QState = require("apps/kos/qstate")
local RecordHeader = require("apps/kos/recordheader")

local MasterRecord = {}
MasterRecord.__index = MasterRecord

MasterRecord.THRESHOLDS = { 256 * 1024, 64 * 1024, 1024 * 1024, 4 * 1024 * 1024 } -- the first is the default
local LEAST = 1024

function MasterRecord.new(o)
    local r = setmetatable({}, MasterRecord)
    r.fs, r.dir, r.instance, r.clock = o.fs, o.dir, o.instance, o.clock
    r.threshold = math.max(LEAST, o.threshold or MasterRecord.THRESHOLDS[1])
    r.auto = o.auto ~= false
    r.state, r.phi, r.known = {}, 0, {}
    r.files, r.damaged = 0, 0 -- how many files are in the state; how many lines could not be read
    r.parts = {}   -- { { file =, from =, size =, lines = } }, oldest first
    r.memory = {}  -- lines not on permanent storage yet, as changes
    r.latest = {}  -- path -> its line in memory
    r.bytes = 0    -- how much memory will take on storage
    return r
end

local function name(self, from) return ("%s-%012d.record"):format(self.instance, from) end

local function head(self, from)
    return RecordHeader.assemble({ type = "masterRecord", instance = self.instance, from = from }, "")
end

local function apply(self, rec)
    local had, has = self.state[rec.path] ~= nil, rec.new ~= nil
    self.state[rec.path] = rec.new
    if has and not had then self.files = self.files + 1 elseif had and not has then self.files = self.files - 1 end
end

--- Reads the next part. True while there is more to read.
-- The parts that are still to be read, the oldest first.
local function todo(self)
    if not self.todo then
        self.todo = {}
        for _, f in ipairs(self.fs.list(self.dir) or {}) do
            local by, from = f:match("^(.*)%-(%d+)%.record$")
            if by == self.instance then self.todo[#self.todo + 1] = { file = f, from = tonumber(from) } end
        end
        table.sort(self.todo, function(a, b) return a.from < b.from end)
    end
    return self.todo
end

-- pure: the text of a part -> { recs, bad, size, open }
local function parse(text)
    local _header, body = RecordHeader.split(text)
    -- after a power cut the last line can lack its end; the next line must not be glued to it
    local open = #body > 0 and body:sub(-1) ~= "\n"
    local recs, _used, bad = QState.readFrom(open and body .. "\n" or body, 0)
    return { recs = recs, bad = bad, size = #text, open = open }
end

--- The long half of reading, for a thread of its own (apps/kos/calc.lua): all files one after the other. A missing one is empty.
function MasterRecord.readAll(paths, progress)
    local out = {}
    for i, path in ipairs(paths) do
        progress(i - 1, #paths)
        local f = io.open(path, "rb")
        out[i] = parse(f and f:read("*a") or "")
        if f then f:close() end
    end
    return out
end

--- Which files readAll has to read for this record.
function MasterRecord:toRead()
    local out = {}
    for i, part in ipairs(todo(self)) do out[i] = self.dir .. "/" .. part.file end
    return out
end

--- read: one part as readAll gave it; without it the part is read here.
function MasterRecord:load(read)
    local part = table.remove(todo(self), 1)
    if part then
        read = read or parse(self.fs.read(self.dir .. "/" .. part.file) or "")
        part.open, part.size, part.lines = read.open, read.size, #read.recs
        self.damaged = self.damaged + read.bad
        for _, rec in ipairs(read.recs) do
            if not self.known[rec.phi] then -- twice when splitting a part was cut short
                self.known[rec.phi] = true
                self.phi = math.max(self.phi, rec.phi)
                apply(self, rec)
            end
        end
        self.parts[#self.parts + 1] = part
    end
    self.loaded = #self.todo == 0
    if self.loaded then self.known = {} end
    return not self.loaded
end

local function line(rec) return QState.line(rec) .. "\n" end

--- One change. labels: more fields for the line (from =, …). Returns the line's change, or nil when nothing changed.
-- sure: it was written, even when size and time are the same as before.
function MasterRecord:note(path, new, did, program, labels, sure)
    assert(self.loaded, "read the record first")
    local old = self.state[path]
    if old == nil and new == nil then return nil end
    if not sure and old and new and old.size == new.size and old.at == new.at and did ~= "move" then return nil end
    local last = self.latest[path]
    local rec
    if last and new and did == "change" and last.program == program and last.new then
        rec = last -- still only in memory: the sum of both changes
        self.bytes = self.bytes - rec._size
        rec.new, rec.t = new, math.floor(self.clock())
    else
        self.phi = self.phi + 1
        rec = { phi = self.phi, by = self.instance, cmd = self.phi, op = "set", path = path, old = old, new = new,
            t = math.floor(self.clock()), did = did, program = program }
        for k, v in pairs(labels or {}) do rec[k] = v end
        self.memory[#self.memory + 1] = rec
        self.latest[path] = rec
    end
    rec._size = #line(rec)
    self.bytes = self.bytes + rec._size
    apply(self, rec)
    return rec
end

--- Has memory passed the threshold? Then it is time to write, or to offer it.
function MasterRecord:full() return self.bytes > self.threshold end

--- How the lines fall into parts: { { from =, text =, lines = } }; room = what the part before can still take.
local function split(self, lines, room)
    local out = {}
    for _, l in ipairs(lines) do
        local part = out[#out]
        if not part and room >= #l.text then
            part = { onto = true, text = {}, size = 0 }
            out[1] = part
            part.left = room
        end
        if not part or part.size + #l.text > part.left then
            part = { from = l.phi, text = {}, size = 0, left = math.max(0, self.threshold - #head(self, l.phi)) }
            out[#out + 1] = part
        end
        part.text[#part.text + 1] = l.text
        part.size = part.size + #l.text
    end
    return out
end

--- How many parts memory alone would make now.
function MasterRecord:partsInMemory()
    if #self.memory == 0 then return 0 end
    return math.max(1, math.ceil(self.bytes / self.threshold))
end

--- Memory to permanent storage. Nothing is lost when it fails: it stays in memory.
function MasterRecord:write()
    if #self.memory == 0 then return true end
    self.fs.mkdir(self.dir)
    local last, lines = self.parts[#self.parts], {}
    for i, rec in ipairs(self.memory) do lines[i] = { phi = rec.phi, text = line(rec) } end
    local room = last and self.threshold - last.size - (last.open and 1 or 0) or 0
    local done = 0
    local problem
    for _, part in ipairs(split(self, lines, room)) do
        local text = table.concat(part.text)
        if part.onto then
            if last.open then text = "\n" .. text end
            local ok, err = self.fs.append(self.dir .. "/" .. last.file, text)
            if not ok then problem = err or "it can't be written" break end
            last.open = nil
        else
            last = { file = name(self, part.from), from = part.from, size = 0, lines = 0 }
            text = head(self, part.from) .. text
            local ok, err = self.fs.write(self.dir .. "/" .. last.file, text)
            if not ok then problem = err or "it can't be written" break end
            self.parts[#self.parts + 1] = last
        end
        last.size, last.lines = last.size + #text, last.lines + #part.text
        done = done + #part.text
    end
    local rest = {}
    self.latest, self.bytes = {}, 0
    for i = done + 1, #self.memory do
        local rec = self.memory[i]
        rest[#rest + 1] = rec
        self.latest[rec.path], self.bytes = rec, self.bytes + rec._size
    end
    self.memory = rest
    if problem then return nil, problem end
    return true
end

--- A new threshold, live. Parts on storage that are larger than it are split; smaller ones stay as they are.
-- The later pieces are written first, so a power cut in between leaves lines twice, never none.
function MasterRecord:setThreshold(bytes)
    self.threshold = math.max(LEAST, bytes)
    local parts = {}
    for _, part in ipairs(self.parts) do
        parts[#parts + 1] = part
        if part.size > self.threshold and part.lines > 1 then
            local _header, body = RecordHeader.split(self.fs.read(self.dir .. "/" .. part.file) or "")
            local lines = {}
            for l in body:gmatch("[^\n]+") do
                local rec = QState.parseLine(l)
                -- a damaged line stays with the one before it
                if rec or #lines == 0 then lines[#lines + 1] = { phi = rec and rec.phi or part.from, text = l .. "\n" }
                else lines[#lines].text = lines[#lines].text .. l .. "\n" end
            end
            local pieces, new, ok = split(self, lines, 0), {}, true
            for i = #pieces, 1, -1 do
                local p = pieces[i]
                local text = head(self, p.from) .. table.concat(p.text)
                ok = ok and #pieces > 1 and self.fs.write(self.dir .. "/" .. name(self, p.from), text)
                new[i] = { file = name(self, p.from), from = p.from, size = #text, lines = #p.text }
            end
            if ok then
                parts[#parts] = nil
                for _, p in ipairs(new) do parts[#parts + 1] = p end
            end
        end
    end
    self.parts = parts
end

--- The newest changes first, at most n: memory, then the last part on storage.
function MasterRecord:recent(n)
    local out = {}
    for i = #self.memory, 1, -1 do
        if #out == n then return out end
        out[#out + 1] = self.memory[i]
    end
    for k = #self.parts, 1, -1 do
        local _header, body = RecordHeader.split(self.fs.read(self.dir .. "/" .. self.parts[k].file) or "")
        local recs = QState.readFrom(body, 0)
        for i = #recs, 1, -1 do
            if #out == n then return out end
            out[#out + 1] = recs[i]
        end
    end
    return out
end

return MasterRecord
