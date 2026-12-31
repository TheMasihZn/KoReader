-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
WordFeed: each word finished on a keyboard, with the line a finger would glide along its keys (masih 2026-12-29: every
typed word appears in the Characters program, drawn as the stroke of a finger gliding over the keys, as in swipe
typing). The keyboards only announce; the Characters program (thread "Build the drawn thumb input") listens and draws.

    local id = WordFeed.subscribe(function(entry) ... end)   -- WordFeed.unsubscribe(id)
    entry = {
        word   = "salam",          -- as written (after a picked suggestion: the picked word)
        lang   = "fa",             -- first two letters of the layout
        layout = "fa_IR",
        source = "uniOS" | "phone",
        swiped = true/false,       -- the word came from a swipe (else from taps or a suggestion)
        at     = 1767000000,       -- os.time()
        aspect = 2.6,              -- width / height of the box of the letter keys (to draw without distortion)
        keys   = { s = {x, y}, ... },        -- centre of each letter key of the layer in use, 0..1 in that box
        path   = { {x, y}, {x, y}, ... },    -- the word's letters in order, 0..1 in that box; a doubled letter
                                              -- appears twice at the same point
    }

Nothing is kept on disk and nothing comes from password, number, no-suggestion or private fields, the terminal or
code (monospace) fields: the keyboards only call WordFeed.emit where they learn words. A word from the phone keyboard
arrives through WordFeed.fromPhone (same entry, source "phone"), taken when the launcher wakes Lua (WordFeed.wake from
apps/kos/androidbars.lua), which it does after each word and when UniOS comes to the front.
]]
local WordFeed = {}

local listeners, next_id, count = {}, 0, 0

---------------------------------------------------------------- the launcher (phone keyboard's words)

local function call(method, sig, use)
    local ok, android = pcall(require, "android")
    if not (ok and android and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env, me = jni.env, android.app.activity.clazz
        local class = env[0].GetObjectClass(env, me)
        local id = env[0].GetMethodID(env, class, method, sig)
        env[0].DeleteLocalRef(env, class)
        if id == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        return use(env, me, id, jni)
    end)
end

--- Replaceable for tests: { listen = fn(on), take = fn() -> string }
WordFeed._device = nil

local function listen(on)
    if WordFeed._device then return WordFeed._device.listen(on) end
    pcall(call, "wordFeedListen", "(I)V", function(env, me, id)
        env[0].CallVoidMethod(env, me, id, on and 1 or 0)
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
    end)
end

local function take()
    if WordFeed._device then return WordFeed._device.take() end
    local ok, s = pcall(call, "wordFeedTake", "()Ljava/lang/String;", function(env, me, id, jni)
        local js = env[0].CallObjectMethod(env, me, id)
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) return nil end
        if js == nil then return nil end
        local out = jni:to_string(js)
        env[0].DeleteLocalRef(env, js)
        return out
    end)
    return ok and s or nil
end

--- Takes the phone keyboard's words and hands them to the listeners; true when any came.
function WordFeed.poll()
    local s = take()
    if not s or s == "" then return false end
    for line in s:gmatch("[^\n]+") do WordFeed.fromPhone(line) end
    return true
end

--- The launcher woke Lua (after each phone word, and when UniOS comes to the front): androidbars.lua calls this.
-- No timer: nothing runs while no word comes.
function WordFeed.wake()
    if count > 0 then WordFeed.poll() end
end

--- Starts listening; the phone keyboard's words are only kept while someone listens.
function WordFeed.subscribe(fn)
    next_id = next_id + 1
    listeners[next_id] = fn
    count = count + 1
    if count == 1 then listen(true) WordFeed.poll() end
    return next_id
end

function WordFeed.unsubscribe(id)
    if listeners[id] == nil then return end
    listeners[id] = nil
    count = count - 1
    if count == 0 then listen(false) end
end

function WordFeed.emit(entry)
    if not entry or not entry.word or entry.word == "" then return end
    for _, fn in pairs(listeners) do pcall(fn, entry) end
end

---------------------------------------------------------------- pure

local function chars(s)
    local out = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end

--- keys = char -> {x, y, w} in screen pixels (centres). Returns normalised keys, the box's aspect, and the word's path.
-- Letters without a key on this layer (digits, a letter of another script) are left out of the path.
function WordFeed.shape(word, keys, lower)
    lower = lower or string.lower
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, k in pairs(keys) do
        local half = (k.w or 0) / 2
        x0, x1 = math.min(x0, k.x - half), math.max(x1, k.x + half)
        y0, y1 = math.min(y0, k.y - half), math.max(y1, k.y + half)
    end
    if x0 == math.huge then return {}, 1, {} end
    local w, h = math.max(1, x1 - x0), math.max(1, y1 - y0)
    local norm = {}
    for c, k in pairs(keys) do
        norm[c] = { math.floor((k.x - x0) / w * 1000 + 0.5) / 1000, math.floor((k.y - y0) / h * 1000 + 0.5) / 1000 }
    end
    local path = {}
    for _, c in ipairs(chars(word)) do
        local p = norm[lower(c)] or norm[c]
        if p then path[#path + 1] = { p[1], p[2] } end
    end
    return norm, math.floor(w / h * 1000 + 0.5) / 1000, path
end

---------------------------------------------------------------- the phone keyboard

--- An entry from the phone keyboard, as the line it sends: word<TAB>layout<TAB>swiped(0/1)<TAB>aspect<TAB>keys
-- where keys = c:x,y;c:x,y;... (0..1). The path is made here from the keys.
function WordFeed.parsePhone(line)
    local word, layout, swiped, aspect, keystr = tostring(line or ""):match("^([^\t]+)\t([^\t]*)\t([01])\t([%d%.]+)\t(.*)$")
    if not word then return nil end
    local keys = {}
    for c, x, y in keystr:gmatch("([^;:]+):([%d%.]+),([%d%.]+)") do keys[c] = { tonumber(x), tonumber(y) } end
    local path = {}
    for _, c in ipairs(chars(word)) do
        local p = keys[c] or keys[c:lower()]
        if p then path[#path + 1] = { p[1], p[2] } end
    end
    return { word = word, layout = layout, lang = layout:sub(1, 2), source = "phone", swiped = swiped == "1",
        aspect = tonumber(aspect), keys = keys, path = path, at = os.time() }
end

function WordFeed.fromPhone(line)
    local e = WordFeed.parsePhone(line)
    if e then WordFeed.emit(e) end
    return e
end

return WordFeed
