-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
QUI: the script of the UI. Lines of text in, changes of the one active state out.
Pure Lua (5.1-5.4, LuaJIT); windows and the network are passed in as hooks. Design: doc/qui.md.

    QUI panel open <id> [left|right|bottom|float|tile]     show a corridor's panel, by its id
    QUI panel close <id>
    QUI panel new <id> <target> [title]                    name a new corridor
    QUI panel list
    QUI delta <id>                  switch the panel to adding (its sign becomes −), and back
    QUI delta <id> + <text>         add a line of content
    QUI delta <id> - <n>            take line n out
    QUI show <id>
    QUI sync                        read the other devices, write q.0__md, send
    QUI snapshot [note]             name this place in the log
    QUI back                        undo the last command of this device
    QUI back <snapshot>             return to a snapshot
    QUI resume                      open here every panel that is open in the state
    QUI kernel                      does the Rust kernel give the same as Lua on this device's log?

"QUI" at the start may be left out; lines starting with # are comments. There is no command that
runs Lua or a shell: a script from another device or a model can only do what is listed above.

Corridor ids come from q.reference (tab separated: id, target, title; # comments) in every level of
Q, deeper levels last so the active one wins; then from "panel new"; then from the installed apps.
Target: app:<app id>, q:<path inside Q>, or panel (a list kept in the state).

Paths in the state (stream "desktop"):
    corridor.<id>.target  corridor.<id>.title
    panel.<id>.open  panel.<id>.place  panel.<id>.adding  panel.<id>.lines
]]

local QUI = {}
QUI.__index = QUI

QUI.REFERENCE = "q.reference"
QUI.OUTPUT = "q.0__md"
QUI.PLACES = { left = true, right = true, bottom = true, float = true, tile = true }

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

--- An id is one word without a dot (dots separate the parts of a path). Any language.
function QUI.isId(id)
    return type(id) == "string" and id ~= "" and #id <= 64 and not id:find("[%s%c%./\\]")
end

--- A path inside Q: no way out of it.
function QUI.isInsideQ(rel)
    if rel == "" or rel:sub(1, 1) == "/" or rel:find("[%c\\:]") then return false end
    for part in rel:gmatch("[^/]+") do if part == ".." then return false end end
    return true
end

function QUI.isTarget(t)
    if t == "panel" then return true end
    local app, rel = t:match("^app:(.+)$"), t:match("^q:(.+)$")
    if app then return not app:find("[%s%c]") end
    return rel ~= nil and QUI.isInsideQ(rel)
end

--- Reads q.reference text into refs. Later lines win. Returns refs, skipped lines.
function QUI.parseReference(text, refs)
    refs = refs or {}
    local bad = 0
    for l in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
        l = l:gsub("\r$", "")
        if l:find("%S") and not l:match("^%s*#") then
            local id, target, title = l:match("^([^\t]+)\t([^\t]+)\t?([^\t]*)$")
            if id and QUI.isId(id) and QUI.isTarget(target) then
                refs[id] = { target = target, title = title ~= "" and title or nil }
            else
                bad = bad + 1
            end
        end
    end
    return refs, bad
end

--[[--
opts:
    store       QState store (apps/kos/qstate.lua)
    references  function() -> list of q.reference texts, φ0 first
    apps        function() -> { [app id] = title }                     (optional)
    counter     function(names) -> name of the next snapshot           (optional)
    open        function(id, target, title, place) -> true | nil, why  (optional: no screen)
    close       function(id)                                           (optional)
    write       function(text) -> true | nil, why  writes q.0__md in the active level (optional)
    send        function() -> text  starts the transport               (optional)
]]
function QUI.new(opts)
    return setmetatable(opts, QUI)
end

function QUI:corridors()
    local refs = {}
    for _, text in ipairs(self.references and self.references() or {}) do QUI.parseReference(text, refs) end
    for _, p in ipairs(self.store:paths("corridor")) do
        local id = p:match("^corridor%.([^%.]+)%.target$")
        if id then
            refs[id] = { target = self.store:get(p), title = self.store:get("corridor." .. id .. ".title") }
        end
    end
    return refs
end

function QUI:find(id)
    local c = self:corridors()[id]
    if c then return c end
    local title = self.apps and self.apps()[id]
    if title then return { target = "app:" .. id, title = title } end
end

function QUI:lines(id) return self.store:get("panel." .. id .. ".lines") or {} end

--- The sign a panel shows: what the next tap does. Adding → "−", otherwise "+".
function QUI:sign(id) return self.store:get("panel." .. id .. ".adding") and "−" or "+" end

