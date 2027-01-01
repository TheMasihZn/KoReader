-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
VoiceCommands: your own voice buttons.

Any word or sound you choose (an obvious one, or one only you would ever say) is bound to a
function: a KOReader/Q action, an Android app, or one of the built-ins below. Speech to text
writes everything you say; when a sentence *starts* with one of your words it is run instead
of being written.

Stored in Q/voice/commands.json (yours to edit by hand too):

    [ { "say": ["jar", "jarred", "gerard", "جر"],   -- what speech-to-text writes when you say it
        "do": "builtin:dictation",                   -- see Kinds below
        "prefix": true,                              -- also match words that start with it
        "confirm": false } ]                         -- ask before running

Kinds of "do":
    builtin:dictation  turn writing on/off      builtin:clear   clear the screen
    builtin:enter      Enter / send             builtin:cancel  forget the last line
    builtin:learn      teach a new voice button
    builtin:up         scroll the open lyrics window up      builtin:down  and down (apps/kos/listenwindow.lua)
    builtin:qui        the words after it are a sentence for QUI (apps/kos/quisentence.lua)
    dispatcher:<name>  any Dispatcher action, e.g. dispatcher:show_search
    app:<package>      open an Android app, e.g. app:com.google.android.apps.bard
    event:<Name>       send a UI event

Teaching ("learn"): pick what it should do, then say your word three times; what the
recogniser actually wrote each time is saved as the word's spellings, so even a word in a
language the model does not know (an Italian "per carità" heard as "پر کاریتا") works.

The pure part (normalize, match, learn) has no UI dependencies and is tested by
tools/corridor/voicecommands_test.lua.
]]

local VoiceCommands = {}

VoiceCommands.LEARN_REPEATS = 3

VoiceCommands.BUILTINS = {
    { id = "builtin:dictation", title = "Writing on / off" },
    { id = "builtin:clear", title = "Clear the screen" },
    { id = "builtin:enter", title = "Enter / send" },
    { id = "builtin:cancel", title = "Forget the last line" },
    { id = "builtin:learn", title = "Teach a new voice button" },
    { id = "builtin:up", title = "Scroll the lyrics up" },
    { id = "builtin:down", title = "Scroll the lyrics down" },
    { id = "builtin:qui", title = "The rest is a command for QUI" },
}

---------------------------------------------------------------- text

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Arabic letters and marks that speech-to-text mixes into Persian
local FOLD = {
    ["ي"] = "ی", ["ى"] = "ی", ["ك"] = "ک", ["ة"] = "ه", ["ۀ"] = "ه",
    ["أ"] = "ا", ["إ"] = "ا", ["آ"] = "ا", ["ؤ"] = "و", ["ئ"] = "ی",
}
local ACCENTS = {
    { "à", "a" }, { "á", "a" }, { "â", "a" }, { "ä", "a" }, { "è", "e" }, { "é", "e" }, { "ê", "e" },
    { "ë", "e" }, { "ì", "i" }, { "í", "i" }, { "î", "i" }, { "ï", "i" }, { "ò", "o" }, { "ó", "o" },
    { "ô", "o" }, { "ö", "o" }, { "ù", "u" }, { "ú", "u" }, { "û", "u" }, { "ü", "u" },
}
local PUNCT = { "،", "؛", "؟", "«", "»", "…" }
local MARKS = { "ً", "ٌ", "ٍ", "َ", "ُ", "ِ", "ّ", "ْ", "ٰ", "ـ", "\u{200C}", "\u{200F}", "\u{200E}" }

--- Lowercase, fold Arabic forms to Persian, strip vowel marks, accents and punctuation.
function VoiceCommands.normalize(s)
    s = trim(s):lower()
    for _i, m in ipairs(MARKS) do s = s:gsub(m, "") end
    for a, b in pairs(FOLD) do s = s:gsub(a, b) end
    -- multi-byte letters are replaced one by one (a [...] class would cut them into bytes)
    for _i, pair in ipairs(ACCENTS) do s = s:gsub(pair[1], pair[2]) end
    for _i, p in ipairs(PUNCT) do s = s:gsub(p, " ") end
    s = s:gsub("[%.,;:!%?\"'%(%)%[%]%-]", " ")
    s = s:gsub("%s+", " ")
    return trim(s)
end

