--[[--
One Telegram bot as a way into UniOS: what a message means, who may send it, what is asked first.
Pure Lua, no network and no screen: updates go in, calls for Telegram come out in bot.out. The network is
apps/kos/telegramnet.lua, the phone's side plugins/telegram.koplugin. Behaviour and cases: functions/telegramBot.function.

    local bot = Bot.new{ record = record, device = device, now = os.time, random = random, save = save }
    bot:startPairing()              -> the code to send to the bot from the owner's own Telegram
    bot:take(updates, server_time)  -> reads what getUpdates gave; answers are added to bot.out
    bot:message(text)               -> to the owner, from UniOS itself

record (kept by the caller, only on this phone): token, name, role ("interface" or "clipboard"), owner, offset.

device (all optional; what is missing is answered with "not on this device"):
    script(text) -> report, ok            runs QUI lines
    explain(lines) -> text
    understand(sentence, done)            done(lines, sure) or done(nil, why); sure = nothing was guessed
    actions() -> { { id, title }, ... }   act(id) -> true, or false and why
    getClipboard() -> text                setClipboard(text)
    type(text), key(name), tap(x, y), swipe(x1, y1, x2, y2) -> true, or false and why
    screen() -> path of a picture         rest(text) -> reply text
    keep(file) -> nothing                 fetches a file sent to the bot; answers with bot:message()
    off()                                 switches this bot off

Who is obeyed: one Telegram account, and only in its own private chat with the bot. Everybody else gets no answer.
Steps that can't be undone wait for a button. A button works once, for ten minutes, and only for the owner.
]]
local Bot = {}
Bot.__index = Bot

Bot.PAIR_SECONDS = 300
Bot.PAIR_TRIES = 5
Bot.OLD_SECONDS = 120       -- an older command is not run before the owner says so
Bot.BUTTON_SECONDS = 600
Bot.MAX_BYTES = 3800        -- of one message; Telegram's limit is 4096 characters
Bot.MAX_CHOICES = 8
Bot.ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789" -- without 0 O 1 I L

---------------------------------------------------------------- words, in the language of the last message

