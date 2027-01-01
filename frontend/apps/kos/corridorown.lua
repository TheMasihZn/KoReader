-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A corridor of its own: a sandbox (functions/corridorOwn.function).

masih, 2026-12-31: every sandbox is a corridor of its own, loaded from the source and the settings that lie in Q, without an APK,
and it can bring up further corridors. Nothing of it may collide with the KOReader of the internet or with another corridor.

It is a second Lua state inside the same program: UniOS is loaded there once more, from its first file on
(apps/kos/corridorinner.lua). So it has modules, windows, settings and errors of its own; an error, an endless loop or a lack of
memory there ends at its door. It draws into a picture in memory that is shown in a window here. As deep as there is memory.

    Own.open{ name =, app =, target = }   in a window; app: opens in it at once
    Own.new{ name =, w =, h =, app =, title =, window =, view = }   one that `view`, a part of `window`, shows. Corridor.sheet{ own = name, … }
        comes here; what it understands and what it asks of the view is written there (apps/kos/corridor.lua). s:run doesn't exist.
        later = fn(s, why): it returns at once and starts in slices while UniOS goes on; then fn(s), or fn(nil, why). Until then s.starting
        is true, s.bb is nil, and what is asked of it does nothing; resize and sleep are kept.
    Own.names()                           the ones there are, open or not
    Own.store(done)                       puts the source into Q, in small steps

Its folder: <data>/corridors/<name>/ with its files, its Q and settings.reader.lua, which holds only what was changed there; the rest
follows the mother's settings each time it starts. Its source: <data>/source/, the mother's own files. A file the user changed there
is kept and is what the corridors run; when they can't start with it, the mother's own is used.

What nobody touches and what does not change by itself is only its picture: no turn, no painting, until a touch or a time it set itself
(the clock, once a minute).

There is one of each device, and the mother has it: the screen, touch, keyboard, microphone, camera, sound, light, network services,
Android and its programs, and the open book. A corridor asks for them (Door below).

What this is not: a wall against a hostile program. C code called from inside can do what UniOS can, and a crash in C ends all. For
Android apps there is the Sandbox with its own APK.
]]

local buffer = require("string.buffer")
local BB = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local Geom = require("ui/geometry")
local QCore = require("apps/kos/qcore")
local Seen = require("apps/kos/ui/seen")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local Screen = Device.screen

local Own = {
    open_ones = {}, -- by name
    -- Programs that hold something there is only one of, or serve the whole device in the background.
    MOTHERS = { "SSH", "autosuspend", "cloudstorage", "cluster", "connect", "coverbrowser", "djai", "energy", "gaze", "gdrive", "hostwindows",
        "httpinspector", "idehandoff", "ideoutputs", "kosync", "laptop", "livestate", "lockscreen", "logcat", "masterrecord", "models", "modules",
        "pointspeak", "privbridge", "q", "qsettings", "reminders", "restbot", "sandbox", "servicecenter", "share", "snapshot", "statistics", "tasks", "telegram",
        "truth", "updates", "voicenotes", "voicewave", "zorinremote" },
}
Own.__index = Own

local there, android = pcall(require, "android") -- not inside a corridor: there corridorinner.lua gives it what is below
Own.android = there and { libs = android.nativeLibraryDir, dir = android.dir, storage = android.getExternalStoragePath() } or nil
---------------------------------------------------------------- folders

local function here() return DataStorage:getFullDataDir() end
local function attr(p, what) return lfs.attributes(p, what) end

function Own.isMothers(id)
    for _i, m in ipairs(Own.MOTHERS) do if m == id then return true end end
    return false
end

function Own.folder(name) return here() .. "/corridors/" .. name end

--- Pure: a name that is also a folder's.
function Own.clean(name)
    name = tostring(name or ""):gsub("[%c/\\:*?\"<>|]", " "):gsub("^[%s%.]+", ""):gsub("%s+$", "")
    return name ~= "" and name or "Corridor"
end