local function words(s)
    local out = {}
    for w in s:gmatch("%S+") do out[#out + 1] = w end
    return out
end

local function isLatin(s) return s:match("^[%a%d ]+$") ~= nil end

--- Does `heard` (normalized words) start with spelling `say`? Returns the number of words used.
local function startsWith(heard, say, prefix)
    local sw = words(VoiceCommands.normalize(say))
    if #sw == 0 or #sw > #heard then return nil end
    for i = 1, #sw - 1 do
        if heard[i] ~= sw[i] then return nil end
    end
    local last, h = sw[#sw], heard[#sw]
    if h == last then return #sw end
    -- "jar" also matches "jarred"/"jared" (Latin only: Persian roots would collide, e.g. جرأت)
    if prefix and isLatin(last) and #last >= 3 and h:sub(1, #last) == last then return #sw end
    return nil
end

---------------------------------------------------------------- matching

--- Finds the voice button an utterance starts with.
-- Returns cmd, rest (the words after it, as said) or nil. Longest spelling wins.
function VoiceCommands.match(commands, utterance)
    local norm = VoiceCommands.normalize(utterance)
    if norm == "" then return nil end
    local heard = words(norm)
    local best, best_n
    for _i, cmd in ipairs(commands or {}) do
        if cmd.enabled ~= false and cmd["do"] then
            for _j, say in ipairs(cmd.say or {}) do
                local n = startsWith(heard, say, cmd.prefix ~= false)
                if n and (not best_n or n > best_n) then best, best_n = cmd, n end
            end
        end
    end
    if not best then return nil end
    local rest = table.concat(heard, " ", best_n + 1)
    return best, rest
end

---------------------------------------------------------------- learning

--- Starts teaching: `action` is a "do" string; the next LEARN_REPEATS utterances are the word.
function VoiceCommands.startLearning(st, action, title)
    st.learning = { action = action, title = title, heard = {} }
    return st.learning
end

--- Feeds one utterance to an active lesson. Returns "more", "done" (with the new command) or nil.
function VoiceCommands.learnStep(st, commands, utterance)
    local l = st.learning
    if not l then return nil end
    local norm = VoiceCommands.normalize(utterance)
    if norm ~= "" then
        local seen = false
        for _i, h in ipairs(l.heard) do if h == norm then seen = true end end
        l.count = (l.count or 0) + 1
        if not seen then l.heard[#l.heard + 1] = norm end
    end
    if (l.count or 0) < VoiceCommands.LEARN_REPEATS then return "more" end
    st.learning = nil
    -- the same action again: add the spellings to it
    for _i, cmd in ipairs(commands) do
        if cmd["do"] == l.action then
            for _j, h in ipairs(l.heard) do
                local dup = false
                for _k, s in ipairs(cmd.say) do if VoiceCommands.normalize(s) == h then dup = true end end
                if not dup then cmd.say[#cmd.say + 1] = h end
            end
            return "done", cmd
        end
    end
    local cmd = { say = l.heard, ["do"] = l.action, title = l.title, prefix = true, confirm = false }
    commands[#commands + 1] = cmd
    return "done", cmd
end

---------------------------------------------------------------- storage

function VoiceCommands.path(q_root)
    return (q_root or "/sdcard/Q") .. "/voice/commands.json"
end

local function jsonString(s)
    return '"' .. tostring(s):gsub('[%z\1-\31"\\]', function(c)
        local m = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\t'] = '\\t' }
        return m[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

function VoiceCommands.encode(commands)
    local out = { "[" }
    for i, c in ipairs(commands) do
        local says = {}
        for _j, s in ipairs(c.say or {}) do says[#says + 1] = jsonString(s) end
        out[#out + 1] = string.format('  {"say": [%s], "do": %s, "title": %s, "prefix": %s, "confirm": %s}%s',
            table.concat(says, ", "), jsonString(c["do"]), jsonString(c.title or ""),
            tostring(c.prefix ~= false), tostring(c.confirm == true), i < #commands and "," or "")
    end
    out[#out + 1] = "]"
    return table.concat(out, "\n") .. "\n"
end

--- Decodes commands.json using the fork's JSON parser (apps/kos/jsonpretty).
function VoiceCommands.decode(text, JsonPretty)
    local out = {}
    local root = JsonPretty and JsonPretty.parse(text or "")
    if not root or root.kind ~= "array" then return out end
    for _i, node in ipairs(root.items or {}) do
        if node.kind == "object" then
            local c = { say = {} }
            for _j, e in ipairs(node.entries) do
                local v = e.value
                if e.key == "say" and v.kind == "array" then
                    for _k, sv in ipairs(v.items or {}) do
                        if sv.kind == "string" then c.say[#c.say + 1] = sv.value end
                    end
                elseif e.key == "say" and v.kind == "string" then
                    c.say[1] = v.value
                elseif v.kind == "string" then
                    c[e.key] = v.value
                elseif v.kind == "boolean" then
                    c[e.key] = v.value
                end
            end
            if c["do"] and #c.say > 0 then out[#out + 1] = c end
        end
    end
    return out
end

-- Nothing is bound until you choose: the file starts with only the way to teach new buttons.
VoiceCommands.DEFAULTS = {
    { say = { "learn voice button", "یاد بگیر" }, ["do"] = "builtin:learn", title = "Teach a new voice button", prefix = false },
}

function VoiceCommands.load(q_root)
    local f = io.open(VoiceCommands.path(q_root), "rb")
    if not f then
        local copy = {}
        for i, c in ipairs(VoiceCommands.DEFAULTS) do
            local say = {}
            for j, w in ipairs(c.say) do say[j] = w end
            copy[i] = { say = say, ["do"] = c["do"], title = c.title, prefix = c.prefix }
        end
        return copy
    end
    local text = f:read("*a")
    f:close()
    local ok, JsonPretty = pcall(require, "apps/kos/jsonpretty")
    if not ok then
        local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
        JsonPretty = ok2 and jp2 or nil
    end
    return VoiceCommands.decode(text, JsonPretty)
end

function VoiceCommands.save(commands, q_root)
    local path = VoiceCommands.path(q_root)
    require("util").makePath((path:gsub("/[^/]*$", "")))
    local f = io.open(path .. ".tmp", "wb")
    if not f then return false end
    f:write(VoiceCommands.encode(commands))
    f:close()
    return os.rename(path .. ".tmp", path)
end

---------------------------------------------------------------- runtime (KOReader)

VoiceCommands.state = { dictation = true }

local function android()
    local ok, a = pcall(require, "android")
    if ok and type(a) == "table" and a.app and a.jni and a.app.activity then return a end
end

--- Calls MainActivity.<method>(String) -> int, or () -> String when arg is nil.
local function jniString(method, arg)
    local a = android()
    if not a then return nil end
    return a.jni:context(a.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, a.app.activity.clazz)
        local sig = arg and "(Ljava/lang/String;)I" or "()Ljava/lang/String;"
        local mid = env[0].GetMethodID(env, cls, method, sig)
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        if arg then
            local js = env[0].NewStringUTF(env, arg)
            local r = env[0].CallIntMethod(env, a.app.activity.clazz, mid, js)
            env[0].DeleteLocalRef(env, js)
            return tonumber(r)
        end
        local js = env[0].CallObjectMethod(env, a.app.activity.clazz, mid)
        if js == nil then return nil end
        local s = jni:to_string(js)
        env[0].DeleteLocalRef(env, js)
        return s
    end)
end

VoiceCommands.jniString = jniString

--- Installed apps: { {label=, package=}, ... } (empty off Android).
function VoiceCommands.listApps()
    local out = {}
    local s = jniString("listLaunchableApps")
    for line in tostring(s or ""):gmatch("[^\n]+") do
        local label, pkg = line:match("^(.-)\t(.+)$")
        if pkg then out[#out + 1] = { label = label, package = pkg } end
    end
    return out
end

function VoiceCommands.openApp(pkg)
    return require("apps/kos/androidapps").open(pkg)
end

local function notify(text)
    local UIManager = require("ui/uimanager")
    local Notification = require("ui/widget/notification")
    UIManager:show(Notification:new{ text = text })
end

--- Runs a command's "do". `hooks` are the VoiceLyrics actions (clear, enter, cancel).
function VoiceCommands.run(cmd, rest, hooks)
    return require("apps/kos/executor").run(cmd["do"] or "", VoiceCommands.act, cmd, rest, hooks)
end

function VoiceCommands.act(cmd, rest, hooks)
    local what = cmd["do"] or ""
    local kind, arg = what:match("^(%w+):(.+)$")
    hooks = hooks or {}
    if kind == "builtin" then
        if arg == "dictation" then
            VoiceCommands.state.dictation = not VoiceCommands.state.dictation
            notify(VoiceCommands.state.dictation and "✎ Writing on" or "✎ Writing off")
        elseif arg == "learn" then
            VoiceCommands.showTeach()
        elseif arg == "qui" then
            local UIManager = require("ui/uimanager")
            UIManager:broadcastEvent(require("ui/event"):new("QuiSentence", rest))
        elseif hooks[arg] then
            hooks[arg](rest)
        end
    elseif kind == "dispatcher" then
        local Dispatcher = require("dispatcher")
        Dispatcher:execute({ [arg] = true })
    elseif kind == "app" then
        if not VoiceCommands.openApp(arg) then notify("Could not open " .. arg) end
    elseif kind == "event" then
        local UIManager = require("ui/uimanager")
        local Event = require("ui/event")
        UIManager:sendEvent(Event:new(arg))
    end
end

--- Called by VoiceLyrics for every finished sentence. Returns true when it was a command
-- (or a lesson step), so it is not written.
function VoiceCommands.handle(utterance, hooks, q_root)
    local st = VoiceCommands.state
    st.commands = st.commands or VoiceCommands.load(q_root)
    if st.learning then
        local r, cmd = VoiceCommands.learnStep(st, st.commands, utterance)
        if r == "more" then
            notify(string.format("Again (%d/%d)", st.learning.count, VoiceCommands.LEARN_REPEATS))
        elseif r == "done" then
            VoiceCommands.save(st.commands, q_root)
            notify("Voice button saved: " .. table.concat(cmd.say, " / "))
        end
        return true
    end
    local cmd, rest = VoiceCommands.match(st.commands, utterance)
    if not cmd then
        -- the words also go to the trigger stream (apps/kos/triggers.lua): spoken sequences and
        -- private word codes from Q/triggers.json. Only when there is at least one voice trigger.
        local ok_t, Triggers = pcall(require, "apps/kos/triggers")
        if ok_t then
            local stream = Triggers.stream(q_root)
            for _, t in ipairs(stream.triggers) do
                if t.modality == "voice" then
                    local fired
                    Triggers.adapters.voice(function(m, s, tm)
                        fired = stream:emit(m, s, tm) or fired
                    end, VoiceCommands.normalize).feedWords(utterance, os.time())
                    return fired ~= nil
                end
            end
        end
        return false
    end
    if cmd.confirm then
        local UIManager = require("ui/uimanager")
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = (cmd.title or cmd["do"]) .. "?",
            ok_callback = function() VoiceCommands.run(cmd, rest, hooks) end,
        })
    else
        VoiceCommands.run(cmd, rest, hooks)
    end
    return true
end

--- Lets you pick what a new voice button does, then listens for the word three times.
function VoiceCommands.showTeach()
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function choose(action, title)
        UIManager:close(dialog)
        VoiceCommands.startLearning(VoiceCommands.state, action, title)
        notify(string.format("Say your word for “%s” (%d times)", title, VoiceCommands.LEARN_REPEATS))
    end
    local buttons = {}
    for _i, b in ipairs(VoiceCommands.BUILTINS) do
        buttons[#buttons + 1] = { { text = b.title, callback = function() choose(b.id, b.title) end } }
    end
    buttons[#buttons + 1] = { { text = "Open an app…", callback = function()
        UIManager:close(dialog)
        VoiceCommands.showAppPicker(choose)
    end } }
    buttons[#buttons + 1] = { { text = "A Q action…", callback = function()
        UIManager:close(dialog)
        VoiceCommands.showActionPicker(choose)
    end } }
    dialog = ButtonDialog:new{ title = "New voice button: what should it do?", buttons = buttons }
    UIManager:show(dialog)
end

function VoiceCommands.showAppPicker(choose)
    local UIManager = require("ui/uimanager")
    local Menu = require("ui/widget/menu")
    local items, menu = {}, nil
    for _i, app in ipairs(VoiceCommands.listApps()) do
        items[#items + 1] = { text = app.label, mandatory = app.package, callback = function()
            UIManager:close(menu)
            choose("app:" .. app.package, "Open " .. app.label)
        end }
    end
    menu = Menu:new{ title = "Open which app?", item_table = items, covers_fullscreen = true, is_borderless = true }
    UIManager:show(menu)
end

function VoiceCommands.showActionPicker(choose)
    local UIManager = require("ui/uimanager")
    local Menu = require("ui/widget/menu")
    local Dispatcher = require("dispatcher")
    Dispatcher:init()
    local items, menu = {}, nil
    for name, def in pairs(Dispatcher.settingsList or {}) do
        if def.category == "none" and def.title then
            items[#items + 1] = { text = def.title, callback = function()
                UIManager:close(menu)
                choose("dispatcher:" .. name, def.title)
            end }
        end
    end
    table.sort(items, function(a, b) return a.text < b.text end)
    menu = Menu:new{ title = "Run which action?", item_table = items, covers_fullscreen = true, is_borderless = true }
    UIManager:show(menu)
end

--- The list of your voice buttons (forget one by tapping it).
function VoiceCommands.showList(q_root)
    local UIManager = require("ui/uimanager")
    local Menu = require("ui/widget/menu")
    local ConfirmBox = require("ui/widget/confirmbox")
    local st = VoiceCommands.state
    st.commands = st.commands or VoiceCommands.load(q_root)
    local menu
    local items = { { text = "+ Teach a new voice button", callback = function()
        UIManager:close(menu); VoiceCommands.showTeach()
    end } }
    for i, c in ipairs(st.commands) do
        items[#items + 1] = { text = table.concat(c.say, " / "), mandatory = c.title or c["do"], callback = function()
            UIManager:show(ConfirmBox:new{
                text = "Forget the voice button “" .. table.concat(c.say, " / ") .. "”?",
                ok_text = "Forget",
                ok_callback = function()
                    table.remove(st.commands, i)
                    VoiceCommands.save(st.commands, q_root)
                    UIManager:close(menu)
                    VoiceCommands.showList(q_root)
                end,
            })
        end }
    end
    menu = Menu:new{ title = "Voice buttons", item_table = items, covers_fullscreen = true, is_borderless = true }
    UIManager:show(menu)
end

return VoiceCommands
