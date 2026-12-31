-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Voice messages like Telegram's (masih 2026-12-26: "we need to take voice, record it like Telegram and show it").
Hold the microphone, speak, let go: the note is kept with its waveform, its length and what was said in it.
Slide left while holding to throw it away; slide up to keep recording without holding (■ ends it).

    VoiceNotes.list(q_root)          the notes, oldest first: { path, wav, ms, wave = {0..31 x 64}, at, text, lang }
    VoiceNotes.parse(json_text)      pure: one note's .json
    VoiceNotes.duration(ms)          pure: "0:07", "12:03"
    VoiceNotes.gesture(kind, dx, dy, state, px_per_mm)  pure: what a touch on the microphone does
    VoiceNotes.start() / progress() / stop() / cancel()  the recorder (Android: voice/VoiceNote.kt)

Files (written by the launcher): Q/voice/notes/YYYY-MM-DD/HHMMSS.wav + .json. Played with apps/kos/sound.lua.
The window is plugins/voicenotes.koplugin. Tested by tools/corridor/voicenotes_test.lua.
]]

local VoiceNotes = {
    CANCEL_MM = 18,  -- slide this far left while holding: thrown away
    LOCK_MM = 14,    -- slide this far up: keeps recording without holding
    BARS = 64,
}

---------------------------------------------------------------- pure

local function unescape(s)
    return (s:gsub("\\u(%x%x%x%x)", function(h)
        local c = tonumber(h, 16)
        if c < 0x80 then return string.char(c) end
        if c < 0x800 then return string.char(0xC0 + math.floor(c / 64), 0x80 + c % 64) end
        return string.char(0xE0 + math.floor(c / 4096), 0x80 + math.floor(c / 64) % 64, 0x80 + c % 64)
    end):gsub("\\(.)", { n = "\n", t = "\t", r = "", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }))
end

local function str(json, key)
    if json:match('"' .. key .. '"%s*:%s*""') then return "" end
    local s = json:match('"' .. key .. '"%s*:%s*"(.-[^\\])"')
    if type(s) ~= "string" then return nil end
    return unescape(s)
end

--- pure: one note's .json -> { ms, wave, at, text, lang }; nil when it is not a note
function VoiceNotes.parse(json)
    if type(json) ~= "string" then return nil end
    local ms = tonumber(json:match('"ms"%s*:%s*(%d+)'))
    if not ms then return nil end
    local wave = {}
    local list = json:match('"wave"%s*:%s*%[([%d,%s]*)%]') or ""
    for n in list:gmatch("%d+") do wave[#wave + 1] = math.min(31, tonumber(n)) end
    return { ms = ms, wave = wave, at = str(json, "at"), text = str(json, "text"), lang = str(json, "lang") }
end

--- pure: "m:ss" (or "h:mm:ss" from an hour)
function VoiceNotes.duration(ms)
    local s = math.floor((ms or 0) / 1000 + 0.5)
    if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s / 60) % 60, s % 60) end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

--- pure: what a touch on the microphone does. kind = KOReader gesture ("touch", "pan", "hold_pan", "tap",
-- "pan_release", "hold_release", "swipe"); dx, dy = how far the finger went from where it came down;
-- state = "idle" | "holding" | "locked". Returns the action ("start", "cancel", "keep", "lock", nil) and the new state.
function VoiceNotes.gesture(kind, dx, dy, state, px_per_mm)
    px_per_mm = px_per_mm or 6.3
    dx, dy = dx or 0, dy or 0
    if state == "idle" then
        if kind == "touch" then return "start", "holding" end
        return nil, "idle"
    end
    if state == "locked" then
        if kind == "tap" or kind == "touch" then return "keep", "idle" end -- ■
        return nil, "locked"
    end
    -- holding
    if kind == "pan" or kind == "hold_pan" then
        if dx <= -VoiceNotes.CANCEL_MM * px_per_mm then return "cancel", "idle" end
        if dy <= -VoiceNotes.LOCK_MM * px_per_mm then return "lock", "locked" end
        return nil, "holding"
    end
    if kind == "tap" then return "lock", "locked" end -- a short tap: Telegram says "hold to record"; here it records until ■
    if kind == "pan_release" or kind == "hold_release" or kind == "swipe" then
        if dx <= -VoiceNotes.CANCEL_MM * px_per_mm then return "cancel", "idle" end
        return "keep", "idle"
    end
    return nil, "holding"
