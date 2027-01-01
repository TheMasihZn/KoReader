-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Truth: all files on all devices, both ways, through one of them, حق (apps/kos/truthsync.lua), and a whole copy of a phone before a reset
(apps/kos/truth.lua). The first device with UniOS becomes حق by itself; the person can choose another one.
]]
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Net = require("apps/kos/telegramnet")
local Truth = require("apps/kos/truth")
local Sync = require("apps/kos/truthsync")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "truth", is_doc_only = false }

-- { role = "truth" or "phone", address, id, name, result, done = { [step] = true }, sync = the person said yes to sharing all files,
-- born = since when UniOS is here, chosen = the person chose this one as حق, asked, synced = what the last exchange did, net, last }. "secret" in the name: the settings of a device go
-- to the others, this one never does (apps/kos/qsettings.lua).
-- The code lies apart, in the folder that Android shows to no other app: the settings lie in the shared storage.
local KEY = "kos_truth_secret"
local WHY = {
    network = _("The connection broke off. Is حق on the same Wi-Fi, with this program open?"),
    find = _("حق was not found in this Wi-Fi. Open this program there and leave it open. Or type its address after the code."),
    away = _("This is not the Wi-Fi where حق was the last time. Tap Sync now to look for it here."),
    code = _("This is not the code that حق shows."), busy = _("حق is busy with another phone. This one goes on by itself afterwards."),
    right = _("Android hides the files of other apps from UniOS, without saying so. Give UniOS the right \"All files access\" (Android's settings, Apps, UniOS, Permissions), then start again."),
    gone = _("No device that has this file answers. Open UniOS on one of them, in the same Wi-Fi."),
    full = _("There is no room left. Everything copied so far stays."), process = _("The work was ended by Android. Start it again, it goes on where it stopped."),
}
-- What no program can copy without root. All of them are to be ticked by hand. The names are short: a phone has room for 18 letters.
local STEPS = {
    { "chats", _("Chats are saved"), _("Android shows nobody the private data of an app. In WhatsApp: Settings, Chats, Chat backup, or Transfer chats. Signal and others have a transfer of their own. Telegram keeps its chats on its servers, except secret chats.") },
    { "codes", _("Login codes moved"), _("Google Authenticator, Samsung Pass, passkeys and the like: move or export them, and log in once on another phone before you reset this one. Without them you can lock yourself out.") },
    { "keys", _("SSH keys are saved"), _("Keys and passwords inside UniOS (.ssh, .gnupg, .git-credentials and the like, for IntelliJ, git and servers) are not copied to حق, because other apps can read its storage. The reset erases them. Move them to another device yourself, or make new ones afterwards and register them anew, for example at GitHub. If you use none, tick this.") },
    { "people", _("Contacts are saved"), _("Contacts, messages, the list of calls and the calendar are not files. Google's backup (Settings, Google, Backup) or Samsung Smart Switch saves them.") },
    { "bank", _("Bank apps, eSIM"), _("Bank apps must be set up again, some only from an old phone. Ask your provider how the eSIM moves before you delete it.") },
    { "sandbox", _("Sandbox is saved"), _("What the apps in the sandbox know is erased with the phone. In the sandbox (version 4 or newer): Settings, Save the memory of all programs. Keep its password somewhere else than on this phone; without it the files can't be opened. Then copy this phone once more, so that حق has them too. Some apps may ask you to sign in again.\n\nAfter the reset: install the sandbox, add the app, press long on it, Load its memory from a file. If you use no apps there, tick this.") },
    { "walled", _("Secure Folder"), _("UniOS can't see into Samsung's Secure Folder, a work profile or a second user, and doesn't notice that something is missing there. Open the Secure Folder, choose the files, and move them out of it before you copy. If you have none, tick this.") },
    { "notes", _("Notes are saved"), _("Samsung Notes keeps its notes in its private folder. In the app: choose all, Share or Save as file, to a folder of this phone. Or switch on its sync with Samsung Cloud. Then copy this phone once more. The same goes for every app that keeps its work to itself. If you use none, tick this.") },
    { "folders", _("Games, app files"), _("Android lets nobody read the folders Android/data and Android/obb, so they are not on حق: downloads inside apps, offline maps, saved games. What you need from there, export from the app itself.") },
    { "card", _("SD card is out"), _("An SD card is not copied. Take it out before the reset, or copy it to a computer. If there is none, tick this.") },
    { "account", _("Google password"), _("Do you know the Google password of this phone? After a reset, Android asks for the account that was on it. Without its password the phone stays locked.") },
    { "second", _("Second copy of حق"), _("When all phones are reset, حق has the only copy. If it breaks or is lost, everything is lost. Copy its folder Truth to a computer or a disk first.") },
}

--- The sandbox saves what its apps know in sealed files. Whether they are newer than the apps nobody can see from outside, so the date is shown.
function App.memory(folder)
    local lfs = require("libs/libkoreader-lfs")
    local ok, iter, state = pcall(lfs.dir, folder .. "/Download/SandboxMemory")
    local n, newest = 0, nil
    if ok then
        for name in iter, state do
            local t = name:find("%.memory$") and lfs.attributes(folder .. "/Download/SandboxMemory/" .. name, "modification")
            if t then n, newest = n + 1, math.max(newest or 0, t) end
        end
    end
    return n, newest
end

