-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The app Telegram in the real UniOS, against a stand-in for Telegram (telegramStandIn.py): a bot is added with its key,
-- paired, given commands, a file and trouble. run.sh starts the stand-in for this test.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Services = require("apps/kos/services")
local JSON = require("json")
local http = require("socket.http")
local lfs = require("libs/libkoreader-lfs")
local BASE = os.getenv("UNIOS_TELEGRAM_STANDIN")
local TOKEN = "123456789:AAstandInKeyForTheTests_0123456789"
local ME, OTHER = 5550001, 777
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Device.screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function test(what, value)
    value = value:gsub("[^%w]", function(c) return ("%%%02X"):format(c:byte()) end)
    return JSON.decode((http.request(BASE .. "/test/" .. what .. "/" .. value)))
end
local function calls() return test("none", "") end
local function say(from, text, more)
    local m = { message_id = 1, date = "$now", text = text, from = { id = from, is_bot = false }, chat = { id = from, type = "private" } }
    for k, v in pairs(more or {}) do m[k] = v end
    test("update", JSON.encode({ message = m }))
end
local function press(which)
    test("update", JSON.encode({ callback_query = { id = "1", from = { id = ME }, data = which, message = { message_id = 1, chat = { id = ME } } } }))
end
local function find(app)
    for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.title == app then return a end end
end

