--[[--
All files of a person on all devices, both ways, through حق (functions/fileSync.function). apps/kos/truth.lua has the connection and the store.

    Sync.shared(path)        does a file of this path belong to all devices? What Android, UniOS and Q keep for one device does not
    Sync.plan(store, id)     pure: what a device lacks → { { act = "new" | "replace" | "beside", path, sha, size, time, old, from }, … }
    Sync.sync(o)             runs beside UniOS, on every device but حق → { sent, got, beside, replaced, kept, kept_bytes, … }
    Sync.join(o)             the first talk with a new code: which of the two devices is حق? → "stay" or "you"
    Sync.elect(here, there)  pure: the same question
    Sync.duplicates(store)   writes Truth/duplicates.tsv: which files a device has more than once

Rules: nothing is deleted anywhere. A file deleted on one device stays on the others and does not come back to that one. A newer version
replaces the older one only when حق has a copy of the older one. Two versions that nobody can put in order both stay, one beside the
other. What a device has under any name is not sent to it again. A device that runs full keeps what it has; the rest lies on حق.
]]
local lfs = require("libs/libkoreader-lfs")
local Truth = require("apps/kos/truth")
local inner = Truth.inner
local Store, Commands, send, line, answered = inner.Store, inner.Commands, inner.send, inner.line, inner.answered