function QUI:openIds()
    local out = {}
    for _, p in ipairs(self.store:paths("panel")) do
        local id = p:match("^panel%.([^%.]+)%.open$")
        if id and self.store:get(p) == true then out[#out + 1] = id end
    end
    return out
end

local function set(path, v) return { op = "set", path = path, new = v } end

--- What is written beside a change: the command, and the sentence it came from with all its commands.
function QUI:labels(say, note)
    return { say = say, note = note, sentence = self.sentence, commands = self.commands }
end

local verbs = {}

function verbs.panel(self, rest, say)
    local what, more = rest:match("^(%S+)%s*(.*)$")
    if what == "list" then
        local refs, ids, out = self:corridors(), {}, {}
        for id in pairs(refs) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            out[#out + 1] = ("%s  %s  %s%s"):format(id, refs[id].target, refs[id].title or "",
                self.store:get("panel." .. id .. ".open") and "  (open)" or "")
        end
        for _, id in ipairs(self:openIds()) do
            if not refs[id] then out[#out + 1] = id .. "  (open)" end
        end
        return #out > 0 and table.concat(out, "\n") or "no panel has a name yet; any app id works too"
    end
    local id, tail = more:match("^(%S+)%s*(.*)$")
    if not id then return nil, "panel open|close|new|list <id>" end
    if not QUI.isId(id) then return nil, "an id is one word without dots or slashes: " .. id end
    if what == "new" then
        local target, title = tail:match("^(%S+)%s*(.*)$")
        target = target or "panel"
        if not QUI.isTarget(target) then return nil, "target must be app:<id>, q:<path in Q> or panel: " .. target end
        local changes = { set("corridor." .. id .. ".target", target) }
        if title and title ~= "" then changes[2] = set("corridor." .. id .. ".title", title) end
        self.store:commit(changes, self:labels(say))
        return "panel " .. id .. " = " .. target
    elseif what == "open" then
        local c = self:find(id)
        if not c then return nil, "no panel " .. id .. " in " .. QUI.REFERENCE .. "; name it with: panel new " .. id .. " panel" end
        local place = tail ~= "" and tail or nil
        if place and not QUI.PLACES[place] then return nil, "place: left, right, bottom, float or tile" end
        place = place or self.store:get("panel." .. id .. ".place")
        if self.open then
            local ok, why = self.open(id, c.target, c.title or id, place)
            if not ok then return nil, why or "could not open " .. id end
        end
        self.store:commit({ set("panel." .. id .. ".open", true), set("panel." .. id .. ".place", place) }, self:labels(say))
        return id .. " is open"
    elseif what == "close" then
        self.store:commit({ set("panel." .. id .. ".open", nil) }, self:labels(say))
        if self.close then self.close(id) end
        return id .. " is closed"
    end
    return nil, "panel open|close|new|list <id>"
end

function verbs.delta(self, rest, say)
    local id, tail = rest:match("^(%S+)%s*(.*)$")
    if not id or not QUI.isId(id) then return nil, "delta <id> [+ text | - n]" end
    if not self:find(id) then return nil, "no panel " .. id .. " in " .. QUI.REFERENCE end
    local base = "panel." .. id
    if tail == "" then
        local adding = not self.store:get(base .. ".adding")
        self.store:commit({ set(base .. ".adding", adding or nil) }, self:labels(say))
        return id .. (adding and ": adding, sign −" or ": not adding, sign +")
    end
    local text = tail:match("^%+%s*(.+)$")
    if text then
        self.store:commit({ { op = "splice", path = base .. ".lines", new = { text } } }, self:labels(say))
        return ("%s: line %d added"):format(id, #self:lines(id))
    end
    local n = tonumber(tail:match("^%-%s*(%d+)$") or tail:match("^−%s*(%d+)$"))
    if n then
        local gone = self:lines(id)[n]
        if not gone then return nil, ("%s has %d lines"):format(id, #self:lines(id)) end
        self.store:commit({ { op = "splice", path = base .. ".lines", at = n - 1, remove = 1 } }, self:labels(say))
        return ("%s: taken out: %s"):format(id, gone)
    end
    return nil, "delta <id> [+ text | - n]"
end

function verbs.show(self, id)
    if not self:find(id) then return nil, "no panel " .. id end
    local out = { id .. " [" .. self:sign(id) .. "]" .. (self.store:get("panel." .. id .. ".open") and " open" or "") }
    for i, l in ipairs(self:lines(id)) do out[#out + 1] = i .. ". " .. l end
    return table.concat(out, "\n")
end

function verbs.snapshot(self, note, say)
    self.store:refresh()
    local names = {}
    for _, m in ipairs(self.store:marks()) do names[#names + 1] = m.path end
    local name = self.counter and self.counter(names) or ("%04d"):format(#names)
    self.store:mark(name, self:labels(say, note ~= "" and note or nil))
    return "snapshot " .. name
end

function verbs.back(self, name, say)
    local before = self:openIds()
    if name == "" then
        local recs, why = self.store:undo(nil, self:labels(say))
        if not recs then return nil, why end
    else
        self.store:refresh()
        local found
        for _, m in ipairs(self.store:marks()) do
            if m.path == name and (not found or m.by == self.store.instance) then found = m end
        end
        if not found then return nil, "no snapshot " .. name end
        self.store:restore(found, self:labels(say))
    end
    self:follow(before)
    return name == "" and "last step undone" or "back at " .. name
end

function verbs.resume(self)
    self.store:refresh()
    local done, failed = 0, {}
    for _, id in ipairs(self:openIds()) do
        local ok, why = self:show(id)
        if ok then done = done + 1 else failed[#failed + 1] = id .. ": " .. tostring(why) end
    end
    return ("%d panel(s) open here"):format(done) .. (#failed > 0 and "\n" .. table.concat(failed, "\n") or "")
end

function verbs.sync(self)
    local fresh = self.store:refresh()
    local others = 0
    for by in pairs(self.store.seen) do if by ~= self.store.instance then others = others + 1 end end
    local out = ("%d new change(s), %d other device(s)"):format(#fresh, others)
    if self.write then
        local ok, why = self.write(self:markdown())
        out = out .. "; " .. QUI.OUTPUT .. (ok and " written" or " not written: " .. tostring(why))
    end
    local sent = self.send and self.send()
    return out .. (sent and "; " .. sent or "")
end

function verbs.kernel(self)
    local QCore = require("apps/kos/qcore")
    local ok, why = QCore.load(self.kernel)
    if not ok then return nil, "the Rust kernel is not in this build: " .. why end
    return QCore.compare(self.store)
end

--- Opens a panel's window from the state, without a change.
function QUI:show(id)
    local c = self:find(id)
    if not c then return nil, "no panel " .. id end
    if not self.open then return true end
    return self.open(id, c.target, c.title or id, self.store:get("panel." .. id .. ".place"))
end

--- After going back: windows follow the state on this device.
function QUI:follow(before)
    local now, was = {}, {}
    for _, id in ipairs(self:openIds()) do now[id] = true end
    for _, id in ipairs(before) do was[id] = true end
    for id in pairs(now) do if not was[id] then self:show(id) end end
    for id in pairs(was) do if not now[id] and self.close then self.close(id) end end
end

--- The window of a panel was closed by hand: the state follows.
function QUI:windowClosed(id)
    if self.store:get("panel." .. id .. ".open") then
        self.store:commit({ set("panel." .. id .. ".open", nil) }, { say = "window closed" })
    end
end

--- Runs one line. Returns text, or nil + why. An empty line or a comment returns "".
function QUI:run(line)
    local say = trim(line:gsub("%c", " "))
    if say == "" or say:sub(1, 1) == "#" then return "" end
    local cmd = say:gsub("^[Qq][Uu][Ii]%s+", "")
    local verb, rest = cmd:match("^(%S+)%s*(.*)$")
    local f = verb and verbs[verb:lower()]
    if not f then return nil, "unknown command: " .. tostring(verb) end
    self.store:refresh()
    return f(self, rest, say)
end

--- Runs a script and stops at the first line that fails. Returns the report, ok.
-- sentence: what the person said, when the script was made from it (apps/kos/quisentence.lua).
function QUI:script(text, sentence)
    self.sentence, self.commands = sentence, sentence and text or nil
    local fine, report, ok = pcall(self.runLines, self, text)
    self.sentence, self.commands = nil, nil
    if not fine then error(report, 0) end
    return report, ok
end

function QUI:runLines(text)
    local out = {}
    for l in (text .. "\n"):gmatch("([^\n]*)\n") do
        local res, why = self:run(l)
        if not res then
            out[#out + 1] = "✗ " .. trim(l) .. "\n  " .. why
            return table.concat(out, "\n"), false
        end
        if res ~= "" then out[#out + 1] = res end
    end
    return table.concat(out, "\n"), true
end

local function md(v)
    v = type(v) == "string" and v or require("apps/kos/qstate").encode(v)
    return (v:gsub("[\n\r]", " "))
end

--[[--
q.0__md: the state for people and models to read. Made from the merged log only, so devices that hold
the same changes would write the same bytes. While they differ, two writers would conflict, so the
caller lets only the master of Q write it once there is one. Rewritten on each sync; the append-only
truth is the log.
]]
function QUI:markdown()
    local s, out = self.store, {}
    local function add(l) out[#out + 1] = l end
    add("# q.0: the desktop state")
    add("")
    add("φ = " .. s.phi .. ". Generated by QUI sync from Q/.q/state/desktop; change it with QUI commands, not here.")
    add("")
    add("## Open panels")
    add("")
    for _, id in ipairs(self:openIds()) do
        add(("- %s [%s]"):format(id, self:sign(id)))
        for i, l in ipairs(self:lines(id)) do add("    " .. i .. ". " .. md(l)) end
    end
    add("")
    add("## State")
    add("")
    for _, p in ipairs(s:paths()) do add("    " .. p .. " = " .. md(s:get(p))) end
    add("")
    add("## Snapshots")
    add("")
    for _, m in ipairs(s:marks()) do add(("- %s (φ %d, %s) %s"):format(m.path, m.phi, m.by, md(m.note or ""))) end
    add("")
    add("## Last 50 changes")
    add("")
    for i = math.max(1, #s.hist - 49), #s.hist do
        local r = s.hist[i]
        add(("- φ%d %s: %s"):format(r.phi, r.by, md(r.say or (r.op .. " " .. (r.path or "")))))
    end
    add("")
    return table.concat(out, "\n")
end

return QUI
