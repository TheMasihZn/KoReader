--[[--
Truth: one device, حق, gathers the files of all the others, and gives them back after a reset (apps/kos/truth.lua does the work).
]]
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Net = require("apps/kos/telegramnet")
local Truth = require("apps/kos/truth")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "truth", is_doc_only = false }

-- { role = "truth" or "phone", address, id, name, result, done = { [step] = true } }. "secret" in the name: the settings of a device go
-- to the others, this one never does (apps/kos/qsettings.lua).
-- The code lies apart, in the folder that Android shows to no other app: the settings lie in the shared storage.
local KEY = "kos_truth_secret"
local WHY = {
    network = _("The connection broke off. Is حق on the same Wi-Fi, with this program open?"),
    find = _("حق was not found in this Wi-Fi. Open this program there and leave it open. Or type its address after the code."),
    code = _("This is not the code that حق shows."), busy = _("حق is busy with another phone. This one goes on by itself afterwards."),
    right = _("Android hides the files of other apps from UniOS, without saying so. Give UniOS the right \"All files access\" (Android's settings, Apps, UniOS, Permissions), then start again."),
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

function App:start(kind, work, done)
    if run then return end
    if not App.sees() then
        self.wrong = WHY.right
        return self:again()
    end
    local state = data() .. "/truth-" .. kind .. ".state"
    os.remove(state)
    awake(true)
    local mine = { kind = kind, state = state }
    run, self.told = mine, nil
    mine.job = Net.job(function() return work(state) end, function(r, why)
        if run ~= mine then return end
        run = nil
        awake(false)
        if done then done(r, why) end
        self:again()
    end)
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
    return { home = home(), code = t.code, address = t.address, id = t.id, name = t.name, state = state, secret = secret(), gate = gate(), extra = extra, port = App._port, own = App._own }
end

---------------------------------------------------------------- what the user chooses

function App:beTruth()
    UIManager:show(ConfirmBox:new{
        text = T(_("Make this phone حق? The files of your other phones are kept here, in the folder %1. %2 are free."), Truth.FOLDER, amount(Truth.free(home()))),
        ok_text = _("This phone is حق"),
        ok_callback = function()
            local t = read()
            t.role, t.code, t.name = "truth", t.role == "truth" and t.code or Truth.newCode(random(10)), Truth.NAME
            save(t)
            permit(home() .. "/" .. Truth.FOLDER, "this device is حق")
            self:serve()
        end,
    })
end

function App:serve()
    local t = read()
    self:start("truth", function(state) return Truth.serve{ root = home() .. "/" .. Truth.FOLDER, code = t.code, name = t.name, state = state, port = App._port } end, function(_r, why)
        self.wrong = why == "busy" and _("Another program uses the port. Close UniOS and open it again.") or WHY[why] or why
    end)
end

--- Asks for the code once; then(t) goes on.
function App:code(go)
    local t = read()
    if t.role == "phone" and t.code then return go(t) end
    local d
    d = InputDialog:new{
        title = _("The code that حق shows"), input = "", input_hint = "ABCD-EFGH-JKLM-NPQR",
        description = _("Open the program Truth on حق and leave it open. Both phones are on the same Wi-Fi."),
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Connect"), is_enter_default = true, callback = function()
                local code, address = Truth.readCode(d:getInputText())
                if not code then return UIManager:show(InfoMessage:new{ text = _("The code has 16 letters and digits, without 0, 1, I and O.") }) end
                UIManager:close(d)
                t.role, t.code, t.address = "phone", code, address
                t.id = t.id or (random(16):gsub(".", function(c) return ("%02x"):format(c:byte()) end))
                t.name = t.name or Truth.folderName(require("device").model or "phone")
                save(t)
                go(t)
            end },
        } },
    }
    UIManager:show(d)
    d:onShowKeyboard()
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
        self:stop()
        self.wrong = nil
        save({ id = read().id })
        self:again()
    end })
end

---------------------------------------------------------------- the window