local plugin = require("ui/uimanager") and require("apps/filemanager/filemanager").instance.telegram
local shared = plugin._shared
local steps, seen = {}, 0
--- do(), then until ready() is true (at most 12 s, or `tries` looks), then the next step.
local function step(what, act, ready, tries) steps[#steps + 1] = { what, act, ready, tries } end
--- The texts sent since the last step.
local function fresh()
    local all, out = calls(), {}
    for i = seen + 1, #all do out[#out + 1] = all[i] end
    return out
end
local function texts()
    local out = {}
    for _, c in ipairs(fresh()) do out[#out + 1] = c.method .. " " .. tostring(c.params.text or "") end
    return table.concat(out, "\n")
end
local function has(s) return function() return texts():find(s, 1, true) ~= nil end end
local function openPanels() return table.concat(plugin.ui.qui:engine():openIds(), ",") end

step("the app opens", function()
    check(not Services.enabled("telegram"), "off until a bot is added")
    require("apps/kos/appregistry"):launch(find("Telegram"), { force = true })
    shot("empty")
end, function() return shared.window ~= nil end)
step("a wrong key is refused", function() plugin:check("123456789:AAwrongKeyWrongKey", "interface") end, function()
    local top = UIManager:getTopmostVisibleWidget()
    return top and tostring(top.text):find("refuses") and #shared.bots == 0
end)
step("the key is accepted and pairing begins", function()
    UIManager:close(UIManager:getTopmostVisibleWidget())
    plugin:check(TOKEN, "interface")
end, function() return shared.bots[1] and shared.bots[1].pairing ~= nil end)
step("a stranger gets no answer", function()
    shot("pairing")
    check(shared.bots[1].record.name == "unios_test_bot", "name")
    seen = #calls()
    say(OTHER, "panel open files")
end, function() return (shared.bots[1].ignored or 0) > 0 end)
step("the owner sends the code", function()
    check(#fresh() == 0, "nothing sent to a stranger")
    say(ME, "/start " .. shared.bots[1].pairing.code)
end, has("belongs to you"))
step("the state shows it", function() shot("paired") end, function()
    return plugin:stateText(shared.bots[1]) == "listening to you" and texts():find("setMyCommands") ~= nil
end)
step("a command runs", function()
    seen = #calls()
    say(ME, "panel new shopping panel Shopping\npanel open shopping right\ndelta shopping + نان")
end, has("line 1 added"))
step("a sentence with known words runs", function()
    check(openPanels() == "shopping", "panel is open: " .. openPanels())
    shot("commands")
    seen = #calls()
    say(ME, "close shopping")
end, has("shopping is closed"))
step("undo button", function()
    check(openPanels() == "", "closed: " .. openPanels())
    seen = #calls()
    press("$b1")
end, has("undone"))
step("sync asks first", function()
    check(openPanels() == "shopping", "open again: " .. openPanels())
    seen = #calls()
    say(ME, "sync")
end, has("can't be undone"))
step("cancel", function() seen = #calls() press("$b2") end, has("Cancelled"))
step("clipboard", function() seen = #calls() say(ME, "/copy سلام از تلگرام") end, has("کپی شد"))
step("a picture of the screen", function()
    check(Device.input.getClipboardText() == "سلام از تلگرام", "clipboard")
    seen = #calls()
    say(ME, "/screen")
end, function()
    for _, c in ipairs(fresh()) do if c.method == "sendPhoto" then return c.params.picture and c.params.chat_id and c.params.bytes > 2000 end end
end)
local home = require("apps/kos/home").get()
step("a file is saved", function()
    seen = #calls()
    test("update", JSON.encode({ message = { message_id = 1, date = "$now", from = { id = ME }, chat = { id = ME, type = "private" },
        document = { file_id = "f1", file_name = "../../note.txt", file_size = 20 } } }))
end, has("Done: "))
step("too many calls: it waits and sends again", function()
    local f = io.open(home .. "/telegram/_.._note.txt")
    check(f and f:read("*a") == "a file from Telegram", "file content")
    if f then f:close() end
    seen = #calls()
    test("fail", "429")
    say(ME, "/copy after trouble")
end, has("Copied"))
-- voice messages: the phone's speech engine is pretended, everything else is real
local VoiceFile = require("apps/kos/voicefile")
local heard = {}
VoiceFile._device = {
    can = function() return true end,
    start = function(path)
        local f = io.open(path, "rb")
        heard[#heard + 1] = { path = path, sound = f and f:read("*a") }
        if f then f:close() end
        local out = io.open(path .. ".json", "wb")
        out:write(JSON.encode{ text = "سلام، این وایس من است.", raw = "سلام این وایس من است", lang = "fa", ms = 1200, model = "bundled" })
        out:close()
        return 1
    end,
}
local CHANNEL = -1001234567890
local function member(status, from)
    test("update", JSON.encode({ my_chat_member = { from = { id = from }, chat = { id = CHANNEL, type = "channel", title = "My channel" },
        new_chat_member = { status = status, can_post_messages = true, can_delete_messages = true } } }))
end
local function voicePost(id)
    test("update", JSON.encode({ channel_post = { message_id = id, date = "$now", chat = { id = CHANNEL, type = "channel" },
        voice = { file_id = "v1", file_size = 26, duration = 1 } } }))
end
local function sent(method, id)
    for _, c in ipairs(fresh()) do
        if c.method == method and ("%.0f"):format(tonumber(c.params.chat_id) or 0) == ("%.0f"):format(CHANNEL)
            and (not id or c.params.message_id == id) then return c end
    end
end
step("the owner puts the bot into a channel", function() seen = #calls() member("administrator", ME) end, has("My channel"))
step("a voice becomes text in the channel, and stays", function() seen = #calls() voicePost(41) end, function()
    local c = sent("sendMessage")
    return c and c.params.text == "سلام، این وایس من است." and c.params.reply_parameters.message_id == 41 and #shared.bots[1].record.voices == 0
end)
step("its state", function()
    check(not sent("deleteMessage"), "nothing is deleted before the owner wants it")
    check(#heard == 1 and heard[1].sound == "OggS a voice from Telegram", "the voice was fetched")
    check(heard[1].path:find("/telegram/.voices/", 1, true) and lfs.attributes(home .. "/telegram/.voices/.nomedia") ~= nil, "it is kept out of sight")
    seen = #calls()
    say(ME, "/voices")
end, function() return has("My channel")() and has("UniOS-persianSpeech")() end)
step("deleting is asked", function() seen = #calls() press("$b1") end, has("for everyone"))
step("deleting is on", function() seen = #calls() press("$b1") end, has("leaves the chat once"))
step("now the voice leaves the channel after its text", function() seen = #calls() voicePost(42) end, function() return sent("deleteMessage", 42) end)
step("trouble in between: text and deletion still both arrive", function()
    local order = {}
    for i, c in ipairs(fresh()) do order[c.method] = i end
    check(order.sendMessage and order.sendMessage < order.deleteMessage, "text first, then the deletion")
    check(lfs.attributes(heard[2].path, "size") == 26, "the copy stays on the phone")
    seen = #calls()
    test("fail", "429")
    voicePost(43)
end, function() return sent("deleteMessage", 43) and sent("sendMessage") end, 100)
step("an old command asks", function()
    seen = #calls()
    say(ME, "panel close shopping", { date = 1000 })
end, has("was not listening"))
step("turned off from afar", function()
    check(openPanels() == "shopping", "the old command did not run")
    seen = #calls()
    say(ME, "/off")
end, function() return texts():find("is off now", 1, true) and not shared.bots[1].asking end)
step("nothing is asked any more", function()
    shot("off")
    seen = #calls()
    say(ME, "panel close shopping")
    steps.since = os.time()
end, function() return os.time() - steps.since >= 3 end)
step("a sentence on the phone itself still shows its commands first", function()
    plugin.ui.qui:sentence("close shopping")
end, function()
    local top = UIManager:getTopmostVisibleWidget()
    if top and top.title and top.title:find("shopping", 1, true) and openPanels() == "shopping" then UIManager:close(top) return true end
end)
step("the key is only in its own file", function()
    check(openPanels() == "shopping" and #fresh() == 0, "off means off")
    G_reader_settings:flush()
    local data = require("datastorage"):getDataDir()
    local with = {}
    local function look(dir)
        for name in lfs.dir(dir) do
            local p = dir .. "/" .. name
            if name ~= "." and name ~= ".." then
                if lfs.attributes(p, "mode") == "directory" then look(p)
                else
                    local f = io.open(p, "rb")
                    if f then if f:read("*a"):find("AAstandInKey", 1, true) then with[#with + 1] = p end f:close() end
                end
            end
        end
    end
    look(os.getenv("HOME"))
    check(#with == 1 and with[1]:find("/secrets/telegram/bots.json", 1, true), "files with the key: " .. table.concat(with, ", "))
    check(#data > 0, "data")
end, function() return true end)

local at = 0
local function go()
    at = at + 1
    local s = steps[at]
    if not s then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(0)
    end
    s[2]()
    local tries = 0
    local function look()
        tries = tries + 1
        local ok, ready = pcall(s[3])
        if ok and ready then check(true, s[1]) return go() end
        if tries > (s[4] or 60) then check(false, s[1] .. ": " .. tostring(ok and texts() or ready)) return go() end
        UIManager:scheduleIn(0.2, look)
    end
    UIManager:scheduleIn(0.2, look)
end
local function safe() local ok, err = xpcall(go, debug.traceback) if not ok then log("ERROR", tostring(err)) UIManager:quit(1) end end
UIManager:scheduleIn(0.1, safe)
