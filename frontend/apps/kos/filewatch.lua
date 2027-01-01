-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The master record of a running UniOS: takes what apps/kos/filegate.lua saw into apps/kos/masterrecord.lua, finds the files that
came past it (C code, shell commands, Linux programs, Android screens) by looking through Q, and asks the user for permissions.

    FileWatch.install()    -- reader.lua, as soon as the settings are read: from here on every write is seen
    FileWatch.start()      -- reader.lua, before the first screen
    FileWatch.record()     -- the record, or nil while it is still being read
    FileWatch.settle()     -- what was seen, into the record now
    FileWatch.write()      -- the record to permanent storage now
    FileWatch.look(done)   -- look through Q now

Nothing runs while nothing happens: a write starts one timer, a look through Q belongs to the start and to coming back.
]]
local FileGate = require("apps/kos/filegate")
local MasterRecord = require("apps/kos/masterrecord")

local FileWatch = {
    SETTLE = 3,        -- seconds after a write until it is one line
    WRITE = 60,        -- seconds until memory goes to permanent storage by itself
    LOOK_EVERY = 600,  -- seconds between two looks through Q
    MOST = 3000,       -- files looked at in one folder of Q; a folder with more is only counted as "large"
    AT_ONCE = 150,     -- files looked at before the screen gets its turn
    BYTES_KEY = "kos_master_record_bytes",
    WRITE_KEY = "kos_master_record_write", -- "auto" or "ask"
    large = {},        -- folders with more than MOST files
}

local record, loading, scanning
local timers = {}

local function ui() return require("ui/uimanager") end
local function warn(...) require("logger").warn("master record:", ...) end

---------------------------------------------------------------- files, without passing the gate again

