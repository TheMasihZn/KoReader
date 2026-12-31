-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Telegram bots on this phone: adding one, pairing it with its owner, listening, and what a bot can do here.
What a message means: apps/kos/telegrambot.lua. The network: apps/kos/telegramnet.lua. Guide: doc/telegram.md.

The keys are in one file in the app's own storage, which other apps can't read and which is never synced or backed up.
Listening is the service "telegram" in Quick settings, off until a bot is added.
]]
local AppWindow = require("apps/kos/appwindow")
local Bot = require("apps/kos/telegrambot")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Net = require("apps/kos/telegramnet")
local Services = require("apps/kos/services")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local VoiceFile = require("apps/kos/voicefile")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local Telegram = WidgetContainer:extend{ name = "telegram", is_doc_only = false }

local POLL_SECONDS = 25      -- how long Telegram holds a question open when there is nothing new
local LONGEST_WAIT = 300     -- between tries without a network
local MAX_BOTS = 8

-- The file browser and the reader each load this plugin; the bots are the same.
local shared = { bots = nil, plugin = nil, window = nil }

---------------------------------------------------------------- the file with the keys

local function folder()
    local ok, android = pcall(require, "android")
    if ok and type(android) == "table" and android.dir then
        return (android.dir:gsub("/files/?$", "")) .. "/no_backup/telegram"
    end
    return DataStorage:getDataDir() .. "/secrets/telegram"
end

local function save()
    local list = {}
    for i, b in ipairs(shared.bots) do list[i] = b.record end
    local path = folder() .. "/bots.json"
    util.makePath(folder())
    local f, why = io.open(path .. ".new", "wb")
    if not f then return nil, why end
    local fine = f:write(require("json").encode({ bots = list }))
    fine = f:close() and fine
    if not fine then return nil, _("could not save") end
    return os.rename(path .. ".new", path)
end