local WORDS = {
    en = {
        paired = "This bot now belongs to you. It answers nobody else.",
        ready = "Write what UniOS should do, or /help.",
        ready_clip = "What you write here goes to the clipboard of the phone. /clip sends the phone's clipboard here.",
        copied = "Copied to the phone's clipboard.", empty = "The clipboard is empty.",
        no_device = "This doesn't work on this device.", done = "Done: %s", failed = "Did not work: %s",
        ask = "This can't be undone. Do it?\n\n%s", guess = "I understood this. Run it?\n\n%s",
        yes = "Do it", run = "Run", no = "Cancel", undo = "Undo",
        cancelled = "Cancelled.", expired = "This button no longer works.",
        old = "The phone was not listening when these came (%d). Run them now?\n\n%s", forget = "Forget them",
        which = "Which one?", unknown = "Not found: %s", unknown_command = "I don't know %s. /help shows what I can do.",
        clip_only = "This bot is only the clipboard. /help shows what it can do.",
        not_understood = "Not understood: %s", off = "This bot is off now. Switch it on again on the phone.",
        fetching = "Saving the file…", kind = "I can read text, pictures and files.", more = "… and %d more",
        help = [[Write a sentence, or a QUI command such as: panel open terminal right

/apps  what can be opened
/open NAME  open an app
/do NAME  an action, such as /do louder
/actions WORD  look for actions
/copy TEXT  to the phone's clipboard
/clip  the phone's clipboard
/type TEXT  type where the cursor is
/key NAME  press a key, such as /key Back
/tap X Y   /swipe X1 Y1 X2 Y2
/screen  a picture of the screen
/undo  take the last QUI step back
/off  switch this bot off

A picture or file is saved on the phone.
Messages to a bot are not end-to-end encrypted: send no passwords.]],
        help_clip = [[What you write here goes to the phone's clipboard.
/clip  sends the phone's clipboard here
/off  switches this bot off
A picture or file is saved on the phone.
Messages to a bot are not end-to-end encrypted: send no passwords.]],
    },
    fa = {
        paired = "این ربات از حالا مال شماست و به هیچ کس دیگر جواب نمی‌دهد.",
        ready = "بنویسید UniOS چه کار کند، یا /help را بزنید.",
        ready_clip = "هر چه اینجا بنویسید به کلیپ‌بورد گوشی می‌رود. /clip کلیپ‌بورد گوشی را اینجا می‌فرستد.",
        copied = "در کلیپ‌بورد گوشی کپی شد.", empty = "کلیپ‌بورد خالی است.",
        no_device = "این کار روی این دستگاه ممکن نیست.", done = "انجام شد: %s", failed = "انجام نشد: %s",
        ask = "این کار برگشت ندارد. انجام شود؟\n\n%s", guess = "این را فهمیدم. اجرا شود؟\n\n%s",
        yes = "انجام بده", run = "اجرا کن", no = "لغو", undo = "برگردان",
        cancelled = "لغو شد.", expired = "این دکمه دیگر کار نمی‌کند.",
        old = "وقتی این‌ها رسید گوشی گوش نمی‌داد (%d پیام). حالا اجرا شود؟\n\n%s", forget = "فراموش کن",
        which = "کدام یکی؟", unknown = "پیدا نشد: %s", unknown_command = "%s را نمی‌شناسم. /help کارهایی را که بلدم نشان می‌دهد.",
        clip_only = "این ربات فقط کلیپ‌بورد است. /help را ببینید.",
        not_understood = "نفهمیدم: %s", off = "ربات خاموش شد. از روی گوشی دوباره روشنش کنید.",
        fetching = "در حال ذخیرهٔ فایل…", kind = "متن، عکس و فایل را می‌توانم بگیرم.", more = "… و %d مورد دیگر",
        help = [[یک جمله بنویسید، یا یک دستور QUI مثل:
panel open terminal right

/apps  چه برنامه‌هایی باز می‌شوند
/open نام  باز کردن برنامه
/do نام  یک کار، مثل ‎/do louder
/actions کلمه  جستجوی کارها
/copy متن  به کلیپ‌بورد گوشی
/clip  کلیپ‌بورد گوشی
/type متن  نوشتن در جای مکان‌نما
/key نام  زدن یک کلید، مثل ‎/key Back
/tap X Y   /swipe X1 Y1 X2 Y2
/screen  عکس صفحه
/undo  برگرداندن آخرین قدم QUI
/off  خاموش کردن این ربات

عکس و فایل روی گوشی ذخیره می‌شود.
پیام به ربات رمزنگاری سرتاسری ندارد: رمز عبور نفرستید.]],
        help_clip = [[هر چه اینجا بنویسید به کلیپ‌بورد گوشی می‌رود.
/clip  کلیپ‌بورد گوشی را اینجا می‌فرستد
/off  این ربات را خاموش می‌کند
عکس و فایل روی گوشی ذخیره می‌شود.
پیام به ربات رمزنگاری سرتاسری ندارد: رمز عبور نفرستید.]],
    },
}
Bot.WORDS = WORDS

function Bot:w(key, ...)
    local s = (WORDS[self.lang] or WORDS.en)[key]
    return select("#", ...) > 0 and s:format(...) or s
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

--- Cuts at a whole UTF-8 character.
function Bot.cut(s, max)
    if #s <= max then return s end
    local n = max
    while n > 0 and (s:byte(n + 1) or 0) >= 0x80 and s:byte(n + 1) < 0xC0 do n = n - 1 end
    return s:sub(1, n) .. "\n…"
end

local function idText(id) return type(id) == "number" and ("%.0f"):format(id) or type(id) == "string" and id or nil end

--- "123456:ABC…" as BotFather writes it, or nil.
function Bot.cleanToken(s)
    s = trim(tostring(s or ""))
    return s:match("^%d+:[%w_%-]+$") and #s >= 20 and s or nil
end

function Bot.new(o)
    o.out, o.buttons, o.lang = {}, {}, "en"
    o.device = o.device or {}
    return setmetatable(o, Bot)
end

---------------------------------------------------------------- what goes out

--- No text that leaves may hold the key.
function Bot:clean(text)
    local token = self.record.token
    text = tostring(text)
    if token and token ~= "" then
        local at, to = text:find(token, 1, true)
        while at do
            text = text:sub(1, at - 1) .. "…" .. text:sub(to + 1)
            at, to = text:find(token, 1, true)
        end
    end
    return text