local function files()
    local raw = FileGate.raw
    local fs = {}
    function fs.read(p)
        local f = raw.open(p, "rb")
        if not f then return nil end
        local text = f:read("*a")
        f:close()
        return text
    end
    local function put(p, text, mode)
        local f, err = raw.open(p, mode)
        if not f then return nil, err end
        local ok, why = f:write(text)
        local closed, late = f:close() -- a full storage can show only here
        if not (ok and closed) then return nil, why or late end
        return true
    end
    function fs.append(p, text) return put(p, text, "ab") end
    function fs.write(p, text) -- whole or not at all
        local ok, err = put(p .. ".new", text, "wb")
        if not ok then raw.remove(p .. ".new") return nil, err end
        return raw.rename(p .. ".new", p)
    end
    function fs.mkdir(p)
        if p == "" or raw.attributes(p, "mode") == "directory" then return end
        fs.mkdir(p:match("^(.*)/[^/]*$") or "")
        raw.mkdir(p)
    end
    function fs.list(d)
        local out = {}
        if raw.attributes(d, "mode") == "directory" then for n in raw.dir(d) do out[#out + 1] = n end end
        return out
    end
    return fs
end

local function facts(p)
    local a = FileGate.raw.attributes(p)
    return a and a.mode ~= "directory" and { size = a.size, at = a.modification } or nil, a and a.mode
end

---------------------------------------------------------------- start

local function setting(key) return G_reader_settings and G_reader_settings:readSetting(key) end

function FileWatch.install()
    local lfs = require("libs/libkoreader-lfs")
    local DataStorage = require("datastorage")
    local QFractal = require("apps/kos/qfractal")
    local ok, android = pcall(require, "android")
    local storage = ok and android and android.getExternalStoragePath and android.getExternalStoragePath() or nil
    local data, cwd = DataStorage:getFullDataDir(), lfs.currentdir()
    local q = QFractal.resolveRoot({ kind = function(p) return lfs.attributes(p, "mode") end }, {
        setting = setting("q_root"), kodir = QFractal.koreaderDir{ data_dir = DataStorage:getDataDir(), cwd = cwd },
        home = storage or os.getenv("HOME"),
    })
    FileGate.install{ lfs = lfs, cwd = cwd, data = data, q = q,
        same = storage and storage ~= "/sdcard" and { { "/sdcard", storage } } or nil }
    FileWatch.root = FileGate.path(q)
    require("apps/kos/keepcaller").install()
end

local function instance()
    local model = "device"
    pcall(function() model = require("device").model or model end)
    return ((model .. "-" .. (setting("device_id") or "0"):gsub("%-", ""):sub(1, 8)):gsub("[^%w%.%-_]", "_"))
end

function FileWatch.record() return record and record.loaded and record or nil end

local function later(name, seconds, fn)
    if timers[name] then return end
    timers[name] = true
    ui():scheduleIn(seconds, function()
        timers[name] = nil
        local ok, err = pcall(fn)
        if not ok then warn(err) end
    end)
end

-- The record may be many megabytes: it is read in a thread of its own, the screen goes on.
local function read(parts)
    if not record or record.loaded then return end
    if not parts then
        local mine = record
        return require("apps/kos/calc").run{ module = "apps/kos/masterrecord", name = "readAll", args = { record:toRead() }, owner = "files",
            title = "Record of all files", done = function(got) if record == mine then read(got or {}) end end }
    end
    if record:load(table.remove(parts, 1)) then return ui():nextTick(function() read(parts) end) end
    loading = false
    if next(FileGate.dirty) then later("settle", 0, FileWatch.settle) end
    later("look", 15, FileWatch.look)
end

function FileWatch.start()
    if not FileGate.installed or record then return end
    record = MasterRecord.new{ fs = files(), dir = FileWatch.root .. "/masterRecord", instance = instance(),
        clock = function() return os.time() * 1000 end,
        threshold = tonumber(setting(FileWatch.BYTES_KEY)), auto = setting(FileWatch.WRITE_KEY) ~= "ask" }
    loading = true
    FileGate.on_change = function()
        if not loading then later("settle", FileWatch.SETTLE, FileWatch.settle) end
    end
    FileGate.on_run = FileWatch.after
    FileGate.on_ask = function() later("ask", 1, FileWatch.ask) end
    later("read", 5, read)
    if #FileGate.waiting() > 0 then later("ask", 8, FileWatch.ask) end
    local quit = ui().quit
    ui().quit = function(...)
        pcall(FileWatch.leave)
        return quit(...)
    end
end

--- UniOS goes to the back or ends: Android may stop it at any moment from here on.
function FileWatch.leave()
    FileWatch.settle()
    if record and record.auto then FileWatch.write() end
end

function FileWatch.back()
    later("settle", 1, FileWatch.settle) -- a Linux program that ended left notes
    if not loading and os.time() - (FileWatch.looked or 0) > FileWatch.LOOK_EVERY then later("look", 5, FileWatch.look) end
end

---------------------------------------------------------------- into the record

local function kept(path, now)
    local v = { size = now.size, at = now.at }
    local old = record.state[path]
    v.program = old and old.program or nil
    return v
end

local function changed()
    if not record or #record.memory == 0 then return end
    if record.auto then
        if record:full() then FileWatch.write() else later("write", FileWatch.WRITE, FileWatch.write) end
    elseif record:full() and not FileWatch.offered then
        FileWatch.offered = true
        later("offer", 1, FileWatch.offer)
    end
    if FileWatch.on_record then pcall(FileWatch.on_record) end
end

function FileWatch.settle()
    local r = FileWatch.record()
    if not r then return end
    pcall(FileGate.children)
    local seen = FileGate.dirty
    FileGate.dirty = {}
    local paths = {}
    for p in pairs(seen) do paths[#paths + 1] = p end
    table.sort(paths)
    for _, p in ipairs(paths) do
        local d = seen[p]
        local now, mode = facts(p)
        local before = r.state[p]
        if mode == "directory" then -- only files have a line; what a moved folder holds is found by the next look
            if d.from then FileWatch.looked = 0 later("look", 5, FileWatch.look) end
        elseif now then
            local v = kept(p, now)
            local from = d.from and not FileGate.raw.attributes(d.from) and (r.state[d.from] or seen[d.from] and seen[d.from].before) and d.from
            local did = from and "move" or (before or d.before) and "change" or "create"
            if did == "create" then v.program = d.program end
            if from then v.program = r.state[from] and r.state[from].program or d.program end
            local labels = {}
            for k, x in pairs(d.labels or {}) do labels[k] = x end
            if from then labels.from = from end
            -- a file from before the record: its line says what it was
            if not before and d.before and did == "change" then
                labels.was = d.before.size
            end
            -- opened, but its time is older than that: nothing was written into it
            r:note(p, v, did, d.program, labels, now.at >= (d.opened or math.huge))
        elseif before or d.before then
            if not before then r.state[p] = d.before r.files = r.files + 1 end
            r:note(p, nil, "remove", d.program, d.labels)
        end -- made and gone again within seconds: a temporary file
    end
    changed()
end

function FileWatch.write()
    local r = FileWatch.record()
    if not r then return nil, "the record is still being read" end
    local ok, err = r:write()
    FileWatch.problem = not ok and tostring(err) or nil
    if ok then FileWatch.offered = nil else warn(err) end
    if FileWatch.on_record then pcall(FileWatch.on_record) end
    return ok, err
end

---------------------------------------------------------------- a look through Q

-- Folders of Q that one screen of Android fills.
local PLACES = { ["Music/DJAI"] = "djai", models = "models", lockScreen = "lockscreen", gaze = "gaze", voice = FileGate.SYSTEM, rec = FileGate.SYSTEM,
    keyboard = FileGate.SYSTEM }

--- Pure: whose file is it when nobody saw who wrote it? Programs with a folder of their own are known by it.
function FileWatch.owner(rel)
    return rel:match("^[Aa]pps/([^/]+)/") or PLACES[rel:match("^([^/]+)/")] or PLACES[rel:match("^([^/]+/[^/]+)/")]
end

local function skipped(rel, name)
    return name:match("%.qpart$") or name:match("%.new$") or rel == ".q" or rel == "masterRecord" or rel == "Q" or rel == "held"
end

--- A command of this program has run: what it changed in Q gets the program's name.
function FileWatch.after(program)
    later("after", 2, function()
        if scanning then return FileWatch.after(program) end
        FileWatch.look(nil, program)
    end)
end

--- Looks through Q a little at a time; done(number of files that were new, changed or gone). program: who did what nobody saw.
function FileWatch.look(done, program)
    local r = FileWatch.record()
    if not r or scanning then return end
    program = program or "unknown"
    scanning = true
    FileWatch.looked = os.time()
    FileWatch.settle()
    local raw, root = FileGate.raw, FileWatch.root
    local home = FileGate.place.data
    local found, news, large, step = {}, {}, {}, 0
    local walk
    -- counts: how many files there are in the folder that has the limit
    function walk(dir, rel, counts, depth)
        local ok, iter, obj = pcall(raw.dir, dir)
        if not ok or depth > 30 then large[dir] = true return end
        local names = {}
        for n in iter, obj do if n ~= "." and n ~= ".." then names[#names + 1] = n end end
        table.sort(names)
        for _, n in ipairs(names) do
            local full, inner = dir .. "/" .. n, rel == "" and n or rel .. "/" .. n
            -- the data folder is UniOS's own: its writes pass the gate, its caches would only fill the record
            if not skipped(inner, n) and full ~= home and not inner:find("%c") then
                local own = counts
                if rel == "" or rel:lower() == "apps" then own = { n = 0, dir = full } end
                if own.n > FileWatch.MOST then large[own.dir] = true break end
                local link = raw.symlinkattributes and raw.symlinkattributes(full, "mode") == "link"
                local now, mode = facts(full)
                if link then now, mode = nil, nil end -- could lead out of Q or in a circle
                step = step + 1
                if mode == "directory" then
                    walk(full, inner, own, depth + 1)
                elseif now then
                    own.n = own.n + 1
                    found[full] = true
                    local old = r.state[full]
                    if (not old or old.size ~= now.size or old.at ~= now.at) and not FileGate.dirty[full] then
                        local v = kept(full, now)
                        v.program = v.program or FileWatch.owner(inner)
                        r:note(full, v, old and "change" or "found", FileWatch.owner(inner) or program)
                        news[#news + 1] = full
                    end
                end
                if step >= FileWatch.AT_ONCE then
                    step = 0
                    coroutine.yield()
                end
            end
        end
    end
    local work = coroutine.create(function()
        if raw.attributes(root, "mode") ~= "directory" then return end
        walk(root, "", { n = 0, dir = root }, 0)
        local gone = {}
        for p in pairs(r.state) do
            if not found[p] and not FileGate.dirty[p] then gone[#gone + 1] = p end
        end
        for i, p in ipairs(gone) do
            if not raw.attributes(p, "mode") then
                r:note(p, nil, "remove", program)
                news[#news + 1] = p
            end
            if i % FileWatch.AT_ONCE == 0 then coroutine.yield() end
        end
    end)
    local function go()
        local ok, err = coroutine.resume(work)
        if ok and coroutine.status(work) ~= "dead" then return ui():scheduleIn(0.02, go) end
        scanning = false
        if not ok then warn(err) end
        FileWatch.large = {}
        for dir in pairs(large) do FileWatch.large[#FileWatch.large + 1] = dir end
        table.sort(FileWatch.large)
        changed()
        if done then done(#news) end
    end
    go()
end

---------------------------------------------------------------- settings of the record

function FileWatch.setThreshold(bytes)
    G_reader_settings:saveSetting(FileWatch.BYTES_KEY, bytes)
    local r = FileWatch.record()
    if r then
        r:setThreshold(bytes)
        FileWatch.offered = nil
        changed()
    end
end

function FileWatch.setAuto(auto)
    G_reader_settings:saveSetting(FileWatch.WRITE_KEY, auto and "auto" or "ask")
    if record then
        record.auto = auto
        changed()
    end
end

---------------------------------------------------------------- questions

--- A program's name as people know it.
function FileWatch.title(program)
    if program == FileGate.SYSTEM or not program then return program or "?" end
    local ok, title = pcall(function()
        for _, app in ipairs(require("apps/kos/appregistry"):getApps()) do if app.id == program then return app.title end end
    end)
    return ok and title or program
end

function FileWatch.short(path)
    if path == FileGate.SHELL then return require("gettext")("commands") end
    local root = FileWatch.root
    if root and path:sub(1, #root + 1) == root .. "/" then return "Q/" .. path:sub(#root + 2) end
    return path == root and "Q" or path
end

--- Memory passed the threshold, and the user wants to be asked before it goes to permanent storage.
function FileWatch.offer()
    local _ = require("gettext")
    local T = require("ffi/util").template
    if not record or #record.memory == 0 then return end
    ui():show(require("ui/widget/confirmbox"):new{
        text = T(_("The master record holds %1 changes that are only in memory. Write them to permanent storage?"), #record.memory),
        ok_text = _("Write"),
        cancel_text = _("Later"),
        ok_callback = function() FileWatch.write() end,
    })
end

--- A program could not write because of an earlier "Never": asks once more whether that was meant. Returns true when the user's answer
-- is the reason. allowed(): after a yes. "Leave it so" stands in the list as the reason and is never asked about again.
function FileWatch.reconsider(program, path, text, allowed)
    local no = FileGate.refusal(program, path)
    if not no then return false end
    if no.why ~= "asked" or FileWatch.dialog then return true end
    local _ = require("gettext")
    local T = require("ffi/util").template
    local folder = FileGate.folder(FileGate.path(path))
    local dialog
    local function answer(fn)
        return function()
            FileWatch.dialog = nil
            ui():close(dialog)
            fn()
            if FileWatch.on_record then pcall(FileWatch.on_record) end
        end
    end
    dialog = require("ui/widget/buttondialog"):new{
        title = T(_("%1 may not write in %2: that was answered with Never on %3."), FileWatch.title(program), FileWatch.short(folder), os.date("%Y-%m-%d", no.time)) .. "\n" .. text,
        buttons = {
            { { text = T(_("Allow it in %1"), FileWatch.short(folder)), callback = answer(function()
                if FileGate.allow(program, folder, "asked") then allowed() end
            end) } },
            { { text = _("Leave it so"), callback = answer(function() FileGate.refuse(program, no.folder, "confirmed") end) } },
        },
        modal = true,
        tap_close_callback = function() FileWatch.dialog = nil end,
    }
    FileWatch.dialog = dialog
    ui():show(dialog)
    return true
end

--- The question for the first program and folder that wait. after(): when it is answered or closed.
function FileWatch.ask(after)
    if FileWatch.dialog then return end
    local g = FileGate.waiting()[1]
    if not g then return after and after() end
    local _ = require("gettext")
    local T = require("ffi/util").template
    local title = FileWatch.title(g.program)
    local names = {}
    for i = 1, math.min(3, #g.files) do names[i] = g.files[i]:match("[^/]*$") end
    if #g.files > 3 then names[4] = T(_("and %1 more"), #g.files - 3) end
    local command = type(g.wish) == "string" and g.wish
    local text = command
        and T(_("%1 wants to run a command that may change files anywhere:\n%2\n\nIt was stopped. After a yes, do it once more."), title, #command > 200 and command:sub(1, 200) .. "…" or command)
        or #g.files > 0
        and T(_("%1 wants to save in %2:\n%3\n\nUntil you answer, it is kept apart."), title, FileWatch.short(g.folder), table.concat(names, "\n"))
        or not g.wish and T(_("%1 wants to make the folder %2."), title, FileWatch.short(g.folder))
        or T(_("%1 wants to move or delete something in %2. It was stopped. After a yes, do it once more."), title, FileWatch.short(g.folder))
    local dialog
    local function answer(fn)
        return function()
            FileWatch.dialog = nil
            ui():close(dialog)
            local failed = fn()
            if failed and #failed > 0 then
                ui():show(require("ui/widget/infomessage"):new{ text = T(_("Could not be saved, still kept apart:\n%1"), table.concat(failed, "\n")) })
            elseif #FileGate.waiting() > 0 then
                later("ask", 0.5, function() FileWatch.ask(after) end)
            end
            if FileWatch.on_record then pcall(FileWatch.on_record) end
            if after then after() end
        end
    end
    local rows = {
        { { text = T(_("Always in %1"), FileWatch.short(g.folder)), callback = answer(function()
            local _ok, _n, failed = FileGate.allow(g.program, g.folder, "asked")
            return failed
        end) } },
        { { text = _("Always, everywhere"), callback = answer(function()
            local _ok, _n, failed = FileGate.allow(g.program, "/", "asked")
            return failed
        end) } },
    }
    if command then rows = { { { text = _("Always run its commands"), callback = answer(function() FileGate.allow(g.program, g.folder, "asked") end) } } } end
    if #g.files > 0 or command then
        rows[#rows + 1] = { { text = _("Only this time"), callback = answer(function()
            local _n, failed = FileGate.once(g.program, g.folder)
            return failed
        end) } }
    end
    rows[#rows + 1] = {
        { text = _("Never"), callback = answer(function() FileGate.refuse(g.program, g.folder, "asked") end) },
        { text = _("Later"), callback = function()
            FileWatch.dialog = nil
            ui():close(dialog)
            if after then after() end
        end },
    }
    dialog = require("ui/widget/buttondialog"):new{ title = text, buttons = rows,
        modal = true, -- Home opened meanwhile must not hide it
        tap_close_callback = function() FileWatch.dialog = nil end }
    FileWatch.dialog = dialog
    ui():show(dialog)
end

return FileWatch
