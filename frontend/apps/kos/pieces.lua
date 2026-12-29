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
    if on then Pieces.sync() end
end

local function folder() return Modules().folder() end
local function part(p) return folder() .. "/" .. p.name .. ".qpart" end

--- A job that needs Drive: work(access) runs beside UniOS. The key to the account is renewed when its hour is over.
local function job(work, done)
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
    end)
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
        files, why = Drive.list(key, place.packages)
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
        if os.rename(part(p), dir .. "/" .. p.name) then p.state = "done" any = p.kind == "apk" and "apk" or any or "qap"
        else p.state, p.why = "fail", "full" end
    end
    if any then changed("done") end
    if any == "apk" then Pieces.install() end
end

local function run(p)
    local target, file = part(p), { id = p.drive, size = p.size, md5 = p.md5 }
    p.state, p.why, p.speed, p.last = "run", nil, nil, nil
    p.job = job(function(key, Drive) return Drive.fetch(key, file, target) end, function(ok, why)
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
    end)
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
function Pieces.start(p)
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

--- This device's own: modules it uses that Drive does not have, and its journal of settings; then the journals of the others.
local function give(place, files, wifi, done)
    local QSettings = require("apps/kos/qsettings")
    local dir, me = QSettings.place()
    local on_drive, up = {}, {}
    for _, f in ipairs(files) do on_drive[f.name] = true end
    for _, m in ipairs(Modules().list()) do
        -- used: UniOS has checked its signature and runs with it; an app or a base has its signature checked by Modules.kt
        local app = m.state == "app" or m.state == "appnew" or m.state == "appoff" or m.state == "newbase"
        local name = ("UniOS-%s-%s.%s"):format(m.id, m.version, app and "apk" or "qap")
        local path = app and m.detail or folder() .. "/" .. name
        local size = (app or m.state == "used") and not on_drive[name] and bytes(path)
        if size and (wifi or size < Pieces.BIG) then up[#up + 1] = { name = name, path = path, about = require("json").encode{ title = m.title } } end
    end
    local share = place.settings and dir and G_reader_settings:nilOrTrue("q_settings_sync")
    job(function(key, Drive)
        local gave, came = 0, 0
        for _, u in ipairs(up) do
            local ok, why = Drive.put(key, place.packages, u.name, u.path, { about = u.about })
            if not ok then return nil, why end
            gave = gave + 1
        end
        if share then
            local there, why = Drive.list(key, place.settings)
            if not there then return nil, why end
            local mine
            for _, f in ipairs(there) do
                if f.name == me .. ".qset" then mine = f
                elseif f.name:find("^[%w%.%-_]+%.qset$") then
                    local path = dir .. "/" .. f.name
                    if f.size > 0 and (lfs().attributes(path, "size") ~= f.size or Drive.md5(path) ~= f.md5) then
                        os.remove(path .. ".qpart") -- a journal grows, so half of an older one is of no use
                        if Drive.fetch(key, f, path .. ".qpart") and os.rename(path .. ".qpart", path) then came = came + 1 end
                    end
                end
            end
            local f = io.open(dir .. "/" .. me .. ".qset", "rb")
            local text = f and QSettings.shareable(f:read("*a")) or ""
            if f then f:close() end
            if text ~= "" and not (mine and mine.md5 == require("ffi/sha2").md5(text)) then
                local out = dir .. "/" .. me .. ".qset.qpart"
                f = io.open(out, "wb")
                if f then
                    f:write(text)
                    f:close()
                    local ok, wrong = Drive.put(key, place.settings, me .. ".qset", out, { id = mine and mine.id })
                    os.remove(out)
                    if not ok then return nil, wrong end
                    gave = gave + 1
                end
            end
        end
        return { gave = gave, came = came }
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
                if (p.state == "offer" or p.state == "pause" and not stopped[p.name]) and (wifi or p.size < Pieces.BIG) then Pieces.start(p) end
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
