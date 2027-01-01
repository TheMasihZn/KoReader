-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Who may change permanent storage, and who did (functions/filePermission.function).

Every file that Lua code of UniOS opens for writing, renames or deletes passes here: io.open, os.rename, os.remove and lfs are
wrapped once, at the start (reader.lua). The program is the first plugin on the call stack, or what FileGate.as says; the
system itself is "UniOS".

Three answers for a program and a place:
  allow    the user gave the permission: it is written, and the path is remembered for the master record
  refuse   the user said no: the program gets "Permission denied"
  ask      nobody said anything yet: what is written goes into a held copy. The program goes on and reads its own copy back;
           the user is asked once for the program and the folder. Yes puts the copies in place, no throws them away. Moving or
           deleting something that is really there can't be held: it is refused this time, and the question is asked too.

UniOS's own places (its data folder, its program folder, Q/.q, temporary files) are free for every program. A path the user picked in
"Save as" is allowed by that. The answers are lines of <data>/settings/filePermissions.tsv: program, folder, answer, why, time;
the last line for a program and folder counts, the deepest folder wins.

Shell commands of a program (os.execute, io.popen) pass here too: one that only reads or only speaks to Android runs, any other one
needs a yes for this program's commands (folder FileGate.SHELL), because nobody can tell where a command writes. The same list of answers rules the Linux
programs and the Android screens (IntellijCommunityAndroid, modules/…/FileGate.kt).

This is a guard rail and no sandbox, like privgate.lua: what C code writes does not pass here. apps/kos/filewatch.lua finds such
files afterwards. Nothing in here may ever throw: an error inside lets the original call through.
]]

local FileGate = {
    SYSTEM = "UniOS",
    -- plugins that are the system itself: they have no window, or only show what the system does. The record names them,
    -- the permission is that of UniOS.
    PARTS = { applauncher = true, autosuspend = true, book = true, completeness = true, coverbrowser = true, docs = true, errorinbox = true, folderfile = true, gestures = true, hotkeys = true,
        kosync = true, masterrecord = true, modules = true, preview = true, profiles = true, q = true, qe = true, qsettings = true, qui = true, settings = true,
        texteditor = true }, -- the text editor writes only when the user taps Save
    dirty = {},      -- [path] = { program =, before = { size, at } or false, from =, labels = }
    held = {},       -- [path] = { program =, copy =, dir = true for a folder }
    wishes = {},     -- [program \t folder] = true: a deletion or a move that was asked for and refused; a command: its text
    -- commands that ask Android or the kernel for something and leave the files alone
    SPEAKERS = { am = true, cmd = true, input = true, svc = true, settings = true, setprop = true, logcat = true, monkey = true, kill = true, killall = true,
        pkill = true, iptables = true, ping = true, sleep = true, mount = true, umount = true },
    SHELL = "/shell", -- the answer about commands stands in the list under this folder, which doesn't exist; "everywhere" covers it
    on_run = nil,    -- called with the program when a command that may have changed files was started
    on_change = nil, -- called when something was added to dirty
    on_ask = nil,    -- called when something new waits for the user
}

local raw = {}       -- the functions as they were
local place = {}     -- cwd, data, q, free = { folder, … }, quiet = { folder, … }, same = { { from, to } }
local answers = {}   -- [program] = { [folder] = "allow" | "refuse" | "ask" }
local reasons = {}   -- the same, with the line's why and time
local picked = {}    -- [path] = true: chosen by the user in this run
local passes = {}    -- [program \t command] = true: may run once
local inside = 0     -- more than 0: calls of the gate itself
local speaker        -- set by FileGate.as
local holding = false
local readList      -- further down

---------------------------------------------------------------- paths