--- Text of n characters that can't be guessed.
local function random(n, alphabet)
    alphabet = alphabet or "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
    local f = assert(io.open("/dev/urandom", "rb"))
    local out, fair = {}, 256 - 256 % #alphabet
    while #out < n do
        for c in f:read(n):gmatch(".") do
            local b = c:byte()
            if b < fair and #out < n then
                out[#out + 1] = alphabet:sub(b % #alphabet + 1, b % #alphabet + 1)
            end
        end
    end
    f:close()
    return table.concat(out)
end

---------------------------------------------------------------- what a bot can do here

local function qui() return shared.plugin.ui and shared.plugin.ui.qui end

local function inboxFolder() return require("apps/kos/home").get() .. "/telegram" end

-- The dot keeps it out of Files and of Android's music players.
local function voicesFolder() return inboxFolder() .. "/.voices" end

--- Fetches a voice message once and writes it down: <chat>-<message>.ogg, .ogg.json beside it. Nothing here is ever deleted.
local function voice(bot, job, done)
    if (tonumber(job.size) or 0) > Net.MAX_FILE then return done(nil, bot:w("voice_size")) end
    local again = math.min(3600, 10 * 3 ^ (tonumber(job.tries) or 0)) -- 10 s, 30 s … an hour; together about two and a half hours
    local dir = voicesFolder() .. "/" .. os.date("%Y-%m-%d", tonumber(job.at) or os.time())
    util.makePath(dir)
    local mark = io.open(voicesFolder() .. "/.nomedia", "ab")
    if mark then mark:close() end
    local path = ("%s/%s-%s.ogg"):format(dir, tostring(job.chat):gsub("[^%w%-]", ""), ("%.0f"):format(tonumber(job.message) or 0))
    local function write()
        VoiceFile.write(path, function(got, why)
            if not got then return done(nil, why, again) end
            done({ text = got.text, small = got.lang == "fa" and got.model == "bundled", path = path })
        end)
    end
    if require("libs/libkoreader-lfs").attributes(path, "mode") == "file" then return write() end
    local token = bot.record.token
    Net.job(function() return Net.fetch(token, job.file, path) end, function(ok, why)
        if ok then return write() end
        if why == "network" then return done(nil, why, 60, true) end
        done(nil, why, again)
    end)
end

--- A free name for a file from outside: no folders, nothing hidden, never over another file.
local function freeName(dir, name)
    name = tostring(name):gsub("[%c/\\:*?\"<>|]", "_"):gsub("^[%.%s]+", ""):gsub("%s+$", "")
    if name == "" then name = "file" end
    if #name > 120 then name = name:sub(-120):gsub("^[\128-\191]+", "") end
    local lfs = require("libs/libkoreader-lfs")
    local stem, ending = name:match("^(.+)(%.[^%.]+)$")
    stem, ending = stem or name, ending or ""
    local path, n = dir .. "/" .. name, 1
    while lfs.attributes(path) do
        n = n + 1
        path = dir .. "/" .. stem .. " " .. n .. ending
    end
    return path
end

local function device(bot)
    local IL = require("apps/kos/inputlayer")
    local WHO = "telegram"
    local function said(ok) if ok then return true end return false, _("not possible right now") end
    local d = {
        actions = function() return require("apps/kos/actions").list() end,
        act = function(id) return require("apps/kos/actions").run(id) end,
        getClipboard = function() return Device.input.getClipboardText() end,
        setClipboard = function(text) Device.input.setClipboardText(text) end,
        type = function(text)
            if IL.type(text, WHO) then return true end
            return false, _("no text box is open")
        end,
        key = function(name) return said(IL.key(name, WHO)) end,
        tap = function(x, y) return said(IL.tap(x, y, WHO)) end,
        swipe = function(x1, y1, x2, y2) return said(IL.swipe(x1, y1, x2, y2, WHO)) end,
        screen = function()
            util.makePath(folder())
            local path = folder() .. "/screen-" .. random(8) .. ".png"
            Device.screen:shot(path)
            return path
        end,
        rest = function(text)
            local Router = require("apps/kos/restrouter")
            local req, why = Router.parseText(text)
            if not req then return why end
            Router.load()
            Router.setHooks(shared.plugin:hooks())
            req.client, req.scopes = "telegram", { "admin" }
            return Router.render(Router.dispatch(req))
        end,
        keep = function(file)
            if (tonumber(file.size) or 0) > Net.MAX_FILE then
                return bot:message(bot:w("failed", _("Telegram gives bots no files over 20 MB.")))
            end
            util.makePath(inboxFolder())
            local path, token = freeName(inboxFolder(), file.name), bot.record.token
            Net.job(function() return Net.fetch(token, file.id, path) end, function(ok, why) bot:result(path, ok, why) end)
        end,
        voice = VoiceFile.can() and function(job, done) return voice(bot, job, done) end or nil,
        voices_folder = voicesFolder(),
        later = function(seconds, f) UIManager:scheduleIn(seconds, f) end,
        off = function()
            bot.record.off = true
            save()
            shared.plugin:show()
        end,
    }
    if qui() then
        d.script = function(text) return qui():run(text) end
        d.explain = function(lines) return qui():explain(lines) end
        d.understand = function(sentence, done)
            qui():understand(sentence, function(work, answered) Net.job(work, answered) end, done)
        end
    end
    return d
end

function Telegram:hooks()
    local Event = require("ui/event")
    return {
        sendEvent = function(name) UIManager:broadcastEvent(Event:new(name)) end,
        openApp = function(name)
            local Registry = require("apps/kos/appregistry")
            for _i, a in ipairs(Registry:getApps()) do
                if a.id == name or a.title:lower() == tostring(name):lower() then Registry:launch(a) return true end
            end
            return false
        end,
        adapters = function() return require("apps/kos/adapters").names() end,
    }
end

---------------------------------------------------------------- listening

local function make(record)
    local bot
    bot = Bot.new{
        record = record, now = os.time, random = random, save = save,
        wake = function() shared.plugin:send(bot) end,
    }
    setmetatable(bot.device, { __index = function(_t, k) return device(bot)[k] end })
    return bot
end

local function load()
    if shared.bots then return end
    shared.bots = {}
    local f = io.open(folder() .. "/bots.json", "rb")
    if f then
        local fine, t = pcall(require("json").decode, f:read("*a"))
        f:close()
        for _i, r in ipairs(fine and type(t) == "table" and t.bots or {}) do shared.bots[#shared.bots + 1] = make(r) end
    end
    -- before December 2026 one key stood in the settings, which travel to the other devices
    local old = Bot.cleanToken(G_reader_settings:readSetting("kos_telegram_token"))
    if old and #shared.bots == 0 then
        shared.bots[1] = make{ token = old, name = "", role = "interface" }
        if not save() then return end
    end
    for _i, key in ipairs{ "kos_telegram_token", "kos_telegram_chats", "kos_telegram_offset", "kos_telegram_interval" } do
        G_reader_settings:delSetting(key)
    end
end

function Telegram:wanted(bot)
    local pairing = bot.pairing and os.time() <= bot.pairing.till
    return Services.enabled("telegram") and not bot.record.off and not bot.dead and (bot.record.owner or pairing) and true or false
end

local WHY = {
    network = _("no connection to Telegram"), tls = _("Telegram's certificate could not be checked, nothing was sent"),
    certificates = _("no certificates on this device, nothing was sent"), process = _("could not start"),
    key = _("Telegram refuses the key"), twice = _("another program is asking with the same key"),
    answer = _("Telegram's answer was not readable"),
}

function Telegram:state(bot, text)
    if bot.state ~= text then
        bot.state = text
        self:show()
    end
end

--- Asks again later; each time without success a little later than before.
function Telegram:later(bot, why, seconds)
    bot.fails = (bot.fails or 0) + 1
    self:state(bot, why)
    local wait = seconds or math.min(LONGEST_WAIT, 5 * 2 ^ math.min(bot.fails - 1, 7))
    bot.again = function() bot.again = nil self:listen(bot) self:send(bot) end
    UIManager:scheduleIn(wait, bot.again)
end

--- What went wrong with a call, or nil. Marks the bot dead when trying again makes no sense.
function Telegram:trouble(bot, r, why)
    if r and r.ok then return end
    if not r or r.error and not r.code then return WHY[r and r.error or why] or WHY.process end
    if r.code == 401 or r.code == 404 then bot.dead = true return WHY.key end
    if r.code == 409 then return WHY.twice end
    return WHY[r.error] or T(_("Telegram answered %1"), r.code)
end

function Telegram:listen(bot)
    if bot.asking or bot.again or not self:wanted(bot) then return end
    Net.trusted(folder())
    local token, offset = bot.record.token, bot.record.offset or 0
    bot.asking = Net.job(function()
        return Net.calls(token, { { method = "getUpdates", params = {
            offset = offset, timeout = POLL_SECONDS, allowed_updates = { "message", "callback_query", "channel_post", "my_chat_member" } } } })[1]
    end, function(r, why)
        bot.asking = nil
        if not self:wanted(bot) then return end
        local bad = self:trouble(bot, r, why)
        if bad then
            if bot.dead then return self:state(bot, bad) end
            return self:later(bot, bad, r and r.retry)
        end
        bot.fails = 0
        self:state(bot, nil)
        local n, not_saved = bot:take(type(r.data) == "table" and r.data or {}, r.date)
        if not n then return self:later(bot, _("the place could not be saved, so nothing runs: ") .. tostring(not_saved)) end
        self:listen(bot)
    end)
end

--- Sends what waits. One process for all of it, so the order stays.
function Telegram:send(bot)
    if bot.sending or bot.again or bot.dead or #bot.out == 0 then return end
    Net.trusted(folder())
    local list, token = bot.out, bot.record.token
    bot.out = {}
    bot.sending = true
    -- the next tick: everything that one message causes goes together
    UIManager:nextTick(function()
        for _i, c in ipairs(bot.out) do list[#list + 1] = c end
        bot.out = {}
        Net.job(function() return Net.calls(token, list) end, function(done, why)
            done = done or {}
            local last, left = done[#done], {}
            local broke = not last or not last.ok and (last.error ~= nil and last.error ~= "file" or last.code == 429 or last.code == 401 or (last.code or 0) >= 500)
            for i, c in ipairs(list) do
                if i > #done or broke and i == #done then
                    left[#left + 1] = c
                else
                    if c.file and c.file.drop then os.remove(c.file.path) end
                    if c.answered then -- what it sends is added to bot.out; bot.sending holds it back until the order is clear
                        local fine, err = pcall(c.answered, done[i].ok, done[i].code or done[i].error)
                        if not fine then logger.warn("Telegram: after", c.method, err) end
                    end
                    if not done[i].ok then logger.warn("Telegram:", c.method, "answered", done[i].code or done[i].error) end
                end
            end
            for _i, c in ipairs(bot.out) do left[#left + 1] = c end
            bot.out = left
            bot.sending = nil
            if broke then
                local bad = self:trouble(bot, last, why)
                if bot.dead then return self:state(bot, bad) end
                if not bot.again then return self:later(bot, bad, last and last.retry) end
            end
            self:send(bot)
        end)
    end)
end

function Telegram:stop(bot)
    if bot.asking then bot.asking.stop() bot.asking = nil end
    if bot.again then UIManager:unschedule(bot.again) bot.again = nil end
end

function Telegram:follow()
    for _i, bot in ipairs(shared.bots) do
        bot.paused = not self:wanted(bot)
        if bot.paused then self:stop(bot) else self:listen(bot) self:send(bot) bot:work() end
    end
    self:show()
end

function Telegram:init()
    shared.plugin = self
    UIManager:nextTick(function()
        if shared.plugin ~= self then return end
        load()
        self:follow()
    end)
end

function Telegram:onKosServiceTelegramChanged()
    if shared.plugin ~= self or not shared.bots then return end
    for _i, bot in ipairs(shared.bots) do bot.fails, bot.dead = 0, nil end
    self:follow()
end

function Telegram:onNetworkConnected()
    if shared.plugin ~= self or not shared.bots then return end
    for _i, bot in ipairs(shared.bots) do if bot.again then self:stop(bot) end end
    self:follow()
end

--- Another program of UniOS has something to say: to every paired bot that takes commands.
function Telegram:onTelegramSay(text)
    if shared.plugin ~= self or not shared.bots then return end
    for _i, bot in ipairs(shared.bots) do
        if bot.record.owner and bot.record.role ~= "clipboard" and self:wanted(bot) then bot:message(text) end
    end
    return true
end

---------------------------------------------------------------- the window

function Telegram:show()
    local w = shared.window
    if w and not w._minimized then w:refresh() end
end

local function switchOn()
    G_reader_settings:saveSetting(Services.key("telegram"), true)
end

function Telegram:add(role)
    if #shared.bots >= MAX_BOTS then
        return UIManager:show(InfoMessage:new{ text = T(_("At most %1 bots."), MAX_BOTS) })
    end
    local d
    d = InputDialog:new{
        title = _("The bot's key"), text_type = "password", input_hint = "123456789:ABC…",
        description = _("In Telegram, open @BotFather, send /newbot, choose a name, and copy the key it gives you. The key stays on this phone."),
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Add"), is_enter_default = true, callback = function()
                local token = Bot.cleanToken(d:getInputText())
                if not token then
                    return UIManager:show(InfoMessage:new{ text = _("That doesn't look like a key from BotFather.") })
                end
                UIManager:close(d)
                self:check(token, role)
            end },
        } },
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- Asks Telegram whose key this is, then pairs.
function Telegram:check(token, role)
    for _i, b in ipairs(shared.bots) do
        if b.record.token == token then
            return UIManager:show(InfoMessage:new{ text = _("This bot is already here.") })
        end
    end
    Net.trusted(folder())
    local wait = InfoMessage:new{ text = _("Asking Telegram…") }
    UIManager:show(wait)
    Net.job(function() return Net.calls(token, { { method = "getMe" } })[1] end, function(r, why)
        UIManager:close(wait)
        local bad = self:trouble({}, r, why)
        if bad then return UIManager:show(InfoMessage:new{ text = bad }) end
        local name = type(r.data) == "table" and type(r.data.username) == "string" and r.data.username:match("^[%w_]+$") or ""
        local bot = make{ token = token, name = name, role = role, offset = 0 }
        shared.bots[#shared.bots + 1] = bot
        local ok, not_saved = save()
        if not ok then
            table.remove(shared.bots)
            return UIManager:show(InfoMessage:new{ text = _("The key could not be saved: ") .. tostring(not_saved) })
        end
        switchOn()
        self:pair(bot)
    end)
end

function Telegram:pair(bot)
    bot.record.off, bot.dead, bot.fails = nil, nil, 0
    local code = bot:startPairing()
    if bot.again then self:stop(bot) end
    self:follow()
    local link = bot.record.name ~= "" and "https://t.me/" .. bot.record.name .. "?start=" .. code
    local d
    d = ButtonDialog:new{
        title = T(_("Make this bot yours: press the button, then Start in Telegram. Or send the bot this code from your own account within 5 minutes:\n\n%1"), code),
        buttons = {
            { { text = _("Open in Telegram"), enabled = link and Device:canOpenLink() or false, callback = function() Device:openLink(link) end } },
            { { text = _("Close"), id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
    bot.paired = function()
        bot.paired = nil
        UIManager:close(d)
        shared.plugin:commands(bot)
        shared.plugin:show()
    end
end

--- The list that Telegram shows beside the text box.
function Telegram:commands(bot)
    local list = bot.record.role == "clipboard" and { { "clip", "The phone's clipboard" }, { "voices", "Voice messages that become text" }, { "off", "Switch this bot off" }, { "help", "Help" } }
        or { { "apps", "What can be opened" }, { "open", "Open an app" }, { "do", "An action" }, { "copy", "To the phone's clipboard" },
            { "clip", "The phone's clipboard" }, { "type", "Type where the cursor is" }, { "screen", "A picture of the screen" },
            { "undo", "Take the last step back" }, { "voices", "Voice messages that become text" }, { "off", "Switch this bot off" }, { "help", "Help" } }
    local out = {}
    for i, c in ipairs(list) do out[i] = { command = c[1], description = c[2] } end
    bot:call("setMyCommands", { commands = out, scope = { type = "chat", chat_id = bot.record.owner } })
end

function Telegram:stateText(bot)
    if bot.dead then return bot.state end
    if bot.record.off or not Services.enabled("telegram") then return _("off") end
    if bot.state then return bot.state end
    if bot.record.owner then return _("listening to you") end
    return self:wanted(bot) and _("waiting for your code") or _("not yours yet")
end

function Telegram:menu(bot)
    local d
    local function row(text, f) return { { text = text, callback = function() UIManager:close(d) f() end } } end
    local rec = bot.record
    d = ButtonDialog:new{
        title = "@" .. rec.name .. "\n" .. self:stateText(bot),
        buttons = {
            row(rec.off and _("Switch on") or _("Switch off"), function()
                rec.off = not rec.off or nil
                bot.dead, bot.state, bot.fails = nil, nil, 0
                if not rec.off then switchOn() end
                save()
                self:follow()
            end),
            row(rec.role == "clipboard" and _("Use it for commands") or _("Use it as clipboard only"), function()
                rec.role = rec.role == "clipboard" and "interface" or "clipboard"
                save()
                if rec.owner then self:commands(bot) end
                self:show()
            end),
            row(rec.owner and _("Pair again") or _("Pair"), function() switchOn() self:pair(bot) end),
            row(_("Remove from this phone"), function()
                UIManager:show(ConfirmBox:new{
                    text = _("Remove the bot and its key from this phone? In Telegram the bot stays; BotFather can delete it."),
                    ok_text = _("Remove"), ok_callback = function()
                        self:stop(bot)
                        rec.off = true
                        for i, b in ipairs(shared.bots) do if b == bot then table.remove(shared.bots, i) break end end
                        save()
                        self:show()
                    end,
                })
            end),
            { { text = _("Close"), id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
end

function Telegram:launchApp()
    load()
    local function build(win, width)
        local rows = {}
        for _i, bot in ipairs(shared.bots) do
            rows[#rows + 1] = { {
                text = ("@%s  –  %s  –  %s"):format(bot.record.name, bot.record.role == "clipboard" and _("clipboard") or _("commands"), self:stateText(bot)),
                align = "left", callback = function() self:menu(bot) end,
            } }
        end
        rows[#rows + 1] = { { text = _("Add a bot for commands"), callback = function() self:add("interface") end } }
        rows[#rows + 1] = { { text = _("Add a bot as clipboard"), callback = function() self:add("clipboard") end } }
        return VerticalGroup:new{
            align = "left",
            TextBoxWidget:new{ face = Font:getFace("cfont", 16), width = width, text = _("Write to your bot in Telegram, and UniOS does it. A bot obeys only the Telegram account it is paired with. It listens while UniOS is running.") },
            ButtonTable:new{ buttons = rows, width = width, show_parent = win },
        }
    end
    shared.window = AppWindow:open{ title = _("Telegram"), build = build, on_close = function() shared.window = nil end }
end

-- for tools/windowTests/telegram.lua
Telegram._shared = shared

return Telegram
