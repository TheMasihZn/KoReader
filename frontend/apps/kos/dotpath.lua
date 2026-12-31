-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Dotted paths: onion-style addresses for Q (stated by Masih, 2026-12-19, corrected the same evening).

  * No slashes. A path is read forward in time, left to right, from where the
    cursor is: every single dot steps one layer forward (into the next name),
    every double dot steps one layer back (like `cd ..`).
        Notes.todo        into Notes, then todo
        Apps.Notes..Music into Apps, into Notes, back one, into Music = Apps.Music
        ....Music         back two, then into Music
  * An Uppercase name is a folder. The first name that is not Uppercase starts a
    file; whatever follows the file goes on *inside* the file (the onion goes on).
  * `Q7` = seven nested Q's (Q.Q.Q.Q.Q.Q.Q). `Q7.3350` = file 3350 in Q's 7th layer.
  * `-3.x` = back three, `+3.x` = three Q layers deeper (number forms).
  * The cursor frame says where we are: the path and the **active directory**
    (Masih's concept, not the old "working directory"): the alley we are in now,
    the one that is active. When it changes, that folder is loaded and the UI goes
    there by itself, to where the work is happening.
  * The cursor also keeps `selected` (what is picked) and `default` (where to fall back).

The reference table (Q/pathMap.jsonl, append-only, one line per move) maps
an old address to the new one per OS version, so an older version's address
can still be found in one unified namespace.
]]

local DotPath = {}

local function isFolder(name) return name:match("^%u") ~= nil end

--- Expands `Q7` into seven `Q` segments; other names stay as they are.
local function expand(name)
    local n = name:match("^Q(%d+)$")
    if n then
        local out = {}
        for i = 1, tonumber(n) do out[i] = "Q" end
        return out
    end
    return { name }
end