--- Absolute, without . .. and //; another name of the same storage becomes the usual one.
function FileGate.path(p)
    p = tostring(p):gsub("\\", "/")
    if p:sub(1, 1) ~= "/" then p = (place.cwd or "") .. "/" .. p end
    local out = {}
    for part in p:gmatch("[^/]+") do
        if part == ".." then out[#out] = nil elseif part ~= "." then out[#out + 1] = part end
    end
    p = "/" .. table.concat(out, "/")
    for _, s in ipairs(place.same or {}) do
        if p == s[1] or p:sub(1, #s[1] + 1) == s[1] .. "/" then return s[2] .. p:sub(#s[1] + 1) end
    end
    return p
end

local function under(p, folder) return folder == "/" or p == folder or p:sub(1, #folder + 1) == folder .. "/" end

local function among(p, folders)
    for _, f in ipairs(folders or {}) do if under(p, f) then return true end end
    return false
end

--- The folder the user is asked about: the first one inside Q, else the one the file lies in.
function FileGate.folder(p)
    if place.q and under(p, place.q) then
        local first = p:sub(#place.q + 2):match("^([^/]+)/")
        return first and place.q .. "/" .. first or place.q
    end
    return p:match("^(.+)/[^/]*$") or "/"
end

---------------------------------------------------------------- who

--- Pure: the program of a chunk name, or nil for the system's own code.
function FileGate.programOf(source)
    if type(source) ~= "string" then return nil end
    return source:match("([^/\\]+)%.koplugin[/\\]")
end

--- The number of this process, from the system's own file (C belongs to the kernel); nil where it can't be known.
function FileGate.pid()
    local f = (raw.open or io.open)("/proc/self/stat", "rb")
    if not f then return nil end
    local pid = f:read("*n")
    f:close()
    return pid
end

function FileGate.program()
    if speaker then return speaker.program end
    for level = 3, 60 do
        local info = debug.getinfo(level, "Sn")
        if not info then break end
        -- from here outwards stands who asked for a new picture or waits for a timer, not who writes
        if info.name == "_repaint" or info.name == "_checkTasks" then return FileGate.SYSTEM end
        -- the place in a book, wherever it was opened from
        if info.source:find("frontend/docsettings.lua", 1, true) then return FileGate.SYSTEM end
        local p = FileGate.programOf(info.source)
        if p and p ~= "errorinbox" then return p end -- it stands around every painting and event, and only passes them on
    end
    return FileGate.SYSTEM
end

--- What fn writes belongs to this program (a download, a sync). labels: fields for its lines in the record.
function FileGate.as(program, fn, labels)
    local before = speaker
    speaker = { program = program, labels = labels }
    local r = { pcall(fn) }
    speaker = before
    if not r[1] then error(r[2], 0) end
    return unpack(r, 2, table.maxn(r)) -- nil, "why" has a hole
end

---------------------------------------------------------------- the answers

--- Pure: { [folder] = answer } of a program -> answer for a path and its folder, by the deepest folder.
function FileGate.deepest(rules, p)
    local best, answer, where = -1, nil, nil
    for folder, a in pairs(rules or {}) do
        local size = folder == "/" and 0 or #folder
        if size > best and under(p, folder) then best, answer, where = size, a, folder end
    end
    return answer, where
end

-- UniOS's own places. Q can lie in the data folder (an older layout): Q itself is never free.
local function free(p)
    if among(p, place.free) then return true end
    for _, w in ipairs(place.wide or {}) do
        if under(p, w) and not (under(place.q, w) and under(p, place.q)) then return true end
    end
    return false
end

FileGate.free = free

function FileGate.verdict(program, p)
    if place.list and p == place.list then return "refuse" end -- nobody gives itself a permission
    if picked[p] then return "allow" end
    pcall(readList)
    local open_place = free(p)
    local system = program == FileGate.SYSTEM or FileGate.PARTS[program]
    local own, where = FileGate.deepest(answers[program], p)
    if not own and system then own, where = FileGate.deepest(answers[FileGate.SYSTEM], p) end
    -- an answer for a wide place ("nowhere") leaves the program its settings
    if own and not (open_place and not free(where)) then return own end
    if open_place then return "allow" end
    return system and "allow" or "ask"
end

local function own(fn, ...)
    inside = inside + 1
    local r = { pcall(fn, ...) }
    inside = inside - 1
    if r[1] then return unpack(r, 2, table.maxn(r)) end
    return nil, r[2]
end

local function put(program, folder, answer, why, time)
    answers[program] = answers[program] or {}
    reasons[program] = reasons[program] or {}
    answers[program][folder] = answer ~= "ask" and answer or (program == FileGate.SYSTEM or FileGate.PARTS[program]) and "ask" or nil
    reasons[program][folder] = answers[program][folder] and { why = why, time = time } or nil
end

-- Android screens and Linux programs add their answers to the same file.
function readList()
    local size, at = raw.attributes(place.list, "size"), raw.attributes(place.list, "modification")
    if size == place.answers_size and at == place.answers_at then return end
    local f = raw.open(place.list, "rb")
    if not f then return end
    answers, reasons = {}, {}
    for l in f:lines() do
        local program, folder, what, why, time = l:match("^([^\t]+)\t([^\t]+)\t(%a+)\t([^\t]*)\t(%d+)$")
        if what == "allow" or what == "refuse" or what == "ask" then put(program, folder, what, why, tonumber(time)) end
    end
    f:close()
    place.answers_size, place.answers_at = size, at
end

local function flat(s) return (tostring(s or ""):gsub("[%c]", " ")) end

local function answer(program, folder, what, why)
    program, folder = flat(program), FileGate.path(folder)
    if folder:find("%c") then return false end
    local time = os.time()
    put(program, folder, what, flat(why), time)
    if place.list then
        local f = raw.open(place.list, "ab")
        if not f then return false end
        f:write(table.concat({ program, folder, what, flat(why), ("%d"):format(time) }, "\t"), "\n")
        f:close()
    end
    return true
end

--- The user's "no" that holds for this program and path: { folder =, why =, time = }, or nil when there is none.
function FileGate.refusal(program, p)
    if not place.list then return nil end
    p = FileGate.path(p)
    if FileGate.verdict(program, p) ~= "refuse" then return nil end
    for _, by in ipairs{ program, FileGate.SYSTEM } do
        local a, where = FileGate.deepest(answers[by], p)
        if a then return { folder = where, why = reasons[by][where].why, time = reasons[by][where].time } end
    end
end

--- The answers in use: { { program =, folder =, answer =, why =, time = } }.
function FileGate.list()
    if place.list then pcall(readList) end
    local out = {}
    for program, rules in pairs(answers) do
        for folder, a in pairs(rules) do
            local r = reasons[program][folder]
            out[#out + 1] = { program = program, folder = folder, answer = a, why = r.why, time = r.time }
        end
    end
    table.sort(out, function(a, b) if a.program ~= b.program then return a.program < b.program end return a.folder < b.folder end)
    return out
end

---------------------------------------------------------------- commands

--- Pure: does this command leave the files alone?
function FileGate.harmless(command)
    local text = command:gsub("[12&]?>%s*/dev/null", " "):gsub("2>&1", " "):gsub("&%s*$", "")
    if text:find("^%s*%l+%s") and FileGate.SPEAKERS[text:match("%l+")] and not text:find("[;|&<>`$\n]") then return true end
    return require("apps/kos/shellguard").reads(text) ~= nil
end

--- May this program run this command now? "allow", "refuse" or "ask"; nothing is asked here.
function FileGate.mayRun(program, command)
    if program == FileGate.SYSTEM or FileGate.PARTS[program] or FileGate.harmless(command) then return "allow" end
    if place.list then pcall(readList) end
    return FileGate.deepest(answers[program], FileGate.SHELL) or "ask"
end

---------------------------------------------------------------- held copies

local function attributes(p, what) return raw.attributes(p, what) end

local function facts(p)
    local a = attributes(p)
    return a and a.mode ~= "directory" and { size = a.size, at = a.modification } or nil
end

--- The list of held copies is a file too: they are still there after UniOS was ended, and one made by a child process is found.
local function saveHeld()
    local lines = {}
    for p, h in pairs(FileGate.held) do
        lines[#lines + 1] = table.concat({ flat(h.program), h.copy or "", h.dir and "folder" or "file", p }, "\t")
    end
    table.sort(lines)
    holding = #lines > 0
    local f = raw.open(place.hold .. "/list.tsv.new", "wb")
    if not f then return end
    f:write(table.concat(lines, "\n"), #lines > 0 and "\n" or "")
    f:close()
    raw.rename(place.hold .. "/list.tsv.new", place.hold .. "/list.tsv")
    place.list_size = attributes(place.hold .. "/list.tsv", "size")
    place.list_at = attributes(place.hold .. "/list.tsv", "modification")
end

local function readHeld()
    local size, at = attributes(place.hold .. "/list.tsv", "size"), attributes(place.hold .. "/list.tsv", "modification")
    if size == place.list_size and at == place.list_at then return end
    place.list_size, place.list_at = size, at
    local f = raw.open(place.hold .. "/list.tsv", "rb")
    if not f then return end
    FileGate.held = {}
    for l in f:lines() do
        local program, copy, kind, p = l:match("^([^\t]*)\t([^\t]*)\t(%a+)\t(.+)$")
        if p and (kind == "folder" or attributes(copy, "mode")) then
            FileGate.held[p] = { program = program, copy = copy ~= "" and copy or nil, dir = kind == "folder" or nil }
        end
    end
    f:close()
    holding = next(FileGate.held) ~= nil
end

local function ask() if FileGate.on_ask then pcall(FileGate.on_ask) end end

local count = 0
local function hold(p, program, dir)
    if not attributes(place.hold, "mode") then raw.mkdir(place.hold) end
    local h = { program = program, dir = dir or nil }
    if not dir then
        repeat
            count = count + 1
            h.copy = ("%s/%d-%d"):format(place.hold, os.time(), count)
        until not attributes(h.copy, "mode")
    end
    FileGate.held[p] = h
    return h
end

local function makePath(folder)
    if attributes(folder, "mode") == "directory" or folder == "" then return end
    makePath(folder:match("^(.*)/[^/]*$") or "")
    raw.mkdir(folder)
end

-- Someone who may write there needs a folder that so far only another program's question holds.
local function realParent(p)
    local parent = p:match("^(.*)/[^/]*$")
    if FileGate.held[parent] and FileGate.held[parent].dir then makePath(parent) end
end

local function copyFile(from, to)
    local a = raw.open(from, "rb")
    if not a then return false end
    local b = raw.open(to, "wb")
    if not b then a:close() return false end
    local ok = true
    while ok do
        local block = a:read(65536)
        if not block then break end
        ok = b:write(block) and true or false
    end
    a:close()
    return b:close() and ok
end

---------------------------------------------------------------- the record's side

local function mark(p, program, from)
    if among(p, place.quiet) then return end
    if place.pid and place.pid ~= FileGate.pid() then -- a child process: its memory ends with it, so it leaves a note
        if attributes(place.hold, "mode") == nil then raw.mkdir(place.hold) end
        local before = facts(p)
        local f = raw.open(place.seen, "ab")
        if f then
            f:write(table.concat({ flat(program), before and ("%d"):format(before.size) or "", before and ("%d"):format(before.at) or "", ("%d"):format(os.time()), p }, "\t"), "\n")
            f:close()
        end
        return
    end
    local d = FileGate.dirty[p]
    if not d then
        d = { before = facts(p) or false, opened = os.time() }
        FileGate.dirty[p] = d
    end
    d.program, d.labels = program, speaker and speaker.labels or d.labels
    if from then d.from = from end
    if FileGate.on_change then pcall(FileGate.on_change) end
end

--- What child processes wrote since the last call, into dirty.
function FileGate.children()
    if not place.seen or not attributes(place.seen, "mode") then return end
    local mine = place.seen .. ".read"
    if not raw.rename(place.seen, mine) then return end
    local f = raw.open(mine, "rb")
    if not f then return end
    for l in f:lines() do
        local program, size, at, opened, p = l:match("^([^\t]*)\t(%d*)\t(%d*)\t(%d+)\t(.+)$")
        if p and not FileGate.dirty[p] then
            FileGate.dirty[p] = { program = program, opened = tonumber(opened), before = size ~= "" and { size = tonumber(size), at = tonumber(at) } or false }
        end
    end
    f:close()
    raw.remove(mine)
end

local function wish(program, p)
    local key = program .. "\t" .. FileGate.folder(p)
    if not FileGate.wishes[key] then
        FileGate.wishes[key] = true
        ask()
    end
end

--- What waits for the user: { { program =, folder =, files = { path, … }, wish = true } }, by program and folder.
function FileGate.waiting()
    own(readHeld)
    local by, out = {}, {}
    local function group(program, folder)
        local key = program .. "\t" .. folder
        if not by[key] then
            by[key] = { program = program, folder = folder, files = {} }
            out[#out + 1] = by[key]
        end
        return by[key]
    end
    for p, h in pairs(FileGate.held) do
        if not h.dir then
            local g = group(h.program, FileGate.folder(p))
            g.files[#g.files + 1] = p
        end
    end
    for p, h in pairs(FileGate.held) do -- a new folder is its own question only while nothing in it waits
        local inside_it
        for _, g in ipairs(out) do inside_it = inside_it or g.program == h.program and (under(g.folder, p) or under(p, g.folder)) end
        if h.dir and not inside_it then group(h.program, FileGate.folder(p .. "/.")) end
    end
    for key in pairs(FileGate.wishes) do
        local program, folder = key:match("^(.-)\t(.*)$")
        group(program, folder).wish = FileGate.wishes[key]
    end
    for _, g in ipairs(out) do table.sort(g.files) end
    table.sort(out, function(a, b) return a.program .. a.folder < b.program .. b.folder end)
    return out
end

--- Puts held copies in place (keep) or throws them away. Returns how many files, and the paths that could not be written.
local function settle(program, folder, keep)
    own(readHeld)
    local n, failed, paths = 0, {}, {}
    for p, h in pairs(FileGate.held) do
        if h.program == program and under(p, folder) then paths[#paths + 1] = p end
    end
    table.sort(paths)
    for _, p in ipairs(paths) do
        local h, ok = FileGate.held[p], true
        if keep then
            makePath(h.dir and p or p:match("^(.*)/[^/]*$"))
            if not h.dir then
                mark(p, program)
                -- the same storage: renamed at once; another one (a card): copied, then the copy goes
                ok = raw.rename(h.copy, p) and true or false
                if not ok then
                    ok = copyFile(h.copy, p)
                    if ok then raw.remove(h.copy) end
                end
            end
        elseif h.copy then
            raw.remove(h.copy)
        end
        if ok then
            FileGate.held[p] = nil
            if not h.dir then n = n + 1 end
        else
            failed[#failed + 1] = p
        end
    end
    if keep then -- folders above it are there now
        for p, h in pairs(FileGate.held) do if h.dir and attributes(p, "mode") == "directory" then FileGate.held[p] = nil end end
    end
    for key in pairs(FileGate.wishes) do
        local by, f = key:match("^(.-)\t(.*)$")
        if by == program and under(f, folder) then FileGate.wishes[key] = nil end
    end
    if #paths > 0 then saveHeld() end
    return n, failed
end

--- From now on (or until it is taken back) this program may write there. Only for what the user tapped.
function FileGate.allow(program, folder, why)
    if not place.hold then return false end
    if not answer(program, folder, "allow", why) then return false end
    return true, settle(program, FileGate.path(folder), true)
end

function FileGate.refuse(program, folder, why)
    if not place.hold then return false end
    if not answer(program, folder, "refuse", why) then return false end
    settle(program, FileGate.path(folder), false)
    return true
end

--- Ask again from now on.
function FileGate.forget(program, folder) return answer(program, folder, "ask", "") end

--- Only what is held now, or the command that was stopped when it is given once more; no answer for later.
function FileGate.once(program, folder)
    local command = FileGate.wishes[program .. "\t" .. folder]
    if type(command) == "string" then passes[program .. "\t" .. command] = true end
    return settle(program, FileGate.path(folder), true)
end
function FileGate.discard(program, folder) return settle(program, FileGate.path(folder), false) end

--- The user picked this path in "Save as".
function FileGate.chosen(p) if place.hold then picked[FileGate.path(p)] = true end end
function FileGate.wasChosen(p) return picked[p] == true end

---------------------------------------------------------------- the wrapped calls

local DENIED = 13
local function denied(p) return nil, tostring(p) .. ": Permission denied", DENIED end
-- The user's own "Never" is no fault of the storage: the program's message says where it can be taken back.
local function refusedByUser(p) return nil, tostring(p) .. ": Permission denied by your answer in Master record, Permissions", DENIED end

local function open(p, mode)
    if type(p) ~= "string" then return raw.open(p, mode) end
    local writes = type(mode) == "string" and mode:find("[wa+]")
    if not writes and not holding then return raw.open(p, mode) end
    local full = FileGate.path(p)
    if writes then readHeld() end
    local h = FileGate.held[full]
    if h and h.dir then return raw.open(p, mode) end
    if not writes then return raw.open(h and h.copy or p, mode) end
    local program = FileGate.program()
    if h and h.program == program then return raw.open(h.copy, mode) end
    local v = FileGate.verdict(program, full)
    if v == "allow" then
        mark(full, program)
        realParent(full)
        return raw.open(p, mode)
    elseif v == "refuse" then
        return refusedByUser(p)
    end
    local there = attributes(full, "mode")
    if there == "directory" or there and there ~= "file" or mode:sub(1, 1) == "r" and not there then return raw.open(p, mode) end
    -- a folder that isn't there: the program would have got an error, so it gets the same one
    local parent = full:match("^(.*)/[^/]*$")
    if parent ~= "" and attributes(parent, "mode") ~= "directory" and not (FileGate.held[parent] and FileGate.held[parent].dir) then
        return raw.open(p, mode)
    end
    h = hold(full, program)
    if there and mode:sub(1, 1) ~= "w" then copyFile(full, h.copy) end
    local f, err, code = raw.open(h.copy, mode)
    if not f then
        FileGate.held[full] = nil
        return nil, err, code
    end
    saveHeld()
    ask()
    return f
end

local function rename(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return raw.rename(a, b) end
    readHeld()
    local from, to = FileGate.path(a), FileGate.path(b)
    local program = FileGate.program()
    local h = FileGate.held[from]
    local v = FileGate.verdict(program, to)
    if h then
        if v == "refuse" then return refusedByUser(b) end
        if h.dir then -- with everything held in it
            local moves = {}
            for p in pairs(FileGate.held) do if under(p, from) then moves[#moves + 1] = p end end
            for _, p in ipairs(moves) do
                FileGate.held[to .. p:sub(#from + 1)] = FileGate.held[p]
                FileGate.held[p] = nil
            end
        elseif v == "allow" then
            mark(to, program)
            realParent(to)
            local ok, err, code = raw.rename(h.copy, b)
            if not ok then return ok, err, code end
            FileGate.held[from] = nil
        else
            local old = FileGate.held[to]
            if old and old.copy then raw.remove(old.copy) end
            FileGate.held[to], FileGate.held[from] = h, nil
        end
        saveHeld()
        ask()
        return true
    end
    if from == to then return raw.rename(a, b) end
    local w = FileGate.verdict(program, from)
    if v == "allow" and w == "allow" then
        mark(from, program)
        mark(to, program, from)
        realParent(to)
        local old = FileGate.held[to]
        local ok, err, code = raw.rename(a, b)
        if ok and old then
            if old.copy then raw.remove(old.copy) end
            FileGate.held[to] = nil
            saveHeld()
        end
        return ok, err, code
    end
    if v == "ask" and w == "allow" and attributes(from, "mode") == "file" and free(from) then
        -- made in a free place and brought out: held like something written there
        local new = hold(to, program)
        local ok, err, code = raw.rename(a, new.copy)
        if not ok then
            FileGate.held[to] = nil
            return ok, err, code
        end
        mark(from, program)
        saveHeld()
        ask()
        return true
    end
    if v ~= "refuse" and w ~= "refuse" and attributes(from, "mode") then wish(program, v == "ask" and to or from) end
    return denied(a)
end

local function remove(p, how)
    if type(p) ~= "string" then return how(p) end
    readHeld()
    local full = FileGate.path(p)
    local program = FileGate.program()
    local h = FileGate.held[full]
    if h then
        if h.copy then raw.remove(h.copy) end
        FileGate.held[full] = nil
        saveHeld()
        return true
    end
    local v = FileGate.verdict(program, full)
    if v == "allow" then
        mark(full, program)
        return how(p)
    end
    if not attributes(full, "mode") then return how(p) end -- its own error: no such file
    if v == "refuse" then return refusedByUser(p) end
    wish(program, full)
    return denied(p)
end

local function mkdir(p)
    if type(p) ~= "string" then return raw.mkdir(p) end
    local full = FileGate.path(p)
    if attributes(full, "mode") then return raw.mkdir(p) end
    local program = FileGate.program()
    local v = FileGate.verdict(program, full)
    if v == "allow" then
        realParent(full)
        return raw.mkdir(p)
    end
    if v == "refuse" then return refusedByUser(p) end
    if not FileGate.held[full] then
        hold(full, program, true)
        saveHeld()
    end
    return true
end

local function look(p, what)
    if holding and type(p) == "string" then
        local h = FileGate.held[FileGate.path(p)]
        if h and h.dir then
            local a = raw.attributes(place.hold)
            if type(what) == "string" then return a[what] end
            return a
        elseif h then
            return raw.attributes(h.copy, what)
        end
    end
    return raw.attributes(p, what)
end

--- A folder's names, with the held ones in it.
local function dir(p)
    if not holding or type(p) ~= "string" then return raw.dir(p) end
    local full, more = FileGate.path(p), {}
    for q in pairs(FileGate.held) do
        if q:match("^(.*)/[^/]*$") == full then more[q:match("[^/]*$")] = true end
    end
    if not next(more) and not (FileGate.held[full] and FileGate.held[full].dir) then return raw.dir(p) end
    local names = {}
    if raw.attributes(full, "mode") == "directory" then
        for n in raw.dir(p) do
            names[#names + 1] = n
            more[n] = nil
        end
    else
        names = { ".", ".." }
    end
    for n in pairs(more) do names[#names + 1] = n end
    local i = 0
    return function()
        i = i + 1
        return names[i]
    end
end

-- An error in here must not start the command a second time, so only the answer is guarded.
local function shell(original, refused)
    return function(command, ...)
        if inside > 0 or type(command) ~= "string" then return original(command, ...) end
        local ok, program, answer = pcall(function()
            local who = FileGate.program()
            local v = FileGate.mayRun(who, command)
            local pass = who .. "\t" .. command
            if v == "ask" and passes[pass] then
                passes[pass] = nil
                v = "allow"
            elseif v == "ask" then
                FileGate.wishes[who .. "\t" .. FileGate.SHELL] = command
                ask()
            end
            return who, v
        end)
        if not ok then
            FileGate.failed = program
        elseif answer ~= "allow" then
            return refused(command)
        elseif program ~= FileGate.SYSTEM and FileGate.on_run and not FileGate.harmless(command) then
            pcall(FileGate.on_run, program)
        end
        return original(command, ...)
    end
end

-- A call goes through the gate, or as it was when the gate itself calls or fails.
local function guarded(gate, original)
    return function(...)
        if inside > 0 then return original(...) end
        inside = inside + 1
        local r = { pcall(gate, ...) }
        inside = inside - 1
        if r[1] then return unpack(r, 2, table.maxn(r)) end
        local o = { pcall(original, ...) }
        if not o[1] then error(o[2], 0) end -- the call itself fails like that, such as listing a folder that isn't there
        FileGate.failed = r[2]
        return unpack(o, 2, table.maxn(o))
    end
end

--[[--
Puts the gate in place, once. o: { cwd =, data = data folder, q = Q folder, free = { more free places }, quiet = { places left out
of the record }, same = { { "/sdcard", "/storage/emulated/0" } }, lfs = }.
]]
function FileGate.install(o)
    if FileGate.installed then return end
    local lfs = o.lfs
    raw = { open = io.open, rename = os.rename, remove = os.remove, mkdir = lfs.mkdir, rmdir = lfs.rmdir, attributes = lfs.attributes, dir = lfs.dir,
        execute = os.execute, popen = io.popen }
    place = { cwd = o.cwd, same = o.same }
    local data, q = FileGate.path(o.data), FileGate.path(o.q)
    place.data, place.q = data, q
    place.list, place.hold = data .. "/settings/filePermissions.tsv", data .. "/held"
    place.seen, place.pid = place.hold .. "/children.tsv", FileGate.pid()
    place.quiet = { data .. "/cache", place.hold, place.list, q .. "/.q/state", q .. "/masterRecord", "/dev", "/proc", "/sys" }
    for _, p in ipairs(o.quiet or {}) do place.quiet[#place.quiet + 1] = FileGate.path(p) end
    place.free = { q .. "/.q", "/tmp", "/dev", "/proc", "/data" }
    for _, p in ipairs(o.free or {}) do place.free[#place.free + 1] = FileGate.path(p) end
    place.wide = { data, FileGate.path(o.cwd) }
    readList()
    readHeld()
    io.open = guarded(open, raw.open)
    os.rename = guarded(rename, raw.rename)
    os.remove = guarded(function(p) return remove(p, raw.remove) end, raw.remove)
    lfs.rmdir = guarded(function(p) return remove(p, raw.rmdir) end, raw.rmdir)
    lfs.mkdir = guarded(mkdir, raw.mkdir)
    lfs.attributes = guarded(look, raw.attributes)
    lfs.dir = guarded(dir, raw.dir)
    os.execute = shell(raw.execute, function() return nil, "exit", 126 end)
    io.popen = shell(raw.popen, function(command) return denied(command) end)
    FileGate.raw, FileGate.place, FileGate.installed = raw, place, true
end

--- For tests: everything as it was.
function FileGate.uninstall(lfs)
    if not FileGate.installed then return end
    io.open, os.rename, os.remove, os.execute, io.popen = raw.open, raw.rename, raw.remove, raw.execute, raw.popen
    lfs.mkdir, lfs.rmdir, lfs.attributes, lfs.dir = raw.mkdir, raw.rmdir, raw.attributes, raw.dir
    FileGate.installed, FileGate.dirty, FileGate.held, FileGate.wishes, FileGate.place = false, {}, {}, {}, nil
    answers, reasons, picked, passes, place, speaker, holding = {}, {}, {}, {}, {}, nil, false
end

return FileGate