local function home() return require("device").home_dir or os.getenv("HOME") end
local function data() return require("datastorage"):getDataDir() end
local function private()
    local ok, android = pcall(require, "android")
    return ok and type(android) == "table" and android.dir and android.dir:gsub("/files/?$", "") or nil
end
local function secret() return (private() and private() .. "/no_backup" or data()) .. "/truth.code" end
--- Where UniOS notes what its own processes write, this copy among them: it changes with every file read.
local function gate()
    local place = require("apps/kos/filegate").place
    return place and place.seen and data() .. place.seen:sub(#place.data + 1)
end
local function read()
    local t = {}
    for k, v in pairs(G_reader_settings:readSetting(KEY) or {}) do t[k] = v end
    local f = io.open(secret(), "rb")
    if f then
        t.code = Truth.readCode(f:read("*a"))
        f:close()
    end
    return t
end
local function save(t)
    local open = {}
    for k, v in pairs(t) do if k ~= "code" then open[k] = v end end
    if t.code then
        if private() then require("libs/libkoreader-lfs").mkdir(private() .. "/no_backup") end
        local f = io.open(secret(), "wb")
        if f then f:write(t.code) f:close() end
    else os.remove(secret()) end
    G_reader_settings:saveSetting(KEY, open)
    G_reader_settings:flush()
end

local function amount(n)
    return n >= 1e10 and ("%d GB"):format(n / 1e9 + 0.5) or n >= 1e9 and ("%.1f GB"):format(n / 1e9) or n >= 1e6 and ("%d MB"):format(n / 1e6 + 0.5) or ("%d KB"):format(math.ceil(n / 1e3))
end
local function day(t) return os.date("%Y-%m-%d %H:%M", t) end

local function random(n)
    local f = assert(io.open("/dev/urandom", "rb"))
    local s = f:read(n)
    f:close()
    return s
end

--- The user tapped it: from now on this program may write into this folder.
local function permit(folder, why)
    local ok, Gate = pcall(require, "apps/kos/filegate")
    if ok then Gate.allow("truth", folder, why) end
end

--- A phone that sleeps breaks the connection.
local function awake(on)
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.timeout then return end
    pcall(function() android.timeout.set(on and -1 or G_reader_settings:readSetting("android_screen_timeout") or 0) end) -- -1: always on, 0: as Android has it
end

--- The apps themselves (not what they know), and what lies inside UniOS. Runs beside UniOS.
local parts -- asked once for each copy: this runs in a process of its own
local function ask(command)
    local text = ""
    require("apps/kos/filegate").as("UniOS", function()
        local p = io.popen(command)
        if p then text = p:read("*a") p:close() end
    end)
    return text
end
local function extra()
    local base = private()
    if not base then return {} end
    local out, closed, odd, keys = Truth.inside(base)
    out.closed, out.odd, out.keys = closed, odd, keys
    if not parts then
        parts = {}
        for _i, a in ipairs(Truth.apps(ask("pm list packages -3 -f 2>/dev/null"))) do
            local all = Truth.parts(ask("pm path " .. a.id .. " 2>/dev/null"))
            if #all == 0 then all = { a.apk } end
            for _j, apk in ipairs(all) do parts[#parts + 1] = { path = Truth.APPS .. "/" .. a.id .. "/" .. apk:match("[^/]*$"), real = apk } end
        end
    end
    for _i, e in ipairs(parts) do out[#out + 1] = e end
    out.no_apps = #parts == 0
    return out
end
App._extra = extra

--- May UniOS see all files? Without "All files access" Android 11 and newer leave the files of other apps out of a folder, with no error.
-- Asked here and not in the process beside UniOS: there is no Java there. When Android gives no answer, the answer is no.
function App.sees()
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.jni then return true end
    if android.app.activity.sdkVersion < 30 then return true end -- a folder without the right says so itself
    local fine, yes = pcall(function()
        return android.jni:context(android.app.activity.vm, function(jni) return jni:callStaticBooleanMethod("android/os/Environment", "isExternalStorageManager", "()Z") end)
    end)
    return fine and yes == true
end

local run -- { job, state, kind }: one work at a time

function App:start(kind, work, done, quiet)
    if run then return end
    if not App.sees() then
        self.wrong = WHY.right
        return self:again()
    end
    local state = data() .. "/truth-" .. kind .. ".state"
    os.remove(state)
    if not quiet then awake(true) end
    local mine = { kind = kind, state = state }
    run, self.told = mine, nil
    mine.job = Net.job(function() return work(state) end, function(r, why)
        if run ~= mine then return end
        run = nil
        awake(false)
        if done then done(r, why) end
        self:again()
    end, { owner = "truth", title = _("Truth"), step = kind == "truth" and _("Keeps the files of the other devices") or _("Files on their way"),
        stop = function() if run == mine then self:stop() end end,
        read = function()
            local t = Truth.told(state)
            if t and t.summing then return t.summing, t.of, _("Reading the files once") end -- these are numbers of files
            if t and t.bytes and t.total and t.total > 0 then return t.bytes, t.total, t.checking and _("Reading everything back") or _("Files on their way") end
        end })
    self:look()
    self:again()
end

function App:stop()
    if not run then return end
    run.job.stop()
    run = nil
    awake(false)
    self:again()
end

local function options(t, state)
    return { home = home(), code = t.code, address = t.address, id = t.id, name = t.name, state = state, secret = secret(), gate = gate(), extra = extra, port = App._port, own = App._own,
        book = data() .. "/truth-sync.files", hint = t.last, last = t.last, all = data() .. "/truth-all.files", pour = t.pour }
end

--- Since when is UniOS on this device? Android knows it, also after updates; a reset or a new installation begins anew.
function App.born()
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.jni then return os.time() end
    local fine, ms = pcall(function()
        return android.jni:context(android.app.activity.vm, function(jni)
            local env, activity = jni.env, android.app.activity.clazz
            local name = jni:callObjectMethod(activity, "getPackageName", "()Ljava/lang/String;")
            local manager = jni:callObjectMethod(activity, "getPackageManager", "()Landroid/content/pm/PackageManager;")
            local info = jni:callObjectMethod(manager, "getPackageInfo", "(Ljava/lang/String;I)Landroid/content/pm/PackageInfo;", name, require("ffi").new("int", 0))
            local class = env[0].GetObjectClass(env, info)
            local field = env[0].GetFieldID(env, class, "firstInstallTime", "J")
            local value = tonumber(env[0].GetLongField(env, info, field))
            for _i, o in ipairs{ class, info, manager, name } do env[0].DeleteLocalRef(env, o) end
            return value
        end)
    end)
    local at = fine and ms and math.floor(ms / 1000)
    return at and at > 1500000000 and at <= os.time() and at or os.time()
end

--- What every device needs, whatever it becomes.
local function prepare(t)
    t.id = t.id or (random(16):gsub(".", function(c) return ("%02x"):format(c:byte()) end))
    t.born = t.born or App.born()
    return t
end

--- In a network at home? Mobile data costs money and has no other device in it.
local function wifi()
    if App._wifi ~= nil then return App._wifi end
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.getNetworkInfo then return true end
    local fine, text = pcall(function() return require("device"):retrieveNetworkInfo() end)
    return fine and (text == _("Connected to Wi-Fi") or text == _("Connected to Ethernet"))
end

---------------------------------------------------------------- what the user chooses

function App:beTruth()
    UIManager:show(ConfirmBox:new{
        text = T(_("Make this phone حق? The files of your other phones are kept here, in the folder %1. %2 are free."), Truth.FOLDER, amount(Truth.free(home()))),
        ok_text = _("This phone is حق"),
        ok_callback = function()
            local t = read()
            t.chosen = true
            self:become(t)
        end,
    })
end

local door -- the process that gives single files of this device to the others
local function shut() if door then door.stop() door = nil end end

function App:open_door(t)
    if door then return end
    local o, mine = options(t), {}
    door = mine
    mine.job = Net.job(function() return Sync.door(o) end, function() if door == mine then door = nil end end)
    mine.stop = function() mine.job.stop() end
end

--- This device is حق from now on.
function App:become(t)
    self:found()
    shut()
    prepare(t)
    t.role, t.code, t.name = "truth", t.code or Truth.newCode(random(10)), Truth.NAME
    save(t)
    permit(home() .. "/" .. Truth.FOLDER, "this device is حق")
    self.wrong = nil
    self:serve()
end

function App:serve(quiet)
    self.held = nil
    local t = prepare(read())
    save(t)
    self:start("truth", function(state)
        return Truth.serve{ root = home() .. "/" .. Truth.FOLDER, code = t.code, name = t.name, state = state, port = App._port, id = t.sync and t.id or nil, born = t.born, chosen = t.chosen }
    end, function(r, why)
        if r and r.handover then -- the other device is حق now; the code stays the same, and everything kept here goes there
            t = read()
            t.role, t.name, t.result, t.chosen, t.pour = "phone", Truth.folderName(require("device").model or "phone"), nil, nil, r.pour or nil
            save(t)
            UIManager:scheduleIn(5, function() self:sync() end) -- the other one opens its door meanwhile
            return
        end
        self.wrong = why == "busy" and _("Another program uses the port. Close UniOS and open it again.") or WHY[why] or why
    end, quiet)
end

---------------------------------------------------------------- all files on all devices

--- How many other devices keep files here.
local function stored(t)
    local ok, store = pcall(Truth.store, home() .. "/" .. Truth.FOLDER)
    local n = 0
    for id, p in pairs(ok and store.phones or {}) do if id ~= t.id and next(p.files) then n = n + 1 end end
    return n
end

--- The one question. Without a yes nothing is read, written or searched.
function App:ask()
    local function answered() -- not before: UniOS may end while the question is open, then it comes again
        local t = read()
        t.asked = os.time()
        save(t)
    end
    UIManager:show(ConfirmBox:new{
        text = _("Share all files between your devices, over your Wi-Fi? What Android and the apps keep for one device stays there. Nothing is deleted.\n\nThe device with the most storage takes everything first, the others the most important, so that all fill up equally. The rest opens with a tap from the device that has it. On each further device you type one code."),
        ok_text = _("Share all files"), cancel_text = _("Not now"),
        ok_callback = function() answered() self:share() end, cancel_callback = answered,
    })
end

--- The search for other devices is over, or not wanted any more: it can take minutes where many devices answer slowly.
function App:found()
    if not self.search then return end
    UIManager:close(self.search.wait)
    self.search.job.stop()
    self.search = nil
end

function App:share()
    if self.search then return end
    if not App.sees() then
        self.wrong = WHY.right
        self:launchApp()
        return self:again()
    end
    local t = prepare(read())
    t.sync, t.asked = true, t.asked or os.time()
    save(t)
    permit(home(), "all files on all devices")
    if t.role == "truth" then
        self:stop() -- it has to look at its own files too
        self:serve()
        return self:launchApp()
    elseif t.role == "phone" and t.code then
        self:launchApp()
        return self:sync()
    end
    local wait = InfoMessage:new{ text = _("Looking for your other devices…") }
    UIManager:show(wait)
    local search = { wait = wait }
    self.search = search
    search.job = Net.job(function()
        local o = { code = Truth.newCode(random(10)), id = t.id, name = "?", port = App._port, own = App._own }
        local _address, why = Truth.find(o) -- nobody has this code: one that listens says so
        return why
    end, function(why)
        if self.search ~= search then return end
        self:found()
        if why == "code" or why == "busy" then return self:join() end
        self:become(read())
        self:launchApp()
    end)
end

--- Asks for the code of the other device; the two find out which of them is حق.
function App:join()
    self:found()
    local t = prepare(read())
    self:typed(_("The code of your other device"), _("Open the program Truth on it: the code stands on top. Both devices are on the same Wi-Fi."), function(code, address)
        t.sync = true
        permit(home(), "all files on all devices")
        local o = options(t)
        o.code, o.address, o.hint, o.born, o.chosen, o.stored = code, address, nil, t.born, t.chosen, stored(t)
        o.name = Truth.folderName(require("device").model or "phone")
        self:stop()
        local wait = InfoMessage:new{ text = _("Looking for حق…") }
        UIManager:show(wait)
        Net.job(function() return Sync.join(o) end, function(r, why)
            UIManager:close(wait)
            if not r then
                self.wrong = WHY[why] or tostring(why) -- what this device was before, it still is
                self:launchApp()
                return self:again()
            end
            t.code, t.last, t.address, t.result = code, r.address, nil, nil
            if r.answer == "you" then self:become(t)
            else
                t.role, t.name, t.chosen, t.pour = "phone", o.name, nil, o.stored > 0 or nil
                save(t)
                self:sync()
            end
            self:launchApp()
        end)
    end)
end

function App:sync(quiet)
    self.held = nil
    local t = prepare(read())
    if t.role ~= "phone" or not t.code then return self:join() end
    if not t.sync then return self:share() end
    self.tried = os.time()
    if not quiet then self.wrong = nil end
    self:start("sync", function(state)
        local o = options(t, state)
        if quiet then o.tries, o.only = 2, t.last and t.last:match("^%d+%.%d+%.%d+%.") end
        return Sync.sync(o)
    end, function(r, why)
        if not r then
            self.misses = (self.misses or 0) + 1
            if quiet and why ~= "code" and why ~= "full" then return end -- not at home, or حق sleeps: the next time
            return self:failed(why)
        end
        self.misses, self.wrong = 0, nil
        t = read()
        if r.poured then t.pour = nil end
        t.synced = { later = r.later, later_bytes = r.later_bytes, alone = r.alone, alone_bytes = r.alone_bytes, at = r.at, sent = r.sent, got = r.got, beside = r.beside, replaced = r.replaced, kept = r.kept, kept_bytes = r.kept_bytes, failed = r.failed }
        t.last = r.address
        save(t)
    end, quiet)
end

--- Pure: is it time for the next exchange? With the charger every half hour, else every six hours; when حق is not found, more seldom.
function App.due(t, now, tried, misses, charging, percent)
    if not charging and percent < 40 then return false end
    local wait = (charging and 1800 or 21600) * 2 ^ math.min(misses or 0, 4)
    return now - math.max(t.synced and t.synced.at or 0, tried or 0) >= math.min(wait, 21600)
end

--- Once a minute: حق listens as long as UniOS runs, the others come by themselves.
function App:auto()
    if self.held then return end
    local t = read()
    if t.role == "phone" and t.sync and t.code and App.sees() and wifi() then self:open_door(t) end
    if run then return end
    if not t.sync or not t.code or not App.sees() then return end
    if t.role == "truth" then return wifi() and self:serve(true) end
    local power = require("device"):getPowerDevice()
    if t.role == "phone" and App.due(t, os.time(), self.tried, self.misses, power:isCharging(), power:getCapacity()) and wifi() then self:sync(true) end
end

local clock -- one for all instances of the plugin (the file manager and the reader have one each)
function App:begin()
    if clock then return end
    clock = self
    local function tick()
        UIManager:scheduleIn(60, tick)
        clock:auto()
    end
    UIManager:scheduleIn(20, function()
        local t = read()
        if not t.sync and not t.asked and not App._quiet and not require("apps/kos/drive").guest() then clock:ask() end
        tick()
    end)
end

--- A window for the code of another device; go(code, address).
function App:typed(title, description, go)
    local d
    d = InputDialog:new{
        title = title, input = "", input_hint = "ABCD-EFGH-JKLM-NPQR", description = description,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Connect"), is_enter_default = true, callback = function()
                local code, address = Truth.readCode(d:getInputText())
                if not code then return UIManager:show(InfoMessage:new{ text = _("The code has 16 letters and digits, without 0, 1, I and O.") }) end
                UIManager:close(d)
                go(code, address)
            end },
        } },
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- Asks for the code once; go(t) goes on.
function App:code(go)
    local t = read()
    if t.role == "phone" and t.code then return go(t) end
    self:typed(_("The code that حق shows"), _("Open the program Truth on حق and leave it open. Both phones are on the same Wi-Fi."), function(code, address)
        t.role, t.code, t.address = "phone", code, address
        prepare(t)
        t.name = t.name ~= Truth.NAME and t.name or Truth.folderName(require("device").model or "phone")
        save(t)
        go(t)
    end)
end

function App:failed(why)
    self.wrong = WHY[why] or tostring(why)
    if why == "code" then
        local t = read()
        t.role, t.code, t.address, t.result = nil, nil, nil, nil -- the result was about another حق
        save(t)
    end
end

function App:send()
    self:code(function(t)
        self.wrong = nil
        t.result = nil -- until this one is through, nobody knows
        save(t)
        self:start("phone", function(state) return Truth.send(options(t, state)) end, function(r, why)
            if not r then return self:failed(why) end
            t = read()
            local function some(list) return { n = #list, unpack(list, 1, 50) } end
            t.result = { at = r.at, files = r.files, bytes = r.bytes, whole = Truth.whole(r), no_apps = r.no_apps, none = r.here == 0, odd = #r.odd, keys = r.keys, unread = some(r.unread), missing = some(r.missing), closed = some(r.closed), moving = some(r.moving) }
            save(t)
        end)
    end)
end

function App:back()
    self:code(function(t)
        local wait = InfoMessage:new{ text = _("Looking for حق…") }
        UIManager:show(wait)
        Net.job(function() return Truth.phones(options(t)) end, function(list, why)
            UIManager:close(wait)
            if not list then self:failed(why) return self:again() end
            local d
            local rows = {}
            for _i, p in ipairs(list) do
                rows[#rows + 1] = { { text = ("%s · %s"):format(p.name, amount(p.bytes)), callback = function()
                    UIManager:close(d)
                    permit(home(), "files brought back from حق")
                    self:start("back", function(state) local o = options(t, state) o.from = p return Truth.back(o) end, function(r, wrong)
                        if not r then return self:failed(wrong) end
                        local text = T(_("%1 files of %2 are here again."), r.files - #r.failed, p.name)
                        if r.beside > 0 then text = text .. "\n\n" .. T(_("%1 of them lie in the folder %2, because this phone has another file of the same name."), r.beside, Truth.BACK) end
                        if #r.failed > 0 then text = text .. "\n\n" .. T(_("%1 could not be brought back, the first: %2"), #r.failed, r.failed[1]) end
                        UIManager:show(InfoMessage:new{ text = text })
                    end)
                end } }
            end
            rows[#rows + 1] = { { text = _("Cancel"), callback = function() UIManager:close(d) end } }
            d = require("ui/widget/buttondialog"):new{ title = #list > 0 and _("Bring back the files of which phone? Nothing on this phone is replaced.") or _("There is no phone on حق yet."), buttons = rows }
            UIManager:show(d)
        end)
    end)
end

function App:forget()
    UIManager:show(ConfirmBox:new{ text = _("Choose anew what this phone is? No file is deleted, here or there."), ok_text = _("Choose anew"), ok_callback = function()
        self:found()
        self:stop()
        shut()
        self.browse = nil
        self.wrong = nil
        local t = read()
        save({ id = t.id, born = t.born, asked = t.asked or os.time() })
        self:again()
    end })
end

---------------------------------------------------------------- every file, wherever it lies

local every -- { stamp, list, at }
function App.everything(t)
    if t.role == "truth" then
        local store = Truth.store(home() .. "/" .. Truth.FOLDER)
        local at = {}
        for _i, p in pairs(store.phones) do at[p.name] = p.address end
        return Sync.all(store), at, store
    end
    local path = data() .. "/truth-all.files"
    local stamp = require("libs/libkoreader-lfs").attributes(path, "modification")
    if not every or every.stamp ~= stamp then every = { stamp = stamp, list = { Sync.everything(path) } } end
    return unpack(every.list)
end

--- Pure: what lies in the folder dir ("" or "a/b/") of list -> folders { name, files, bytes }, files
function App.folder(list, dir)
    local folders, files, by = {}, {}, {}
    for _i, e in ipairs(list) do
        if e.path:sub(1, #dir) == dir then
            local name, more = e.path:sub(#dir + 1):match("^([^/]+)(/?)")
            if more == "/" then
                if not by[name] then by[name] = { name = name, files = 0, bytes = 0 } folders[#folders + 1] = by[name] end
                by[name].files, by[name].bytes = by[name].files + 1, by[name].bytes + e.size
            else files[#files + 1] = e end
        end
    end
    table.sort(folders, function(a, b) return a.name < b.name end)
    table.sort(files, function(a, b) if a.path ~= b.path then return a.path < b.path end return a.time > b.time end)
    return folders, files
end

local function show(file) require("apps/filemanager/filemanagerutil").openFile(require("apps/kos/filesview").host(), file, nil, true) end
App._show = show

--- Pure: the other devices that have it.
local function others(e, own)
    local out = {}
    for _i, name in ipairs(e.names) do if name ~= own then out[#out + 1] = name end end
    return #out > 0 and table.concat(out, ", ") or own
end

function App:tap(e, here)
    if here then return App._show(here) end
    local t = read()
    if run and run.kind == "sync" then self:stop() end -- حق talks with one at a time; the exchange goes on later
    permit(home(), "a file fetched from another device")
    local _list, at = App.everything(t)
    local o = options(t)
    o.at = at
    if t.role == "truth" then o.last = nil end
    local wait = InfoMessage:new{ text = T(_("%1 comes from %2, %3"), e.path:match("[^/]*$"), others(e, t.name), amount(e.size)) }
    UIManager:show(wait)
    Net.job(function() return Sync.fetch(o, e) end, function(path, why)
        UIManager:close(wait)
        if not path then return UIManager:show(InfoMessage:new{ text = why == "full" and WHY.full or WHY.gone }) end
        self:again()
        App._show(home() .. "/" .. path)
    end)
end

function App:browsing(t)
    local lfs = require("libs/libkoreader-lfs")
    local list, _at, store = App.everything(t)
    local dir = self.browse
    local function go(to) return function() self.browse = to self:again() end end
    local up = nil
    if dir ~= "" then up = dir:match("^(.*/)[^/]+/$") or "" end
    local out = { { text = "../", callback = go(up) } }
    local folders, files = App.folder(list, dir)
    for _i, f in ipairs(folders) do out[#out + 1] = { text = f.name .. "/", mandatory = amount(f.bytes), callback = go(dir .. f.name .. "/") } end
    for _i, e in ipairs(files) do
        local here = home() .. "/" .. Truth.safe(e.path)
        if lfs.attributes(here, "size") ~= e.size then here = nil end
        if not here and store and store:has(e.sha, e.size, true) then here = store:real(store.sums[e.sha]) end
        out[#out + 1] = { text = e.path:match("[^/]*$"), mandatory = here and "✓ " .. amount(e.size) or others(e, t.name) .. " " .. amount(e.size), callback = function() self:tap(e, here) end }
    end
    return out
end

--- Room: first what may go is shown, and only a yes removes it.
function App:clean()
    if run and run.kind == "sync" then self:stop() end
    local t = read()
    local function work(go)
        local o = options(t)
        o.go = go
        if t.role == "truth" then o.store = Truth.store(home() .. "/" .. Truth.FOLDER) end
        return Sync.clean(o)
    end
    local wait = InfoMessage:new{ text = _("Looking for old versions and builds that another device has too…") }
    UIManager:show(wait)
    Net.job(function() return work() end, function(r, why)
        UIManager:close(wait)
        if not r then return UIManager:show(InfoMessage:new{ text = WHY[why] or tostring(why) }) end
        if #r.files == 0 then return UIManager:show(InfoMessage:new{ text = _("There is nothing to remove: no old version and no build here that surely lies on another device too.") }) end
        local lines = {}
        for i, e in ipairs(r.files) do
            if i > 8 then lines[#lines + 1] = T(_("and %1 more"), #r.files - 8) break end
            lines[#lines + 1] = e.path:match("[^/]*$") .. " · " .. amount(e.size)
        end
        UIManager:show(ConfirmBox:new{
            text = T(_("Remove %1 files from this device? That frees %2.\n\n%3\n\nThese are old versions and builds. Each one is read on another device once more before it goes. Source code, documents and photos stay."), #r.files, amount(r.bytes), table.concat(lines, "\n")),
            ok_text = _("Remove"),
            ok_callback = function()
                permit(home(), "old versions and builds removed")
                local doing = InfoMessage:new{ text = _("Reading the copies on the other device…") }
                UIManager:show(doing)
                Net.job(function() return work(r.files) end, function(d, wrong)
                    UIManager:close(doing)
                    UIManager:show(InfoMessage:new{ text = d and T(_("%1 files were removed, %2 are free again. Kept, because the other copy could not be proven: %3."), #d.files, amount(d.bytes), d.stayed) or WHY[wrong] or tostring(wrong) })
                    self:again()
                end)
            end,
        })
    end)
end

---------------------------------------------------------------- the window

--- Pure: what the last exchange did.
function App.exchanged(x)
    local line = T(_("Last exchange: %1. Sent: %2. Came: %3."), day(x.at), x.sent, x.got)
    if x.replaced > 0 then line = line .. "\n" .. T(_("Newer versions that came: %1. The older ones are on حق."), x.replaced) end
    if x.beside > 0 then line = line .. "\n" .. T(_("Files with another version beside them: %1. Both were changed; keep the one you want."), x.beside) end
    if x.kept > 0 then line = line .. "\n" .. T(_("Only on حق, because this device is full: %1 files, %2."), x.kept, amount(x.kept_bytes)) end
    if (x.later or 0) > 0 then line = line .. "\n" .. T(_("On your other devices, so that all fill up equally: %1 files, %2. They open with a tap in All files."), x.later, amount(x.later_bytes)) end
    if (x.alone or 0) > 0 then line = line .. "\n" .. T(_("Only on this device, because حق is full: %1 files, %2."), x.alone, amount(x.alone_bytes)) end
    if x.failed > 0 then line = line .. "\n" .. T(_("Not done yet: %1 files. The next time they are tried again."), x.failed) end
    return line
end

--- Pure: what stands on top. t: the setting; told: how far the work is; kind: the work that runs.
function App.headline(t, told, kind, wrong)
    told = told or {}
    if kind == "truth" then
        local line = T(_("This phone is حق. Code: %1"), t.code) .. (t.own and "\n" .. T(_("Address: %1"), t.own) or "")
        if told.checking then return line .. "\n" .. T(_("%1: reading everything back, %2 of %3"), told.phone, amount(told.bytes), amount(told.total)) end
        if told.checked then return line .. "\n" .. T(_("%1: %2 files are here and were read back."), told.phone, told.files) end
        if told.synced then return line .. "\n" .. T(_("%1 exchanged its files on %2."), told.phone, day(told.at)) end
        if told.phone then return line .. "\n" .. T(_("%1: %2 came, now %3"), told.phone, amount(told.bytes), told.path:match("[^/]*$")) end
        return line .. "\n" .. (t.sync and _("Your other devices come by themselves while UniOS is open here. Delete nothing in the folder Truth: the devices share files there.")
            or _("Waiting for a phone. Leave this open and the phone on its charger. Delete nothing in the folder Truth: phones share files there."))
    elseif kind then
        if told.again then return told.again == "busy" and WHY.busy or _("The connection broke off. Trying again.") end
        if told.looking then return T(_("Looking for files: %1"), told.looking) end
        if told.checking then return T(_("حق reads everything back from its storage: %1 of %2"), amount(told.bytes or 0), amount(told.total or 0)) end
        if told.summing then return T(_("Reading the files once: %1 of %2"), told.summing, told.of) .. "\n" .. told.path end
        if told.path then return (told.back and _("From حق: ") or "") .. T(_("%1 of %2, file %3 of %4"), amount(told.bytes), amount(told.total), told.files, told.of) .. "\n" .. told.path end
        return _("Looking for حق…")
    end
    if wrong then return wrong end
    local r = t.result
    if t.role == "truth" then return _("This phone is حق. It does not take files now.") end
    if t.synced and (not r or t.synced.at > r.at + 3600) then return App.exchanged(t.synced) end
    if not r then return _("One phone, named حق, keeps the files of all your phones. Choose what this phone is.") end
    if r.none then return _("Do not reset this phone. UniOS saw no file on it at all, so nothing is proven.") end
    if not r.whole then return T(_("Do not reset this phone. Files that are not on حق: %1."), r.missing.n + r.unread.n + r.closed.n) end
    local open = 0
    for _i, s in ipairs(STEPS) do if not (t.done or {})[s[1]] then open = open + 1 end end
    local line = T(_("All %1 files (%2) that UniOS can see are on حق, read back on %3."), r.files, amount(r.bytes), day(r.at))
    if r.no_apps then line = line .. "\n" .. _("Android named no apps, so the apps themselves are not among them. Install them anew.") end
    if (r.odd or 0) > 0 then line = line .. "\n" .. T(_("%1 links, pipes and the like are no files and were left out."), r.odd) end
    if open > 0 then return line .. "\n" .. T(_("Do not reset this phone yet: %1 steps are open."), open) end
    if os.time() - r.at > 3600 then return line .. "\n" .. _("Copy it once more just before the reset, for what is new since then.") end
    return line .. "\n" .. _("All steps are done. This phone can be reset.")
end

function App:rows(t, kind)
    if self.browse and t.sync then return self:browsing(t) end
    local out = {}
    local function both()
        if not t.sync or not t.role then return end
        table.insert(out, 1, { text = _("All files"), mandatory = "›", callback = function() self.browse = "" self:again() end })
        table.insert(out, 2, { text = _("Free up space"), mandatory = "›", callback = function() self:clean() end })
    end
    if t.role == "truth" then
        local ok, store = pcall(Truth.store, home() .. "/" .. Truth.FOLDER)
        for _i, p in pairs(ok and store.phones or {}) do
            local n, b = 0, 0
            for _j, e in pairs(p.files) do n, b = n + 1, b + e.size end
            if n > 0 and p.id ~= t.id then
                local whole = p.checked and not next(p.broken)
                out[#out + 1] = { text = p.name, mandatory = (whole or t.sync) and "✓" or _("open"), callback = function()
                    UIManager:show(InfoMessage:new{ text = amount(b) .. ", " .. (whole and T(_("read back %1"), day(p.checked.at)) or _("not complete")) .. "\n\n" .. T(_("%1 files of %2 lie in the folder %3. Delete nothing in the folder %4: a file that several phones have lies there only once."), n, p.name, Truth.FOLDER .. "/" .. p.name, Truth.FOLDER) .. (next(p.broken) and "\n\n" .. _("Some copies are damaged. Copy that phone once more.") or "") })
                end }
            end
        end
        table.sort(out, function(a, b) return a.text < b.text end)
        local d = Sync.known(home() .. "/" .. Truth.FOLDER)
        if d then
            out[#out + 1] = { text = _("Duplicates"), mandatory = ("%d"):format(d.files), callback = function()
                UIManager:show(InfoMessage:new{ text = T(_("Files that a device has more than once: %1. The further copies take %2.\n\nAll devices together have %3; حق needs %4 for them, because the same content lies here only once.\n\nThe list is %5. Nothing was deleted."),
                    d.files, amount(d.extra), amount(d.all), amount(d.once), Truth.FOLDER .. "/" .. Sync.LIST) })
            end }
        end
        both()
        return out
    end
    both()
    local r = t.result
    if kind or not r then return out end
    for _i, what in ipairs{ { "unread", _("not read") }, { "closed", _("closed") }, { "missing", _("missing") } } do
        for _j, path in ipairs(r[what[1]]) do out[#out + 1] = { text = path:match("[^/]*$"), mandatory = what[2], callback = function() UIManager:show(InfoMessage:new{ text = path .. "\n\n" .. what[2] }) end } end
    end
    for _i, s in ipairs(STEPS) do
        local done = (t.done or {})[s[1]]
        local more = ""
        if s[1] == "sandbox" then
            local n, newest = App.memory(home())
            more = "\n\n" .. (n > 0 and T(_("%1 saved files are here, the newest of %2."), n, day(newest)) or _("No saved file is here."))
        end
        if s[1] == "keys" and r.keys then more = "\n\n" .. T(_("Such files on this phone: %1."), r.keys) end
        out[#out + 1] = { text = s[2], mandatory = done and "✓" or _("open"), callback = function()
            UIManager:show(ConfirmBox:new{ text = s[2] .. "\n\n" .. s[3] .. more, ok_text = done and _("Not done yet") or _("Done"), ok_callback = function()
                t = read()
                t.done = t.done or {}
                t.done[s[1]] = not done or nil
                save(t)
                self:again()
            end })
        end }
    end
    return out
end

function App:buttons(t, kind)
    local function button(text, f) return { text = text, callback = function() f(self) end } end
    local function hold(app) app.held = true app:stop() end
    if t.role == "truth" then
        local out = { { kind and button(_("Stop"), hold) or button(_("Take files"), App.serve), button(_("Choose anew"), App.forget) } }
        table.insert(out, 1, { button(_("Type another code"), App.join) })
        if not t.sync then table.insert(out, 1, { button(_("Share all files"), App.share) }) end
        return out
    end
    if kind then return { { button(_("Stop"), hold) } } end
    if t.role == "phone" then
        return { { button(_("Sync now"), App.sync) }, { button(_("Copy before reset"), App.send), button(_("Bring files back"), App.back) }, { button(_("Choose anew"), App.forget) } }
    end
    return { { button(_("Share all files"), App.share) }, { button(_("This phone is حق"), App.beTruth), button(_("Type another code"), App.join) },
        { button(_("Copy before reset"), App.send), button(_("Bring files back"), App.back) } }
end

--- Shows a new text on top. A copy takes hours, so nothing is painted for the same text or a window out of sight, and else only these lines.
function App:say(text)
    local win, head = self.window.moved_to or self.window, self.head
    if win._minimized or text == self.said then return end
    if self.short then return self:again() end
    self.said = text
    local before = head:getSize().h
    head:setText(text)
    if head:getSize().h ~= before then return self:again() end -- the list below moves
    UIManager:setDirty(win, "ui", head.dimen:copy())
end

--- Every two seconds while something runs.
function App:look()
    if not run then return end
    local mine = run
    UIManager:scheduleIn(2, function()
        if run ~= mine then return end
        local told = Truth.told(mine.state)
        local fresh = told and told.checked and not (self.told or {}).checked
        self.told = told
        if fresh or told and told.synced and told.at ~= self.came then
            self.came = told.at
            self:again()
        elseif self.window and self.head then
            self:say(App.headline(self:facts(), told, mine.kind))
        end
        self:look()
    end)
end

function App:facts()
    local t = read()
    if t.role == "truth" then t = setmetatable({ own = Truth.address() }, { __index = t }) end
    return t
end

function App:again()
    if self.window then (self.window.moved_to or self.window):refresh() end
end

function App:init()
    self.ui.menu:registerToMainMenu(self)
    self:begin()
end

function App:addToMainMenu(items)
    items.truth = { text = _("Truth"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function App:launchApp()
    if self.window then return require("apps/kos/windows").raise(self.window.moved_to or self.window) end
    self.window = require("apps/kos/appwindow"):open{
        title = _("Truth") .. " · " .. Truth.NAME,
        on_close = function() -- the work goes on
            self.window, self.head = nil, nil
            if run and run.kind == "truth" then awake(false) end -- it needs no light for that
        end,
        build = function(win, width, height)
            local t, kind = self:facts(), run and run.kind
            local buttons, rows = require("ui/widget/buttontable"):new{ width = width, buttons = self:buttons(t, kind), show_parent = win }, self:rows(t, kind)
            local function text(words) return require("ui/widget/textboxwidget"):new{ text = words, face = require("ui/font"):getFace("smallinfofont"), width = width } end
            self.said, self.short = App.headline(t, run and self.told, kind, self.wrong), false
            self.head = text(self.said)
            -- the keyboard is open and little is left: the rows count more than the end of the text
            local least = #rows > 0 and require("apps/kos/winstyle").q(1) * math.min(#rows, 3) or 0
            if height - self.head:getSize().h - buttons:getSize().h < 1.3 * least and self.said:find("\n") then
                self.short = true
                self.head = text(self.said:match("^[^\n]*"))
            end
            if run and kind ~= "truth" then -- it searches or exchanges files: this line is going to change
                require("apps/kos/ui/loading").start(self.head, { parent = win, painting = true })
            end
            return { y = {
                [1] = self.head,
                [2] = { rest = 0.1, function(w, h)
                    return require("ui/widget/menu"):new{ width = w, height = h, no_title = true, is_borderless = true, is_popout = false, item_table = rows, show_parent = win,
                        onMenuSelect = function(_self, item) item.callback() return true end }
                end },
                [-1] = buttons,
            } }
        end,
    }
    if read().role == "truth" then
        if run then awake(true) else self:serve() end
    end
end

return App
