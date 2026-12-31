-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
All files of a person on all devices, both ways, through حق (functions/fileSync.function). apps/kos/truth.lua has the connection and the store.

    Sync.shared(path)        does a file of this path belong to all devices? What Android, UniOS and Q keep for one device does not
    Sync.plan(store, id)     pure: what a device lacks → { { act = "new" | "replace" | "beside", path, sha, size, time, old, from }, … }
    Sync.sync(o)             runs beside UniOS, on every device but حق → { sent, got, beside, replaced, kept, kept_bytes, … }
    Sync.join(o)             the first talk with a new code: which of the two devices is حق? → "stay" or "you"
    Sync.elect(here, there)  pure: the same question
    Sync.door(o)             runs beside UniOS on every device but حق: gives single files to the others and proves what it has
    Sync.fetch(o, e)         one file from whichever device has it → its path here
    Sync.all(store)          pure: every file of every device → { { path, sha, size, time, names }, … }
    Sync.clean(o)            old versions and builds of this device that others surely have; removes only what o.go names
    Sync.duplicates(store)   writes Truth/duplicates.tsv: which files a device has more than once

Room: حق is the device with the most storage and takes everything first. The others take the essential first, and only as long as they are
not fuller than حق, in percent; so all fill up together. What a device does not have is in its list and comes with a tap.

Rules: nothing is deleted anywhere, but for Sync.clean after the person's yes. A file deleted on one device stays on the others and does not come back to that one. A newer version
replaces the older one only when حق has a copy of the older one. Two versions that nobody can put in order both stay, one beside the
other. What a device has under any name is not sent to it again. A device that runs full keeps what it has; the rest lies on حق.
]]
local lfs = require("libs/libkoreader-lfs")
local Truth = require("apps/kos/truth")
local inner = Truth.inner
local Store, Commands, send, line, answered = inner.Store, inner.Commands, inner.send, inner.line, inner.answered

local Sync = { FRESH = 5, -- a file written in the last seconds may still be written: the next time
    AGAIN = 600, -- so long the files of حق itself count as looked at
    KEEP = 2, -- versions of a program that stay: when the newest one fails, the one before is needed
    PARTS = ".truth", LIST = "duplicates.tsv" }

---------------------------------------------------------------- pure

-- First folders that belong to one device, or that travel in another way (Q: apps/kos/qsettings.lua and Devices).
local OWN = { Android = true, koreader = true, Q = true, UniOS = true, [Truth.FOLDER] = true, [Truth.BACK] = true, [Truth.APPS] = true, [Truth.WITHIN] = true, ["LOST.DIR"] = true }

--- Pure. A folder is asked with "/" at its end.
function Sync.shared(path)
    if OWN[path:match("^[^/]+")] or ("/" .. path):find("/%.") or path:find("^Download/SandboxMemory/") or path:find("^Download/UniOS/") then return false end
    return not Truth.key(path) and not path:find("%.truthpart$") and not path:find("%.crdownload$") and not path:find("%.part$")
end

Truth.shared = Sync.shared

local function set(text) local t = {} for w in text:gmatch("%S+") do t[w] = true end return t end
local SOURCE = set[[lua py kt kts java c h cc cpp hpp rs go js ts tsx jsx mjs css html htm xml json toml yaml yml gradle sh bat ps1 sql swift m mm rb php pl r tex md txt
    csv tsv ipynb formulas function qui cmake properties cfg ini conf svg s asm proto diff patch glsl vert frag cs scala dart vue]]
local PAPERS = set"pdf epub doc docx xls xlsx ppt pptx odt ods odp rtf azw3 mobi djvu fb2 chat record memory"
local PHOTOS = set"jpg jpeg png heic heif webp gif dng raw tif tiff"
local VOICE = set"m4a amr opus ogg wav 3ga"
local FILMS = set"mp4 mkv mov webm avi 3gp mp3 flac aac"
local PROGRAMS = set"apk apks xapk aab qap deb rpm appimage exe msi dmg whl"
local function ending(path) return (path:match("%.([^%./]+)$") or ""):lower() end

--- Pure: how essential a file is: 1 what somebody wrote (source code, documents), 2 photos, 3 voices, 4 films and music, 5 anything else,
-- 6 programs to install and what a build made.
function Sync.rank(path)
    local e = ending(path)
    if SOURCE[e] or PAPERS[e] then return 1 elseif PHOTOS[e] then return 2 elseif VOICE[e] then return 3 elseif FILMS[e] then return 4 end
    return (PROGRAMS[e] or ("/" .. path):find("/build/") or ("/" .. path):find("/target/")) and 6 or 5
end

-- A folder with this name is what a build made only when one of these files lies beside it.
local BUILDS = { build = { "build.gradle", "build.gradle.kts", "CMakeLists.txt" }, target = { "Cargo.toml", "pom.xml" } }

local function newer(a, b) -- "94.10" is newer than "94.9"
    local x, y = a:gmatch("%d+"), b:gmatch("%d+")
    while true do
        local p, q = x(), y()
        if not p or not q then return p ~= nil end
        if tonumber(p) ~= tonumber(q) then return tonumber(p) > tonumber(q) end
    end
end