local Sync = { FRESH = 5, -- a file written in the last seconds may still be written: the next time
    AGAIN = 600, -- so long the files of حق itself count as looked at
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

function Sync.plan(store, id)
    local mine = store.phones[id]
    local have = {}
    for path, e in pairs(mine.files) do if not mine.gone[path] and Sync.shared(path) then have[e.sha] = true end end
    local versions = {} -- [path] = { [sha] = { entry, from } }: what any device has now
    for _, p in pairs(store.phones) do
        for path, e in pairs(p.files) do
            if not p.gone[path] and not p.broken[e.sha] and Sync.shared(path) then
                local v = versions[path]
                if not v then v = {} versions[path] = v end
                local old = v[e.sha]
                if not old or p.name < old.from then v[e.sha] = { sha = e.sha, size = e.size, time = e.time, from = p.name } end
            end
        end
    end
    local out, planned = {}, {}
    for path, all in pairs(versions) do
        local alive = {}
        for _, a in pairs(all) do
            local old = false
            for _, b in pairs(all) do old = old or older(store.later[path], a, b) end
            if not old then alive[#alive + 1] = a end
        end
        table.sort(alive, function(a, b) if a.time ~= b.time then return a.time > b.time end return a.sha < b.sha end)
        local here = not mine.gone[path] and mine.files[path] or nil
        local taken = here ~= nil
        for _, v in ipairs(alive) do
            if not have[v.sha] and not planned[v.sha] then
                local act
                if here and older(store.later[path], here, v) then act = "replace"
                elseif mine.had[v.sha] then act = nil -- it was deleted here
                elseif taken then act = "beside" else act = "new" end
                if act then
                    planned[v.sha], taken = true, true
                    out[#out + 1] = { act = act, path = path, sha = v.sha, size = v.size, time = v.time, old = act == "replace" and here.sha or nil, from = v.from }
                    if act == "replace" then here = nil end
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.time ~= b.time then return a.time > b.time end return a.path < b.path end) -- the newest first, if there is no room for all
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

--- Pure: here is the device that shows the code, there the one where it was typed; each { born, stored, chosen }. -> is `there` حق?
-- One that keeps files of others stays حق. Then the person's own choice counts, then who has UniOS for longer.
function Sync.elect(here, there)
    if (here.stored > 0) ~= (there.stored > 0) then return there.stored > 0 end
    if here.stored > 0 then return false end
    if here.chosen ~= there.chosen then return there.chosen end
    return there.born < here.born
end

---------------------------------------------------------------- files of this device

--- -> { { path, size, time, real }, … }, only those for all devices. Folders that belong to one device are not even opened.
function Sync.list(home, tick)
    local out, todo = {}, { "" }
    while #todo > 0 do
        local dir = table.remove(todo)
        local ok, iter, state = pcall(lfs.dir, dir == "" and home or home .. "/" .. dir)
        if ok then
            for name in iter, state do
                local path = dir == "" and name or dir .. "/" .. name
                if name ~= "." and name ~= ".." then
                    local a = lfs.symlinkattributes(home .. "/" .. path)
                    if a and a.mode == "directory" then if Sync.shared(path .. "/") then todo[#todo + 1] = path end
                    elseif a and a.mode == "file" and Sync.shared(path) then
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
    local born, stored, chosen = rest:match("^(%d+) (%d+) (%d)$")
    if not born then error("network", 0) end
    local n = 0
    for id, p in pairs(c.store.phones) do if id ~= c.o.id and next(p.files) then n = n + 1 end end
    local you = Sync.elect({ born = c.o.born or 0, stored = n, chosen = c.o.chosen == true }, { born = tonumber(born), stored = tonumber(stored), chosen = chosen == "1" })
    send(c.conn, you and "you\n" or "stay\n")
    if you then
        c.store.handover = true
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

--- W: what this device lacks, one a line, then an empty one.
function Commands.W(c)
    local alive = inner.awake(c.conn)
    local _ = c.phone -- a device without any file has a list too
    for _i, e in ipairs(Sync.plan(c.store, c.phone.id)) do
        if e.act == "replace" and not c.store:secure(e.old, alive) then e.act = "beside" end
        if c.store:has(e.sha, e.size, true) then
            send(c.conn, Truth.line{ sha = e.sha, size = e.size, time = e.time, path = e.path, at = e.act .. "\t" .. (e.act == "replace" and e.old or e.from) } .. "\n")
        end
        alive()
    end
    send(c.conn, "\n")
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
    send(c.conn, ("%d\n"):format(c.store:revision()))
    c.tell({ phone = c.phone.name, synced = true, at = os.time() }, true)
end

---------------------------------------------------------------- the other devices

function Sync.join(o)
    o.tries = 1
    return inner.steady(o, inner.teller(nil), function(conn)
        send(conn, ("J %d %d %d\n"):format(o.born, o.stored or 0, o.chosen and 1 or 0))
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
        local r = { name = name, sent = 0, got = 0, beside = 0, replaced = 0, kept = 0, kept_bytes = 0, failed = 0, unread = 0 }
        local alive = inner.awake(conn)
        send(conn, "Q\n")
        tell({ name = name, looking = 0 }, true)
        local revision = tonumber(answered(conn))
        local list, now, changed = Sync.list(o.home, function(n) alive() tell{ name = name, looking = n } end), {}, false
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
        if not changed and revision == last then return finish() end
        writeBook(o.book, book, 0)

        -- to حق
        local there = inner.manifest(conn, o.id)
        local total, done, files = 0, 0, 0
        for _, e in ipairs(list) do
            local t = there[e.path]
            e.known = not e.sha or t and t.sha == e.sha and t.at ~= "gone"
            if not e.known then total = total + e.size end
        end
        local function count(path) return function(n)
            done = done + n
            tell{ name = name, path = path, bytes = done, total = total, files = files, of = #list }
        end end
        local full = false
        for _, e in ipairs(list) do
            files = files + 1
            if not e.known and not full then
                local before = done + e.size
                local answer = inner.gone(e.real) and "" or inner.give(conn, e, e.sha, count(e.path))
                done = before
                if answer == "D" then r.sent = r.sent + 1 step()
                elseif answer == "E full" then full = true break -- it hangs up; what others have can come the next time
                elseif answer ~= "" then
                    r.failed, book[e.path] = r.failed + 1, nil
                end
            end
            alive()
        end
        if full then error("full", 0) end
        for path, t in pairs(there) do
            if not now[path] and t.at ~= "gone" and Sync.shared(path) and inner.gone(o.home .. "/" .. path) then send(conn, "X " .. Truth.esc(path) .. "\n") end
        end
        for path in pairs(book) do if not now[path] and inner.gone(o.home .. "/" .. path) then book[path] = nil end end

        -- from حق
        send(conn, "W\n")
        local want = {}
        total, done = 0, 0
        while true do
            local l = answered(conn)
            if l == "" then break end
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
                    if not ok then os.remove(part) end
                end
                local act = e.act
                if ok then
                    local real = o.home .. "/" .. path
                    local a = lfs.attributes(real)
                    if act == "replace" then -- only the very file whose older version حق has
                        local b = book[e.path]
                        if not (a and b and b.sha == e.more and a.size == b.size and a.modification == b.time) then ok = false end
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
        send(conn, "E\n")
        last = tonumber(answered(conn))
        writeBook(o.book, book, (r.failed + r.unread + r.kept) == 0 and last or 0)
        return finish()
    end)
end

return Sync
