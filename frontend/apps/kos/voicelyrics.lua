-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
VoiceLyrics: Spotify-lyrics-style background live transcription & voice-command
typing/pasting engine for UniOS.

Pure core (zero UI deps, unit-tested on desktop Lua):
  * Parses natural spoken commands (English & Persian):
      "type <text>" / "تایپ کن <text>" -> types <text> into the active input box
      "type this" / "type it"          -> types the active spoken lyric line
      "paste" / "پیست کن" / "بچسبان"    -> pastes clipboard (or last lyric) into input box
      "send it" / "submit" / "بفرست"    -> triggers enter/submit on active input box
      "clear lyrics" / "پاک کن"         -> clears the background lyrics stack
      any other phrase                  -> streams onto the Spotify-lyrics backdrop
  * Maintains a rolling visible lyrics window (faded past lines + bold active focal
    line + subtle interim line) styled with Material Institutional Gray contrast.
  * Append-only Q/voice/transcript.jsonl feed so Termux STT, Colab Whisper, or any
    entangled Q device streams transcriptions directly onto the background canvas.
]]

local VoiceLyrics = {}

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function jsonEscape(s)
    s = tostring(s or "")
    local map = {
        ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b',
        ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
    }
    return '"' .. s:gsub('[%z\1-\31"\\]', function(c)
        return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

---------------------------------------------------------------- pure state & command parser

function VoiceLyrics.newState()
    return {
        lines = {},          -- array of { text = "...", ts = "...", role = "lyric" }
        interim = nil,       -- live partial hypothesis string or nil
        listening = false,
        last_action = nil,
        file_offset = 0,     -- byte offset for tailing Q/voice/transcript.jsonl
    }
end

-- Shared singleton state across OverviewScreen and VoiceWave strip
VoiceLyrics.state = VoiceLyrics.newState()

--- Parses a spoken utterance into an executable voice command or a Spotify-lyric line.
function VoiceLyrics.parseCommand(utterance)
    local raw = trim(utterance)
    if raw == "" then return { action = "noop", text = "" } end
    local low = raw:lower()

    -- 1. Clear commands
    if low == "clear lyrics" or low == "clear transcript" or low == "clear screen"
            or raw == "پاک کن" or raw == "متن را پاک کن" then
        return { action = "clear", text = "" }
    end

    -- 2. Enter / submit commands
    if low == "send it" or low == "press enter" or low == "submit" or low == "hit enter"
            or raw == "بفرست" or raw == "ارسال کن" then
        return { action = "enter", text = "" }
    end

    -- 3. Paste commands (English & Persian)
    if low == "paste" or low == "paste it" or low == "paste this" or low == "paste that"
            or low == "paste for me" or raw == "پیست کن" or raw == "بچسبان" or raw == "پیست" then
        return { action = "paste", text = nil }
    end
    local paste_payload = raw:match("^[Pp][Aa][Ss][Tt][Ee][%s:,]+(.+)$")
    if paste_payload and trim(paste_payload) ~= "" then
        return { action = "paste_text", text = trim(paste_payload) }
    end

    -- 4. Type commands (English & Persian)
    if low == "type it" or low == "type this" or low == "type that" or low == "type for me"
            or raw == "تایپ کن" or raw == "این را تایپ کن" or raw == "اینو تایپ کن" then
        return { action = "type_last", text = nil }
    end
    local type_en = raw:match("^[Tt][Yy][Pp][Ee][%s:,]+(.+)$")
    if type_en and trim(type_en) ~= "" then
        local t = trim(type_en)
        local tl = t:lower()
        if tl == "it" or tl == "this" or tl == "that" or tl == "for me" then
            return { action = "type_last", text = nil }
        end
        return { action = "type", text = t }
    end
    local type_fa = raw:match("^تایپ کن[%s:,]+(.+)$")
    if type_fa and trim(type_fa) ~= "" then
        return { action = "type", text = trim(type_fa) }
    end

    -- 5. Default: stream as Spotify-style background lyric line
    return { action = "lyric", text = raw }
end

VoiceLyrics.KEEP = 10000 -- sentences to scroll back to, some weeks of talking in about 2 MB

--- Appends a spoken line into the rolling Spotify-lyrics history (the last VoiceLyrics.KEEP).
function VoiceLyrics.pushLine(st, text, ts)
    st = st or VoiceLyrics.state
    text = trim(text)
    if text == "" then return st end
    st.lines[#st.lines + 1] = { text = text, ts = ts or os.date("!%Y-%m-%dT%H:%M:%SZ") }
    while #st.lines > VoiceLyrics.KEEP do
        table.remove(st.lines, 1)
    end
    st.interim = nil
    return st
end

--- Returns the most recent spoken lyric line (or nil if empty).
function VoiceLyrics.lastLyric(st)
    st = st or VoiceLyrics.state
    local n = #st.lines
    if n == 0 then return nil end
    return st.lines[n].text
end

--- Builds the Spotify-lyrics focal window for rendering on the background canvas:
-- past lines fade gently by distance (opacity 0.55 -> 0.25), active line glows at 1.0,
-- optional live interim line sits below at 0.65.
function VoiceLyrics.visibleLines(st, max_past)
    st = st or VoiceLyrics.state
    max_past = max_past or 3
    local n = #st.lines
    local out = {}
    if n > 0 then
        local first = math.max(1, n - max_past)
        for i = first, n do
            local dist = n - i
            local is_active = (dist == 0)
            local weight = is_active and 1.0 or math.max(0.24, 0.58 - (dist - 1) * 0.16)
            out[#out + 1] = {
                text = st.lines[i].text,
                role = is_active and "active" or "past",
                distance = dist,
                weight = weight,
            }
        end
    end
    if st.interim and trim(st.interim) ~= "" then
        out[#out + 1] = {
            text = trim(st.interim),
            role = "interim",
            distance = 1,
            weight = 0.62,
        }
    end
    return out
end

--- Formats one append-only JSONL transcript line for Q/voice/transcript.jsonl.
function VoiceLyrics.formatJsonlLine(text, source, ts)
    return string.format(
        '{"ts":%s,"source":%s,"text":%s}',
        jsonEscape(ts or os.date("!%Y-%m-%dT%H:%M:%SZ")),
        jsonEscape(source or "mic"),
        jsonEscape(text or "")
    )
end

--- Parses JSONL or plain-text transcript chunk into an array of utterance strings.
function VoiceLyrics.parseChunk(chunk)
    if type(chunk) ~= "string" or chunk == "" then return {} end
    local ok_jp, JsonPretty = pcall(require, "apps/kos/jsonpretty")
    if not ok_jp then
        local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
        if ok2 then JsonPretty = jp2 end
    end
    local out = {}
    for line in (chunk .. "\n"):gmatch("(.-)\n") do
        local t = trim(line)
        if t ~= "" then
            if t:sub(1, 1) == "{" and JsonPretty then
                local node = JsonPretty.parse(t)
                if node and node.kind == "object" then
                    for _i, e in ipairs(node.entries) do
                        if e.key == "text" and e.value and e.value.kind == "string" and trim(e.value.value) ~= "" then
                            out[#out + 1] = trim(e.value.value)
                            break
                        end
                    end
                end
            else
                out[#out + 1] = t
            end
        end
    end
    return out
end

--- The same lines with their times: { text, start, ts, words = { { word, from, to }, … } }, times in clock ms.
function VoiceLyrics.parseRecords(chunk)
    local out = {}
    for line in (chunk .. "\n"):gmatch("(.-)\n") do
        local text = VoiceLyrics.parseChunk(line)[1]
        if text then
            local ok, r = pcall(function() return require("json").decode(line) end)
            r = ok and type(r) == "table" and r or {}
            out[#out + 1] = { text = text, start = r.start, ts = r.ts, raw = type(r.raw) == "string" and r.raw or nil, words = type(r.words) == "table" and r.words or nil }
        end
    end
    return out
end

---------------------------------------------------------------- runtime (KOReader UI)

local function findFocusedInput()
    local UIManager = require("ui/uimanager")
    local stack = UIManager._window_stack or {}
    for i = #stack, 1, -1 do
        local w = stack[i] and stack[i].widget
        if w and not w.toast then
            -- InputDialog's own `input` is its text, a string: look at each, not only the first that is set
            for _i, key in ipairs({ "input", "_input_widget", "input_widget" }) do
                local inp = w[key]
                if type(inp) == "table" and type(inp.addChars) == "function" then return inp, w end
            end
        end
    end
    return nil, nil
end

VoiceLyrics.focusedInput = findFocusedInput -- also for characters drawn with the thumb (apps/kos/thumbinput.lua)

local function injectText(text)
    if not text or text == "" then return false end
    local inp, owner = findFocusedInput()
    if inp then
        pcall(inp.addChars, inp, text)
        if owner and owner.scheduleSearch then pcall(owner.scheduleSearch, owner) end
        local UIManager = require("ui/uimanager")
        UIManager:setDirty(owner or inp, "ui")
        return true
    end
    -- No input open: stage into clipboard so user can paste anywhere
    local Device = require("device")
    if Device:hasClipboard() then
        pcall(Device.input.setClipboardText, text)
    end
    return false
end
VoiceLyrics.inject = function(text) return injectText(text) end -- for apps/kos/voicecompose.lua

local function refreshOverviewIfVisible()
    local lw = package.loaded["apps/kos/listenwindow"] -- the lyrics window, when it was opened
    if lw and lw.isOpen() then pcall(lw.refresh) end
    local UIManager = require("ui/uimanager")
    local stack = UIManager._window_stack or {}
    for i = #stack, 1, -1 do
        local w = stack[i] and stack[i].widget
        if w and w.name == "overview_screen" and w.layout then
            pcall(w.layout, w)
            UIManager:setDirty(w, "ui")
            return
        end
    end
end

--- Processes an incoming spoken utterance: updates Spotify-lyrics backdrop and executes
-- any "type ..." or "paste" / "clear" / "send" voice command immediately.
-- `raw`: what was heard before it was tidied ("up up up" is tidied to "up").
function VoiceLyrics.ingest(utterance, st, raw)
    st = st or VoiceLyrics.state
    local lw = package.loaded["apps/kos/listenwindow"]
    local function scroll(text)
        if not (lw and lw.hear(text)) then return nil end
        st.last_action = "scroll"
        return { action = "scroll", text = "" }
    end
    -- your own voice buttons first (Q/voice/commands.json); they are run, not written
    local ok_vc, VoiceCommands = pcall(require, "apps/kos/voicecommands")
    if ok_vc and VoiceCommands then
        local hooks = {
            up = function(rest) scroll("up " .. (rest or "")) end,
            down = function(rest) scroll("down " .. (rest or "")) end,
            clear = function() VoiceLyrics.ingest("clear lyrics", st) end,
            enter = function() VoiceLyrics.ingest("send it", st) end,
            cancel = function()
                table.remove(st.lines)
                refreshOverviewIfVisible()
            end,
        }
        local ok_h, handled = pcall(VoiceCommands.handle, utterance, hooks, VoiceLyrics.q_root)
        if ok_h and handled then
            st.last_action = "command"
            return { action = "command", text = utterance }
        end
        local scrolled = scroll(raw or utterance) -- also while writing is off
        if scrolled then return scrolled end
        if not VoiceCommands.state.dictation then
            return { action = "noop", text = "" } -- writing is off: only commands are heard
        end
    end
    local cmd = VoiceLyrics.parseCommand(utterance)
    if cmd.action == "noop" then return cmd end

    if cmd.action == "clear" then
        st.lines = {}
        st.interim = nil
        st.last_action = "cleared"
        refreshOverviewIfVisible()
        return cmd
    end

    if cmd.action == "lyric" then
        VoiceLyrics.pushLine(st, cmd.text)
        st.last_action = "lyric"
        -- (no longer copied to the clipboard: with always-on speech to text that would
        -- overwrite whatever you copied every few seconds; "paste"/"type it" use lastLyric)
        refreshOverviewIfVisible()
        return cmd
    end

    if cmd.action == "type" or cmd.action == "type_last" then
        local payload = (cmd.action == "type") and cmd.text or VoiceLyrics.lastLyric(st)
        if payload and payload ~= "" then
            VoiceLyrics.pushLine(st, "⌨ " .. payload)
            injectText(payload)
            st.last_action = "typed"
        end
        refreshOverviewIfVisible()
        return cmd
    end

    if cmd.action == "paste" or cmd.action == "paste_text" then
        local ok_d, Device = pcall(require, "device")
        local payload = cmd.text
        if not payload or payload == "" then
            if ok_d and Device and Device:hasClipboard() then
                local ok_c, clip = pcall(Device.input.getClipboardText)
                if ok_c and type(clip) == "string" and trim(clip) ~= "" then
                    payload = clip
                end
            end
            if not payload or payload == "" then
                payload = VoiceLyrics.lastLyric(st)
            end
        elseif ok_d and Device and Device:hasClipboard() then
            pcall(Device.input.setClipboardText, payload)
        end
        if payload and payload ~= "" then
            VoiceLyrics.pushLine(st, "📋 " .. payload)
            injectText(payload)
            st.last_action = "pasted"
        end
        refreshOverviewIfVisible()
        return cmd
    end

    if cmd.action == "enter" then
        local inp, owner = findFocusedInput()
        if inp and type(inp.enter_callback) == "function" then
            pcall(inp.enter_callback)
        elseif owner and type(owner.openFirstResult) == "function" then
            pcall(owner.openFirstResult, owner)
        end
        st.last_action = "enter"
        return cmd
    end

    return cmd
end

--- Tails new bytes appended to Q/voice/transcript.jsonl and ingests each line cleanly.
function VoiceLyrics.pollFeed(q_root, st)
    st = st or VoiceLyrics.state
    local path = (q_root or "/sdcard/Q") .. "/voice/transcript.jsonl"
    local f = io.open(path, "rb")
    if not f then return 0 end
    local size = f:seek("end") or 0
    if not st.feed_started then
        -- start at the end: what was said before KOReader started is history, not new commands
        st.feed_started = true
        st.file_offset = size
        f:close()
        return 0
    end
    if size < (st.file_offset or 0) then
        st.file_offset = 0 -- file rotated/truncated
    end
    if size == (st.file_offset or 0) then
        f:close()
        return 0
    end
    f:seek("set", st.file_offset or 0)
    local chunk = f:read("*a") or ""
    f:close()
    st.file_offset = size
    local lines = VoiceLyrics.parseChunk(chunk)
    local records = VoiceLyrics.parseRecords(chunk)
    local ok_p, Pointing = pcall(require, "apps/kos/pointing")
    -- the same sentences also join the one active state (Live state app, apps/kos/livestate.lua)
    local ok_ls, LiveState = pcall(require, "apps/kos/livestate")
    for i, line in ipairs(lines) do
        local lw = package.loaded["apps/kos/listenwindow"]
        local raw = records[i] and records[i].text == line and records[i].raw or nil
        local order = lw and lw.isOpen() and lw.order(raw or line) -- "up": not something said
        if ok_ls and not order and (not G_reader_settings or G_reader_settings:nilOrTrue("kos_live_state")) then
            pcall(LiveState.said, line, q_root)
        end
        -- "from here", "up to here" and a comment on what lies between are not written anywhere else
        if ok_p and records[i] and records[i].text == line then
            local ok_h, rest = pcall(Pointing.heard, records[i])
            if ok_h then line = rest else require("logger").warn("VoiceLyrics:", rest) end
        end
        if line then VoiceLyrics.ingest(line, st, raw) end
    end
    return #lines
end

--- Reads the words being spoken right now (Q/voice/partial.txt, written by the launcher's
-- SpeechEngine) into st.interim. Returns true when it changed.
function VoiceLyrics.pollPartial(q_root, st)
    st = st or VoiceLyrics.state
    local f = io.open((q_root or "/sdcard/Q") .. "/voice/partial.txt", "rb")
    local text = ""
    if f then text = trim(f:read("*a") or ""); f:close() end
    local new = (text ~= "") and text or nil
    if new == st.interim then return false end
    st.interim = new
    refreshOverviewIfVisible()
    return true
end

--- Triggers one-shot Termux speech-to-text capture on Android (appends to Q/voice/transcript.jsonl).
function VoiceLyrics.triggerAndroidDictation(q_root)
    local root = q_root or "/sdcard/Q"
    local cmd = string.format(
        "am startservice --user 0 -n com.termux/.app.RunCommandService -a com.termux.RUN_COMMAND "
        .. "--es com.termux.RUN_COMMAND_PATH '/data/data/com.termux/files/usr/bin/bash' "
        .. "--esa com.termux.RUN_COMMAND_ARGUMENTS '-c,mkdir -p %s/voice && t=$(termux-speech-to-text 2>/dev/null) && [ -n \"$t\" ] && printf \"%%s\\n\" \"$t\" >> %s/voice/transcript.jsonl' "
        .. "--ez com.termux.RUN_COMMAND_BACKGROUND true >/dev/null 2>&1 &",
        root, root
    )
    os.execute(cmd)
end

return VoiceLyrics