function Own.names()
    local out, dir = {}, here() .. "/corridors"
    if attr(dir, "mode") == "directory" then
        for n in lfs.dir(dir) do if n:sub(1, 1) ~= "." and attr(dir .. "/" .. n, "mode") == "directory" then out[#out + 1] = n end end
    end
    table.sort(out)
    return out
end

local function read(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function write(p, s)
    local f = io.open(p .. ".new", "wb")
    if not f then return false end
    local ok = f:write(s)
    return f:close() and ok and os.rename(p .. ".new", p) or false
end

local LIST = "files.tsv" -- what was put there, and its fingerprint: a file that differs from it was changed by the user

local function mark(s) return ("%d %s"):format(#s, require("ffi/sha2").md5(s)) end

local function readList(folder)
    local out = {}
    for l in (read(folder .. "/" .. LIST) or ""):gmatch("[^\n]+") do
        local m, rel = l:match("^([^\t]+)\t(.+)$")
        if rel then out[rel] = m end
    end
    return out
end

local function writeList(folder, list)
    local lines = {}
    for rel, m in pairs(list) do lines[#lines + 1] = m .. "\t" .. rel end
    table.sort(lines)
    write(folder .. "/" .. LIST, table.concat(lines, "\n") .. "\n")
end

--- Brings the files of `from` that match into `to`: new and changed ones, never over a file that was changed there. `rest`: called between;
-- without it a file whose size and time are the same as last time is not read again.
local function mirror(from, to, roots, wanted, rest)
    local list = readList(to)
    local function walk(rel)
        local mode = attr(from .. "/" .. rel, "mode")
        if mode == "directory" then
            local names = {}
            for n in lfs.dir(from .. "/" .. rel) do if n:sub(1, 1) ~= "." then names[#names + 1] = n end end
            for _i, n in ipairs(names) do walk(rel .. "/" .. n) end
        elseif mode == "file" and wanted(rel) then
            local seen = "@" .. rel
            local stamp = not rest and ("%d %d"):format(attr(from .. "/" .. rel, "size"), attr(from .. "/" .. rel, "modification")) or nil
            if stamp and list[seen] == stamp and attr(to .. "/" .. rel, "mode") then return end
            list[seen] = stamp
            local s = read(from .. "/" .. rel)
            if s and list[rel] ~= mark(s) or s and not attr(to .. "/" .. rel, "mode") then
                local there = read(to .. "/" .. rel)
                if not there or mark(there) == list[rel] or there == s then
                    util.makePath(to .. "/" .. (rel:match("^(.*)/") or ""))
                    if there == s or write(to .. "/" .. rel, s) then list[rel] = mark(s) end
                end
            end
            if rest then rest() end
        end
    end
    util.makePath(to)
    for _i, rel in ipairs(roots) do walk(rel) end
    writeList(to, list)
end

local ROOTS = { "frontend", "plugins", "ffi", "common", "datastorage.lua", "defaults.lua", "koreaderunify.lua", "setupkoenv.lua" }

function Own.source() return Own.stored or here() .. "/source" end -- stored: in a corridor, the one of the outermost

-- What the mother runs now: changes with an update and with every module.
local function edition()
    local files, bytes, times = 0, 0, 0
    local function walk(p)
        local a = attr(p)
        if not a then return end
        if a.mode == "directory" then
            for n in lfs.dir(p) do if n:sub(1, 1) ~= "." then walk(p .. "/" .. n) end end
        else files, bytes, times = files + 1, bytes + a.size, (times * 31 + a.modification) % 2^31 end
    end
    for _i, p in ipairs(ROOTS) do walk(p) end
    return ("%d %d %d"):format(files, bytes, times)
end

local function ready() return read(Own.source() .. "/ready") == edition() end

local storing
function Own.store(done)
    if storing or Own.stored or ready() then return done and done() end
    storing = true
    local now = require("ui/time").now
    local work = coroutine.create(function()
        local started = now()
        os.remove(Own.source() .. "/ready")
        mirror(lfs.currentdir(), Own.source(), ROOTS, function(rel) return rel:match("%.lua$") or rel:match("^plugins/") end, function()
            if now() - started > 15000 then coroutine.yield() started = now() end -- 15 ms, then the screen gets its turn
        end)
        write(Own.source() .. "/ready", edition())
    end)
    local function go()
        local ok, err = coroutine.resume(work)
        if ok and coroutine.status(work) ~= "dead" then return UIManager:scheduleIn(0.02, go) end
        storing = nil
        if not ok then logger.warn("Corridor: the source was not stored:", err) end
        if done then done(ok) end
    end
    go()
end

---------------------------------------------------------------- the door

local Door = {}

Door["end"] = function(s) UIManager:nextTick(function() if not s.ended then if s.window then s.window:close(true) else s:finish() end end end) end
function Door.log(s, text) logger.warn("Corridor", s.name, text) end
function Door.online() return require("ui/network/manager"):isConnected() == true end
function Door.clipboard(_s, text)
    if text then Device.input.setClipboardText(text) return end
    return Device:hasClipboard() and Device.input.getClipboardText() or ""
end
function Door.launch(_s, id)
    local app = require("apps/kos/appregistry").app(id)
    if app then UIManager:nextTick(function() require("apps/kos/appregistry"):launch(app) end) end
    return app ~= nil
end
function Door.read(_s, file) UIManager:nextTick(function() require("apps/reader/readerui"):showReader(file) end) end
--- What a program wants from Android or from the mother: Corridor.intent, or { text = } to share.
function Door.intent(_s, i)
    if type(i) ~= "table" then return false end
    if i.text then
        if not Device:canShareText() then return false end
        Device:doShareText(i.text, i.title, nil, i.type)
        return true
    end
    return require("apps/kos/corridor").intent(i) and true or false
end
function Door.keyboard(s, on)
    UIManager:nextTick(function() if not s.ended then s:_keyboard(on) end end)
end

local inside = {} -- the corridors something runs in now, the innermost last
local function serve(text)
    local ok, out = pcall(function()
        local q = buffer.decode(text)
        local r = { pcall(assert(Door[q.what], "the mother doesn't do that: " .. tostring(q.what)), inside[#inside], unpack(q, 1, q.n)) }
        if not r[1] then return buffer.encode{ ok = false, err = tostring(r[2]) } end
        local o = { ok = true, n = table.maxn(r) - 1 }
        for i = 2, table.maxn(r) do o[i - 1] = r[i] end
        return buffer.encode(o)
    end)
    return ok and out or buffer.encode{ ok = false, err = "the mother could not answer" }
end

local function call(s, name, text)
    inside[#inside + 1] = s
    s.busy = true
    local ok, out = s.lua:call(name, text)
    s.busy = nil
    inside[#inside] = nil
    return ok, out
end

--- Asks the corridor. Returns what its function returns; nil after an error, which is written down.
function Own:ask(what, ...)
    if self.ended or not self.lua or self.busy or self.starting then return end
    local q = buffer.encode{ what = what, n = select("#", ...), ... }
    local ok, text = call(self, "__corridor", q)
    local r = ok and buffer.decode(text)
    if r and r.ok then return unpack(r, 1, r.n) end
    self.error = r and r.err or text
    self.errors = (self.errors or 0) + 1
    logger.err("Corridor", self.name, what, self.error)
end

---------------------------------------------------------------- made and ended

local function copyable(v, seen) -- settings can hold functions while UniOS runs
    if type(v) ~= "table" then return type(v) ~= "function" and type(v) ~= "userdata" and type(v) ~= "cdata" and v or nil end
    seen = seen or {}
    if seen[v] then return nil end
    seen[v] = true
    local out = {}
    for k, x in pairs(v) do out[k] = copyable(x, seen) if x == false then out[k] = false end end
    seen[v] = nil
    return out
end

-- only: the one program this corridor is for (a sheet of the table). Of the plugins it then loads that one's alone, not all seventy; every other
-- program opens in the mother. Returns also the name of that plugin, nil when the program is none.
local function mothersPrograms(only)
    local HostScreen, set, apps = require("apps/kos/hostscreen"), {}, {}
    local app = only and require("apps/kos/appregistry").app(only)
    local alone = app and app.plugin and type(app.plugin.path) == "string" and app.plugin.path:match("([^/]+)%.koplugin/?$") or nil
    for _i, id in ipairs(Own.MOTHERS) do set[id] = true end
    for _i, a in ipairs(require("apps/kos/appregistry"):getApps()) do
        if alone and a.id ~= only or set[a.id] or a.mothers or not (HostScreen.can(a) or a.id == "windows" or a.id == "assistant") then
            local icon = a.icon_file
            if type(icon) == "function" then icon = icon() end
            apps[#apps + 1] = { id = a.id, title = a.title, description = a.description, order = a.order, icon = icon or a.icon_args and a.icon_args.file }
        end
    end
    return set, apps, alone
end

local SLICE = 0.05 -- seconds that it may take from UniOS in one go while it starts

local function start(s, source, slice)
    local err
    s.lua, err = QCore.inner(serve)
    if not s.lua then return false, err end
    local first = ""
    if source then for _i, p in ipairs{ "common", "frontend", "" } do first = first .. source .. "/" .. (p ~= "" and p .. "/" or "") .. "?.lua;" end end
    local set, apps, alone = mothersPrograms(s.barless and s.only)
    local values = buffer.encode{
        door = s.lua.door,
        name = s.name, title = s.title, data = s.data, source = source, first = first, path = (package.path:gsub("[^;]*%.koplugin[^;]*;?", "")), cpath = (package.cpath:gsub("[^;]*%.koplugin[^;]*;?", "")),
        settings = copyable(G_reader_settings.data), w = s.w, h = s.h, dpi = Screen:getDPI(), bb_type = Screen.bb:getType(),
        night = Screen.night_mode == true, cbb = BB:getUseCBB(), scaling = require("apps/kos/scaling").installed, keys = Device:hasKeys(),
        home = G_reader_settings:readSetting("home_dir") or Device.home_dir or lfs.currentdir(), mothers = set, apps = apps, alone = alone,
        android = Own.android, stored = Own.source(), docs = require("apps/kos/docs").folder(), hung = Own.hung, slice = slice, barless = s.barless,
    }
    local file = "frontend/apps/kos/corridorinner.lua"
    local code = read((source and source .. "/" or "") .. file) or read(file)
    local ok
    ok, err = s.lua:load(code, file)
    if not ok then return false, err end
    return call(s, nil, values)
end

-- Goes on until it runs. again(fn): when the next slice comes; nil: all in one go. done(ok, why).
local function boot(s, source, again, done)
    local function step(ok, out)
        if s.ended then return end
        if ok and out == "more" then
            return again(function() if s.ended then return end step(call(s, "__start", "")) end)
        end
        if not ok and source then -- a file in it was changed so that nothing starts any more
            logger.warn("Corridor: its stored source does not start:", out)
            s.source_error, source = out, nil
            s.lua:free()
            return step(start(s, nil, again and SLICE))
        end
        done(ok, out)
    end
    step(start(s, source, again and SLICE))
end

--- Makes it. Returns nil and why, when it can't start.
function Own.new(o)
    local s = setmetatable({ own = true, name = Own.clean(o.name), window = o.window, view = o.view, barless = o.barless,
        w = math.max(120, math.floor(o.w)), h = math.max(120, math.floor(o.h)) }, Own)
    if Own.open_ones[s.name] then return nil, _("It is open already.") end -- two would write the same files
    s.title, s.data = o.title or s.name, Own.folder(s.name)
    util.makePath(s.data .. "/Q")
    local why
    Own.open_ones[s.name], s.starting = s, true
    local id = type(o.app) == "table" and o.app.id or o.app
    s.only = id
    s.shown = require("apps/kos/work").start{ key = "corridor:" .. s.name, owner = id or "corridor", title = s.title, step = _("Starting"), state = "loading", usual = "corridor" }
    local function done(ok, err)
        s.starting = nil
        if not ok then
            s.shown:fail(tostring(err))
            logger.err("Corridor", s.name, "did not start:", err)
            Own.open_ones[s.name], s.ended, why = nil, true, err
            if s.lua then s.lua:free() s.lua = nil end
            if o.later then o.later(nil, err) end
            return
        end
        s.shown:finish()
        s:_picture(s:ask("picture"))
        if s.want then s:resize(s.want.w, s.want.h) end
        if o.app then s:launch(type(o.app) == "table" and o.app.id or o.app) end
        s:turn()
        UIManager:scheduleIn(5, Own.store)
        if o.later then o.later(s) end
    end
    local function go()
        if s.ended then return end
        -- its programs' own settings files start as the mother's
        pcall(mirror, here() .. "/settings", s.data .. "/settings", (function()
            local names = {}
            for n in lfs.dir(here() .. "/settings") do if n:match("%.lua$") or n:match("%.json$") then names[#names + 1] = n end end
            return names
        end)(), function() return true end)
        pcall(mirror, here(), s.data, { "history.lua" }, function() return true end) -- the books of the mother, which also opens them
        -- looking through all fonts of a phone takes seconds; the mother's list is as good
        pcall(mirror, here() .. "/cache/fontlist", s.data .. "/cache/fontlist", { "fontinfo.dat" }, function() return true end)
        boot(s, ready() and Own.source() or nil, o.later and function(fn) UIManager:scheduleIn(0.01, fn) end, done)
    end
    if o.later then UIManager:scheduleIn(0.05, go) else go() end -- so that the window is seen first
    if why then return nil, why end
    return s
end

function Own:_picture(p, stride, w, h, kind, inverse)
    if not p then return end
    self.bb = QCore.picture(p, stride, w, h, kind)
    self.bb:setInverse(inverse)
    self.w, self.h, self.once = w, h, nil -- a new page has to be painted once, also where nobody sees it
end

--- One round of its main loop. The next one comes by itself when something is due there.
function Own:turn()
    if self.ended or self.busy or self.starting then return end
    if self.timer then UIManager:unschedule(self.timer) end
    self.asleep = self.slept or self.once and not Seen.screen(self) or nil
    if self.asleep then -- it paints nothing until it is seen; what it was told to do goes on
        self.seen_again = self.seen_again or function() self:turn() end
        Seen.waitFor(function() return Seen.screen(self) end, self.seen_again)
    end
    local errors = self.errors
    local d, wait = self:ask("turn", self.asleep)
    if self.errors == errors then self.again = nil
    elseif (self.again or 0) < 3 then -- stopped in the middle: what was still to be done or painted is not forgotten
        self.again, wait = (self.again or 0) + 1, 0.5
    end
    if d then
        self.once = true
        self.damage = self.damage and { x = math.min(d.x, self.damage.x), y = math.min(d.y, self.damage.y), x2 = math.max(d.x2, self.damage.x2),
            y2 = math.max(d.y2, self.damage.y2) } or d
        self:_show()
    end
    if wait then
        self.timer = self.timer or function() self:turn() end
        UIManager:scheduleIn(math.max(0.01, wait), self.timer)
    end
end

local function windowOf(s) return s.window and (s.window.moved_to or s.window) end

function Own:_show()
    if not (self.window and self.view) then return end
    UIManager:setDirty(windowOf(self), function()
        local p = self.painted or self.damage
        self.painted = nil
        return "ui", not self.ended and self.view:region(p) or nil
    end)
end

function Own:pending() return self.damage ~= nil end

--- What changed in its picture since the last time: { x, y, x2, y2 }, or nil.
function Own:paint()
    if self.ended or self.starting then return end
    local night = Screen.night_mode == true
    if self.night ~= nil and self.night ~= night then
        self:ask("night", night)
        self:_picture(self:ask("picture"))
        self:turn()
    end
    self.night = night
    local d = self.damage
    self.damage, self.painted = nil, d
    return d
end

function Own:resize(w, h)
    w, h = math.max(120, math.floor(w)), math.max(120, math.floor(h))
    if self.starting then self.want = { w = w, h = h } return end
    if self.ended or w == self.w and h == self.h then return end
    local p, stride, width, height, kind, inverse = self:ask("resize", w, h)
    if not p and not self.ended then p, stride, width, height, kind, inverse = self:ask("picture") end -- stopped in the middle: the old picture is gone already
    self:_picture(p, stride, width, height, kind, inverse)
    self:turn()
end

local function plain(ges)
    local out = {}
    for k, v in pairs(ges) do
        if type(v) ~= "table" and type(v) ~= "function" and type(v) ~= "cdata" then out[k] = v
        elseif k == "relative" then out[k] = { x = v.x, y = v.y }
        elseif type(v) == "table" and v.x and v.y then out[k] = { x = v.x, y = v.y, w = v.w or 0, h = v.h or 0 } end
    end
    out.time = type(ges.time) == "number" and ges.time or nil
    return out
end

--- A gesture in its own coordinates, a key or text.
function Own:send(event)
    local a, name, used = event.args[1], event.handler, nil
    if name == "onGesture" then used = self:ask("gesture", plain(a))
    elseif name == "onTextInput" then self:ask("text", a)
    elseif name == "onKeyPress" or name == "onKeyRepeat" then self:ask("key", a.key, a.modifiers, name == "onKeyRepeat") end
    self:turn()
    return used
end

--- A finger or wheel elsewhere (the touchpad): "down" | "move" | "up" | "wheel", as HostScreen:pointer.
function Own:pointer(...) self:ask("pointer", ...) self:turn() end

function Own:launch(id)
    local ok, why = self:ask("launch", id)
    self:turn()
    return ok, why
end

function Own:intent(i)
    if i.app then return self:launch(i.app) end
    return Door.intent(self, i)
end

function Own:sleep(yes)
    if self.slept == yes then return end
    self.slept = yes
    self:turn()
end

--- Does a window in it hold something that is not saved?
function Own:unsaved()
    for _i, w in ipairs(self:ask("windows") or {}) do if w.unsaved then return true end end
    return false
end

function Own:finish()
    if self.ended then return end
    if self.busy then return UIManager:nextTick(function() self:finish() end) end -- it asked for it itself and is still running
    self:_keyboard(false)
    self:ask("finish")
    self.ended = true
    if self.starting then self.shown:cancel() end
    if self.timer then UIManager:unschedule(self.timer) end
    Own.open_ones[self.name] = nil
    self.bb = nil -- its memory goes with it
    if self.lua then self.lua:free() self.lua = nil end
end

---------------------------------------------------------------- the mother's keyboard types into it

local function field(s, on_parent)
    return setmetatable({}, {
        __index = function(t, name)
            if name == "in_window" then return true end -- ui/dock.lua gives it no strip of the mother's screen
            if name == "own_corridor" then return s end
            if name == "dialog_frame" or type(name) ~= "string" then return nil end
            if name == "parent" and not on_parent then
                local p = field(s, true)
                rawset(t, "parent", p)
                return p
            end
            local kind, v = s:ask("field", on_parent, name)
            if kind == "value" then return v end
            if kind ~= "function" then return nil end
            return function(_self, ...)
                local _k, r = s:ask("field", on_parent, name, true, ...)
                s:turn()
                return r
            end
        end,
        __newindex = function(_t, name, v) if not on_parent and type(v) ~= "table" and type(v) ~= "function" then s:ask("set", name, v) end end,
    })
end

--- The field that is typed in there now, for a keyboard that lies elsewhere (a sheet of the endless table), or nil.
function Own:typed() return self:ask("field", false) ~= "none" and field(self) or nil end

function Own:_keyboard(on)
    if not on then
        local kb = self.keyboard
        self.keyboard = nil
        if kb then kb:hideKeyboard() kb:free() end
        return
    end
    if self.keyboard or self.view and self.view.keys and self.view:keys() then return end -- a keyboard that lies elsewhere types into it
    local kb = require("ui/widget/virtualkeyboard"):new{ inputbox = field(self), keyboard_layer = self:ask("field", false, "input_type") == "number" and 4 or 2 }
    self.keyboard = kb
    local closed = kb.onCloseWidget
    kb.onCloseWidget = function(k, ...)
        if self.keyboard == k then self.keyboard = nil self:ask("hidden") end
        if closed then return closed(k, ...) end
    end
    kb:showKeyboard()
end

---------------------------------------------------------------- in a window

local View = Widget:extend{ screen = nil }

function View:getSize() return self.dimen end
function View:front() return self.at ~= nil end
function View:holds(pos) return self.at and self.at:contains(pos) and Geom:new{ x = pos.x - self.at.x, y = pos.y - self.at.y, w = 0, h = 0 } or nil end
function View:region(d) return self.at and (d and Geom:new{ x = self.at.x + d.x, y = self.at.y + d.y, w = d.x2 - d.x, h = d.y2 - d.y } or self.at) end

function View:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self.at = Geom:new{ x = x, y = y, w = self.dimen.w, h = self.dimen.h }
    local s = self.screen
    if not (s and s.bb) then return self:_waiting(bb, x, y) end
    for _i, fire in ipairs(self._burning or {}) do fire:leave() end
    self._burning = nil
    if s.w ~= self.dimen.w or s.h ~= self.dimen.h then s:resize(self.dimen.w, self.dimen.h) end
    s:paint()
    bb:blitFrom(s.bb, x, y, 0, 0, self.dimen.w, self.dimen.h)
end

-- Until it runs, on a phone for seconds: the program's icon, and "Loading…", which burns.
function View:_waiting(bb, x, y)
    local Style = require("apps/kos/winstyle")
    local w, h = self.dimen.w, self.dimen.h
    local size, p = Style.q(2), Style.painter(bb, x, y, self)
    local Grid = require("apps/kos/ui/grid")
    local left = Grid.down((w - size) / 2) + Grid.inset() -- both begin where everything begins in a cell
    if self.app then p:app(self.app, left, math.floor(h / 2 - size), size) end
    p:text(_("Loading…"), left, math.floor(h / 2) + Style.pad(), w - left, p.c.text2, { size = 14, middle = Style.q(1), waiting = true })
end

local KEYS = { onKeyPress = true, onKeyRepeat = true, onTextInput = true }
function View:handleEvent(event)
    local s, name = self.screen, event.handler
    if not (s and self.at) or s.ended then return false end
    if name == "onGesture" then
        local ges = event.args[1]
        local from = ges.ges:match("pan") and ges.start_pos or ges.pos
        if not (from and self.at:contains(from)) then return false end
        s:send(require("ui/event"):new("Gesture", require("apps/kos/corridor").translate(ges, self.at)))
        return true
    elseif KEYS[name] then
        local key = event.args[1]
        if name == "onKeyPress" and key.match and key:match({ Device.input.group.Back }) and s:ask("home") then return false end -- Back at its Home is Back for the window
        s:send(event)
        return true
    end
    return false
end

local function freeName()
    local n = 1
    while Own.open_ones["Corridor " .. n] do n = n + 1 end
    return "Corridor " .. n
end

function Own.open(o)
    o = o or {}
    local AppWindow, Windows = require("apps/kos/appwindow"), require("apps/kos/windows")
    local name = Own.clean(o.name or freeName())
    if Own.open_ones[name] then
        if Own.open_ones[name].window then Windows.raise(Own.open_ones[name].window.moved_to or Own.open_ones[name].window) end
        return Own.open_ones[name].window, Own.open_ones[name]
    end
    local s, view, window
    local before = Windows.launching_app
    local shows = o.app or before or require("apps/kos/appregistry").app("corridor")
    Windows.launching_app = shows
    AppWindow.pending_target = o.target or AppWindow.pending_target
    window = AppWindow:open{
        title = o.app and o.app.title or name,
        build = function(_window, w, h)
            view = View:new{ screen = s, app = shows, dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
            if s then s.view = view end -- built anew: the keyboard came, or another size
            return view
        end,
        confirm_close = function(_window, close)
            if not (s and s:unsaved()) then return close() end
            UIManager:show(require("ui/widget/confirmbox"):new{ text = _("Something in this corridor is not saved. Close it all the same?"),
                ok_text = _("Close"), ok_callback = close })
        end,
        on_close = function() if s then s:finish() end end,
    }
    Windows.launching_app = before
    if not view then return window end
    local function win() return window.moved_to or window end
    if not win().edge then win().edge = true win():refresh() end
    local why
    s, why = Own.new{ name = name, w = view.dimen.w, h = view.dimen.h, app = o.app, window = window, view = view, later = function(there)
        if there then return UIManager:setDirty(win(), "ui") end
        window:close(true)
        require("apps/kos/corridor").open{ app = o.app, target = o.target } -- one that shares the mother's program is better than none
    end }
    if not s then
        if why then logger.warn("Corridor:", why) end
        return
    end
    view.screen = s
    UIManager:setDirty(win(), "ui")
    return window, s
end

--- The one whose window is in front, or shown at `pos`: there ALM and the search are its own business.
function Own.inFront(pos)
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not (w.toast or w.is_keyboard) then
            local win = w.allPanes and (pos and w:_paneAt(pos) or not pos and w.focused) or w
            for _n, s in pairs(Own.open_ones) do
                if win == windowOf(s) and s.view and (pos and s.view:holds(pos) or not pos and s.view:front()) then return s end
            end
            return nil
        end
    end
end

return Own
