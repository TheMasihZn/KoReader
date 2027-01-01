-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The first file that runs in a corridor of its own (functions/corridorOwn.function). apps/kos/corridorown.lua starts it.

Here nothing of the mother exists: this is a second Lua state in the same program, with its own modules, settings, windows and
errors. What reader.lua does for a device, this does for a screen that is only memory: no window of the system, no touchscreen,
no light, no radio. Those are the mother's. Whatever needs them asks her through `mother(what, …)`.

Input: `...` = the start values, packed (string.buffer). Defines the global function __corridor(packed) -> packed, the only door.
Starting takes long on a phone, and there is one thread: so it goes in slices. The first call and each __start() work for `slice` seconds and
return "more", until "ok". A slice can end only between two files or two pieces of text.
]]

local start = ...
if type(start) ~= "string" or start == "apps/kos/corridorinner" then return end -- only corridorown.lua may start it

local buffer = require("string.buffer")
local ffi = require("ffi")
local o = buffer.decode(start)
if not coroutine.running() then
    local work = coroutine.create(debug.getinfo(1, "f").func)
    function __start() -- luacheck: ignore
        local ok, out = coroutine.resume(work, start)
        if not ok then error(debug.traceback(work, tostring(out)), 0) end
        return out
    end
    return __start()
end

-- On Android Lua is interpreted here. Room for compiled code there is (reader.lua), but the hook below, which ends a program that never
-- comes back, is not called from compiled loops. What takes time while painting is C there.
if o.android then jit.off() jit.flush() end

-- What only the mother may do. Plain values in, plain values out.
package.path, package.cpath = o.first .. o.path, o.cpath
local QCore = require("apps/kos/qcore")
local ask = QCore.outer(o.door)
local function mother(what, ...)
    local r = buffer.decode(ask(buffer.encode{ what = what, n = select("#", ...), ... }))
    if not r.ok then return nil, r.err end
    return unpack(r, 1, r.n)
end

---------------------------------------------------------------- in slices

local HUNG, deadline, last = o.hung or 15, nil, nil
local starting, clock, began, pausing = coroutine.running(), nil, nil, true
local function pause()
    if not (o.slice and starting and clock) or coroutine.running() ~= starting or not pausing then return end
    if clock() - began < o.slice then return end
    deadline = nil
    pcall(coroutine.yield, "more") -- not possible below a function of C: then it goes on
    deadline, began = os.time() + HUNG, clock()
end

-- A slow phone may paint for longer than HUNG: each piece of text gives it more time, up to eight times as much.
local function begin()
    deadline = os.time() + HUNG
    last = deadline + 7 * HUNG
end
local function alive() if deadline then deadline = math.min(os.time() + HUNG, last) end end