end

---------------------------------------------------------------- files

function VoiceNotes.root(q_root)
    return (q_root or require("apps/kos/qfractal").here()) .. "/voice/notes"
end

function VoiceNotes.list(q_root)
    local lfs = require("libs/libkoreader-lfs")
    local root = VoiceNotes.root(q_root)
    local out = {}
    if lfs.attributes(root, "mode") ~= "directory" then return out end
    local days = {}
    for d in lfs.dir(root) do if d:match("^%d%d%d%d%-%d%d%-%d%d$") then days[#days + 1] = d end end
    table.sort(days)
    for _, d in ipairs(days) do
        local names = {}
        for f in lfs.dir(root .. "/" .. d) do if f:match("^%d+%.json$") then names[#names + 1] = f end end
        table.sort(names)
        for _, f in ipairs(names) do
            local path = root .. "/" .. d .. "/" .. f
            local h = io.open(path, "rb")
            local note = h and VoiceNotes.parse(h:read("*a"))
            if h then h:close() end
            if note then
                note.path = path
                note.wav = path:gsub("%.json$", ".wav")
                note.day = d
                out[#out + 1] = note
            end
        end
    end
    return out
end

---------------------------------------------------------------- the recorder (Android)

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

local function callString(method)
    return call(method, "()Ljava/lang/String;", function(env, me, id, jni)
        local s = env[0].CallObjectMethod(env, me, id)
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) return nil end
        if s == nil then return nil end
        local out = jni:to_string(s)
        env[0].DeleteLocalRef(env, s)
        return out
    end)
end

--- Replaceable for tests and the desktop: { start = fn() -> int, progress = fn() -> string, stop = fn() -> path, cancel = fn() }
VoiceNotes._device = nil

--- pure: which notes fit on the screen. heights[i] = height of note i (oldest first), room = free height,
-- skip = how many of the newest notes are scrolled away below. Returns first, last (last - first + 1 notes,
-- newest at the bottom; none: first > last) and the skip actually used (never past the oldest page).
-- n = number of notes (default #heights; give it when heights is filled lazily, LuaJIT has no __len on tables).
function VoiceNotes.page(heights, room, skip, n)
    n = n or #heights
    skip = math.max(0, math.min(skip or 0, n - 1))
    local last, used, first = n - skip, 0, n - skip + 1
    for i = last, 1, -1 do
        if used + heights[i] > room and i < last then break end
        used = used + heights[i]
        first = i
    end
    if first == 1 and skip > 0 then -- at the oldest end: fill the screen rather than leave it half empty
        while last < n and used + heights[last + 1] <= room do last = last + 1 used = used + heights[last] end
        skip = n - last
    end
    return first, last, skip
end

--- pure: the skip after a swipe. older = true shows the notes above the first one shown.
function VoiceNotes.scroll(n, first, last, skip, older)
    if older then return math.min(n - 1, skip + math.max(1, last - first)) end
    return math.max(0, skip - math.max(1, last - first))
end

--- 2 recording, 1 asking for the microphone, -1 refused, 0 busy, nil: this launcher can't (older APK or desktop)
function VoiceNotes.start()
    if VoiceNotes._device then return VoiceNotes._device.start() end
    return call("voiceNoteStart", "()I", function(env, me, id) return tonumber(env[0].CallIntMethod(env, me, id)) end)
end

--- ms, level (0..31) while recording; nil otherwise
function VoiceNotes.progress()
    local s = VoiceNotes._device and VoiceNotes._device.progress() or callString("voiceNoteProgress")
    local ms, level = (s or ""):match("^(%d+) (%d+)$")
    if not ms then return nil end
    return tonumber(ms), tonumber(level)
end

--- the kept .wav, or nil when it was too short
function VoiceNotes.stop()
    local s = VoiceNotes._device and VoiceNotes._device.stop() or callString("voiceNoteStop")
    if s == nil or s == "" then return nil end
    return s
end

function VoiceNotes.cancel()
    if VoiceNotes._device then return VoiceNotes._device.cancel() end
    call("voiceNoteCancel", "()V", function(env, me, id) env[0].CallVoidMethod(env, me, id) end)
end

return VoiceNotes