--- Pure: list of { path } -> what may go when room is needed: programs of which Sync.KEEP newer versions lie in the same folder, and what a
-- build can make again. Never source code, never a program without newer ones.
function Sync.old(list)
    local there, groups, out = {}, {}, {}
    for _, e in ipairs(list) do there[e.path] = true end
    for _, e in ipairs(list) do
        local dir, name = e.path:match("^(.-)([^/]+)$")
        local kind = ending(name)
        if PROGRAMS[kind] then
            local stem, version = name:match("^(.-)[%-_ ]v?(%d[%d%.]*)%.[^%.]+$")
            if stem and stem ~= "" and not stem:lower():find("part") then
                -- a base of UniOS takes only modules of its own first number: each of them keeps its versions
                local key = table.concat({ dir, stem, kind, kind == "qap" and version:match("^%d+") or "" }, "\n")
                groups[key] = groups[key] or {}
                table.insert(groups[key], { e = e, version = version })
            end
        elseif not SOURCE[kind] and not PAPERS[kind] and kind ~= "jar" and kind ~= "so" then
            for folder, beside in pairs(BUILDS) do
                local before = ("/" .. e.path):match("^/(.-)" .. folder .. "/")
                local made = false
                if before and (before == "" or before:sub(-1) == "/") then for _, f in ipairs(beside) do made = made or there[before .. f] end end
                if made then out[#out + 1] = { path = e.path, size = e.size, time = e.time, real = e.real, why = "build" } break end
            end
        end
    end
    for _, g in pairs(groups) do
        table.sort(g, function(a, b) if a.version ~= b.version then return newer(a.version, b.version) end return a.e.path < b.e.path end)
        for i = Sync.KEEP + 1, #g do
            local e = g[i].e
            out[#out + 1] = { path = e.path, size = e.size, time = e.time, real = e.real, why = "old" }
        end
    end
    table.sort(out, function(a, b) if a.why ~= b.why then return a.why == "old" end return a.path < b.path end) -- old versions first
    return out
end

--- Pure: a leads to b by newer versions of this path.
local function leads(later, a, b)
    if not later then return false end
    local todo, been = { a }, { [a] = true }
    while #todo > 0 do
        for next_one in pairs(later[table.remove(todo)] or {}) do
            if next_one == b then return true end
            if not been[next_one] then been[next_one] = true todo[#todo + 1] = next_one end
        end
    end
    return false
end

--- Pure: is version a of this path out of date, because there is b?
local function older(later, a, b)
    if a.sha == b.sha or not leads(later, a.sha, b.sha) then return false end
    if not leads(later, b.sha, a.sha) then return true end
    if a.time ~= b.time then return a.time < b.time end -- changed there and back: only the time is left
    return a.sha < b.sha
end

--- Pure: { [path] = versions that are not out of date, the newest first }, each { sha, size, time, from, names }; and { [sha] = devices that have it }
local function current(store)
    local versions, copies = {}, {}
    for _, p in pairs(store.phones) do
        local seen = {}
        for path, e in pairs(p.files) do
            if not p.gone[path] and not p.broken[e.sha] and Sync.shared(path) then
                if not seen[e.sha] then seen[e.sha], copies[e.sha] = true, (copies[e.sha] or 0) + 1 end
                local v = versions[path]
                if not v then v = {} versions[path] = v end
                local old = v[e.sha]
                if not old then old = { sha = e.sha, size = e.size, time = e.time, from = p.name, names = {} } v[e.sha] = old end
                table.insert(old.names, p.name)
                if p.name < old.from then old.from, old.time, old.size = p.name, e.time, e.size end
            end
        end
    end
    for path, all in pairs(versions) do
        local alive = {}
        for _, a in pairs(all) do
            local old = false
            for _, b in pairs(all) do old = old or older(store.later[path], a, b) end
            if not old then alive[#alive + 1] = a end
        end
        table.sort(alive, function(a, b) if a.time ~= b.time then return a.time > b.time end return a.sha < b.sha end)
        versions[path] = alive
    end
    return versions, copies
end

function Sync.all(store)
    local out = {}
    for path, alive in pairs((current(store))) do
        for _, v in ipairs(alive) do
            table.sort(v.names)
            out[#out + 1] = { path = path, sha = v.sha, size = v.size, time = v.time, names = v.names }
        end
    end
    return out
end

--- Pure: an older version of v that came beside the file earlier, and lies there still: the new one takes its place, or there would be one more each time.
local function placed(store, path, v, have)
    local stem = path:match("^(.*[^/])%.[^%./]+$") or path
    for sha in pairs(store.later[path] or {}) do
        local at = have[sha]
        if at and at ~= path and at:sub(1, #stem + 2) == stem .. " (" and leads(store.later[path], sha, v.sha) and not leads(store.later[path], v.sha, sha) then return at, sha end
    end
end

function Sync.plan(store, id)
    local mine = store.phones[id]
    local have = {}
    for path, e in pairs(mine.files) do
        if not mine.gone[path] and Sync.shared(path) and (not have[e.sha] or path:find(" (", 1, true)) then have[e.sha] = path end
    end
    local versions, copies = current(store)
    local out, planned = {}, {}
    for path, alive in pairs(versions) do
        local here = not mine.gone[path] and mine.files[path] or nil
        local taken = here ~= nil
        for _, v in ipairs(alive) do
            if not have[v.sha] and not planned[v.sha] then
                local act
                if here and older(store.later[path], here, v) then act = "replace"
                elseif mine.had[v.sha] then act = nil -- it was deleted here
                elseif taken then act = "beside" else act = "new" end
                if act then
                    local to, old = path, act == "replace" and here.sha or nil
                    if act == "beside" then
                        local at, sha = placed(store, path, v, have)
                        if at then act, to, old = "replace", at, sha end
                    end
                    planned[v.sha], taken = true, true
                    out[#out + 1] = { act = act, path = to, sha = v.sha, size = v.size, time = v.time, old = old, from = v.from, rank = Sync.rank(path), copies = copies[v.sha] }
                    if act == "replace" and to == path then here = nil end
                end
            end
        end
    end
    table.sort(out, function(a, b) -- there may be no room for all: the essential first, then what only one device has, then the newest
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.copies ~= b.copies then return a.copies < b.copies end
        if a.time ~= b.time then return a.time > b.time end
        return a.path < b.path
    end)
    return out
end

--- Pure: where a version goes that can't have the name itself: "photo (Fold 7).jpg", with a number when that is taken too.
function Sync.beside(path, from, taken)
    local stem, ending = path:match("^(.*[^/])(%.[^%./]+)$")
    if not stem then stem, ending = path, "" end
    local n, try = 1, nil
    repeat
        try = ("%s (%s%s)%s"):format(stem, Truth.safe(from):gsub("/", " "), n > 1 and " " .. n or "", ending)
        n = n + 1
    until not taken(try)
    return try
end

--- Pure: here is the device that shows the code, there the one where it was typed; each { born, stored, chosen, size }. -> is `there` حق?
-- The person's own choice counts first, then the larger storage (more than a tenth larger), then who keeps files of others already, then who
-- has UniOS for longer. A حق that gives up its place pours everything it keeps into the new one.
function Sync.elect(here, there)
    if here.chosen ~= there.chosen then return there.chosen end
    local a, b = here.size or 0, there.size or 0
    if math.max(a, b) > 1.1 * math.min(a, b) then return b > a end
    if (here.stored > 0) ~= (there.stored > 0) then return there.stored > 0 end
    if here.stored > 0 then return false end
    return there.born < here.born
end

--- Pure: what of a plan goes to a device now, so that it does not get fuller than حق: used of total bytes there, level = how full حق is (0 to 1).
-- A newer version of what it has goes always. -> list, files that stay elsewhere, their bytes
function Sync.spread(plan, used, total, level)
    local out, n, bytes = {}, 0, 0
    for _, e in ipairs(plan) do
        if e.act == "replace" or not total or (used + e.size) / total <= level then
            used = (used or 0) + e.size
            out[#out + 1] = e
        else n, bytes = n + 1, bytes + e.size end
    end
    return out, n, bytes
end

---------------------------------------------------------------- files of this device

--- -> { { path, size, time, real }, … }, only those for all devices. Folders that belong to one device are not even opened.
-- pour: this device was حق before; what it kept for the others goes to the new one too.
function Sync.list(home, tick, pour)
    local out, todo = {}, { "" }
    local function mine(path) return pour and path:find("^" .. Truth.FOLDER .. "/[^/]+/") ~= nil or Sync.shared(path) end
    if pour then todo[2] = Truth.FOLDER end
    while #todo > 0 do
        local dir = table.remove(todo)
        local ok, iter, state = pcall(lfs.dir, dir == "" and home or home .. "/" .. dir)
        if ok then
            for name in iter, state do
                local path = dir == "" and name or dir .. "/" .. name
                if name ~= "." and name ~= ".." then
                    local a = lfs.symlinkattributes(home .. "/" .. path)
                    if a and a.mode == "directory" then if mine(path .. "/") then todo[#todo + 1] = path end
                    elseif a and a.mode == "file" and mine(path) then
                        out[#out + 1] = { path = path, size = a.size, time = a.modification, real = home .. "/" .. path }
                    end
                end
            end
        end
        if tick then tick(#out) end
    end
    table.sort(out, function(a, b) return a.path < b.path end)
    return out
end

--- The sum of e, from the book when its size and time are the same. For the exchange that is enough: the bytes are compared when they
-- travel. "This phone can be reset" never comes from here. nil: not now.
local function sum(e, book, tick)
    local b = book[e.path]
    if b and b.size == e.size and b.time == e.time then return b.sha end
    if e.time > os.time() - Sync.FRESH and e.time <= os.time() then return nil end
    local sha, size = Truth.sum(e.real, tick)
    if not sha then return nil end
    local a = lfs.attributes(e.real)
    if not a or a.size ~= size or a.modification ~= e.time then return nil end -- it is being written
    e.size = size
    return sha
end

---------------------------------------------------------------- حق

--- The files of حق itself, as those of a device: they are not copied into Truth, the list only says where they are.
function Store:own(id, alive)
    if self.looked and os.time() - self.looked < Sync.AGAIN then return end
    local p = self:phone(id, Truth.NAME)
    local lines, there = {}, {}
    local function flush() if #lines > 0 then self:write(p, table.concat(lines)) lines = {} end end
    for _, e in ipairs(Sync.list(self.home, alive)) do
        there[e.path] = true
        local before = p.files[e.path]
        local sha = sum(e, p.files, alive)
        if sha and (not before or before.sha ~= sha or before.time ~= e.time or p.gone[e.path]) then
            local new = { sha = sha, size = e.size, time = e.time, path = e.path, at = "=" .. e.path }
            lines[#lines + 1] = Truth.line(new) .. "\n"
            self:learn(p, new)
            if #lines > 200 then flush() end
        end
    end
    for path in pairs(p.files) do
        if not there[path] and not p.gone[path] and inner.gone(self.home .. "/" .. path) then
            p.gone[path] = true
            lines[#lines + 1] = "#gone\t" .. Truth.esc(path) .. "\n"
        end
    end
    flush()
    self.looked = os.time()
end

--- Makes sure that a content lies in Truth itself, before the only other copy of it is replaced. -> does it?
function Store:secure(sha, alive)
    local at = self.sums[sha]
    if not at then return false end
    local real = self:real(at)
    if at:sub(1, 1) ~= "=" then return lfs.attributes(real, "mode") == "file" end
    local e, p
    for _, q in pairs(self.phones) do
        for _, f in pairs(q.files) do if f.sha == sha then e, p = f, q break end end
        if e then break end
    end
    if not e or Truth.free(self.root) < e.size + Truth.SPARE then return false end
    local part = self.root .. "/.part-" .. sha
    if not Sync.copy(real, part, alive) or Truth.sum(part, alive) ~= sha then os.remove(part) return false end
    local to = self:place(p, e)
    if not require("util").makePath(inner.folderOf(self.root .. "/" .. to)) or not os.rename(part, self.root .. "/" .. to) then os.remove(part) return false end
    lfs.touch(self.root .. "/" .. to, e.time)
    self.sums[sha] = to
    self:mend({ sha = sha, at = to })
    return true
end

function Sync.copy(from, to, tick)
    local f = io.open(from, "rb")
    local g = f and io.open(to, "wb")
    if not g then if f then f:close() end return false end
    local ok = true
    while ok do
        local s = f:read(Truth.CHUNK)
        if not s then break end
        ok = g:write(s) ~= nil
        if tick then tick(0) end
    end
    f:close()
    return g:close() and ok or false
end

--- A newer version of a file of حق itself takes its place, once the older one lies in Truth. New files of others don't come to a second
-- place on حق: they are in Truth already.
function Store:renew(id, alive)
    local p, revision = self.phones[id], self:revision()
    if self.renewed == revision then return end
    self.renewed = revision
    for _, e in ipairs(p and Sync.plan(self, id) or {}) do
        local real, at = self.home .. "/" .. e.path, self.sums[e.sha]
        if e.act == "replace" and at and self:secure(e.old, alive) then
            local part = self.root .. "/.part-" .. e.sha
            local a, b = lfs.attributes(real), p.files[e.path]
            if a and a.size == b.size and a.modification == b.time and Truth.free(self.root) > e.size + Truth.SPARE
                and Sync.copy(self:real(at), part, alive) and Truth.sum(part, alive) == e.sha and os.rename(part, real) then
                lfs.touch(real, e.time)
                self:note(p, { sha = e.sha, size = e.size, time = e.time, path = e.path, at = "=" .. e.path })
            else os.remove(part) end
        end
    end
end

--- What the lists hold, as one number that grows with every line.
function Store:revision()
    local n = 0
    for _, p in pairs(self.phones) do n = n + (lfs.attributes(self.root .. "/" .. p.name .. ".files", "size") or 0) end
    return n
end

--- Pure: { { from, size, sha, paths }, … }, the largest first; and the bytes of all files on all devices, and those that Truth needs for them.
function Sync.twice(store)
    local out, all, once, seen = {}, 0, 0, {}
    for _, p in pairs(store.phones) do
        local by = {}
        for path, e in pairs(p.files) do
            all = all + e.size
            if not seen[e.sha] then seen[e.sha] = true once = once + e.size end
            if not p.gone[path] and e.size > 0 and Sync.shared(path) then
                by[e.sha] = by[e.sha] or { from = p.name, size = e.size, sha = e.sha, paths = {} }
                table.insert(by[e.sha].paths, path)
            end
        end
        for _, d in pairs(by) do if #d.paths > 1 then table.sort(d.paths) out[#out + 1] = d end end
    end
    table.sort(out, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        if a.from ~= b.from then return a.from < b.from end
        return a.sha < b.sha
    end)
    return out, all, once
end

function Sync.duplicates(store)
    local list, all, once = Sync.twice(store)
    local extra = 0
    for _, d in ipairs(list) do extra = extra + d.size * (#d.paths - 1) end
    local path = store.root .. "/" .. Sync.LIST
    local f = io.open(path .. ".new", "wb")
    if not f then return end
    f:write(("#unios-duplicates 1\t%d\t%d\t%d\t%d\n#device\tsize\tsha256\tpaths\n"):format(#list, extra, all, once))
    for _, d in ipairs(list) do
        for i, p in ipairs(d.paths) do d.paths[i] = Truth.esc(p) end
        f:write(Truth.esc(d.from), "\t", ("%d"):format(d.size), "\t", d.sha, "\t", table.concat(d.paths, "\t"), "\n")
    end
    if f:close() then os.rename(path .. ".new", path) end
end

--- The first line of that list -> { files, extra, all, once } or nil. extra: bytes that the second and further ones take on the devices.
function Sync.known(root)
    local f = io.open(root .. "/" .. Sync.LIST, "rb")
    if not f then return end
    local files, extra, all, once = (f:read("*l") or ""):match("^#unios%-duplicates 1\t(%d+)\t(%d+)\t(%d+)\t(%d+)")
    f:close()
    return files and { files = tonumber(files), extra = tonumber(extra), all = tonumber(all), once = tonumber(once) } or nil
end

--- J born stored chosen: a device with a new code. Answers who is حق from now on.
function Commands.J(c, rest)
    local born, stored, chosen, size = rest:match("^(%d+) (%d+) (%d) (%d+)$")
    if not born then error("network", 0) end
    local n = 0
    for id, p in pairs(c.store.phones) do if id ~= c.o.id and next(p.files) then n = n + 1 end end
    local you = Sync.elect({ born = c.o.born or 0, stored = n, chosen = c.o.chosen == true, size = c.o.size or select(2, Truth.usage(c.store.root)) }, { born = tonumber(born), stored = tonumber(stored), chosen = chosen == "1", size = tonumber(size) })
    send(c.conn, you and "you\n" or "stay\n")
    if you then
        c.store.handover, c.store.pour = true, n > 0
        error("done", 0)
    end
end

--- Q: from here on it is an exchange and no copy before a reset. Answers how far the lists are.
function Commands.Q(c)
    c.quick = true
    local alive = inner.awake(c.conn)
    if c.o.id then
        c.store:own(c.o.id, alive)
        c.store:renew(c.o.id, alive)
    end
    send(c.conn, ("%d\n"):format(c.store:revision()))
end

--- X path: the device has deleted this file. It stays here.
function Commands.X(c, path)
    path = Truth.unesc(path)
    if not c.phone.files[path] or c.phone.gone[path] then return end
    c.phone.gone[path] = true
    c.store:write(c.phone, "#gone\t" .. Truth.esc(path) .. "\n")
end

--- H id name: the list of a device from a former حق, one line each, then an empty one: what it had, in which order, and what it deleted.
-- Where a file lies is where it will lie when the former حق has sent it (Sync.list with pour).
function Commands.H(c, rest)
    local id, name = rest:match("^(%x+) (.+)$")
    local lines, own = {}, id == c.o.id
    while true do
        local l = line(c.conn)
        if l == "" then break end
        local e = Truth.read(l)
        if e and e.sha ~= "-" and e.at and e.at ~= "?" then
            local at = e.at:sub(1, 1) == "=" and e.at:sub(2) or Truth.FOLDER .. "/" .. e.at
            e.at = own and "=" .. e.path or c.phone.name .. "/" .. Truth.safe(at)
            lines[#lines + 1] = Truth.line(e)
        elseif e or l:find("^#gone\t") then lines[#lines + 1] = l end
    end
    if not id or #lines == 0 then return end
    local p = id == c.phone_id and c.phone or c.store:phone(id, Truth.unesc(name))
    if next(p.files) then return end -- it is known here, by its own word
    c.store:write(p, table.concat(lines, "\n") .. "\n")
    for _, l in ipairs(lines) do c.store:heard(p, l) end
end

--- W used total: what this device takes now, one a line, then what stays elsewhere and an empty line.
function Commands.W(c, rest)
    local alive = inner.awake(c.conn)
    local used, total = rest:match("^(%d+) (%d+)$")
    local full, size = Truth.usage(c.store.root)
    local plan = {}
    for _i, e in ipairs(Sync.plan(c.store, c.phone.id)) do if c.store:has(e.sha, e.size, true) then plan[#plan + 1] = e end end
    local list, n, bytes = Sync.spread(plan, tonumber(used), size and tonumber(total), size and full / size)
    for _i, e in ipairs(list) do
        if e.act == "replace" and not c.store:secure(e.old, alive) then e.act = "give" end -- it was written over on حق: the device gives the older one first
        send(c.conn, Truth.line{ sha = e.sha, size = e.size, time = e.time, path = e.path, at = e.act .. "\t" .. (e.act == "beside" and e.from or e.act ~= "new" and e.old or e.from) } .. "\n")
        alive()
    end
    send(c.conn, ("#later %d %d\n\n"):format(n, bytes))
end

--- A: every file of every device and who has it, one a line, and where the devices were the last time; then an empty line.
function Commands.A(c)
    local out = {}
    local function flush() if #out > 0 then send(c.conn, table.concat(out, "\n") .. "\n") out = {} end end
    for _, p in pairs(c.store.phones) do if p.address then out[#out + 1] = "#at\t" .. Truth.esc(p.name) .. "\t" .. p.address end end
    for _, e in ipairs(Sync.all(c.store)) do
        out[#out + 1] = Truth.line{ sha = e.sha, size = e.size, time = e.time, path = e.path, at = table.concat(e.names, "\t") }
        if #out > 500 then flush() end
    end
    flush()
    send(c.conn, "\n")
end

--- K sum: is this content here, now, read from the storage? On حق it must lie in Truth, which nobody cleans up: so two devices that make room
-- at the same time can't both remove the last copy.
function Commands.K(c, sha)
    local alive = inner.awake(c.conn)
    local at = c.store.sums[sha]
    local ok = at and (c.o.door or c.store:secure(sha, alive))
    at = c.store.sums[sha]
    local got = ok and Truth.sum(c.store:real(at), alive)
    if got and got ~= sha and not c.o.door and at:sub(1, 1) ~= "=" then c.store:damaged(sha, at) end -- a device that has it sends it again
    send(c.conn, got == sha and "yes\n" or "no\n")
end

--- Z sum size: the same, as far as it can be seen without reading.
function Commands.Z(c, rest)
    local sha, size = rest:match("^(%x+) (%d+)$")
    send(c.conn, sha and c.store:has(sha, tonumber(size), true) and "yes\n" or "no\n")
end

--- C sum from: the bytes of a content from there on: how many, and they; or -.
function Commands.C(c, rest)
    local sha, from = rest:match("^(%x+) (%d+)$")
    from = tonumber(from)
    local at = sha and c.store.sums[sha]
    local real = at and c.store:real(at)
    local size = real and lfs.attributes(real, "size")
    local f = size and size >= from and io.open(real, "rb")
    if not f then return send(c.conn, "-\n") end
    f:seek("set", from)
    send(c.conn, ("%d\n"):format(size - from))
    local left = size - from
    while left > 0 do
        local s = f:read(math.min(left, 65536)) or ("\0"):rep(math.min(left, 65536))
        send(c.conn, s)
        left = left - #s
    end
    f:close()
end

--- E: the end of an exchange. Answers how far the lists are now.
function Commands.E(c)
    Sync.duplicates(c.store)
    if c.address and c.phone.address ~= c.address then
        c.phone.address = c.address
        c.store:write(c.phone, "#address\t" .. c.address .. "\n")
    end
    send(c.conn, ("%d\n"):format(c.store:revision()))
    c.tell({ phone = c.phone.name, synced = true, at = os.time() }, true)
end

---------------------------------------------------------------- the other devices

function Sync.join(o)
    o.tries = 1
    return inner.steady(o, inner.teller(nil), function(conn)
        send(conn, ("J %d %d %d %d\n"):format(o.born, o.stored or 0, o.chosen and 1 or 0, o.size or select(2, Truth.usage(o.home)) or 0))
        return { answer = answered(conn), address = o.found }
    end)
end

--- What was seen here the last time: [path] = { sha, size, time }, and the number that حق gave.
local function readBook(path)
    local book, revision = {}, nil
    local f = path and io.open(path, "rb")
    if f then
        revision = tonumber((f:read("*l") or ""):match("^#unios%-book 1\t(%d+)"))
        for l in f:lines() do local e = Truth.read(l) if e then book[e.path] = e end end
        f:close()
    end
    return book, revision
end
local function writeBook(path, book, revision)
    if not path then return end
    local f = io.open(path .. ".new", "wb")
    if not f then return end
    f:write(("#unios-book 1\t%d\n"):format(revision or 0))
    for _, e in pairs(book) do f:write(Truth.line{ sha = e.sha, size = e.size, time = e.time, path = e.path }, "\n") end
    if f:close() then os.rename(path .. ".new", path) end
end

function Sync.sync(o)
    local tell = inner.teller(o.state)
    local book, last = readBook(o.book)
    return inner.steady(o, tell, function(conn, name, step)
        local r = { name = name, sent = 0, got = 0, beside = 0, replaced = 0, kept = 0, kept_bytes = 0, later = 0, later_bytes = 0, alone = 0, alone_bytes = 0, failed = 0, unread = 0 }
        local alive = inner.awake(conn)
        send(conn, "Q\n")
        tell({ name = name, looking = 0 }, true)
        local revision = tonumber(answered(conn))
        local list, now, changed = Sync.list(o.home, function(n) alive() tell{ name = name, looking = n } end, o.pour), {}, false
        for i, e in ipairs(list) do
            now[e.path] = e
            local b = book[e.path]
            e.sha = sum(e, book, function() alive() tell{ name = name, summing = i, of = #list, path = e.path } end)
            if not e.sha then r.unread = r.unread + 1
            elseif not b or b.sha ~= e.sha or b.time ~= e.time then
                book[e.path], changed = { sha = e.sha, size = e.size, time = e.time, path = e.path }, true
                if i % 500 == 0 then writeBook(o.book, book, 0) end -- hours of work are not lost
            end
        end
        for path in pairs(book) do if not now[path] and inner.gone(o.home .. "/" .. path) then changed = true break end end
        local function finish()
            r.at, r.address = os.time(), o.found
            tell({ name = name, result = r }, true)
            return r
        end
        if not changed and revision == last and not o.pour then return finish() end
        writeBook(o.book, book, 0)

        -- to حق
        if o.pour then
            local root = o.home .. "/" .. Truth.FOLDER
            for file in lfs.dir(root) do
                local f = file:find("%.files$") and io.open(root .. "/" .. file, "rb")
                local id = f and (f:read("*l") or ""):match("^#unios%-truth 1\t(%x+)")
                if id then
                    send(conn, "H " .. id .. " " .. Truth.esc((file:gsub("%.files$", ""))) .. "\n")
                    for l in f:lines() do if l ~= "" then send(conn, l .. "\n") end end
                    send(conn, "\n")
                end
                if f then f:close() end
            end
        end
        local there = inner.manifest(conn, o.id)
        local total, done, files = 0, 0, 0
        for _, e in ipairs(list) do
            local t = there[e.path]
            e.known = not e.sha or t and t.sha == e.sha and not t.at
            if not e.known then total = total + e.size end
        end
        local function count(path) return function(n)
            done = done + n
            tell{ name = name, path = path, bytes = done, total = total, files = files, of = #list }
        end end
        table.sort(list, function(a, b) -- حق may run full: the essential first
            local x, y = Sync.rank(a.path), Sync.rank(b.path)
            if x ~= y then return x < y end
            return a.path < b.path
        end)
        for _, e in ipairs(list) do
            files = files + 1
            if not e.known then
                local before = done + e.size
                local answer = inner.gone(e.real) and "" or inner.give(conn, e, e.sha, count(e.path))
                done = before
                if answer == "D" then r.sent = r.sent + 1 step()
                elseif answer == "E full" then r.alone, r.alone_bytes = r.alone + 1, r.alone_bytes + e.size
                elseif answer ~= "" then
                    r.failed, book[e.path] = r.failed + 1, nil
                end
            end
            alive()
        end
        for path, t in pairs(there) do
            if not now[path] and t.at ~= "gone" and Sync.shared(path) and inner.gone(o.home .. "/" .. path) then send(conn, "X " .. Truth.esc(path) .. "\n") end
        end
        for path in pairs(book) do if not now[path] and inner.gone(o.home .. "/" .. path) then book[path] = nil end end

        -- from حق
        local used, size = Truth.usage(o.home)
        send(conn, size and ("W %d %d\n"):format(used, size) or "W\n")
        local want = {}
        total, done = 0, 0
        while true do
            local l = answered(conn)
            if l == "" then break end
            local n, b = l:match("^#later (%d+) (%d+)$")
            if n then r.later, r.later_bytes = tonumber(n), tonumber(b) end
            local e = Truth.read(l)
            local act, more = (e and e.at or ""):match("^(%a+)\t(.*)$")
            if act and Truth.fine(e.path) and Sync.shared(e.path) then
                e.act, e.more = act, more
                want[#want + 1], total = e, total + e.size
            end
        end
        local free, util = Truth.free(o.home), require("util")
        local parts = o.home .. "/" .. Sync.PARTS
        for i, e in ipairs(want) do
            local part = parts .. "/" .. e.sha
            local from = lfs.attributes(part, "size") or 0
            if from > e.size then os.remove(part) from = 0 end
            local path = Truth.safe(e.path)
            if free < e.size - from + Truth.SPARE then r.kept, r.kept_bytes = r.kept + 1, r.kept_bytes + e.size
            else
                local ok = false
                local f = util.makePath(parts) and io.open(part, "ab")
                if f then
                    send(conn, ("C %s %d\n"):format(e.sha, from))
                    local size = tonumber(answered(conn))
                    local broke
                    if size then
                        local fine, why = pcall(inner.take, conn, f, size, function(n)
                            done = done + n
                            tell{ name = name, path = path, bytes = done, total = total, files = i, of = #want, back = true }
                        end)
                        broke = not fine and why
                    end
                    ok = f:close() and size ~= nil
                    if broke then error(broke, 0) end
                    ok = ok and Truth.sum(part, alive) == e.sha
                    if not ok then
                        os.remove(part)
                        send(conn, "K " .. e.sha .. "\n") -- is the copy on حق damaged? Then it says so to itself
                        answered(conn)
                    end
                end
                local act = e.act
                if ok then
                    local real = o.home .. "/" .. path
                    local a = lfs.attributes(real)
                    if act == "replace" or act == "give" then -- only the very file whose older version حق has
                        local b = book[e.path]
                        local function same() return a and b and b.sha == e.more and a.size == b.size and a.modification == b.time end
                        if not same() then ok = false
                        elseif act == "give" then
                            act = "replace"
                            if inner.give(conn, { path = e.path, size = b.size, time = b.time, real = real }, b.sha, function() end) ~= "D" then
                                act, path = "beside", Sync.beside(path, name, function(p) return not inner.gone(o.home .. "/" .. p) end) -- no room there: both stay
                            end
                            a = lfs.attributes(real)
                            if act == "replace" and not same() then ok = false end
                        end
                    elseif act == "beside" or a then
                        act = "beside"
                        path = Sync.beside(path, act == e.act and e.more or name, function(p) return not inner.gone(o.home .. "/" .. p) end)
                    end
                end
                ok = ok and util.makePath(inner.folderOf(o.home .. "/" .. path)) and os.rename(part, o.home .. "/" .. path)
                if ok then
                    lfs.touch(o.home .. "/" .. path, e.time)
                    local a = lfs.attributes(o.home .. "/" .. path)
                    book[path] = { sha = e.sha, size = e.size, time = a and a.modification or e.time, path = path }
                    send(conn, "F " .. Truth.line(book[path]) .. "\n")
                    if answered(conn) ~= "D" then error("network", 0) end
                    free = free - e.size
                    r.got = r.got + 1
                    if act == "replace" then r.replaced = r.replaced + 1 elseif act == "beside" then r.beside = r.beside + 1 end
                    step()
                    if r.got % 200 == 0 then writeBook(o.book, book, 0) end
                else r.failed = r.failed + 1 end
            end
            alive()
        end
        if o.all then
            send(conn, "A\n")
            local f = io.open(o.all .. ".new", "wb")
            while true do
                local l = answered(conn)
                if l == "" then break end
                if f then f:write(l, "\n") end
            end
            if f and f:close() then os.rename(o.all .. ".new", o.all) end
        end
        r.poured = o.pour and r.failed + r.unread + r.alone == 0
        send(conn, "E\n")
        last = tonumber(answered(conn))
        writeBook(o.book, book, (r.failed + r.unread + r.kept + r.alone) == 0 and last or 0)
        return finish()
    end)
end

---------------------------------------------------------------- one file, from anywhere

--- What the last exchange said about all devices -> { { path, sha, size, time, names }, … }, { [name] = address }
function Sync.everything(path)
    local out, at = {}, {}
    local f = io.open(path, "rb")
    for l in f and f:lines() or function() end do
        local name, address = l:match("^#at\t([^\t]+)\t([%d%.]+)$")
        if name then at[Truth.unesc(name)] = address else
            local e = Truth.read(l)
            if e then
                e.names, e.at = {}, e.at
                for n in (e.at or ""):gmatch("[^\t]+") do e.names[#e.names + 1] = n end
                e.at = nil
                out[#out + 1] = e
            end
        end
    end
    if f then f:close() end
    return out, at
end

--- Every device but حق listens too, one port further: C gives a file, K and Z prove that it is here. Nothing else, and nothing is written.
function Sync.door(o)
    local port = (o.port or Truth.PORT) + 1
    local server, why = require("socket").bind("*", port, 8)
    if not server then return nil, why end
    server:settimeout(30)
    local store, seen = { sums = {}, home = o.home, real = inner.Store.real }, nil
    function store.has(_, sha, size)
        local at = store.sums[sha]
        return at and lfs.attributes(store:real(at), "size") == size and at or nil
    end
    while true do
        local sock = server:accept()
        if sock then
            local now = lfs.attributes(o.book, "modification")
            if now ~= seen then
                seen, store.sums = now, {}
                for path, e in pairs((readBook(o.book))) do store.sums[e.sha] = "=" .. path end
            end
            Truth.talk(sock, { code = o.code, name = o.name, door = true, only = "CKZN" }, store, function() end)
        end
    end
end

--- e: { path, sha, size, time, names }; o.at: { [name] = address }, o.last: where حق was. Asks حق, then the devices that have the file.
-- -> the path here, or nil and why ("full", "find": no device that has it answers)
function Sync.fetch(o, e)
    local util = require("util")
    if Truth.free(o.home) < e.size + Truth.SPARE then return nil, "full" end
    local parts = o.home .. "/" .. Sync.PARTS
    local part = parts .. "/" .. e.sha
    local tell = inner.teller(o.state)
    local function from(address, port)
        local conn = address and inner.connect(o, address, port)
        if not conn then return false end
        local ok, fine = pcall(function()
            local f = util.makePath(parts) and io.open(part, "ab")
            if not f then return false end
            local have = f:seek("end")
            send(conn, ("C %s %d\n"):format(e.sha, have))
            local size = tonumber(answered(conn))
            local took = size and pcall(inner.take, conn, f, size, function(n) have = have + n tell{ path = e.path, bytes = have, total = e.size, files = 1, of = 1 } end)
            f:close()
            if not took then return false end
            if Truth.sum(part) == e.sha then return true end
            os.remove(part)
            return false
        end)
        conn:close()
        return ok and fine
    end
    local got = o.last and from(o.last) -- the port of حق
    for _, name in ipairs(got and {} or e.names) do
        got = got or o.at[name] and from(o.at[name], (o.port or Truth.PORT) + 1)
    end
    if not got then return nil, "find" end
    local path = Truth.safe(e.path)
    local function taken(p) return not inner.gone(o.home .. "/" .. p) end
    if taken(path) then path = Sync.beside(path, e.names[1] or Truth.NAME, taken) end
    if not util.makePath(inner.folderOf(o.home .. "/" .. path)) or not os.rename(part, o.home .. "/" .. path) then return nil, "full" end
    lfs.touch(o.home .. "/" .. path, e.time)
    return path
end

---------------------------------------------------------------- room

--- Without o.go: -> { files = { { path, size, sha, why }, … }, bytes }: what may go and lies on another device too. Nothing is touched.
-- With o.go, the list that the person said yes to: each file is read here and on the other device once more, and goes only when both are what
-- the list says -> { files = removed ones, bytes, stayed }
-- o.store: on حق itself, its store: then the other device is asked at its door.
function Sync.clean(o)
    local book = o.store and {} or readBook(o.book)
    if o.store then for path, e in pairs((o.store.phones[o.id] or { files = {} }).files) do book[path] = e end end
    local list = {}
    if o.go then list = o.go else
        for _, e in ipairs(Sync.old(Sync.list(o.home))) do
            local b = book[e.path]
            if b and b.size == e.size and b.time == e.time then list[#list + 1] = { path = e.path, size = e.size, time = e.time, sha = b.sha, why = e.why } end
        end
    end
    local function work(ask, after)
        local r = { files = {}, bytes = 0, stayed = 0 }
        for _, e in ipairs(list) do
            local real, ok = o.home .. "/" .. e.path, false
            if not o.go then ok = ask("Z " .. e.sha .. " " .. ("%d"):format(e.size), e)
            elseif Truth.sum(real) == e.sha and ask("K " .. e.sha, e) then
                local a = lfs.attributes(real)
                ok = a and a.size == e.size and a.modification == e.time and os.remove(real)
                if ok and after then after(e) end
            end
            if ok then r.files[#r.files + 1], r.bytes = e, r.bytes + e.size else r.stayed = r.stayed + 1 end
        end
        return r
    end
    if not o.store then
        o.tries = 1
        return inner.steady(o, inner.teller(nil), function(conn)
            return work(function(q) send(conn, q .. "\n") return answered(conn) == "yes" end, function(e) send(conn, "X " .. Truth.esc(e.path) .. "\n") end)
        end)
    end
    local conns = {}
    local r = work(function(q, e)
        for id, p in pairs(o.store.phones) do
            local has = false
            if id ~= o.id and p.address then for path, f in pairs(p.files) do has = has or f.sha == e.sha and not p.gone[path] end end
            if has then
                if conns[id] == nil then conns[id] = inner.connect(o, p.address, (o.port or Truth.PORT) + 1) or false end
                local ok, yes = pcall(function() send(conns[id], q .. "\n") return answered(conns[id]) == "yes" end)
                if ok and yes then return true end
                if not ok then conns[id] = false end
            end
        end
        return false
    end)
    for _, c in pairs(conns) do if c then c:close() end end
    return r
end

return Sync