end

function Bot:call(method, params, file)
    self.out[#self.out + 1] = { method = method, params = params, file = file }
    if self.wake then self.wake() end
end

--- buttons: list of rows, each a list of { text, function }. Pressing one switches off all of the message.
function Bot:message(text, buttons)
    if not self.record.owner then return end
    text = self:clean(text)
    if not text:find("%S") then text = "–" end
    local params = { chat_id = self.record.owner, text = Bot.cut(text, Bot.MAX_BYTES), link_preview_options = { is_disabled = true } }
    if buttons then
        local group, rows = { till = self.now() + Bot.BUTTON_SECONDS, text = params.text }, {}
        for _, row in ipairs(buttons) do
            local shown = {}
            for _, b in ipairs(row) do
                local key = self.random(24)
                self.buttons[key] = { group = group, press = b[2] }
                shown[#shown + 1] = { text = Bot.cut(b[1], 60), callback_data = key }
            end
            rows[#rows + 1] = shown
        end
        params.reply_markup = { inline_keyboard = rows }
    end
    self:call("sendMessage", params)
end

function Bot:confirm(text, yes, run)
    self:message(text, { { { yes, run }, { self:w("no"), function() return self:w("cancelled") end } } })
end

function Bot:result(what, ok, why)
    if ok then self:message(self:w("done", what)) else self:message(self:w("failed", tostring(why or what))) end
end

---------------------------------------------------------------- pairing

function Bot:startPairing()
    self.pairing = { code = self.random(10, Bot.ALPHABET), till = self.now() + Bot.PAIR_SECONDS, tries = Bot.PAIR_TRIES }
    return self.pairing.code
end

function Bot:stopPairing() self.pairing = nil end

--- True when this message paired the bot.
function Bot:tryPair(text, from)
    local p = self.pairing
    if not p then return false end
    if self.now() > p.till then self.pairing = nil return false end
    local code = trim(text):gsub("^/start%s+", ""):upper()
    if code ~= p.code then
        -- "/start" alone is what Telegram's own button sends; only something that looks like a code is a try
        if #code == #p.code and code:find("^%w+$") then
            p.tries = p.tries - 1
            if p.tries <= 0 then self.pairing = nil end
        end
        return false
    end
    self.pairing = nil
    self.record.owner = from
    self.buttons = {}
    if not self.save() then self.record.owner = nil return false end
    if self.paired then self.paired() end
    self:message(self:w("paired") .. "\n\n" .. self:w(self.record.role == "clipboard" and "ready_clip" or "ready"))
    return true
end

---------------------------------------------------------------- what may run without asking

-- Words in the name of a KOReader action after which something is gone, sent or stopped.
local FINAL = { "delete", "remove", "reset", "clear", "erase", "wipe", "trash", "forget", "purge", "restart", "reboot",
    "poweroff", "power_off", "shutdown", "exit", "quit", "logout", "send", "push", "sync", "upload", "export", "share",
    "install", "update", "pay", "buy" }

function Bot.isFinal(id)
    local name = tostring(id):lower()
    if name == "system.send" then return true end
    if not name:find("^action%.") then return false end
    for _, word in ipairs(FINAL) do if name:find(word, 1, true) then return true end end
    return false
end

--- Does this text consist of QUI commands? Returns "run", "ask" (one of them sends or writes for good), or nil.
function Bot.quiKind(text)
    local kind
    for l in (text .. "\n"):gmatch("([^\n]*)\n") do
        l = trim(l)
        if l ~= "" and l:sub(1, 1) ~= "#" then
            local bare, named = l:gsub("^[Qq][Uu][Ii]%s+", "")
            local verb, rest = bare:match("^(%S+)%s*(.*)$")
            verb = verb and verb:lower()
            local fits = named > 0
                or verb == "panel" and (rest == "list" or rest:find("^open%s+%S") or rest:find("^close%s+%S+$") or rest:find("^new%s+%S"))
                or verb == "delta" and (rest:find("^%S+$") or rest:find("^%S+%s+%+") or rest:find("^%S+%s+%-%s*%d+$") or rest:find("^%S+%s+−%s*%d+$"))
                or verb == "show" and rest:find("^%S+$")
                or (verb == "sync" or verb == "resume" or verb == "kernel") and rest == ""
                or verb == "back" and (rest == "" or rest:find("^%d+$"))
                or verb == "snapshot"
            if not fits then return nil end
            if verb == "sync" then kind = "ask" else kind = kind or "run" end
        end
    end
    return kind
end

-- After these alone, one step back is exactly this step.
local function undoable(text)
    local bare = trim(text):gsub("^[Qq][Uu][Ii]%s+", "")
    return not bare:find("\n") and (bare:find("^panel%s+open") or bare:find("^panel%s+close") or bare:find("^panel%s+new") or bare:find("^delta%s"))
end

function Bot:runScript(text)
    if not self.device.script then return self:message(self:w("no_device")) end
    local report, ok = self.device.script(text)
    self.steps = (self.steps or 0) + 1
    local step = self.steps
    if ok and undoable(text) then
        return self:message(report, { { { self:w("undo"), function()
            if self.steps ~= step then return self:w("expired") end -- something else ran since
            self:runScript("back")
        end } } })
    end
    self:message(report)
end

function Bot:script(text, kind)
    if kind == "ask" then
        return self:confirm(self:w("ask", text), self:w("yes"), function() self:runScript(text) end)
    end
    self:runScript(text)
end

---------------------------------------------------------------- actions and apps

function Bot:act(a)
    local function run() self:result(a.title, self.device.act(a.id)) end
    if Bot.isFinal(a.id) then return self:confirm(self:w("ask", a.title), self:w("yes"), run) end
    run()
end

--- Entries whose id or title is `name`, else those that contain it.
function Bot.find(list, name)
    local exact, part = {}, {}
    name = trim(name):lower()
    for _, a in ipairs(list) do
        local id, title = a.id:lower(), tostring(a.title):lower()
        if id == name or title == name or id:match("^%a+%.(.+)$") == name then exact[#exact + 1] = a
        elseif title:find(name, 1, true) or id:find(name, 1, true) then part[#part + 1] = a end
    end
    return #exact > 0 and exact or part, #exact > 0
end

local function isApp(a) return a.id:find("^app%.") or a.id:find("^android%.") end

function Bot:list(only_apps)
    local out = {}
    for _, a in ipairs(self.device.actions and self.device.actions() or {}) do
        if not only_apps or isApp(a) then out[#out + 1] = a end
    end
    return out
end

function Bot:choose(name, only_apps)
    if not (self.device.actions and self.device.act) then return self:message(self:w("no_device")) end
    if name == "" then return self:names(self:list(only_apps)) end
    local found = Bot.find(self:list(only_apps), name)
    if #found == 0 then return self:message(self:w("unknown", name)) end
    if #found == 1 then return self:act(found[1]) end
    local rows = {}
    for i = 1, math.min(#found, Bot.MAX_CHOICES) do
        local a = found[i]
        rows[i] = { { a.title .. " (" .. a.id:match("^%a+") .. ")", function() self:act(a) end } }
    end
    self:message(self:w("which") .. (#found > Bot.MAX_CHOICES and "\n" .. self:w("more", #found - Bot.MAX_CHOICES) or ""), rows)
end

function Bot:names(list)
    local out, size, left = {}, 0, 0
    for _, a in ipairs(list) do
        local l = a.title .. "  –  " .. a.id
        if size + #l < Bot.MAX_BYTES - 100 then out[#out + 1] = l; size = size + #l + 1 else left = left + 1 end
    end
    if left > 0 then out[#out + 1] = self:w("more", left) end
    self:message(#out > 0 and table.concat(out, "\n") or self:w("unknown", ""))
end

---------------------------------------------------------------- commands

local commands = {}

function commands.help(self) self:message(self:w(self.record.role == "clipboard" and "help_clip" or "help")) end
commands.start = commands.help

function commands.off(self)
    self:message(self:w("off"))
    if self.device.off then self.device.off() end
end

function commands.clip(self)
    if not self.device.getClipboard then return self:message(self:w("no_device")) end
    local text = self.device.getClipboard()
    self:message(text and text ~= "" and text or self:w("empty"))
end

function commands.copy(self, text)
    if not self.device.setClipboard then return self:message(self:w("no_device")) end
    if text == "" then return self:message(self:w("empty")) end
    self.device.setClipboard(text)
    self:message(self:w("copied"))
end

local ON_CLIPBOARD_BOT = { help = true, start = true, off = true, clip = true, copy = true }

function commands.apps(self) self:names(self:list(true)) end
function commands.open(self, name) self:choose(name, true) end
commands["do"] = function(self, name) self:choose(name, false) end
function commands.actions(self, name)
    self:names(name == "" and self:list(false) or (Bot.find(self:list(false), name)))
end
function commands.undo(self) self:runScript("back") end

local function direct(name, read)
    commands[name] = function(self, text)
        if not self.device[name] then return self:message(self:w("no_device")) end
        local args = read(text)
        if not args then return self:message(self:w("failed", "/" .. name .. " " .. text)) end
        self:result("/" .. name, self.device[name](unpack(args)))
    end
end
local function numbers(n)
    return function(text)
        local out = {}
        for d in text:gmatch("%-?%d+") do out[#out + 1] = tonumber(d) end
        return #out == n and out or nil
    end
end
direct("type", function(t) return t ~= "" and { t } or nil end)
direct("key", function(t) return t:find("^%w+$") and { t } or nil end)
direct("tap", numbers(2))
direct("swipe", numbers(4))

function commands.screen(self)
    local path = self.device.screen and self.device.screen()
    if not path then return self:message(self:w("no_device")) end
    self:call("sendPhoto", { chat_id = self.record.owner }, { field = "photo", path = path, drop = true })
end

function Bot:sentence(text)
    if not self.device.understand then return self:message(self:w("not_understood", text)) end
    self.device.understand(text, function(lines, sure)
        if not lines then return self:message(self:w("not_understood", tostring(sure or text))) end
        local script = table.concat(lines, "\n")
        local kind = Bot.quiKind(script)
        if kind == "ask" then return self:script(script, kind) end
        if sure == true and kind then return self:runScript(script) end
        self:confirm(self:w("guess", self.device.explain and self.device.explain(lines) or script), self:w("run"),
            function() self:runScript(script) end)
    end)
end

--- A text from the owner.
function Bot:text(text)
    local bare = trim(text)
    local name, rest = bare:match("^/(%a+)%s*(.*)$")
    local to = bare:match("^/%a+(@%S+)")
    if name and to then rest = trim(bare:sub(#name + 2 + #to)) end
    -- "/settings/x" is a path of the REST router, not a command
    if name and bare:sub(#name + 2, #name + 2) == "/" then name = nil end
    if self.record.role == "clipboard" then
        if not name then return commands.copy(self, text) end
        if not ON_CLIPBOARD_BOT[name:lower()] then return self:message(self:w("clip_only")) end
    end
    if name then
        local f = commands[name:lower()]
        if not f then return self:message(self:w("unknown_command", "/" .. name)) end
        return f(self, rest)
    end
    local kind = Bot.quiKind(bare)
    if kind then return self:script(bare, kind) end
    if bare:find("^%u+%s+/") or bare:find("^/%a+/") then
        if not self.device.rest then return self:message(self:w("no_device")) end
        local function run() self:message(self.device.rest(bare)) end
        if bare:find("^DELETE%s") then return self:confirm(self:w("ask", bare), self:w("yes"), run) end
        return run()
    end
    if self.device.actions and self.device.act then
        local found, exact = Bot.find(self:list(false), bare)
        if exact and #found == 1 then return self:act(found[1]) end
    end
    self:sentence(bare)
end

--- The file in a message: { id, name, size }, or nil.
function Bot.fileOf(m)
    if type(m.photo) == "table" and #m.photo > 0 then
        local best = m.photo[#m.photo]
        return { id = best.file_id, name = "photo.jpg", size = best.file_size }
    end
    for _, kind in ipairs{ "document", "audio", "video", "voice" } do
        local f = m[kind]
        if type(f) == "table" and type(f.file_id) == "string" then
            local name = type(f.file_name) == "string" and f.file_name or kind .. (kind == "voice" and ".ogg" or kind == "audio" and ".mp3" or kind == "video" and ".mp4" or "")
            return { id = f.file_id, name = name, size = f.file_size }
        end
    end
end

function Bot:ownMessage(m)
    if type(m.text) == "string" then return self:text(m.text) end
    local file = Bot.fileOf(m)
    if not file then return self:message(self:w("kind")) end
    if not self.device.keep then return self:message(self:w("no_device")) end
    self:message(self:w("fetching"))
    self.device.keep(file)
end

---------------------------------------------------------------- what comes in

function Bot:setLang(from, text)
    if type(text) == "string" and text:find("[\216-\219][\128-\191]") then self.lang = "fa"
    elseif type(from.language_code) == "string" and from.language_code:find("^fa") then self.lang = "fa"
    else self.lang = "en" end
end

function Bot:press(q)
    local from = type(q.from) == "table" and idText(q.from.id)
    if not from or from ~= self.record.owner then self.ignored = (self.ignored or 0) + 1 return end
    local b = type(q.data) == "string" and self.buttons[q.data]
    local fine = b and not b.group.used and self.now() <= b.group.till
    self:call("answerCallbackQuery", { callback_query_id = q.id, text = not fine and self:w("expired") or nil })
    if b then self.buttons[q.data] = nil end
    if not fine then return end
    b.group.used = true
    -- since Bot API 10.5 a press may name its message by inline_message_id only
    local where = {}
    if type(q.message) == "table" and type(q.message.chat) == "table" then
        where.chat_id, where.message_id = self.record.owner, q.message.message_id
    elseif type(q.inline_message_id) == "string" then
        where.inline_message_id = q.inline_message_id
    end
    if where.message_id or where.inline_message_id then self:call("editMessageReplyMarkup", where) end
    local said = b.press()
    if type(said) == "string" then self:message(said) end
end

--- One update. Returns the message when it is the owner's and too old to run without asking.
function Bot:update(u, time)
    if type(u.callback_query) == "table" then return self:press(u.callback_query) end
    local m = u.message
    if type(m) ~= "table" or type(m.from) ~= "table" or type(m.chat) ~= "table" then return end
    local from, chat = idText(m.from.id), idText(m.chat.id)
    -- the account's own private chat: there, the chat has the number of the account
    if not from or m.from.is_bot == true or m.chat.type ~= "private" or chat ~= from then
        self.ignored = (self.ignored or 0) + 1
        return
    end
    if type(m.text) == "string" and self.pairing then
        self:setLang(m.from, m.text)
        if self:tryPair(m.text, from) then return end
    end
    if from ~= self.record.owner then self.ignored = (self.ignored or 0) + 1 return end
    self:setLang(m.from, m.text)
    if type(m.date) ~= "number" or time - m.date > Bot.OLD_SECONDS then
        if self.record.role ~= "clipboard" and type(m.text) == "string" then return m end
    end
    self:ownMessage(m)
end

function Bot:guard(f, ...)
    local ok, res = pcall(f, self, ...)
    if ok then return res end
    self:message(self:w("failed", tostring(res)))
end

--[[--
What getUpdates gave. The place is saved before anything runs, so nothing runs twice, even after a crash.
server_time: the time in Telegram's own answer; the phone's clock may be wrong. Returns how many were new, or nil + why.
]]
function Bot:take(updates, server_time)
    local new, offset = {}, self.record.offset or 0
    for _, u in ipairs(updates) do
        if type(u) == "table" and type(u.update_id) == "number" and u.update_id >= offset then
            new[#new + 1] = u
        end
    end
    if #new == 0 then return 0 end
    table.sort(new, function(a, b) return a.update_id < b.update_id end)
    self.record.offset = new[#new].update_id + 1
    local ok, why = self.save()
    if not ok then self.record.offset = offset return nil, why or "not saved" end
    for key, b in pairs(self.buttons) do
        if b.group.used or self.now() > b.group.till then self.buttons[key] = nil end
    end
    local old, time, last = {}, server_time or self.now(), nil
    for _, u in ipairs(new) do
        if u.update_id ~= last then
            local m = self:guard(Bot.update, u, time)
            if m then old[#old + 1] = m end
        end
        last = u.update_id
    end
    if #old > 0 then
        local texts = {}
        for i, m in ipairs(old) do texts[i] = "• " .. Bot.cut(m.text, 200) end
        self:message(self:w("old", #old, table.concat(texts, "\n")), { {
            { self:w("run"), function() for _, m in ipairs(old) do self:guard(Bot.ownMessage, m) end end },
            { self:w("forget"), function() return self:w("cancelled") end },
        } })
    end
    return #new
end

return Bot
