-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The Telegram bot (apps/kos/telegrambot.lua): the cases of functions/telegramBot.function, then what must never happen;
-- the REST router's secrets and the local HTTP door.  `luajit tests/kos/bottest.lua write` writes the .output again.
package.path = "frontend/?.lua;" .. package.path
unpack = unpack or table.unpack
local Bot = require("apps/kos/telegrambot")
local J = require("apps/kos/qstate")
local TOKEN = "123456789:AAexampleKeyForTheTests_0123456789"

local APPS = { { id = "app.terminal", title = "Terminal" }, { id = "app.texteditor", title = "Text editor" },
    { id = "android.org.example.text", title = "Text messages" }, { id = "system.louder", title = "Louder" },
    { id = "action.clear_history", title = "Clear history" }, { id = "action.night_mode", title = "Night mode" } }

--- A bot with a pretended phone. log: what the phone was told to do.
local function make(role, owner, o)
    o = o or {}
    local log, clock, keys, saves = {}, { t = 1000000 }, 0, 0
    local function did(...) log[#log + 1] = table.concat({ ... }, " ") return true end
    local clip = ""
    local bot = Bot.new{
        record = { token = TOKEN, name = "mybot", role = role, owner = owner, offset = 0 },
        now = function() return clock.t end,
        random = function(n, abc) if abc then return ("K7"):rep(n / 2) end keys = keys + 1 return "b" .. keys end,
        save = function() saves = saves + 1 if o.full then return nil, "disk full" end return true end,
        device = {
            script = function(t) did("script", t) if t:find("nowhere") then return "✗ no corridor nowhere", false end return "ran " .. t, true end,
            explain = function(l) return table.concat(l, " and ") end,
            understand = function(s, done)
                if s == "open the terminal" then return done({ "panel open terminal" }, true) end
                if s == "make it quiet and send all" then return done({ "sync" }, true) end
                if s:find("terminal") then return done({ "panel open terminal right" }, false) end
                done(nil, "no command for this")
            end,
            actions = function() return APPS end,
            act = function(id) return did("act", id) end,
            getClipboard = function() return clip end,
            setClipboard = function(t) clip = t did("clipboard", t) end,
            type = function(t) return did("type", t) end,
            key = function(k) if k == "Nokey" then return false, "no such key" end return did("key", k) end,
            tap = function(x, y) return did("tap", x, y) end,
            swipe = function(...) return did("swipe", ...) end,
            screen = function() did("screen") return "/tmp/screen.png" end,
            rest = function(t) did("rest", t) return "200" end,
            keep = function(f) did("keep", f.name) end,
            off = function() did("off") end,
        },
    }
    return bot, log, clock
end

local n = 0
local function update(o) n = n + 1 o.update_id = o.update_id or n return o end
local function msg(from, text, date, more)
    local m = { message_id = n + 1, date = date or 1000000, text = text, from = { id = from, is_bot = false }, chat = { id = from, type = "private" } }
    for k, v in pairs(more or {}) do m[k] = v end
    return update{ message = m }
end
local function press(from, data) return update{ callback_query = { id = "q", from = { id = from }, data = data, message = { message_id = 5, chat = { id = from } } } } end

---------------------------------------------------------------- the cases of the function

local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local DIR = "functions/telegramBot.function/telegramBot"

--- One case: { role, owner, steps }. A step: { from, say | press | file, age, group, wait }.
local function play(case)
    n = 0
    local bot, log, clock = make(case.role, case.owner)
    if case.pairing then bot:startPairing() end
    local out = {}
    for _, s in ipairs(case.steps) do
        clock.t = clock.t + (s.wait or 0)
        bot.out = {}
        for i = #log, 1, -1 do log[i] = nil end
        local u
        if s.press then u = press(s.from, s.press)
        else
            u = msg(s.from, s.say, clock.t - (s.age or 0), s.file and { document = { file_id = "f1", file_name = s.file, file_size = 9 } })
            if s.group then u.message.chat = { id = s.group, type = "group" } end
        end
        bot:take({ u }, clock.t)
        local sent = {}
        for i, c in ipairs(bot.out) do
            local text = c.params.text or c.method
            if text == Bot.WORDS.en.help or text == Bot.WORDS.fa.help then text = "(help)" end
            sent[i] = { text = text }
            if c.method == "answerCallbackQuery" then sent[i].text = "(press answered)" .. (c.params.text and " " .. c.params.text or "")
            elseif c.method ~= "sendMessage" then sent[i].text = "(" .. c.method .. ")" end
            if c.params.reply_markup then
                sent[i].buttons = {}
                for _, row in ipairs(c.params.reply_markup.inline_keyboard) do
                    for _, b in ipairs(row) do table.insert(sent[i].buttons, b.callback_data .. " " .. b.text) end
                end
            end
        end
        out[#out + 1] = { sent = sent, did = { unpack(log) } }
    end
    return out, bot
end

local got, cases = {}, 0
for l in read(DIR .. ".input"):gmatch("[^\n]+") do
    cases = cases + 1
    got[cases] = J.encode((play(J.decode(l))))
end
if arg and arg[1] == "write" then
    local f = io.open(DIR .. ".output", "w") f:write(table.concat(got, "\n"), "\n") f:close()
end
local line = 0
for l in read(DIR .. ".output"):gmatch("[^\n]+") do
    line = line + 1
    assert(got[line] == l, "case " .. line .. "\n got  " .. tostring(got[line]) .. "\n want " .. l)
end
assert(line == cases and cases > 0)

---------------------------------------------------------------- what must never happen

local ME, OTHER = 5550001, 777
-- others: no answer, nothing done; also in a group, as a bot, and by pressing the owner's button
local bot, log = make("interface", "5550001")
bot:take({ msg(OTHER, "panel open terminal"), msg(OTHER, "/off"), msg(OTHER, "/start " .. ("K7"):rep(5)) }, 1000000)
local g = msg(ME, "panel open terminal") g.message.chat = { id = -100, type = "group" }
local mine_in_others = msg(ME, "panel open terminal") mine_in_others.message.chat = { id = OTHER, type = "private" }
local robot = msg(ME, "panel open terminal") robot.message.from.is_bot = true
bot:take({ g, mine_in_others, robot, update{ message = { text = "x" } }, update{ edited_message = {} }, update{} }, 1000000)
assert(#bot.out == 0 and #log == 0 and bot.ignored == 6, bot.ignored)
bot:take({ msg(ME, "sync") }, 1000000)
local yes = bot.out[1].params.reply_markup.inline_keyboard[1][1].callback_data
bot:take({ press(OTHER, yes) }, 1000000)
assert(#log == 0 and #bot.out == 1, "a stranger's press does nothing")
-- the same update twice, and an update from before, run once
local u = msg(ME, "panel open terminal")
bot:take({ u, u }, 1000000) bot:take({ u }, 1000000)
assert(#log == 1, #log)
-- two presses of one question: once; the button names its message by inline_message_id only
bot:take({ update{ callback_query = { id = "q", from = { id = ME }, data = yes, inline_message_id = "im1" } }, press(ME, yes) }, 1000000)
assert(#log == 2 and log[2] == "script sync")
local edits = 0
for _, c in ipairs(bot.out) do if c.method == "editMessageReplyMarkup" then edits = edits + 1 assert(c.params.inline_message_id == "im1") end end
assert(edits == 1)
-- the place can't be saved: nothing runs, and the place stays
local full, full_log = make("interface", "5550001", { full = true })
local count, why = full:take({ msg(ME, "panel open terminal") }, 1000000)
assert(count == nil and why == "disk full" and #full_log == 0 and full.record.offset == 0)
-- pairing: five wrong codes and it is over; after five minutes too; a wrong length is no try
local p = make("interface")
p:startPairing()
for _ = 1, 9 do p:take({ msg(OTHER, "hello there") }, 1000000) end
for _ = 1, 5 do p:take({ msg(OTHER, "AAAAAAAAAA") }, 1000000) end
p:take({ msg(ME, ("K7"):rep(5)) }, 1000000)
assert(p.record.owner == nil and #p.out == 0)
local late, _, clock = make("interface")
late:startPairing() clock.t = clock.t + 301
late:take({ msg(ME, ("K7"):rep(5)) }, clock.t)
assert(late.record.owner == nil)
-- a code works once
local once = make("interface")
once:startPairing()
once:take({ msg(ME, "/start " .. ("K7"):rep(5)), msg(OTHER, ("K7"):rep(5)) }, 1000000)
assert(once.record.owner == "5550001")
-- the key never leaves, not even in an error
bot.out = {}
bot.device.rest = function() error("https://api.telegram.org/bot" .. TOKEN .. "/x") end
bot:take({ msg(ME, "GET /routes") }, 1000000)
assert(#bot.out == 1 and not bot.out[1].params.text:find("AAexample", 1, true))
-- a long text is cut at a whole character
local cut = Bot.cut(("س"):rep(3000), 3801)
assert(#cut == 3800 + 4 and cut:sub(-6, -5) == "س")
assert(Bot.cleanToken(" " .. TOKEN .. "\n") == TOKEN and not Bot.cleanToken("hello") and not Bot.cleanToken(TOKEN .. "/../x"))
assert(Bot.isFinal("action.clear_history") and Bot.isFinal("system.send") and not Bot.isFinal("app.updates") and not Bot.isFinal("action.night_mode"))

---------------------------------------------------------------- voice messages that become text

--- A bot with a pretended speech engine. told: jobs that wait for their text; finish(i, got, why, later, free) ends one.
local function speaker(o)
    local b, l, c = make("interface", "5550001", o)
    local s = { bot = b, log = l, clock = c, jobs = {}, waits = {} }
    b.device.voice = function(job, done) s.jobs[#s.jobs + 1] = { job = job, done = done } end
    b.device.later = function(seconds, f) s.waits[#s.waits + 1] = { seconds = seconds, f = f } end
    b.device.voices_folder = "/q/telegram/.voices"
    --- What Telegram says to all that was sent; bad[method] = refused.
    function s.telegram(bad)
        local sent = {}
        while #b.out > 0 do
            local call = table.remove(b.out, 1)
            sent[#sent + 1] = call
            if call.answered then call.answered(not (bad and bad[call.method]), bad and bad[call.method] and 400 or 200) end
        end
        return sent
    end
    return s
end
local GROUP, CHAN = -1001, -1002
local function member(from, chat, kind, status, rights)
    local new = { status = status }
    for k, v in pairs(rights or {}) do new[k] = v end
    return update{ my_chat_member = { from = { id = from }, chat = { id = chat, type = kind, title = kind == "channel" and "Chan" or "Group" }, new_chat_member = new } }
end
local function voice(from, chat, kind, id, more)
    local m = { message_id = id, date = 1000000, voice = { file_id = "v" .. id, file_size = 10 }, chat = { id = chat, type = kind } }
    if from then m.from = { id = from, first_name = "Masih" } end
    for k, v in pairs(more or {}) do m[k] = v end
    return update(kind == "channel" and { channel_post = m } or { message = m })
end
local ALL = { can_post_messages = true, can_delete_messages = true }

local s = speaker()
-- somebody else puts the bot into a chat: nothing there is looked at
s.bot:take({ member(OTHER, GROUP, "supergroup", "administrator", ALL), voice(ME, GROUP, "supergroup", 1), voice(nil, CHAN, "channel", 2) }, 1000000)
assert(#s.jobs == 0 and #s.bot.out == 0 and not s.bot.record.chats[tostring(GROUP)])
-- the owner does: the owner's voices only, not those of others, not forwarded ones, not Telegram's copy of a channel post
s.bot:take({ member(ME, GROUP, "supergroup", "administrator", ALL), member(ME, CHAN, "channel", "administrator", ALL) }, 1000000)
assert(#s.telegram() == 2)
s.bot:take({ voice(OTHER, GROUP, "supergroup", 3), voice(ME, GROUP, "supergroup", 4, { forward_origin = { type = "user" } }),
    voice(ME, GROUP, "supergroup", 5, { is_automatic_forward = true }), voice(ME, GROUP, "supergroup", 6, { sender_chat = { id = CHAN } }),
    msg(ME, "panel open terminal", nil, { chat = { id = GROUP, type = "supergroup" } }) }, 1000000)
assert(#s.jobs == 0 and #s.log == 0 and #s.bot.out == 0)
-- one after the other, in order, into the same chat and topic
s.bot:take({ voice(ME, GROUP, "supergroup", 7, { is_topic_message = true, message_thread_id = 70 }), voice(nil, CHAN, "channel", 8), voice(ME, ME, "private", 9) }, 1000000)
assert(#s.jobs == 1 and #s.bot.record.voices == 3)
s.jobs[1].done({ text = "یک", path = "/x" })
s.jobs[1].done({ text = "twice", path = "/x" })
local sent = s.telegram()
assert(#sent == 1 and sent[1].params.chat_id == "-1001" and sent[1].params.text == "یک" and sent[1].params.message_thread_id == 70 and sent[1].params.reply_parameters.message_id == 7)
assert(#s.jobs == 2 and #s.bot.record.voices == 2)
s.jobs[2].done({ text = "  " }) -- nobody speaks: no text
assert(#s.bot.out == 0 and #s.jobs == 3)
s.jobs[3].done({ text = "three" })
assert(#s.bot.record.voices == 1, "the job stays until Telegram has the text")
sent = s.telegram()
assert(sent[1].params.chat_id == "5550001" and #s.bot.record.voices == 0)
-- a long one comes in pieces, none too long, nothing lost
local long = ("این یک جمله است. "):rep(700)
local pieces = Bot.pieces(long, Bot.MAX_BYTES)
for _, p in ipairs(pieces) do assert(#p <= Bot.MAX_BYTES and p:find("%.$")) end
assert(#pieces > 1 and table.concat(pieces, " ") .. " " == long)
assert(#Bot.pieces(("س"):rep(5000), 3801) == 3)

-- deleting: never before the owner has said so twice, never without the text and the copy
s.bot:take({ msg(ME, "/voices") }, 1000000)
local function button(i) return s.bot.out[#s.bot.out].params.reply_markup.inline_keyboard[1][i or 1].callback_data end
local first = button()
s.telegram()
s.bot:take({ press(ME, first) }, 1000000)
assert(not s.bot.record.voices_delete)
local sure = button()
s.telegram()
s.bot:take({ press(OTHER, sure) }, 1000000)
assert(not s.bot.record.voices_delete)
s.bot:take({ press(ME, sure) }, 1000000)
assert(s.bot.record.voices_delete == true)
s.telegram()
local function one(id, got, bad)
    s.bot:take({ voice(ME, GROUP, "supergroup", id) }, 1000000)
    s.jobs[#s.jobs].done(got)
    local names = {}
    local all = s.telegram(bad)
    for i, c in ipairs(all) do names[i] = c.method end
    return table.concat(names, " "), all
end
local what, all = one(20, { text = "سلام", path = "/x" })
assert(what == "sendMessage deleteMessage" and all[2].params.message_id == 20 and all[1].params.text == "Masih: سلام")
assert(one(21, { text = "سلام" }) == "sendMessage", "no copy on the phone, no deletion")
assert(one(22, { text = long, path = "/x" }) == ("sendMessage "):rep(#Bot.pieces("Masih: " .. long, Bot.MAX_BYTES)) .. "deleteMessage")
what, all = one(23, { text = "سلام", path = "/x" }, { sendMessage = true })
assert(what == "sendMessage sendMessage" and all[2].params.chat_id == "5550001", "a refused text: no deletion, the owner is told")
what, all = one(24, { text = "سلام", path = "/x" }, { deleteMessage = true })
assert(what == "sendMessage deleteMessage sendMessage" and all[3].params.text:find("Group"))
assert(one(25, { text = "", path = "/x" }) == "", "no words: the voice stays")

-- trouble: tried again later, the network doesn't count, then the owner is told
s.bot:take({ voice(ME, GROUP, "supergroup", 30) }, 1000000)
for i = 1, 20 do s.jobs[#s.jobs].done(nil, "network", 60, true) assert(#s.waits == i) s.waits[i].f() end
for _ = 1, Bot.VOICE_TRIES - 1 do s.jobs[#s.jobs].done(nil, "speech", 10) s.waits[#s.waits].f() end
assert(#s.bot.out == 0 and #s.bot.record.voices == 1)
s.jobs[#s.jobs].done(nil, "speech", 10)
assert(#s.telegram() == 1 and #s.bot.record.voices == 0)
-- switched off: it waits, and goes on when it is on again
s.bot.paused = true
s.bot:take({ voice(ME, GROUP, "supergroup", 31) }, 1000000)
local before = #s.jobs
s.bot.paused = nil s.bot:work()
assert(#s.jobs == before + 1)
-- UniOS ends meanwhile: another bot with the same record writes it down
local again = speaker()
again.bot.record = s.bot.record
again.bot:work()
assert(#again.jobs == 1 and again.jobs[1].job.message == 31)
-- taken out of the chat by anybody: over; a bigger group keeps its place
s.bot:take({ update{ message = { message_id = 1, chat = { id = GROUP, type = "group" }, from = { id = OTHER }, migrate_to_chat_id = -1009 } } }, 1000000)
assert(s.bot.record.chats["-1009"] and not s.bot.record.chats["-1001"])
s.bot:take({ member(OTHER, -1009, "supergroup", "kicked") }, 1000000)
assert(not s.bot.record.chats["-1009"])
-- the place can't be saved: nothing is remembered either, Telegram sends it again
local poor = speaker{ full = true }
poor.bot:take({ member(ME, CHAN, "channel", "administrator", ALL), voice(nil, CHAN, "channel", 40) }, 1000000)
assert(#poor.jobs == 0 and #poor.bot.record.voices == 0 and not next(poor.bot.record.chats) and #poor.bot.out == 0)
-- an ordinary member doesn't see the voices: it says so
local plain = speaker()
plain.bot:take({ member(ME, GROUP, "supergroup", "member") }, 1000000)
assert(plain.bot.out[1].params.text:find("administrator"))
-- a device without a speech engine: nothing waits for ever
local none = make("interface", "5550001")
none:take({ member(ME, CHAN, "channel", "administrator", ALL), voice(nil, CHAN, "channel", 50) }, 1000000)
assert(not none.record.voices)

---------------------------------------------------------------- the router and the local HTTP door

local store = { kos_rest_clients = { tg42 = { "read", "write", "control" } }, colab_ai_token = "x" }
G_reader_settings = { readSetting = function(_, k) return store[k] end, saveSetting = function(_, k, v) store[k] = v end }
local R = dofile("frontend/apps/kos/restrouter.lua")
local Http = dofile("frontend/apps/kos/httpadapter.lua")
R.setHooks{}
assert(R.dispatch{ method = "GET", path = "/settings/colab_ai_token", scopes = { "admin" } } == 403)
assert(R.dispatch{ method = "PUT", path = "/settings/kos_rest_tokens", body = "x", scopes = { "admin" } } == 403)
assert(R.dispatch{ method = "PUT", path = "/settings/kos_y", body = "3", scopes = { "admin" } } == 200 and store.kos_y == "3")
assert(R.dispatch{ method = "GET", path = "/routes", client = "nobody" } == 403)
local tokens = { s3cret = "tg42" }
local raw = "PUT /settings/kos_x HTTP/1.1\r\nHost: x\r\nX-Rest-Token: s3cret\r\nContent-Length: 2\r\n\r\n77EXTRA"
local req = Http.parse(raw, tokens) assert(req.method == "PUT" and req.body == "77" and req.client == "tg42" and req.scopes == nil)
assert(R.dispatch(req) == 200 and store.kos_x == "77")
local _, code = Http.parse("GET /routes HTTP/1.1\r\n\r\n", tokens) assert(code == 401)
_, code = Http.parse("GET /routes HTTP/1.1\r\nX-Rest-Token: bad\r\n\r\n", tokens) assert(code == 401)
_, code = Http.parse("nonsense", tokens) assert(code == 400)
_, code = Http.parse("POST /x HTTP/1.1\r\nX-Rest-Token: s3cret\r\nContent-Length: 99999\r\n\r\n", tokens) assert(code == 413)
local JSON = { encode = function() return "error=no" end }
local resp = Http.response(404, { error = "no" }, JSON) assert(resp:find("^HTTP/1.1 404 Not Found") and resp:find("Content%-Length: 8"))
print("bot+http ok, " .. cases .. " cases")
