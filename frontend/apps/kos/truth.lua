-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One device of a person, named حق, keeps the files of all the others (functions/sourceOfTruth.function). Each device is copied
to it whole, over the network at home, and only when حق has read everything back from its own storage and found it equal is the
device said to be copied. Nothing is ever deleted, on either side.

On حق:       <home>/Truth/<device>/<path as on the device>, and <home>/Truth/<device>.files: one line for each file
             (sha256, size, time, path, where it lies in Truth). The last line for a path counts. Equal files of devices lie there once.
Elsewhere:   Truth.back(…) fetches a device's files again. A file that is there and different stays; the fetched one goes beside
             it, under <home>/Truth-back/<device>/.

    Truth.serve(o)   -- o: { root, code, name, port, state }; runs until it is stopped
    Truth.send(o)    -- o: { home, code, address, port, id, name, state, extra } -> { files, bytes, unread, moving, missing, … }
    Truth.back(o)    -- o: { home, code, address, port, id, name, state, from } -> { files, bytes, beside, … }
    Truth.phones(o)  -- -> { { id, name, files, bytes }, … }
    Truth.find(o)    -- -> address of حق in this network
All of them wait for the network, so they run beside UniOS (Net.job), and tell how far they are in the file o.state.
They answer nil and why: "network", "code" (not the code of this حق), "busy", "full", "find".

The line is TLS with keys made for each connection. Nobody has a certificate at home, so both sides prove that they know the code,
bound to this very connection: whoever stands between them has other keys on each side, and the proof fails. The code has 80 bits.
]]
local lfs = require("libs/libkoreader-lfs")
local buffer = require("string.buffer")

local Truth = { PORT = 7305, FOLDER = "Truth", BACK = "Truth-back", NAME = "حق", APPS = "Apps of this phone", WITHIN = "Inside UniOS", CHUNK = 256 * 1024,
    SPARE = 1024 * 1024 * 1024, -- so much stays free on حق, or Android itself stops working
    ROUNDS = 3,
    QUIET = 10, -- seconds without a word on the line
    LONG = 200 * 1024 * 1024 } -- a file whose sum takes a while

local function sha2() return require("ffi/sha2") end
local function clock() return require("socket").gettime() end

---------------------------------------------------------------- pure parts

local LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" -- none that looks like another

