-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The pieces of UniOS that wait in Q on Google Drive (folder Q/packages), and the way they come to this device: each one by
itself, with pause, resume, another try and skipping, like a download manager (functions/pieces.function).

    Pieces.look(done)           -- asks Drive what is there; done(true) or done(nil, why)
    Pieces.rows()               -- { piece, … }, what the program Modules shows
    Pieces.start(p) .pause(p) .skip(p) .act(p)   -- act: what a tap does in the piece's state
    Pieces.startAll() .pauseAll()
    Pieces.sync()               -- the whole round: look, fetch, install, bring this device's own new things to Drive
    Pieces.watch()              -- once: a round after the start and every quarter of an hour while UniOS is on the screen

A piece: { name =, id =, version =, kind = "qap"|"apk", title =, size =, state =, have = bytes on this device, speed =, why =, needs = {} }.
States: offer (can be fetched), run, wait (its turn comes), pause, fail, held (complete, waits for a piece it needs), skip,
needbase (this UniOS is too old for it), done (it lies in the folder; the module folder goes on from here).

What was fetched halfway lies beside the others as <name>.qpart, which neither the module folder nor any sync takes for a
file. So a pause needs no memory: it holds over a restart. A file gets its real name only when it is whole.
Up to `merge` this is plain Lua without files: tests/kos/piecestest.lua.
]]

local Pieces = { AT_ONCE = 3, EVERY = 15 * 60, TRIES = 4, BIG = 20 * 1024 * 1024, SETTING = "kos_drive_pieces" }

---------------------------------------------------------------- pure

--- The same names as Name.kt in :modules.
function Pieces.parse(name)
    local id, version, kind = name:match("^UniOS%-(%l%w*)%-([%d%.]+)%.(%l+)$")
    if not id or (kind ~= "qap" and kind ~= "apk") or version:find("%.%.") or version:find("^%.") or version:find("%.$") then return nil end
    return { name = name, id = id, version = version, kind = kind }
end