--- Pure: what stands on top. t: the setting; told: how far the work is; kind: the work that runs.
function App.headline(t, told, kind, wrong)
    told = told or {}
    if kind == "truth" then
        local line = T(_("This phone is حق. Code: %1"), t.code) .. (t.own and "\n" .. T(_("Address: %1"), t.own) or "")
        if told.checking then return line .. "\n" .. T(_("%1: reading everything back, %2 of %3"), told.phone, amount(told.bytes), amount(told.total)) end
        if told.checked then return line .. "\n" .. T(_("%1: %2 files are here and were read back."), told.phone, told.files) end
        if told.phone then return line .. "\n" .. T(_("%1: %2 came, now %3"), told.phone, amount(told.bytes), told.path:match("[^/]*$")) end
        return line .. "\n" .. _("Waiting for a phone. Leave this open and the phone on its charger. Delete nothing in the folder Truth: phones share files there.")
    elseif kind then
        if told.again then return told.again == "busy" and WHY.busy or _("The connection broke off. Trying again.") end
        if told.looking then return T(_("Looking for files: %1"), told.looking) end
        if told.checking then return T(_("حق reads everything back from its storage: %1 of %2"), amount(told.bytes or 0), amount(told.total or 0)) end
        if told.path then return T(_("%1 of %2, file %3 of %4"), amount(told.bytes), amount(told.total), told.files, told.of) .. "\n" .. told.path end
        return _("Looking for حق…")
    end
    if wrong then return wrong end
    local r = t.result
    if t.role == "truth" then return _("This phone is حق. It does not take files now.") end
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
    local out = {}
    if t.role == "truth" then
        local ok, store = pcall(Truth.store, home() .. "/" .. Truth.FOLDER)
        for _i, p in pairs(ok and store.phones or {}) do
            local n, b = 0, 0
            for _j, e in pairs(p.files) do n, b = n + 1, b + e.size end
            if n > 0 then
                local whole = p.checked and not next(p.broken)
                out[#out + 1] = { text = p.name, mandatory = whole and "✓" or _("open"), callback = function()
                    UIManager:show(InfoMessage:new{ text = amount(b) .. ", " .. (whole and T(_("read back %1"), day(p.checked.at)) or _("not complete")) .. "\n\n" .. T(_("%1 files of %2 lie in the folder %3. Delete nothing in the folder %4: a file that several phones have lies there only once."), n, p.name, Truth.FOLDER .. "/" .. p.name, Truth.FOLDER) .. (next(p.broken) and "\n\n" .. _("Some copies are damaged. Copy that phone once more.") or "") })
                end }
            end
        end
        table.sort(out, function(a, b) return a.text < b.text end)
        return out
    end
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
    if kind then return { { button(_("Stop"), App.stop) } } end
    if t.role == "truth" then return { { button(_("Take files"), App.serve), button(_("Choose anew"), App.forget) } } end
    if t.role == "phone" then return { { button(_("Copy to حق"), App.send), button(_("Bring files back"), App.back) }, { button(_("Choose anew"), App.forget) } } end
    return { { button(_("This phone is حق"), App.beTruth) }, { button(_("Copy this phone to حق"), App.send) }, { button(_("Bring files back from حق"), App.back) } }
end

--- Shows a new text on top. A copy takes hours, so nothing is painted for the same text or a window out of sight, and else only these lines.
function App:say(text)
    local win, head = self.window.moved_to or self.window, self.head
    if win._minimized or text == head.text then return end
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
        if fresh then self:again()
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

function App:init() self.ui.menu:registerToMainMenu(self) end

function App:addToMainMenu(items)
    items.truth = { text = _("Truth"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function App:launchApp()
    if self.window then return require("apps/kos/windows").raise(self.window.moved_to or self.window) end
    self.window = require("apps/kos/appwindow"):open{
        title = _("Truth") .. " · " .. Truth.NAME,
        on_close = function() self.window, self.head = nil, nil end, -- the work goes on
        build = function(win, width, height)
            local t, kind = self:facts(), run and run.kind
            self.head = require("ui/widget/textboxwidget"):new{ text = App.headline(t, run and self.told, kind, self.wrong), face = require("ui/font"):getFace("smallinfofont"), width = width }
            return { y = {
                [1] = self.head,
                [2] = { rest = 0.4, function(w, h)
                    return require("ui/widget/menu"):new{ width = w, height = h, no_title = true, is_borderless = true, is_popout = false, item_table = self:rows(t, kind), show_parent = win,
                        onMenuSelect = function(_self, item) item.callback() return true end }
                end },
                [-1] = require("ui/widget/buttontable"):new{ width = width, buttons = self:buttons(t, kind), show_parent = win },
            } }
        end,
    }
    if read().role == "truth" and not run then self:serve() end
end

return App