-- As the one of Lua, which can't be left in the middle.
local loading = {}
function require(name) -- luacheck: ignore
    local there = package.loaded[name]
    if there ~= nil then return there end
    if loading[name] then error("loop or previous error loading module '" .. name .. "'", 2) end
    local tried = {}
    for _i, find in ipairs(package.loaders) do
        local fn = find(name)
        if type(fn) == "function" then
            loading[name] = true
            local r = { pcall(fn, name) }
            loading[name] = nil
            if not r[1] then error(r[2], 0) end
            if r[2] ~= nil then package.loaded[name] = r[2] elseif package.loaded[name] == nil then package.loaded[name] = true end
            pause()
            return package.loaded[name]
        end
        tried[#tried + 1] = type(fn) == "string" and fn or nil
    end
    error("module '" .. name .. "' not found:" .. table.concat(tried), 2)
end
function dofile(file) -- luacheck: ignore
    local r = { assert(loadfile(file))() }
    pause()
    return unpack(r, 1, table.maxn(r))
end

---------------------------------------------------------------- where it lives

local getenv = os.getenv
local env = { KO_HOME = o.data, KO_MULTIUSER = false, IS_ANDROID = o.android and "true" or false }
os.getenv = function(name) -- luacheck: ignore
    if env[name] ~= nil then return env[name] or nil end
    return getenv(name)
end
os.exit = function() mother("end") error("this corridor was ended", 0) end -- luacheck: ignore

-- A program that never comes back would stop the mother too: after HUNG seconds it gets an error instead.
debug.sethook(function()
    if deadline and os.time() > deadline then error("it did not answer for " .. HUNG .. " seconds and was stopped", 2) end
end, "", 1000000)

if o.android then -- for ffi/loadlib.lua alone
    package.loaded.android = { nativeLibraryDir = o.android.libs, dir = o.android.dir,
        LOGI = function() end, LOGV = function() end, LOGD = function() end,
        LOGW = function(s) mother("log", tostring(s)) end, LOGE = function(s) mother("log", tostring(s)) end,
        getExternalStoragePath = function() return o.android.storage end }
end
package.path = o.path
ffi.log = function() end -- luacheck: ignore
require("setupkoenv")
package.path = o.first .. package.path -- the stored source before everything
ffi.log = nil
if o.android then -- from here on there is no Android: programs do what they do elsewhere, and Device asks the mother
    package.loaded.android = nil
    package.preload.android = function() error("Android belongs to the mother corridor", 0) end
end

local logger = require("logger")
clock = (function()
    local now = require("ffi/util").gettime
    return function() local s, u = now() return s + u / 1e6 end
end)()
began, deadline = clock(), os.time() + HUNG

---------------------------------------------------------------- the device: a picture in memory

local DataStorage = require("datastorage")
G_defaults = require("luadefaults"):open()
-- The mother's settings, and over them what was changed here. Only the changes are in this corridor's file.
local util = require("util")
G_reader_settings = require("luasettings"):open(DataStorage:getDataDir() .. "/settings.reader.lua")
local GONE = "corridor_gone" -- the names of what was deleted here
local flush, base, all = G_reader_settings.flush, o.settings, util.tableDeepCopy(o.settings)
for k, v in pairs(G_reader_settings.data) do if k ~= GONE then all[k] = v end end
for _i, k in ipairs(G_reader_settings.data[GONE] or {}) do all[k] = nil end
G_reader_settings.data = all
G_reader_settings.flush = function(settings)
    local own, gone = {}, {}
    for k, v in pairs(all) do
        if type(v) == "table" and type(base[k]) == "table" then if not util.tableEquals(v, base[k]) then own[k] = v end
        elseif v ~= base[k] then own[k] = v end
    end
    for k in pairs(base) do if all[k] == nil then gone[#gone + 1] = k end end
    own[GONE] = gone[1] and gone or nil
    settings.data = own
    local ok, err = pcall(flush, settings)
    settings.data = all
    if not ok then error(err, 0) end
    return settings
end
all.q_root = o.data .. "/Q" -- a Q in Q (apps/kos/qfractal.lua)
all.extra_plugin_paths = nil
all.kos_keyboard_open = false -- the keyboard is the mother's
all.kos_corridor_windows = nil -- or each program in it would open one more
all.kos_launching, all.kos_crash_counts = nil, nil -- about the mother's last start

local FileGate = require("apps/kos/filegate")
require("apps/kos/filewatch").install()
local inside = o.data .. "/"
-- Its own folder is free. Elsewhere it reads, and writes only what the user picked in a chooser.
FileGate.verdict = function(_program, p)
    if p == o.data or p:sub(1, #inside) == inside or p == "/dev/null" or FileGate.wasChosen(p) then return "allow" end
    return "refuse"
end
FileGate.mayRun = function(_program, command) return FileGate.harmless(command) and "allow" or "refuse" end

local BB = require("ffi/blitbuffer")
BB:setUseCBB(o.cbb)
BB:enableCBB(o.cbb)
local lang = G_reader_settings:readSetting("language")
if lang then require("gettext").changeLang(lang) end

local Geom -- after the paths are set
local function picture(w, h)
    local bb = BB.new(w, h, o.bb_type)
    bb:fill(BB.COLOR_WHITE)
    if Geom then bb:setInverse(o.night and 1 or 0) end -- at the start toggleNightMode does it
    return bb
end

local damage
local Framebuffer = require("ffi/framebuffer")
local Screen = Framebuffer:extend{}
function Screen:init()
    self.bb = picture(o.w, o.h)
    Framebuffer.init(self)
    self.dpi = o.dpi
end
function Screen:resize(w, h)
    self.bb:free()
    self.bb = picture(w, h)
    self.screen_size = Geom:new{ x = 0, y = 0, w = w, h = h }
end
for _i, name in ipairs{ "refreshFullImp", "refreshPartialImp", "refreshNoMergePartialImp", "refreshFlashPartialImp", "refreshUIImp",
    "refreshNoMergeUIImp", "refreshFlashUIImp", "refreshFastImp", "refreshA2Imp" } do
    Screen[name] = function(screen, x, y, w, h)
        x, y = math.max(0, math.floor(x or 0)), math.max(0, math.floor(y or 0))
        local x2 = math.min(screen:getWidth(), math.ceil(x + (w or screen:getWidth())))
        local y2 = math.min(screen:getHeight(), math.ceil(y + (h or screen:getHeight())))
        if x2 <= x or y2 <= y then return end
        local d = damage
        damage = d and { x = math.min(d.x, x), y = math.min(d.y, y), x2 = math.max(d.x2, x2), y2 = math.max(d.y2, y2) } or { x = x, y = y, x2 = x2, y2 = y2 }
    end
end

local function yes() return true end
local function no() return false end

local Generic = require("device/generic/device")
local Device = Generic:extend{
    model = "Corridor", isTouchDevice = yes, hasKeys = o.keys and yes or no, hasKeyboard = no, hasColorScreen = yes, hasEinkScreen = no, hasFrontlight = no,
    hasWifiToggle = no, hasBattery = no, canSuspend = no, canReboot = no, canPowerOff = no, hasOTAUpdates = no,
    needsScreenRefreshAfterResume = no, canHWInvert = no, hasClipboard = yes, isDesktop = no, isDefaultFullscreen = yes,
    canOpenLink = yes, canShareText = yes, hasExitOptions = no, home_dir = o.home, display_dpi = o.dpi, in_corridor = o.name,
}
function Device:openLink(link) return mother("intent", { url = link }) end
function Device:doShareText(text) return mother("intent", { text = text }) end
function Device:initNetworkManager(NetworkMgr)
    function NetworkMgr:isWifiOn() return true end
    function NetworkMgr:isConnected() return mother("online") end
end
function Device:info() return "Corridor" end
Device.screen = Screen:new{ device = Device }
Device.input = require("device/input"):new{ device = Device, input = { -- fingers come through __corridor
    open = function() end, close = function() end, closeAll = function() end, setTimer = function() end, clearTimer = function() end,
    waitForEvent = function() return false, 110 end } }
Device.input.hasClipboardText = function() return (mother("clipboard") or "") ~= "" end
Device.input.getClipboardText = function() return mother("clipboard") or "" end
Device.input.setClipboardText = function(text) mother("clipboard", text) end
package.loaded.device = Device
Device:init()
if o.night ~= (Device.screen.bb:getInverse() == 1) then Device.screen:toggleNightMode() end
Geom = require("ui/geometry")
if o.scaling then require("apps/kos/scaling").install(Device) end

pcall(function() require("apps/kos/ui/sky").install() end)
require("document/canvascontext"):init(Device)
require("ui/bidi").setup(lang)
for k, v in pairs(G_reader_settings:readSetting("fontmap") or {}) do require("ui/font").fontmap[k] = v end

local UIManager = require("ui/uimanager")
local Event = require("ui/event")
for _i, name in ipairs{ "keyblur", "lensview", "screenmarks", "wordicons", "dialogplace" } do
    pcall(function() require("apps/kos/" .. name).install() end)
end
UIManager._gated_quit = function() return false end
UIManager.quit = function() mother("end") end

---------------------------------------------------------------- what is the mother's

-- The keyboard: a field that wants it is remembered, and the mother's keyboard types into it (Do.field).
local typing
local Keyboard = require("ui/widget/widget"):extend{ dimen = Geom:new{ x = 0, y = 0, w = 0, h = 0 }, visible = false, is_mothers = true }
function Keyboard:showKeyboard() typing, self.visible = self, true mother("keyboard", true) end
function Keyboard:hideKeyboard()
    self.visible = false
    if typing == self then typing = nil mother("keyboard", false) end
end
function Keyboard:setVisibility(on) if on then self:showKeyboard() else self:hideKeyboard() end end
function Keyboard:isVisible() return self.visible end
function Keyboard:setInputBox(field) self.inputbox = field end
Keyboard.free, Keyboard.onClose = Keyboard.hideKeyboard, Keyboard.hideKeyboard
for _i, name in ipairs{ "lockVisibility", "setGapWidget", "init", "setKeyboardLayout" } do Keyboard[name] = function() end end
package.loaded["ui/widget/virtualkeyboard"] = Keyboard

-- Programs that hold something there is only one of (o.mothers): their icons are here, they open in the mother.
local PluginLoader, Registry = require("pluginloader"), require("apps/kos/appregistry")
local discover = PluginLoader._discover
PluginLoader._discover = function(loader)
    local list = discover(loader)
    for _i, p in ipairs(list) do
        if (o.mothers[p.name] or o.alone and not ({ [o.alone] = true, errorinbox = true, applauncher = true })[p.name]) and not p.disabled then p.disabled, p.main = true, p.meta end
        local stored = o.source and o.source .. "/" .. p.path
        if stored and require("libs/libkoreader-lfs").attributes(stored .. "/main.lua", "mode") == "file" then
            p.path, p.meta, p.main = stored, stored .. "/_meta.lua", p.disabled and stored .. "/_meta.lua" or stored .. "/main.lua"
        end
    end
    return list
end
local getApps = Registry.getApps
Registry.getApps = function(...)
    local apps, at = getApps(...), {}
    for i, a in ipairs(apps) do at[a.id] = i end
    for _i, a in ipairs(o.apps) do
        apps[at[a.id] or #apps + 1] = { id = a.id, title = a.title, description = a.description, icon_args = { file = a.icon }, icon_file = a.icon,
            order = a.order, mothers = true, wrapper_launch = function() mother("launch", a.id) end }
    end
    return apps
end
-- KOReader's engine for books keeps its state for the whole program, so a book opens in the mother too.
require("apps/reader/readerui").showReader = function(_reader, file) mother("read", file) end

if o.barless then require("apps/kos/wintaskbar").hosted = "alone" end -- the mother's bar is below it
local Corridor = require("apps/kos/corridor") -- its name, on the card of ALM
local Own = require("apps/kos/corridorown") -- for the ones in it
Own.stored, Own.android, Own.hung = o.stored, o.android, o.hung
Corridor.intent = function(i) return mother("intent", i) end
local Docs = require("apps/kos/docs") -- the mother's pages, not a copy in every corridor
Docs.folder = function() return o.docs end
Docs.install = function(done) if done then done() end end
local path = Corridor.path
Corridor.path = function(s)
    local below = path(s)
    return o.title .. (below and " › " .. below or "")
end

---------------------------------------------------------------- what the mother may ask

local time = require("ui/time")
local Do = {}

--- One round of the main loop. Returns the changed rectangle and the seconds until something is due.
function Do.turn(asleep)
    require("apps/kos/ui/seen").leave(asleep)
    local wait = UIManager:_checkTasks()
    if not asleep then UIManager:_repaint() end
    local again = UIManager._task_queue_dirty
    local d = damage
    damage = nil
    if d then Corridor.lines(d) end
    return d, again and 0 or wait and math.max(0, time.to_s(wait - time.now())) or nil
end

local bb
function Do.picture()
    bb = Device.screen.bb
    return QCore.address(bb.data), tonumber(bb.stride), bb.w, bb.h, bb:getType(), bb:getInverse()
end

function Do.resize(w, h)
    Device.screen:resize(w, h)
    local size = Geom:new{ x = 0, y = 0, w = w, h = h }
    UIManager:broadcastEvent(Event:new("SetDimensions", size))
    UIManager:broadcastEvent(Event:new("ScreenResize", size))
    UIManager:setDirty("all", "ui")
    return Do.picture()
end

function Do.night(on)
    if o.night == on then return end
    o.night = on
    Device.screen:toggleNightMode()
    G_reader_settings:saveSetting("night_mode", on)
    UIManager:setDirty("all", "ui")
end

function Do.gesture(ges)
    for _i, key in ipairs{ "pos", "start_pos", "end_pos" } do if ges[key] then ges[key] = Geom:new(ges[key]) end end
    return require("apps/kos/emptyroom").send(Event:new("Gesture", ges))
end

function Do.key(name, modifiers, again)
    UIManager:sendEvent(Event:new(again and "KeyRepeat" or "KeyPress", require("device/key"):new(name, modifiers)))
end

local HostScreen, finger = require("apps/kos/hostscreen"), nil
function Do.pointer(...)
    finger = finger or setmetatable({ run = function(_s, fn, ...) return fn(...) end }, { __index = HostScreen })
    finger.w, finger.h = Device.screen:getWidth(), Device.screen:getHeight()
    finger:pointer(...)
end

function Do.search(text) require("apps/kos/usearch").show(text) end

function Do.text(s) UIManager:sendEvent(Event:new("TextInput", s)) end

function Do.launch(id)
    local app = Registry.app(id)
    if not app then return nil, "no such program" end
    UIManager:_checkTasks() -- its Home, which waits for its turn at the start, would come up over what has no window of its own
    return Registry:launch(app, { new = true })
end

function Do.run(code) -- tests and the mother's own programs; never what comes from outside
    return assert(loadstring(code))()
end

function Do.windows()
    local out = {}
    for _i, w in ipairs(require("apps/kos/windows").list) do out[#out + 1] = { title = require("apps/kos/windows").displayTitle(w), unsaved = w.confirm_close ~= nil } end
    return out
end

--- What the mother's keyboard does with the field: name = nil: is it there? Else its method, or the value it has.
function Do.field(on_parent, name, ...)
    local field = typing and typing.inputbox
    if on_parent then field = field and field.parent end
    if not field then return "none" end
    local v = field[name]
    if type(v) == "function" then
        if select("#", ...) == 0 then return "function" end
        return "result", v(field, select(2, ...))
    end
    if type(v) == "table" and name ~= "charlist" then return "none" end
    return "value", v
end
function Do.set(name, value) if typing and typing.inputbox then typing.inputbox[name] = value end end
function Do.hidden() if typing then typing.visible = false typing = nil end end

function Do.empty(squares) return require("apps/kos/emptyroom").free(squares) end

function Do.home() return require("apps/kos/startpage").inFront() and true or false end

function Do.memory() return collectgarbage("count") end

function Do.finish()
    for _i, w in ipairs({ unpack(require("apps/kos/windows").list) }) do pcall(w.close, w, true) end
    pcall(UIManager.broadcastEvent, UIManager, Event:new("FlushSettings"))
    G_reader_settings:flush()
end

function __corridor(s) -- luacheck: ignore
    local q = buffer.decode(s)
    begin()
    if q.what == "resize" then deadline = last end -- everything is laid out again; half of it would stay cut
    local r = { pcall(Do[q.what], unpack(q, 1, q.n)) }
    deadline = nil
    local n = table.maxn(r)
    local out = { ok = r[1], n = n - 1 }
    if r[1] then for i = 2, n do out[i - 1] = r[i] end else out.err = tostring(r[2]) logger.err("Corridor:", r[2]) end
    return buffer.encode(out)
end

---------------------------------------------------------------- its Home

require("apps/filemanager/filemanager"):showFiles(o.home)
local TextWidget = require("ui/widget/textwidget")
local paint = TextWidget.paintTo
TextWidget.paintTo = function(...) paint(...) alive() pause() end
if o.slice then -- the first picture too
    last = math.huge
    UIManager:_checkTasks()
    UIManager:_repaint()
end
starting, deadline = nil, nil
return "ok"