--- 10 bytes nobody can guess -> "ABCD-EFGH-JKLM-NPQR"
function Truth.newCode(bytes)
    local out, bits, held = {}, 0, 0
    for i = 1, 10 do
        held, bits = held * 256 + bytes:byte(i), bits + 8
        while bits >= 5 do
            local unit = 2 ^ (bits - 5)
            local v = math.floor(held / unit)
            out[#out + 1] = LETTERS:sub(v + 1, v + 1)
            held, bits = held - v * unit, bits - 5
        end
    end
    return (table.concat(out):gsub("(....)(....)(....)(....)", "%1-%2-%3-%4"))
end

--- What a person typed -> the code, or nil. An address may follow it: "ABCD-EFGH-JKLM-NPQR 192.168.1.7".
function Truth.readCode(text)
    text = tostring(text or "")
    local address = text:match("%f[%d](%d+%.%d+%.%d+%.%d+)%f[^%d%.]")
    if address then text = text:gsub(address:gsub("%.", "%%."), "", 1) end
    local code = text:upper():gsub("[%s%-]", "")
    if #code ~= 16 or code:find("[^" .. LETTERS .. "]") then return nil end
    return (code:gsub("(....)(....)(....)(....)", "%1-%2-%3-%4")), address
end

function Truth.proof(code, side, binding) return sha2().hmac(sha2().sha256, code, "unios truth 1 " .. side .. binding) end

function Truth.esc(s) return (s:gsub("[%c%%]", function(c) return ("%%%02X"):format(c:byte()) end)) end
function Truth.unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

--- A path of another device is taken only when it stays inside its folder.
function Truth.fine(path)
    if path == "" or #path > 3000 or path:sub(1, 1) == "/" or path:find("%z") then return false end
    for part in (path .. "/"):gmatch("(.-)/") do
        if part == "" or part == "." or part == ".." or #part > 255 then return false end
    end
    return true
end

--- A name of a device as a folder's name.
function Truth.folderName(name)
    name = tostring(name):gsub('[%c/\\:*?"<>|]', " "):gsub("%s+", " "):gsub("^[%s%.]+", ""):gsub("[%s%.]+$", ""):gsub("^=+", "")
    return name ~= "" and name:sub(1, 80) or "phone"
end

function Truth.line(e) return table.concat({ e.sha, ("%d"):format(e.size), ("%d"):format(e.time), Truth.esc(e.path), Truth.esc(e.at or "") }, "\t") end

--- One line of a .files list, or nil. "-" instead of the sum: the file is not there any more in the wanted form.
function Truth.read(l)
    local sha, size, time, path, at = l:match("^(%S+)\t(%d+)\t(%-?%d+)\t([^\t]+)\t?([^\t]*)$")
    if not sha or not (sha == "-" or #sha == 64 and not sha:find("%X")) then return nil end
    path, at = Truth.unesc(path), Truth.unesc(at)
    if not Truth.fine(path) then return nil end
    return { sha = sha, size = tonumber(size), time = tonumber(time), path = path, at = at ~= "" and at or nil }
end

--- What a person has to know before a reset. r: the answer of Truth.send. -> are all files on حق that UniOS can see?
function Truth.whole(r) return r ~= nil and r.checked == true and (r.here or 0) > 0 and #r.unread == 0 and #r.missing == 0 and #r.closed == 0 end

--- Android shows nobody the private folders of the apps: that is known and said, and no fault of this copy.
function Truth.private(path) return path:find("^Android/data") ~= nil or path:find("^Android/obb") ~= nil end

---------------------------------------------------------------- files

local function teller(path)
    local at = 0
    return function(t, now)
        if not path or not now and clock() - at < 0.5 then return end
        at = clock()
        local f = io.open(path .. ".new", "wb")
        if f then
            f:write(buffer.encode(t))
            f:close()
            os.rename(path .. ".new", path)
        end
    end
end

--- How far the work is, for the window: the last thing it told, or nil.
function Truth.told(path)
    local f = io.open(path, "rb")
    if not f then return end
    local s = f:read("*a")
    f:close()
    local ok, t = pcall(buffer.decode, s)
    return ok and type(t) == "table" and t or nil
end

--- Is it really not there? Only then may a file count as deleted; any other error means that it can't be read. -> gone, attributes
local function gone(path, look)
    local a, _, errno = (look or lfs.attributes)(path)
    return not a and (errno == 2 or errno == 20), a -- no such file; a part of its path is no folder any more
end

--- All files below home. -> list of { path, size, time, real }, list of folders that can't be read, list of links, pipes and the like
function Truth.walk(home, extra, tick)
    local list, closed, odd = {}, {}, {}
    local function shut(path) if not Truth.private(path) then closed[#closed + 1] = path ~= "" and path or home end end
    local own = extra and extra.own or {}
    local todo = { "" }
    while #todo > 0 do
        local dir = table.remove(todo)
        local ok, iter, state = pcall(lfs.dir, dir == "" and home or home .. "/" .. dir)
        if not ok then if dir == "" or not gone(home .. "/" .. dir) then shut(dir) end else
            for name in iter, state do
                if name ~= "." and name ~= ".." then
                    local path = dir == "" and name or dir .. "/" .. name
                    local missing, a = gone(home .. "/" .. path, lfs.symlinkattributes)
                    if not a then if not missing then shut(path) end
                    elseif a.mode == "directory" then
                        todo[#todo + 1] = path -- a folder Truth too: this phone was حق once and may hold the only copy of others
                    elseif a.mode == "file" and not own[home .. "/" .. path] and not path:find("^" .. Truth.FOLDER .. "/%.part%-") and not path:find("^%.truth/") then
                        list[#list + 1] = { path = path, size = a.size, time = a.modification, real = home .. "/" .. path }
                        if tick then tick(#list) end
                    elseif a.mode ~= "file" then odd[#odd + 1] = path end
                end
            end
        end
    end
    for _, path in ipairs(extra and extra.closed or {}) do closed[#closed + 1] = path end
    for _, path in ipairs(extra and extra.odd or {}) do odd[#odd + 1] = path end
    local here = #list
    for _, e in ipairs(extra or {}) do
        local missing, a = gone(e.real)
        if not a and not missing then closed[#closed + 1] = e.path end
        if a and a.mode == "file" then list[#list + 1] = { path = e.path, size = a.size, time = a.modification, real = e.real } end
    end
    table.sort(list, function(a, b) return a.path < b.path end)
    return list, closed, odd, here
end

-- What lies inside UniOS itself and goes with it when the phone is reset. Programs, caches and downloaded models are not data of a person.
Truth.INSIDE = {
    { "app_apps", function(p) return not (p:find("^[^/]+/Caches/") or p:find("^[^/]+/Tmp/") or p:find("^[^/]+/Logs/") or p:find("/%.gradle/") or p:find("/%.m2/") or p:find("/%.cache/")) end },
    { "files/songs" }, { "files/imported" }, { "no_backup/gaze" },
    { "files", function(p) return p == "matrix.csv" or p == "events.jsonl" or p == "signals.tsv" or p:find("^words%-[^/]+%.events$") ~= nil end, flat = true },
}
--- Keys and passwords stay on their device: Truth can be read by every app that may see the storage.
function Truth.key(p)
    p = "/" .. p
    return p:find("/%.ssh/") or p:find("/%.gnupg/") or p:find("/%.config/gh/") or p:find("/%.git%-credentials$") or p:find("/%.netrc$") or p:find("/%.docker/") or p:find("/%.aws/") and true or false
end

--- base: Android's private folder of UniOS. -> files for the walk, as { path, real }
function Truth.inside(base)
    local out, closed, odd, keys = {}, {}, {}, 0
    for _, part in ipairs(Truth.INSIDE) do
        local dir = base .. "/" .. part[1]
        local list = {}
        if part.flat then
            local ok, iter, state = pcall(lfs.dir, dir)
            if ok then for name in iter, state do list[#list + 1] = { path = name } end else closed[#closed + 1] = dir end
        elseif lfs.attributes(dir, "mode") == "directory" then
            local shut, others
            list, shut, others = Truth.walk(dir)
            for _, p in ipairs(others) do if not Truth.key(p) and (not part[2] or part[2](p)) then odd[#odd + 1] = Truth.WITHIN .. "/" .. part[1] .. "/" .. p end end
            for _, p in ipairs(shut) do if not Truth.key(p .. "/") and (not part[2] or part[2](p .. "/")) then closed[#closed + 1] = Truth.WITHIN .. "/" .. part[1] .. "/" .. p end end
        end
        for _, e in ipairs(list) do
            if Truth.key(e.path) then keys = keys + 1
            elseif not part[2] or part[2](e.path) then -- a folder among them is left out by the walk
                out[#out + 1] = { path = Truth.WITHIN .. "/" .. part[1] .. "/" .. e.path, real = dir .. "/" .. e.path }
            end
        end
    end
    return out, closed, odd, keys
end

--- What "pm list packages -3 -f" says -> { { id, dir, apk }, … }
function Truth.apps(text)
    local out = {}
    for l in text:gmatch("[^\r\n]+") do
        local path, id = l:match("^package:(/.+%.apk)=([%w_%.]+)$")
        if id then out[#out + 1] = { id = id, apk = path } end
    end
    return out
end

--- What "pm path <id>" says -> { path, … }: the app and its parts for this screen and language. Without all of them it can't be installed.
function Truth.parts(text)
    local out = {}
    for l in text:gmatch("[^\r\n]+") do out[#out + 1] = l:match("^package:(/.+%.apk)$") end
    return out
end

--- A path as the shared storage of Android takes it: : ? * " < > | \\ and control characters are not possible there.
function Truth.safe(path)
    return (path:gsub("[^/]+", function(part)
        return (part:gsub('[%c:?*"<>|\\]', "_"))
    end))
end

local function inLua(path, size, tick)
    local f = io.open(path, "rb")
    if not f then return nil end
    local h = sha2().sha256()
    while true do
        local b, wrong
        if size > 0 then b, wrong = f:read(math.min(Truth.CHUNK, size)) end
        if not b then
            f:close()
            return not wrong and h() or nil
        end
        h(b)
        size = size - #b
        tick(0)
    end
end

--- The system's own program does it: Lua is up to a hundred times slower where LuaJIT may not compile.
local function outside(path, size)
    if path:find("[%c'\"\\$`]") then return nil end
    local function ask(command)
        local p = io.popen(command)
        local answer = p and p:read("*l")
        if p then p:close() end
        local sha = answer and answer:match("^(%x+)%s")
        return sha and #sha == 64 and sha or nil
    end
    local sha = ask("sha256sum '" .. path .. "' 2>/dev/null")
    if not sha or lfs.attributes(path, "size") == size then return sha end
    -- it grew meanwhile. When head fails, the word behind it makes a sum that no file has.
    return ask(("{ head -c %d '%s' || echo failed; } 2>/dev/null | sha256sum"):format(size, path))
end

--- The sum of a file as long as it is now, also when it grows meanwhile, and its size; nil when it can't be read. tick(0) comes while it takes long, tick(size) at the end.
function Truth.sum(path, tick)
    tick = tick or function() end
    local size, sha = lfs.attributes(path, "size"), nil
    if not size then return nil end
    if size > Truth.LONG then -- beside this process, so that the other side hears something meanwhile
        local util = require("ffi/util")
        local pid, fd = util.runInSubProcess(function(_pid, out) util.writeToFD(out, outside(path, size) or "-", true) end, true)
        if pid then
            while util.getNonBlockingReadSize(fd) == 0 and not util.isSubProcessDone(pid) do
                util.usleep(200000)
                local ok, why = pcall(tick, 0)
                if not ok then util.terminateSubProcess(pid) util.readAllFromFD(fd) util.isSubProcessDone(pid, true) error(why, 0) end
            end
            sha = util.readAllFromFD(fd)
            util.isSubProcessDone(pid, true)
            sha = sha and sha:match("^%x+$")
        end
    elseif size > Truth.CHUNK then sha = outside(path, size) end
    sha = sha or inLua(path, size, tick)
    if sha then tick(size) end
    return sha, size
end

--- Bytes that are free where path lies; huge when nobody can tell.
function Truth.free(path)
    local d = require("util").diskUsage(path)
    return d.available or d.total and d.used and d.total - d.used or math.huge
end

--- Bytes that are used where path lies, and how many it has; nil when nobody can tell.
function Truth.usage(path)
    local d = require("util").diskUsage(path)
    if d.used and d.total and d.total > 0 then return d.used, d.total end
end

local function folderOf(path) return path:match("^(.*)/[^/]*$") end

---------------------------------------------------------------- the line

local function secure(sock, side)
    local ssl = require("ssl")
    sock:settimeout(20)
    -- SECLEVEL=0: libssl hides the ciphers without a certificate otherwise; the one here is a fresh P-256 key and AES-256
    local conn = ssl.wrap(sock, { mode = side == "phone" and "client" or "server", protocol = "tlsv1_2", verify = "none", curve = "prime256v1",
        ciphers = "AECDH-AES256-SHA:@SECLEVEL=0", options = { "all", "no_ticket", "no_renegotiation" } })
    if not conn then sock:close() return nil end
    conn:settimeout(20)
    if not conn:dohandshake() then conn:close() return nil end
    local mine, other = conn:getfinished(), conn:getpeerfinished()
    if not mine or not other then conn:close() return nil end
    local binding = side == "phone" and mine .. other or other .. mine
    return conn, binding
end

local function same(a, b) -- takes as long for a wrong one
    if type(a) ~= "string" or #a ~= #b then return false end
    local bit, d = require("bit"), 0
    for i = 1, #a do d = bit.bor(d, bit.bxor(a:byte(i), b:byte(i))) end
    return d == 0
end

local function send(conn, s)
    local at = 1
    while at <= #s do
        local n, _, some = conn:send(s, at)
        if not n and (some or 0) < at then error("network", 0) end
        at = (n or some) + 1
    end
end

-- LuaSec reads a line of any length; nobody without the code comes so far as to send a long one, but for the first.
local function line(conn)
    local l = conn:receive("*l")
    if not l then error("network", 0) end
    return l
end

--- Reads size bytes into f.
local function take(conn, f, size, tick)
    while size > 0 do
        local want = math.min(size, 65536)
        local s = conn:receive(want)
        if not s then error("network", 0) end
        if not f:write(s) then error("full", 0) end
        size = size - #s
        tick(#s)
    end
end

--- While something takes long here: tells the other side now and then that this one is still there.
local function awake(conn)
    local told = clock()
    return function()
        if clock() - told > Truth.QUIET then
            told = clock()
            send(conn, "N\n")
        end
    end
end

--- The next answer; "N" only says that the other side is still there.
local function answered(conn)
    local l
    repeat l = line(conn) until l ~= "N"
    return l
end

---------------------------------------------------------------- حق

local Store = {}
Store.__index = Store

--- Pure: does a file of this path belong to all devices? apps/kos/truthsync.lua says it.
function Truth.shared() return false end

-- had: every sum this device ever had under such a path. gone: paths it deleted; their files stay here. struck: the sum before a "-".
local function newPhone(id, name) return { id = id, name = name, files = {}, broken = {}, had = {}, gone = {}, struck = {} } end

--- A line of a list, read or just written. When a path had another sum before on the same device, that one is the older version of it
-- (later[path][old sum][new sum]): this order needs no clock, and so a file can be told to be out of date on another device.
function Store:learn(p, e)
    local old = p.files[e.path]
    local before = old and old.sha or p.struck[e.path]
    if e.sha == "-" then
        p.struck[e.path], p.files[e.path] = before, nil
        return
    end
    if before and before ~= e.sha then
        local at = self.later[e.path]
        if not at then at = {} self.later[e.path] = at end
        at[before] = at[before] or {}
        at[before][e.sha] = true
        if e.at and e.at == "=" .. e.path and self.sums[before] == e.at then self.sums[before] = nil end -- written over: the older content is not there any more
    end
    p.files[e.path], p.struck[e.path], p.gone[e.path], self.known[e.sha] = e, nil, nil, true
    if Truth.shared(e.path) then p.had[e.sha] = true end
    -- "=path" is a file of حق itself, outside of Truth: good enough to give on, but no copy that counts before a reset
    -- "?": only the device itself has it, حق has no room
    if e.at and e.at ~= "?" and (e.at:sub(1, 1) ~= "=" or not self.sums[e.sha]) then self.sums[e.sha] = e.at end
end

--- Where a file of a list really lies.
function Store:real(at) return at:sub(1, 1) == "=" and self.home .. "/" .. at:sub(2) or self.root .. "/" .. at end

--- One line of the list of p.
function Store:heard(p, l)
    local e = Truth.read(l)
    local what, sum = l:match("^#(%a+)\t(%x+)$")
    if what == "damaged" then p.broken[sum] = true elseif what == "mended" then p.broken[sum] = nil end
    local at, n, b = l:match("^#checked\t(%d+)\t(%d+)\t(%d+)$")
    if at then p.checked = { at = tonumber(at), files = tonumber(n), bytes = tonumber(b) }
    elseif e and e.sha == "-" then self:learn(p, e) p.checked = nil
    elseif e and e.at and Truth.fine(e.at) then self:learn(p, e)
    elseif l:find("^#gone\t") then p.gone[Truth.unesc(l:sub(7))] = true
    elseif l:find("^#address\t") then p.address = l:match("\t([%d%.]+)$") end
end

--- The lists of all devices in root.
function Truth.store(root)
    local s = setmetatable({ root = root, home = folderOf(root), phones = {}, sums = {}, later = {}, known = {} }, Store)
    for name in lfs.dir(root) do
        if name:match("%.files$") then
            local f = io.open(root .. "/" .. name, "rb")
            local id = f and (f:read("*l") or ""):match("^#unios%-truth 1\t(%x+)")
            if id then
                local p = newPhone(id, (name:gsub("%.files$", "")))
                for l in f:lines() do s:heard(p, l) end
                s.phones[id] = p
            end
            if f then f:close() end
        end
    end
    for _, p in pairs(s.phones) do for sum in pairs(p.broken) do s.sums[sum] = nil end end -- it has to come again
    return s
end

function Store:phone(id, name)
    local p = self.phones[id]
    if p then return p end
    name = Truth.folderName(name)
    local try, n = name, 1
    while lfs.attributes(self.root .. "/" .. try .. ".files", "mode") or lfs.attributes(self.root .. "/" .. try, "mode") do
        n = n + 1
        try = name .. " " .. n
    end
    p = newPhone(id, try)
    local f = io.open(self.root .. "/" .. try .. ".files", "wb")
    if not f then error("full", 0) end
    f:write("#unios-truth 1\t", id, "\n")
    f:close()
    self.phones[id] = p
    return p
end

function Store:write(p, lines)
    local f = io.open(self.root .. "/" .. p.name .. ".files", "ab")
    local ok = f and f:write(lines)
    if f then ok = f:close() and ok end
    if not ok then error("full", 0) end
end

function Store:note(p, e)
    self:write(p, Truth.line(e) .. "\n")
    self:learn(p, e)
end

--- The copy at `at` is damaged. It may stand for files of other devices too: they are not read back any more, until it comes again.
function Store:damaged(sha, at)
    if self.sums[sha] == at then self.sums[sha] = nil end
    for _, p in pairs(self.phones) do
        local hit = false
        for _, e in pairs(p.files) do hit = hit or e.sha == sha and e.at == at end
        if hit and not p.broken[sha] then
            p.broken[sha] = true
            local f = io.open(self.root .. "/" .. p.name .. ".files", "ab")
            if f then f:write("#damaged\t", sha, "\n") f:close() end
        end
    end
end

--- A new copy came: every device that has this content points to it.
function Store:mend(new)
    for _, p in pairs(self.phones) do
        for path, e in pairs(p.files) do
            if e.sha == new.sha and e.at ~= new.at then self:note(p, { sha = e.sha, size = e.size, time = e.time, path = path, at = new.at }) end
        end
        if p.broken[new.sha] then
            p.broken[new.sha] = nil
            local f = io.open(self.root .. "/" .. p.name .. ".files", "ab")
            if f then f:write("#mended\t", new.sha, "\n") f:close() end
        end
    end
end

--- The window of حق shows when a device was last read back whole.
function Store:checked(p, files, bytes)
    local f = io.open(self.root .. "/" .. p.name .. ".files", "ab")
    if not f then return end
    for sum in pairs(p.broken) do f:write("#mended\t", sum, "\n") end -- the device has no such file any more
    p.broken = {}
    p.checked = { at = os.time(), files = files, bytes = bytes }
    f:write(("#checked\t%d\t%d\t%d\n"):format(p.checked.at, files, bytes))
    f:close()
end

--- Is this content there already, for whichever device? Its size is looked at now, its bytes at the end (V).
function Store:has(sha, size, quick)
    local at = self.sums[sha]
    if not at or not quick and at:sub(1, 1) == "=" then return nil end
    return lfs.attributes(self:real(at), "size") == size and at or nil
end

--- Where a new file goes: under its own name, or beside an older one of that name.
function Store:place(p, e)
    local path = Truth.safe(e.path)
    local at = p.name .. "/" .. path
    if not lfs.attributes(self.root .. "/" .. at, "mode") then return at end
    local stem, ending = path:match("^(.*[^/])(%.[^%./]+)$")
    if not stem then stem, ending = path, "" end
    at = p.name .. "/" .. stem .. "~" .. e.sha:sub(1, 12) .. ending
    local n = 1
    while lfs.attributes(self.root .. "/" .. at, "mode") do -- damaged and sent again
        n = n + 1
        at = p.name .. "/" .. stem .. "~" .. e.sha:sub(1, 12) .. "~" .. n .. ending
    end
    return at
end

local Commands = {}

--- F sum size time path: a file. Answers D (there), or S <from> and then takes the bytes; D, E changed.
function Commands.F(c, rest)
    local e = Truth.read(rest)
    if not e or e.sha == "-" then error("network", 0) end
    e.at = nil
    local s = c.store
    e.at = s:has(e.sha, e.size, c.quick)
    if e.at then
        s:note(c.phone, e)
        return send(c.conn, "D\n")
    end
    local part = s.root .. "/.part-" .. e.sha
    local from = lfs.attributes(part, "size") or 0
    if from > e.size then from = 0 end
    local free = Truth.free(s.root)
    if free < e.size - from + Truth.SPARE then
        if c.quick then -- the device keeps the only copy; the others hear where it is
            local before = c.phone.files[e.path]
            e.at = "?"
            if not before or before.sha ~= e.sha or before.at ~= "?" then s:note(c.phone, e) end
            return send(c.conn, "E full\n")
        end
        send(c.conn, "E full\n")
        error("full", 0)
    end
    local f = io.open(part, from > 0 and "ab" or "wb")
    if not f then send(c.conn, "E full\n") error("full", 0) end
    send(c.conn, ("S %d\n"):format(from))
    local ok, wrong = pcall(take, c.conn, f, e.size - from, function(n)
        c.bytes = c.bytes + n
        c.tell{ phone = c.phone.name, path = e.path, files = c.files, bytes = c.bytes }
    end)
    if ok then require("ffi/util").fsyncOpenedFile(f) end
    local closed = f:close()
    if not ok then error(wrong, 0) end
    if not closed then error("full", 0) end
    if Truth.sum(part, awake(c.conn)) ~= e.sha then
        os.remove(part) -- our own half file, not one of the user's
        return send(c.conn, "E changed\n")
    end
    local at = s:place(c.phone, e)
    local function move() return require("util").makePath(folderOf(s.root .. "/" .. at)) and os.rename(part, s.root .. "/" .. at) end
    if not move() then -- a name this storage does not take (too long, say): it lies under its sum, the list knows its real name
        at = c.phone.name .. "/.names/" .. e.sha
        if not move() then send(c.conn, "E name\n") return end
    end
    lfs.touch(s.root .. "/" .. at, e.time)
    e.at = at
    local known = s.known[e.sha] -- does a list already name it, with a damaged copy or with none in Truth?
    s:note(c.phone, e)
    if known then s:mend(e) end
    c.files = c.files + 1
    send(c.conn, "D\n")
end

--- T bytes: is there room for so much? Answers the bytes that are missing.
function Commands.T(c, rest)
    local free = Truth.free(c.store.root)
    send(c.conn, ("%d\n"):format(math.max(0, tonumber(rest) + Truth.SPARE - free)))
end

--- V: reads every file of this device back from the storage. P done total …, B path for each wrong one, then V files bytes.
function Commands.V(c)
    local s, total, done, files, told = c.store, 0, 0, 0, 0
    local bad = 0
    local by = {} -- a file that stands for several is read once
    for _, e in pairs(c.phone.files) do
        if not by[e.at] then by[e.at] = {} total = total + e.size end
        table.insert(by[e.at], e)
        files = files + 1
    end
    for at, all in pairs(by) do
        local sum = Truth.sum(s:real(at), function(n)
            done = done + n
            if clock() - told > 0.5 then
                told = clock()
                send(c.conn, ("P %d %d\n"):format(done, total))
                c.tell{ phone = c.phone.name, checking = true, bytes = done, total = total }
            end
        end)
        for _, e in ipairs(all) do
            if sum ~= e.sha then
                s:damaged(e.sha, at)
                s:note(c.phone, { sha = "-", size = 0, time = 0, path = e.path })
                files, bad = files - 1, bad + 1
                send(c.conn, "B " .. Truth.esc(e.path) .. "\n")
            end
        end
    end
    if bad == 0 then s:checked(c.phone, files, total) end
    send(c.conn, ("V %d %d\n"):format(files, total))
    c.tell({ phone = c.phone.name, checked = true, files = files, bytes = total }, true)
end

--- L: the devices, one a line, then an empty one.
function Commands.L(c)
    for id, p in pairs(c.store.phones) do
        local n, b = 0, 0
        for _, e in pairs(p.files) do n, b = n + 1, b + e.size end
        if n > 0 and id ~= c.o.id then send(c.conn, table.concat({ id, n, ("%d"):format(b), Truth.esc(p.name) }, "\t") .. "\n") end
    end
    send(c.conn, "\n")
end

--- M id: the files of a device, one a line, then an empty one.
function Commands.M(c, id)
    local out = {}
    local p = c.store.phones[id] or { files = {}, gone = {} }
    for _, e in pairs(p.files) do -- damaged ones too: a phone after its reset must hear of them
        if c.quick or c.phone_id ~= id or e.at:sub(1, 1) ~= "=" then
            out[#out + 1] = Truth.line{ sha = e.sha, size = e.size, time = e.time, path = e.path, at = c.quick and (p.gone[e.path] and "gone" or e.at:sub(1, 1) ~= "=" and not c.store:has(e.sha, e.size, true) and "lost") or nil } .. "\n"
        end
        if #out > 500 then send(c.conn, table.concat(out)) out = {} end
    end
    send(c.conn, table.concat(out) .. "\n")
end

--- G id path: its size and its bytes, or - when it can't be read.
function Commands.G(c, rest)
    local id, path = rest:match("^(%x+)\t(.+)$")
    local e = id and c.store.phones[id] and c.store.phones[id].files[Truth.unesc(path)]
    local at = e and c.store:real(e.at)
    local f = e and lfs.attributes(at, "size") == e.size and io.open(at, "rb")
    if not f then return send(c.conn, "-\n") end
    send(c.conn, ("%d\n"):format(e.size))
    local left = e.size
    while left > 0 do
        local s = f:read(math.min(left, 65536))
        if not s then f:close() error("network", 0) end
        send(c.conn, s)
        left = left - #s
    end
    f:close()
end

function Commands.N() end -- still there

--- The conversation with one device.
function Truth.talk(sock, o, store, tell)
    o.peer = sock:getpeername()
    local conn, binding = secure(sock, "truth")
    if not conn then return end
    local ok = pcall(function()
        local hello = conn:receive(512) -- a fixed length, so that a stranger can't send a line without an end
        local proof, id, name = tostring(hello):match("^UNIOS%-TRUTH 1 (%x+) (%x+) ([^\n]*)\n")
        if not proof or not same(proof, Truth.proof(o.code, "phone", binding)) or #id ~= 32 then
            conn:send("no\n")
            return
        end
        send(conn, Truth.proof(o.code, "truth", binding) .. " " .. Truth.esc(o.name) .. "\n")
        local c = { address = o.peer, conn = conn, store = store, files = 0, bytes = 0, tell = tell, phone_id = id, o = o }
        name = Truth.unesc(name)
        setmetatable(c, { __index = function(t, k) -- a device that only fetches gets no folder
            if k == "phone" then
                local p = store:phone(id, name)
                rawset(t, k, p)
                return p
            end
        end })
        conn:settimeout(180)
        while true do
            local l = line(conn)
            local command = (not o.only or o.only:find(l:sub(1, 1), 1, true)) and Commands[l:sub(1, 1)]
            if not command then return end
            command(c, l:sub(3))
        end
    end)
    conn:close()
    return ok
end

function Truth.serve(o)
    local server, why
    for i = 1, 10 do -- the one before may just be going
        server, why = require("socket").bind("*", o.port or Truth.PORT, 8)
        if server then break end
        if i < 10 then require("ffi/util").usleep(300000) end
    end
    if not server then return nil, why and "busy" end
    if not require("util").makePath(o.root) then return nil, "full" end
    -- pictures of all devices belong into the gallery of حق, so no .nomedia here
    local store, tell = Truth.store(o.root), teller(o.state)
    tell({ waiting = true }, true)
    server:settimeout(30) -- it only wakes up for a device
    while true do
        local sock = server:accept()
        if sock then Truth.talk(sock, o, store, tell) end
        if store.handover then server:close() return { handover = true, pour = store.pour } end
    end
end

---------------------------------------------------------------- the other devices

--- This device's own address in the network at home.
function Truth.address()
    local udp = require("socket").udp()
    if not udp or not udp:setpeername("192.0.2.1", 9) then return nil end -- nothing is sent
    local ip = udp:getsockname()
    udp:close()
    return ip and ip ~= "0.0.0.0" and not ip:find("^127%.") and ip or nil
end

local function connect(o, address, port)
    local socket = require("socket")
    local sock = socket.tcp()
    sock:settimeout(5)
    if not sock:connect(address, port or o.port or Truth.PORT) then sock:close() return nil, "network" end
    local conn, binding = secure(sock, "phone")
    if not conn then return nil, "busy" end -- حق talks with one device at a time; it answers when that one is done
    local hello = ("UNIOS-TRUTH 1 %s %s "):format(Truth.proof(o.code, "phone", binding), o.id)
    local name = Truth.esc(Truth.folderName(o.name))
    hello = hello .. name .. "\n"
    conn:send(hello .. (" "):rep(512 - #hello))
    local proof, its = tostring(conn:receive("*l")):match("^(%x+) (.*)$")
    if not proof or not same(proof, Truth.proof(o.code, "truth", binding)) then conn:close() return nil, "code" end
    conn:settimeout(180)
    return conn, Truth.unesc(its)
end

--- Asks all 254 addresses of this network at once who listens on the port; the code tells which one is حق.
function Truth.find(o)
    local socket = require("socket")
    local own = o.own or Truth.address()
    local net = own and own:match("^(%d+%.%d+%.%d+%.)")
    if not net then return nil, "network" end
    if o.only and net ~= o.only then return nil, "away" end -- by itself it never searches a network where حق was not before
    if o.hint then
        local conn = connect(o, o.hint)
        if conn then conn:close() return o.hint end
    end
    local waiting, address = {}, {}
    for i = 1, 254 do
        local ip = net .. i
        if ip ~= own or o.own then
            local s = socket.tcp()
            if s then
                s:settimeout(0)
                s:connect(ip, o.port or Truth.PORT)
                waiting[#waiting + 1], address[s] = s, ip
            end
        end
    end
    local found, till = {}, clock() + 3
    while #waiting > 0 and clock() < till do
        local _, ready = socket.select(nil, waiting, till - clock())
        for _, s in ipairs(ready) do
            if s:getpeername() then found[#found + 1] = address[s] end
            for i = #waiting, 1, -1 do if waiting[i] == s then table.remove(waiting, i) end end
        end
        if #ready == 0 then break end
    end
    for s in pairs(address) do s:close() end
    local why = "find"
    for _, ip in ipairs(found) do
        local conn, wrong = connect(o, ip)
        if conn then conn:close() return ip end
        why = wrong
    end
    return nil, why
end

local function manifest(conn, id)
    send(conn, "M " .. id .. "\n")
    local out, n = {}, 0
    while true do
        local l = line(conn)
        if l == "" then return out, n end
        local e = Truth.read(l)
        if e then out[e.path], n = e, n + 1 end
    end
end

--- Works with a line that may break: `work(conn)` starts again, and what is done stays done.
local function steady(o, tell, work)
    local broken = 0
    while true do
        local address, why = o.address, nil
        if not address then address, why = Truth.find(o) end
        local conn, name
        if address then conn, name = connect(o, address) if not conn then why = name end end
        if why == "away" then return nil, why end
        if conn then
            o.found = address
            local steps = 0
            local ok, res, wrong = pcall(work, conn, name, function() steps = steps + 1 end)
            conn:close()
            if ok then return res, wrong end
            why = res
            if why ~= "network" then return nil, tostring(why) end
            if steps > 0 then broken = 0 end
        end
        if why == "code" then return nil, why end
        if why ~= "busy" then broken = broken + 1 end
        if broken > (o.tries or 20) then return nil, why end
        tell({ again = why }, true)
        require("ffi/util").sleep(why == "busy" and 5 or math.min(broken, 10))
    end
end

--- Offers a file to حق and sends its bytes when they are wanted. -> its answer
local function give(conn, e, sha, count)
    send(conn, "F " .. Truth.line{ sha = sha, size = e.size, time = e.time, path = e.path } .. "\n")
    local answer = answered(conn)
    if answer:sub(1, 1) ~= "S" then return answer end
    local file = io.open(e.real, "rb")
    if not file then error("network", 0) end
    local from = tonumber(answer:sub(3))
    file:seek("set", from)
    local left = e.size - from
    while left > 0 do
        local s = file:read(math.min(left, 65536))
        -- it became shorter: the rest is filled, the sum is wrong, and it is sent anew
        s = s or ("\0"):rep(math.min(left, 65536))
        send(conn, s)
        left = left - #s
        count(#s)
    end
    file:close()
    return answered(conn)
end

function Truth.send(o)
    local tell = teller(o.state)
    -- [path] = { size, time, sha, sure }: sums made in this run. Never those of an earlier one: other content can have the same size and time.
    local seen = {}
    return steady(o, tell, function(conn, name, step)
        local r = { name = name, unread = {}, moving = {}, missing = {}, closed = {}, files = 0, bytes = 0 }
        local quiet = clock()
        local function alive()
            if clock() - quiet > Truth.QUIET then quiet = clock() send(conn, "N\n") end
        end
        local function sum(e, tick)
            local s = seen[e.path]
            if s and s.sure and s.size == e.size and s.time == e.time then return s.sha end
            local begun = os.time()
            local sha, size = Truth.sum(e.real, function(n) alive() tick(n) end)
            if not sha then return nil end
            e.size = size
            s = { sha = sha, size = size, time = e.time, path = e.path }
            s.sure = e.time < begun - 1 -- one written in this very second may change once more without a new time
            seen[e.path] = s
            return sha
        end
        local there = manifest(conn, o.id)
        local total, done, list
        local function tick(path) return function(n)
            done = done + n
            tell{ name = name, path = path, bytes = done, total = total, files = r.files, of = #list }
        end end
        --- One file. -> true, or nil when it could not be read, or false when it changed under our hands; and whether it was sent
        local function one(e)
            for _ = 1, Truth.ROUNDS do
                local missing, a = gone(e.real)
                if missing then return true end -- it was deleted here
                if not a then return nil end
                e.size, e.time = a.size, a.modification
                local sha = sum(e, function() tell{ name = name, path = e.path, bytes = done, total = total, files = r.files, of = #list } end)
                if not sha then return nil end
                local t = there[e.path]
                if t and t.sha == sha then return true end
                local answer = give(conn, e, sha, tick(e.path))
                quiet = clock()
                if answer == "D" then
                    there[e.path] = { sha = sha, size = e.size }
                    step()
                    return true, true
                elseif answer == "E full" then error("full", 0)
                elseif answer == "E name" then return nil end
                seen[e.path] = nil
            end
            return false
        end
        -- what this work itself writes all the time
        local own = { [tostring(o.gate)] = true, [tostring(o.gate) .. ".read"] = true, [tostring(o.state)] = true, [tostring(o.state) .. ".new"] = true, [tostring(o.secret)] = true }
        local function round()
            local again = {}
            local extra = o.extra and o.extra() or {}
            extra.own, r.no_apps, r.keys = own, extra.no_apps, extra.keys
            tell({ name = name, looking = 0 }, true)
            list, r.closed, r.odd, r.here = Truth.walk(o.home, extra, function(n) alive() tell{ name = name, looking = n } end)
            total, done = 0, 0
            r.unread, r.files, r.bytes = {}, 0, 0
            for _, e in ipairs(list) do
                r.bytes = r.bytes + e.size
                local s, t = seen[e.path], there[e.path]
                e.known = s and s.sure and t and s.size == e.size and s.time == e.time and s.sha == t.sha
                if not e.known then total = total + e.size end
            end
            send(conn, ("T %d\n"):format(total))
            r.short = tonumber(line(conn))
            -- equal files need no room, so more may fit than it seems; when it really does not, F says so
            for _, e in ipairs(list) do
                if not e.known then
                    local before = done + e.size
                    local ok, new = one(e)
                    done = before -- also one that needed no sending, or more than one
                    if ok == nil then r.unread[#r.unread + 1] = e.path
                    elseif new or not ok then again[#again + 1] = e.path end
                    if ok == false then r.moving[#r.moving + 1] = e.path end
                end
                r.files = r.files + 1
                alive()
            end
            return again
        end
        -- until nothing new was found, or what is written all the time was copied three times
        for _ = 1, Truth.ROUNDS do
            r.moving = {}
            r.late = round()
            if #r.late == 0 then break end
        end
        local unread = {}
        for _, p in ipairs(r.unread) do unread[p] = true end
        -- حق reads everything back
        for _ = 1, 2 do
            send(conn, "V\n")
            local bad = 0
            while true do
                local l = line(conn)
                local kind, rest = l:sub(1, 1), l:sub(3)
                if kind == "P" then
                    local n, of = rest:match("^(%d+) (%d+)$")
                    tell{ name = name, checking = true, bytes = tonumber(n), total = tonumber(of) }
                elseif kind == "B" then bad = bad + 1
                elseif kind == "V" then break
                else error("network", 0) end
            end
            there = manifest(conn, o.id)
            if bad == 0 then break end
            for _, e in ipairs(list) do
                if not there[e.path] and not unread[e.path] and one(e) == nil then
                    r.unread[#r.unread + 1], unread[e.path] = e.path, true
                end
            end
        end
        for _, e in ipairs(list) do
            local s = seen[e.path]
            if not unread[e.path] and not (s and there[e.path] and there[e.path].sha == s.sha) and not gone(e.real) then r.missing[#r.missing + 1] = e.path end
        end
        r.checked, r.at = #r.missing == 0, os.time()
        tell({ name = name, result = r }, true)
        return r
    end)
end

function Truth.phones(o)
    o.tries = 1
    return steady(o, teller(nil), function(conn)
        send(conn, "L\n")
        local out = {}
        while true do
            local l = line(conn)
            if l == "" then break end
            local id, n, b, name = l:match("^(%x+)\t(%d+)\t(%d+)\t(.*)$")
            if id then out[#out + 1] = { id = id, files = tonumber(n), bytes = tonumber(b), name = Truth.folderName(Truth.unesc(name)) } end
        end
        table.sort(out, function(a, b) return a.name < b.name end)
        return out
    end)
end

function Truth.back(o)
    local tell = teller(o.state)
    return steady(o, tell, function(conn, name, step)
        local r = { files = 0, bytes = 0, beside = 0, failed = {} }
        local files, all = manifest(conn, o.from.id)
        local total, done = 0, 0
        for _, e in pairs(files) do total = total + e.size end
        local free = Truth.free(o.home)
        for path, e in pairs(files) do
            local function show() tell{ name = name, path = path, bytes = done, total = total, files = r.files, of = all, back = true } end
            show()
            local to, there = nil, false
            local beside = o.home .. "/" .. Truth.BACK .. "/" .. o.from.name .. "/"
            for _, at in ipairs{ o.home .. "/" .. Truth.safe(path), beside .. Truth.safe(path), beside .. e.sha:sub(1, 12) .. "/" .. Truth.safe(path) } do
                to = at
                local a = lfs.attributes(at)
                if not a then break end
                send(conn, "N\n")
                there = a.mode == "file" and a.size == e.size and Truth.sum(at, awake(conn)) == e.sha
                if there then break end
                to = nil
            end
            if there then done = done + e.size
            elseif not to then r.failed[#r.failed + 1] = path -- other files of that name are here
            else
                local f = require("util").makePath(folderOf(to)) and io.open(to .. ".truthpart", "wb")
                if free < e.size + Truth.SPARE / 4 then
                    if f then f:close() os.remove(to .. ".truthpart") end
                    error("full", 0)
                end
                if f then send(conn, "G " .. o.from.id .. "\t" .. Truth.esc(path) .. "\n") end
                local size = f and tonumber(line(conn))
                if size ~= e.size then
                    if f then f:close() os.remove(to .. ".truthpart") end
                    r.failed[#r.failed + 1] = path
                else
                    local ok, wrong = pcall(take, conn, f, size, function(n) done = done + n show() end)
                    local closed = f:close()
                    if not ok or not closed or Truth.sum(to .. ".truthpart", awake(conn)) ~= e.sha then
                        os.remove(to .. ".truthpart")
                        if not ok then error(wrong, 0) end
                        r.failed[#r.failed + 1] = path
                    elseif os.rename(to .. ".truthpart", to) then
                        lfs.touch(to, e.time)
                        free = free - size
                        r.bytes = r.bytes + size
                        if to:sub(1, #o.home + #Truth.BACK + 2) == o.home .. "/" .. Truth.BACK .. "/" then r.beside = r.beside + 1 end
                        step()
                    else r.failed[#r.failed + 1] = path end
                end
            end
            r.files = r.files + 1
        end
        tell({ name = name, back = true, result = r }, true)
        return r
    end)
end

-- For apps/kos/truthsync.lua, which goes on from here: both directions, for all devices.
Truth.inner = { Store = Store, Commands = Commands, steady = steady, manifest = manifest, line = line, answered = answered, send = send, take = take, awake = awake,
    gone = gone, teller = teller, folderOf = folderOf, give = give, clock = clock, connect = connect, talk = Truth.talk }

return Truth