--- Reads an address into moves, forward in time.
-- @treturn table list of { op = "into", name = "..." } and { op = "back" }
function DotPath.parse(address)
    address = tostring(address or "")
    local moves = {}
    local sign, n, after = address:match("^([%+%-])(%d+)(.*)$")
    if sign then
        for _ = 1, tonumber(n) do
            moves[#moves + 1] = sign == "-" and { op = "back" } or { op = "into", name = "Q" }
        end
        address = after
    end
    local i = 1
    while i <= #address do
        local dots = address:match("^%.+", i)
        if dots then
            for _ = 1, math.floor(#dots / 2) do moves[#moves + 1] = { op = "back" } end
            i = i + #dots                                   -- a single dot left over just separates
        else
            local name = address:match("^[^%.]+", i)
            for _, part in ipairs(expand(name)) do moves[#moves + 1] = { op = "into", name = part } end
            i = i + #name
        end
    end
    return moves
end

--- Where an address leads from `here` (a list of folder names from the first-level Q).
-- Returns folders (list) and the names inside the file (list).
function DotPath.resolve(address, here)
    local folders, inside = {}, {}
    for i, f in ipairs(here or {}) do folders[i] = f end
    for _, m in ipairs(DotPath.parse(address)) do
        if m.op == "back" then
            if #inside > 0 then
                table.remove(inside)                          -- back out of the file's layers first
            elseif #folders == 0 then
                return nil, "went back past the first-level Q"
            else
                table.remove(folders)
            end
        elseif #inside == 0 and isFolder(m.name) then
            folders[#folders + 1] = m.name
        else
            inside[#inside + 1] = m.name
        end
    end
    return folders, inside
end

--- Writes a folder list (+ names inside) back as one dotted address, direct form:
-- runs of Q are written Qn (Q.Q.Q → Q3).
function DotPath.format(folders, inside)
    local out, run = {}, 0
    local function flush()
        if run == 1 then out[#out + 1] = "Q" elseif run > 1 then out[#out + 1] = "Q" .. run end
        run = 0
    end
    for _, f in ipairs(folders or {}) do
        if f == "Q" then run = run + 1 else flush(); out[#out + 1] = f end
    end
    flush()
    for _, n in ipairs(inside or {}) do out[#out + 1] = n end
    return table.concat(out, ".")
end

--- The same address, iterated form (Q3 → Q.Q.Q).
function DotPath.iterated(address)
    local out, afterName = {}, false
    for _, m in ipairs(DotPath.parse(address)) do
        if m.op == "back" then
            out[#out + 1] = ".."
            afterName = false
        else
            out[#out + 1] = (afterName and "." or "") .. m.name
            afterName = true
        end
    end
    return table.concat(out)
end

---------------------------------------------------------------- cursor
local Cursor = {}
Cursor.__index = Cursor

--- A cursor: current / selected / default directories, each a list of folder names.
function DotPath.cursor(default)
    local d = default or { "Q" }
    local current = {}
    for i, f in ipairs(d) do current[i] = f end
    return setmetatable({ default = d, current = current, selected = nil, trail = "", stops = {} }, Cursor)
end

--- One procedural step: go to an address from where we are. Returns the step as an action.
function Cursor:go(address)
    local from = DotPath.format(self.current)
    local folders, inside = DotPath.resolve(address, self.current)
    if not folders then return nil, inside end
    self.current = folders
    self.selected = (#inside > 0) and DotPath.format(folders, inside) or nil
    local to = DotPath.format(folders)
    -- every path appends to one trail: read from the default, it reproduces where we are.
    -- A selected file is left first (one double dot per layer inside it), so the trail stays exact.
    local leave = string.rep("..", self.insideDepth or 0)
    if self.trail == "" or address:sub(1, 1) == "." or leave ~= "" then
        self.trail = self.trail .. leave .. address
    else
        self.trail = self.trail .. "." .. address
    end
    self.insideDepth = #inside
    if to ~= from and self.onActiveDirectory then self.onActiveDirectory(to, folders) end
    return { ["do"] = "go", address = address, from = from, to = to, selected = self.selected }
end

--- Real folder on disk for a folder list: the first Q is qRoot, every name after it a subfolder.
function DotPath.toDisk(folders, qRoot)
    local parts = { qRoot }
    for i = 2, #folders do parts[#parts + 1] = folders[i] end
    return table.concat(parts, "/")
end

--- A stop: wherever we pause, one record is made (the cursor frame at that moment).
function Cursor:stop(t)
    local record = { ["do"] = "stop", n = #self.stops + 1, t = t, trail = self.trail,
                     current = DotPath.format(self.current), selected = self.selected }
    self.stops[#self.stops + 1] = record
    return record
end

--- Reproduces a cursor frame from its trail: the same moves from the same default.
function DotPath.replay(trail, default)
    local c = DotPath.cursor(default)
    if trail ~= "" then
        local folders, inside = DotPath.resolve(trail, c.current)
        if not folders then return nil, inside end
        c.current = folders
        c.selected = (#inside > 0) and DotPath.format(folders, inside) or nil
    end
    c.trail = trail
    c.insideDepth = select(2, DotPath.resolve(trail, DotPath.cursor(default).current)) and
        #select(2, DotPath.resolve(trail, DotPath.cursor(default).current)) or 0
    return c
end

function Cursor:reset()
    local copy = {}
    for i, f in ipairs(self.default) do copy[i] = f end
    self.current, self.selected = copy, nil
    return { ["do"] = "reset", to = DotPath.format(copy) }
end

--- What is being read, at a glance.
function Cursor:where()
    return { current = DotPath.format(self.current), selected = self.selected, default = DotPath.format(self.default) }
end

---------------------------------------------------------------- reference table
--- Parses Q/pathMap.jsonl lines {"version": "0.7", "from": "Q3500", "to": "Q3400"} (append-only).
function DotPath.loadMap(jsonl_text)
    local moves = {}
    for line in tostring(jsonl_text or ""):gmatch("[^\n]+") do
        local version = line:match('"version"%s*:%s*"([^"]*)"')
        local from = line:match('"from"%s*:%s*"([^"]*)"')
        local to = line:match('"to"%s*:%s*"([^"]*)"')
        if from and to then moves[#moves + 1] = { version = version, from = from, to = to } end
    end
    return moves
end

local function startsWith(address, prefix)
    return address == prefix or address:sub(1, #prefix + 1) == prefix .. "."
end

--- An address written in an older OS version → today's address.
-- Moves are in file order, each tagged with the version that made it; every move
-- after the last one of `written_in` is applied in order (all of them if nil).
function DotPath.upgrade(address, moves, written_in)
    local start = 1
    if written_in then
        for i, m in ipairs(moves) do
            if m.version == written_in then start = i + 1 end
        end
    end
    for i = start, #moves do
        local m = moves[i]
        if startsWith(address, m.from) then
            address = m.to .. address:sub(#m.from + 1)
        end
    end
    return address
end

return DotPath