--- 83 < 83.1 < 84 < 100: negative, 0 or positive.
function Pieces.compare(a, b)
    local x, y = {}, {}
    for n in a:gmatch("%d+") do x[#x + 1] = tonumber(n) end
    for n in b:gmatch("%d+") do y[#y + 1] = tonumber(n) end
    for i = 1, math.max(#x, #y) do
        local d = (x[i] or 0) - (y[i] or 0)
        if d ~= 0 then return d end
    end
    return 0
end

--- What a file says about itself on Drive (its description, made by tools/pieces.py or by the device that put it there).
function Pieces.card(text)
    local ok, t = pcall(function() return require("json").decode(text, require("json").decode.simple) end)
    if not ok or type(t) ~= "table" then return {} end
    local needs = {}
    for id, v in pairs(type(t.needs) == "table" and t.needs or {}) do
        if type(id) == "string" and type(v) == "string" and v:find("^[%d%.]+$") then needs[id] = v end
    end
    return { title = type(t.title) == "string" and t.title or nil, about = type(t.about) == "string" and t.about or nil,
        base = type(t.base) == "string" and t.base:find("^[%d%.]+$") and t.base or nil, needs = needs }
end

--- The newest file of every piece that this device does not have yet.
-- files: Drive.list; mine: Modules.list(); skipped: { [id] = version }; have(name) -> bytes of a half file or nil; there(name) -> lies in the folder
function Pieces.merge(files, mine, skipped, have, there, paused)
    local newest, base, got = {}, nil, {}
    for _, m in ipairs(mine) do
        if m.state == "base" then base = m.version end
        -- also one that was left out: the same version would be left out again
        if m.version ~= "" and m.state ~= "data" and m.state ~= "missing" and (not got[m.id] or Pieces.compare(m.version, got[m.id]) > 0) then got[m.id] = m.version end
    end
    for _, f in ipairs(files) do
        local p = Pieces.parse(f.name)
        if p and (not newest[p.id] or Pieces.compare(p.version, newest[p.id].version) > 0) then
            local card = Pieces.card(f.about)
            p.drive, p.size, p.md5 = f.id, f.size, f.md5
            p.title, p.about, p.base, p.needs = card.title or p.id, card.about, card.base, card.needs or {}
            newest[p.id] = p
        end
    end
    local out = {}
    for id, p in pairs(newest) do
        local old = p.kind == "qap" and base and Pieces.compare(p.version, base) <= 0 -- the base has it inside
        if not old and not (got[id] and Pieces.compare(p.version, got[id]) <= 0) and not there(p.name) then
            p.have = have(p.name) or 0
            p.state = skipped[id] and Pieces.compare(p.version, skipped[id]) <= 0 and "skip" or base and p.base and Pieces.compare(p.base, base) > 0 and "needbase"
                or (p.have > 0 or paused and paused[p.name]) and "pause" or "offer"
            out[#out + 1] = p
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

--- Of the complete ones (state held) those that may be used: every piece they need is there, or is complete too.
function Pieces.ready(list)
    local by, set = {}, {}
    for _, p in ipairs(list) do by[p.id] = p if p.state == "held" then set[p.id] = p end end
    local again = true
    while again do
        again = false
        for id, p in pairs(set) do
            for need, version in pairs(p.needs) do
                local q = by[need]
                if q and q.state ~= "done" and not set[need] and Pieces.compare(q.version, version) >= 0 then set[id] = nil again = true break end
            end
        end
    end
    local out = {}
    for _, p in ipairs(list) do if set[p.id] then out[#out + 1] = p end end
    return out
end

--- p and every piece it needs, also theirs.
function Pieces.with(list, p)
    local by, out, seen = {}, {}, {}
    for _, q in ipairs(list) do by[q.id] = q end
    local function add(q)
        if seen[q.id] then return end
        seen[q.id] = true
        for need in pairs(q.needs) do if by[need] then add(by[need]) end end
        out[#out + 1] = q
    end
    add(p)
    return out
end

---------------------------------------------------------------- this device

local list, looked, round = {}, nil, nil
local listeners = {}
local access, access_till

local function Modules() return require("apps/kos/modules") end
local function lfs() return require("libs/libkoreader-lfs") end
local function bytes(path) return lfs().attributes(path, "size") end
local function setting() return G_reader_settings:readSetting(Pieces.SETTING) or {} end
local function save(t) G_reader_settings:saveSetting(Pieces.SETTING, t) end
local function changed(what) for f in pairs(listeners) do f(what) end end

function Pieces.listen(f) listeners[f] = true return function() listeners[f] = nil end end
function Pieces.rows() return list end
function Pieces.looked() return looked end
function Pieces.connected() return require("apps/kos/drive").account() ~= nil end
function Pieces.automatic() return setting().by_hand ~= true end
function Pieces.setAutomatic(on)
    local s = setting()
    s.by_hand = not on or nil
    save(s)
    if on then
        Pieces.permit(true)
        Pieces.sync()
    end
end

local function folder() return Modules().folder() end

--- What the user said about writing into the folder, for apps/kos/filegate.lua: yes by signing in, by turning the automatic
-- way on and by a tap on a piece, no by becoming a guest.
function Pieces.permit(yes)
    pcall(function()
        local Gate, QSettings = require("apps/kos/filegate"), require("apps/kos/qsettings")
        local wish = yes and "allow" or "refuse"
        local said = {}
        for _, a in ipairs(Gate.list()) do said[a.program .. "\t" .. a.folder] = a.answer end
        local function answer(program, place, why) if said[program .. "\t" .. Gate.path(place)] ~= wish then Gate[wish](program, place, why) end end
        answer("updates", folder(), "automatic updates")
        local dir = QSettings.place()
        if dir then answer("sync", dir:gsub("/%.q/settings$", "") .. "/masterRecord", "the same on all devices") end
    end)
end

local function as(program, f, labels)
    local ok, Gate = pcall(require, "apps/kos/filegate")
    if ok then return Gate.as(program, f, labels) end
    return f()
end
local function part(p) return folder() .. "/" .. p.name .. ".qpart" end

--- A job that needs Drive: work(access) runs beside UniOS. The key to the account is renewed when its hour is over.
local function job(work, done, about)
    local Net, Drive = require("apps/kos/telegramnet"), require("apps/kos/drive")
    Net.trusted(require("datastorage"):getDataDir() .. "/cache")
    local account = Drive.account()
    if not account then done(nil, "signin") return { stop = function() end } end
    local key = access_till and os.time() < access_till and access or nil
    return Net.job(function()
        local fresh, lasts
        if not key then
            fresh, lasts = Drive.access(account)
            if not fresh then return nil, lasts end
        end
        local res, why = work(key or fresh, Drive)
        return { res = res, why = why, fresh = fresh, lasts = lasts }
    end, function(res, why)
        if res and res.fresh then access, access_till = res.fresh, os.time() + res.lasts - 120 end
        if not res then return done(nil, why) end
        if res.why == "signin" then access = nil access_till = nil end
        done(res.res, res.why)
    end, about or { owner = "modules", step = "Google Drive" })
end
Pieces.job = job

local function merge(files)
    local running, dir = {}, folder()
    for _, p in ipairs(list) do if p.state == "run" or p.state == "wait" or p.state == "held" or p.state == "fail" then running[p.name] = p end end
    list = Pieces.merge(files, Modules().list(), setting().skipped or {}, function(name) return bytes(dir .. "/" .. name .. ".qpart") end,
        function(name) return bytes(dir .. "/" .. name) ~= nil end, setting().paused)
    for i, p in ipairs(list) do
        local r = running[p.name]
        if r and r.md5 == p.md5 then list[i] = r running[p.name] = nil end
    end
    for _, r in pairs(running) do if r.job then r.job.stop() r.job = nil end end -- a newer version took its place
end

function Pieces.look(done)
    if not folder() then return done(nil, "device") end
    job(function(key, Drive)
        local place, why = Drive.place(key)
        if not place then return nil, why end
        local files
        files, why = Drive.packages(key, place)
        return files and { files = files, place = place }, why
    end, function(res, why)
        if res then
            looked = { at = os.time(), files = res.files, place = res.place }
            merge(res.files)
        end
        changed("list")
        done(res and true, why)
    end)
end

---------------------------------------------------------------- the queue

local step

local function finish()
    local dir, any = folder(), false
    for _, p in ipairs(Pieces.ready(list)) do
        if as("updates", function() return os.rename(part(p), dir .. "/" .. p.name) end) then p.state = "done" any = p.kind == "apk" and "apk" or any or "qap"
        else p.state, p.why = "fail", "full" end
    end
    if any then changed("done") end
    if any == "apk" then Pieces.install() end
end

local function run(p)
    local target, file = part(p), { id = p.drive, size = p.size, md5 = p.md5 }
    p.state, p.why, p.speed, p.last = "run", nil, nil, nil
    p.job = job(function(key, Drive) return as("updates", function() return Drive.fetch(key, file, target) end) end, function(ok, why)
        p.job, p.speed = nil, nil
        p.have = bytes(target) or 0
        if p.state ~= "run" then return end
        if ok then
            p.state = "held"
            finish()
        else
            p.tries = (p.have > (p.reached or 0)) and 1 or (p.tries or 0) + 1 -- as long as it gets further it may go on
            p.reached = p.have
            p.why = why
            if (why == "network" or why == "tls" or why == "signin" or type(why) == "number" and why >= 500 or why == 429) and p.tries < Pieces.TRIES then
                p.state, p.after = "wait", os.time() + 2 ^ p.tries
            else
                p.state = "fail"
            end
        end
        changed("list")
        step()
    end, { hidden = true }) -- the piece itself is on the list (Work.sources.pieces)
end

local ticking
local function tick()
    ticking = nil
    local now, busy = require("ui/time").now(), false
    for _, p in ipairs(list) do
        if p.state == "run" then
            busy = true
            local have = bytes(part(p)) or 0
            if p.last and now > p.last.at then
                local v = (have - p.last.have) / require("ui/time").to_s(now - p.last.at)
                p.speed = p.speed and p.speed * 0.7 + v * 0.3 or v
            end
            p.last = { at = now, have = have }
            p.have = have
        elseif p.state == "wait" then busy = true end
    end
    changed("progress")
    if busy then step() end
end

function step()
    local running, waiting = 0, false
    for _, p in ipairs(list) do if p.state == "run" then running = running + 1 end end
    for _, p in ipairs(list) do
        if p.state == "wait" then
            if running < Pieces.AT_ONCE and (p.after or 0) <= os.time() then run(p) running = running + 1 else waiting = true end
        end
    end
    if (running > 0 or waiting) and not ticking then
        ticking = tick
        require("ui/uimanager"):scheduleIn(1, tick)
    end
end

--- Forgets that the user stopped or skipped it.
local function wanted(p)
    local s = setting()
    if s.skipped and s.skipped[p.id] or s.paused and s.paused[p.name] then
        if s.skipped then s.skipped[p.id] = nil end
        if s.paused then s.paused[p.name] = nil end
        save(s)
    end
end

--- Also starts what p needs: half of a change is worse than none.
function Pieces.start(p, by_itself)
    if not by_itself then Pieces.permit(true) end
    for _, q in ipairs(Pieces.with(list, p)) do
        if q.state == "offer" or q.state == "pause" or q.state == "fail" or q.state == "skip" then
            wanted(q)
            q.state, q.after, q.tries, q.reached = "wait", nil, 0, nil
        end
    end
    step()
    changed("list")
end

function Pieces.pause(p)
    local s = setting()
    s.paused = s.paused or {}
    s.paused[p.name] = true -- the automatic round leaves it alone
    save(s)
    p.state = "pause"
    if p.job then p.job.stop() p.job = nil end
    p.speed = nil
    p.have = bytes(part(p)) or 0
    step()
    changed("list")
end

--- Not this version. The next one is offered again.
function Pieces.skip(p)
    if p.job then p.job.stop() p.job = nil end
    os.remove(part(p))
    local s = setting()
    s.skipped = s.skipped or {}
    s.skipped[p.id] = p.version
    if s.paused then s.paused[p.name] = nil end
    save(s)
    p.state, p.have, p.speed = "skip", 0, nil
    step()
    changed("list")
end

function Pieces.act(p)
    if p.state == "run" or p.state == "wait" then Pieces.pause(p)
    elseif p.state ~= "done" and p.state ~= "held" and p.state ~= "needbase" then Pieces.start(p) end
end

function Pieces.startAll() for _, p in ipairs(list) do if p.state == "offer" or p.state == "pause" or p.state == "fail" then Pieces.start(p) end end end
function Pieces.pauseAll()
    for _, p in ipairs(list) do if p.state == "wait" then Pieces.pause(p) end end -- first those, or they would take the free places
    for _, p in ipairs(list) do if p.state == "run" then Pieces.pause(p) end end
end

---------------------------------------------------------------- the round of all devices

--- Apps of their own that lie in the folder and are newer than what is installed. Android updates them without a question
-- once UniOS has installed them; the first time it asks. Each file is tried by itself only once.
function Pieces.install()
    if not Pieces.automatic() then return end
    local s, any = setting(), false
    s.tried = s.tried or {}
    for _, m in ipairs(Modules().list()) do
        if m.state == "appnew" and s.tried[m.id] ~= m.version then
            s.tried[m.id], any = m.version, true
            Modules().install(m.detail)
        end
    end
    if any then save(s) end
end

--- A folder in which every file has one device that writes it: this device's own go to Drive, those of the others come here.
-- owner(name) -> the device, nil for what is none of these files; text(path) -> what may travel of an own file.
-- Runs in a job. How many went and came, or nil, why.
local function both(key, Drive, parent, dir, me, owner, text)
    local gave, came, on_drive = 0, 0, {}
    local there, why = Drive.list(key, parent)
    if not there then return nil, why end
    if lfs().attributes(dir, "mode") ~= "directory" then as("sync", function() lfs().mkdir(dir) end) end
    for _, f in ipairs(there) do
        local by, path = owner(f.name), dir .. "/" .. f.name
        on_drive[f.name] = f
        if by and by ~= me and f.size > 0 and (bytes(path) ~= f.size or Drive.md5(path) ~= f.md5) then
            local half = path .. ".new"
            os.remove(half) -- it may be half of an older one
            as("sync", function() if Drive.fetch(key, f, half) and os.rename(half, path) then came = came + 1 end end, { from = by })
        end
    end
    local mine = {}
    for name in lfs().dir(dir) do if owner(name) == me then mine[#mine + 1] = name end end
    for _, name in ipairs(mine) do
        local t, old = text(dir .. "/" .. name), on_drive[name]
        if t and t ~= "" and not (old and old.md5 == require("ffi/sha2").md5(t)) then
            -- a copy, because the file goes on growing
            local out = dir .. "/" .. name .. ".new"
            local ok, wrong = as("sync", function()
                local f = io.open(out, "wb")
                if not f then return nil, "full" end
                f:write(t)
                f:close()
                local fine, bad = Drive.put(key, parent, name, out, { id = old and old.id })
                os.remove(out)
                return fine, bad
            end)
            if not ok then return nil, wrong end
            gave = gave + 1
        end
    end
    return gave, came
end

local function whole(path)
    local f = io.open(path, "rb")
    local text = f and f:read("*a")
    if f then f:close() end
    return text
end

--- This device's own: modules it uses that Drive does not have, its journal of settings and its record of files; and those of the others.
local function give(place, files, wifi, done)
    local QSettings = require("apps/kos/qsettings")
    local dir, me = QSettings.place()
    local on_drive, up = {}, {}
    for _, f in ipairs(files) do on_drive[f.name] = true end
    for _, m in ipairs(Modules().list()) do
        -- used: UniOS has checked its signature and runs with it; an app has its signature checked by Apps.kt, a base by Android
        local app = m.state == "app" or m.state == "appnew" or m.state == "appoff" or m.state == "newbase"
        local name = ("UniOS-%s-%s.%s"):format(m.id, m.version, app and "apk" or "qap")
        local path = app and m.detail or folder() .. "/" .. name
        local size = (app or m.state == "used") and not on_drive[name] and bytes(path)
        if size and (wifi or size < Pieces.BIG) then up[#up + 1] = { name = name, path = path, about = require("json").encode{ title = m.title } } end
    end
    local share = dir and G_reader_settings:nilOrTrue("q_settings_sync")
    local records = dir and dir:gsub("/%.q/settings$", "") .. "/masterRecord"
    local ok, Watch = pcall(require, "apps/kos/filewatch")
    local record = ok and Watch.record()
    job(function(key, Drive)
        local settings = 0
        for _, u in ipairs(up) do
            local fine, wrong = Drive.put(key, place.packages, u.name, u.path, { about = u.about })
            if not fine then return nil, wrong end
        end
        if share then
            local gave
            gave, settings = both(key, Drive, place.settings, dir, me, function(name) return name:match("^([%w%.%-_]+)%.qset$") end,
                function(path) return QSettings.shareable(whole(path) or "") end)
            if not gave then return nil, settings end
        end
        if record then
            local gave, why = both(key, Drive, place.record, records, record.instance, function(name) return name:match("^([%w%.%-_]+)%-" .. ("%d"):rep(12) .. "%.record$") end, whole)
            if not gave then return nil, why end
        end
        return { came = settings }
    end, function(res, why)
        if res and res.came > 0 then pcall(QSettings.applyRemote) end
        done(res, why)
    end)
end

local function onWifi()
    local ok, connected, kind = pcall(function() return require("android").getNetworkInfo() end)
    return not ok or connected ~= "false" and tostring(kind) ~= "2" -- 2: the mobile network (ActivityExtensions.kt)
end

--- One round. done(true) or done(nil, why)
function Pieces.sync(done)
    done = done or function() end
    if round then return done(nil, "busy") end
    if not Pieces.connected() then return done(nil, "signin") end
    round = true
    local function over(ok, why)
        round = nil
        looked = looked or {}
        looked.why = why
        changed("list")
        done(ok, why)
    end
    Pieces.look(function(ok, why)
        if not ok then return over(nil, why) end
        local wifi = onWifi()
        if Pieces.automatic() then
            local stopped = setting().paused or {}
            for _, p in ipairs(list) do
                -- what the user paused stays paused; what broke off because UniOS was closed goes on
                if (p.state == "offer" or p.state == "pause" and not stopped[p.name]) and (wifi or p.size < Pieces.BIG) then Pieces.start(p, true) end
            end
            Pieces.install()
        end
        give(looked.place, looked.files, wifi, over)
    end)
end

local watching
function Pieces.watch()
    if watching then return end
    watching = true
    local UIManager = require("ui/uimanager")
    local function again()
        pcall(Pieces.sync)
        UIManager:scheduleIn(Pieces.EVERY, again)
    end
    UIManager:scheduleIn(12, again) -- after Modules.watch has said that this start is good
end

--- Tests only.
function Pieces._reset() list, looked, round, access, access_till = {}, nil, nil, nil, nil end

return Pieces
