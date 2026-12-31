-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
VoiceCompose: the layer after the IPA stream. Masih says what he means; this writes it tidily into
the focused input ("Azar-Nava write"):

- it removes fillers, stutters and false starts, and may put his meaning in order;
- it keeps his terminology exactly: every term of Q/voice/glossary.tsv he used (his words, Arabic
  loanwords used in Persian like «واج», English and German terms, mixed scripts) must appear
  unchanged, or the suggestion is refused;
- when he quotes a reference (Q/refs/proverbs.tsv, examples.tsv, memes.tsv, songs.tsv), it is
  kept verbatim and tagged [ref:<kind>:<id>].
The cleaned text is a suggestion (tap to accept); the raw IPA and text are kept in
Q/voice/composed/<device>.jsonl either way.

Where the language model runs: a backend that announced itself in Q/.sync/backends/<id>.json
(the PC, running this same app in an Android emulator) gets the job through Q sync
(Q/.sync/jobs/<id>.json -> <id>.result.json); with no fresh backend, the local model on
127.0.0.1:8080 (localllm, OpenAI-compatible) is asked directly.
Pure parts (prompt, checks, reference matching, job files) are tested by
tools/corridor/voicecompose_test.lua.
]]

local QTsv = require("apps/kos/qtsv")

local VoiceCompose = {}

VoiceCompose.GLOSSARY_HEADER = { "term", "ipa", "language", "origin", "meaning", "note" }
VoiceCompose.REF_HEADER = { "id", "text", "ipa", "language", "meaning", "source", "tags", "added" }
VoiceCompose.REF_KINDS = { "proverbs", "examples", "memes", "songs" }
VoiceCompose.BACKEND_FRESH_S = 180
VoiceCompose.LOCAL_LLM = "http://127.0.0.1:8080/v1/chat/completions"

-- His own terms from his messages (2026-12-20); he adds more in the file itself.
VoiceCompose.SEED_TERMS = {
    { term = "واج", language = "fa", origin = "ar", meaning = "phoneme" },
    { term = "هجا", language = "fa", origin = "ar", meaning = "syllable" },
    { term = "IPA", language = "en", origin = "en", meaning = "International Phonetic Alphabet" },
    { term = "LLM", language = "en", origin = "en" },
    { term = "استریم", language = "fa", origin = "en", meaning = "stream" },
    { term = "اپند", language = "fa", origin = "en", meaning = "append" },
    { term = "اوورلپ", language = "fa", origin = "en", meaning = "overlap" },
    { term = "آوتسورس", language = "fa", origin = "en", meaning = "outsource" },
    { term = "بک اند", language = "fa", origin = "en", meaning = "backend" },
    { term = "امولاتور", language = "fa", origin = "en", meaning = "emulator" },
    { term = "اینپوت متد", language = "fa", origin = "en", meaning = "input method" },
    { term = "نورال نتورک", language = "fa", origin = "en", meaning = "neural network" },
    { term = "آرکیتکچر", language = "fa", origin = "en", meaning = "architecture" },
    { term = "ترمینولوژی", language = "fa", origin = "en", meaning = "terminology" },
    { term = "لاگ‌مل", language = "fa", origin = "en", meaning = "log-mel" },
}

function VoiceCompose.paths(q_root)
    q_root = q_root or "/sdcard/Q"
    local p = { glossary = q_root .. "/voice/glossary.tsv", refs = {} }
    for _, k in ipairs(VoiceCompose.REF_KINDS) do p.refs[k] = q_root .. "/refs/" .. k .. ".tsv" end
    return p
end

--- Creates missing files: the glossary with his seed terms, the reference files with headers only.
function VoiceCompose.seed(q_root)
    local p = VoiceCompose.paths(q_root)
    QTsv.mkdirs(q_root .. "/voice"); QTsv.mkdirs(q_root .. "/refs")
    if QTsv.ensure(p.glossary, VoiceCompose.GLOSSARY_HEADER) then
        for _, t in ipairs(VoiceCompose.SEED_TERMS) do QTsv.append(p.glossary, VoiceCompose.GLOSSARY_HEADER, t) end
    end
    for _, path in pairs(p.refs) do QTsv.ensure(path, VoiceCompose.REF_HEADER) end
end

function VoiceCompose.load(q_root)
    local p = VoiceCompose.paths(q_root)
    local glossary = QTsv.read(p.glossary)
    local refs = {}
    for kind, path in pairs(p.refs) do
        for _, r in ipairs((QTsv.read(path))) do r.kind = kind; refs[#refs + 1] = r end
    end
    -- Persian terms without an IPA get their vocalized record (apps/kos/vocalize.lua): letters + vowels
    local ok_v, Vocalize = pcall(require, "apps/kos/vocalize")
    if ok_v then
        local lex = Vocalize.load(q_root)
        for _, g in ipairs(glossary) do
            if (g.ipa or "") == "" and g.language == "fa" then
                local ok, rec = pcall(Vocalize.get, q_root, g.term, lex)
                if ok and rec then g.ipa, g.vocalized = rec.ipa, rec.vocalized end
            end
            if g.origin == "ar" then -- its Arabic root family (apps/kos/arabicroot.lua), e.g. واج → و-و-ج
                local ok_r, AR = pcall(require, "apps/kos/arabicroot")
                if ok_r then g.root = AR.hash(g.term) end
            end
        end
    end
    return glossary, refs
end

local function contains(hay, needle)
    return needle ~= nil and needle ~= "" and hay ~= nil and hay:find(needle, 1, true) ~= nil
end

--- Glossary terms he used in this utterance (found in the raw text, or by their IPA in the IPA).
function VoiceCompose.usedTerms(glossary, raw_text, ipa)
    local used = {}
    for _, g in ipairs(glossary) do
        if contains(raw_text, g.term) or contains(ipa, g.ipa) then used[#used + 1] = g.term end
    end
    return used
end

--- References he quoted (by text in the raw text, or by IPA in the IPA).
function VoiceCompose.matchRefs(refs, raw_text, ipa)
    local hits = {}
    for _, r in ipairs(refs) do
        if contains(raw_text, r.text) or contains(ipa, r.ipa) then hits[#hits + 1] = r end
    end
    return hits
end

--- The instruction for the language model (one string; the IPA and raw text follow it).
function VoiceCompose.prompt(ipa, raw_text, used_terms, ref_hits)
    local lines = {
        "You write what Masih means, as clean text for the field he is typing in.",
        "Input: what he said, as IPA phones (| short pause, ‖ he stopped) and, when available, a rough transcript.",
        "Decide the language(s) yourself; he mixes Persian, English, German and Italian, and Arabic words used in Persian.",
        "Remove fillers, stutters, repetitions and false starts. You may put his meaning in order.",
        "Keep his terminology exactly as he said it, in its own script. Never translate or replace these terms:",
    }
    if #used_terms > 0 then
        lines[#lines + 1] = "  " .. table.concat(used_terms, " | ")
    else
        lines[#lines + 1] = "  (none listed; still keep technical terms as he said them)"
    end
    if #ref_hits > 0 then
        lines[#lines + 1] = "He quoted these; keep each verbatim and add its tag right after it:"
        for _, r in ipairs(ref_hits) do
            lines[#lines + 1] = string.format("  %s  [ref:%s:%s]", r.text, r.kind, r.id)
        end
    end
    lines[#lines + 1] = "Answer with the clean text only."
    lines[#lines + 1] = ""
    lines[#lines + 1] = "IPA: " .. (ipa or "")
    if raw_text and raw_text ~= "" then lines[#lines + 1] = "Transcript: " .. raw_text end
    return table.concat(lines, "\n")
end

--- Checks a suggestion: every used term and every quoted reference must be in it unchanged.
-- Returns ok and the list of what is missing.
function VoiceCompose.check(text, used_terms, ref_hits)
    local missing = {}
    for _, t in ipairs(used_terms) do
        if not contains(text, t) then missing[#missing + 1] = t end
    end
    for _, r in ipairs(ref_hits or {}) do
        if not contains(text, r.text) then missing[#missing + 1] = r.text end
    end
    return #missing == 0, missing
end

---------------------------------------------------------------- backends and jobs (through Q sync)

local function jsonEscape(s)
    return (tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n"
        elseif c == "\t" then return "\\t" end
        return string.format("\\u%04x", c:byte())
    end))
end
VoiceCompose.jsonEscape = jsonEscape

local function jsonString(s, key)
    local v = s:match('"' .. key .. '"%s*:%s*"(.-[^\\])"') or s:match('"' .. key .. '"%s*:%s*""') and ""
    if not v then return nil end
    return (v:gsub("\\u(%x%x%x%x)", function(h)
        local cp = tonumber(h, 16)
        if cp < 0x80 then return string.char(cp) end
        if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
        return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end):gsub("\\(.)", function(c)
        if c == "n" then return "\n" elseif c == "t" then return "\t" end
        return c
    end))
end
VoiceCompose.jsonString = jsonString

--- The announcement a backend writes (and refreshes) in Q/.sync/backends/<id>.json.
function VoiceCompose.announcement(id, caps, now)
    return string.format('{"id":"%s","caps":["%s"],"ts":%d}', jsonEscape(id), table.concat(caps, '","'), now)
end

--- The freshest backend (announcement text list) offering `cap`, or nil.
function VoiceCompose.pickBackend(announcements, cap, now, fresh_s)
    local best, best_ts
    for _, text in ipairs(announcements) do
        local ts = tonumber(text:match('"ts"%s*:%s*(%d+)'))
        local caps = text:match('"caps"%s*:%s*%[(.-)%]') or ""
        if ts and now - ts <= (fresh_s or VoiceCompose.BACKEND_FRESH_S) and caps:find('"' .. cap .. '"', 1, true) then
            if not best_ts or ts > best_ts then best, best_ts = jsonString(text, "id"), ts end
        end
    end
    return best
end

--- A job file's content (the backend answers in <id>.result.json with {"id":..,"text":..}).
function VoiceCompose.jobJson(id, from, prompt, now)
    return string.format('{"id":"%s","from":"%s","kind":"compose","ts":%d,"prompt":"%s"}',
        jsonEscape(id), jsonEscape(from), now, jsonEscape(prompt))
end

--- OpenAI-compatible chat request body.
function VoiceCompose.chatBody(prompt)
    return '{"messages":[{"role":"user","content":"' .. jsonEscape(prompt) .. '"}],"temperature":0.2}'
end

--- The answer text of an OpenAI-compatible chat response.
function VoiceCompose.chatAnswer(body)
    return body and jsonString(body:match('"message"%s*:%s*(%b{})') or "", "content")
end

--- Asks the local model (blocking, short timeout). Returns the text or nil, err.
function VoiceCompose.askLocal(prompt, url)
    local ok_h, http = pcall(require, "socket.http")
    local ok_l, ltn12 = pcall(require, "ltn12")
    if not (ok_h and ok_l) then return nil, "no http" end
    http.TIMEOUT = 20
    local body = VoiceCompose.chatBody(prompt)
    local out = {}
    local _, code = http.request{
        url = url or VoiceCompose.LOCAL_LLM, method = "POST",
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#body) },
        source = ltn12.source.string(body), sink = ltn12.sink.table(out),
    }
    if code ~= 200 then return nil, "http " .. tostring(code) end
    return VoiceCompose.chatAnswer(table.concat(out))
end

local function readAll(path)
    local f = io.open(path, "rb"); if not f then return nil end
    local s = f:read("*a"); f:close(); return s
end

local function writeFile(path, text)
    local f = io.open(path, "wb"); if not f then return false end
    f:write(text); f:close(); return true
end

local function listDir(dir, pattern)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then ok, lfs = pcall(require, "lfs") end
    local out = {}
    if not ok then
        -- no lfs (plain Lua on a PC): ask the shell
        local cmd = package.config:sub(1, 1) == "\\" and ('dir /b "' .. dir:gsub("/", "\\") .. '" 2>nul')
            or ('ls -1 "' .. dir .. '" 2>/dev/null')
        local p = io.popen(cmd)
        if p then
            for name in p:lines() do if name:match(pattern) then out[#out + 1] = dir .. "/" .. name end end
            p:close()
        end
        return out
    end
    pcall(function()
        for name in lfs.dir(dir) do if name:match(pattern) then out[#out + 1] = dir .. "/" .. name end end
    end)
    return out
end

--- Backend side: answer every job that has no result yet with the local model. Returns how many.
function VoiceCompose.serveJobs(q_root, ask)
    ask = ask or VoiceCompose.askLocal
    local n = 0
    for _, path in ipairs(listDir(q_root .. "/.sync/jobs", "%.json$")) do
        if not path:match("%.result%.json$") then
            local result = path:gsub("%.json$", ".result.json")
            if not readAll(result) then
                local job = readAll(path) or ""
                local text = ask(jsonString(job, "prompt") or "")
                if text then
                    writeFile(result, string.format('{"id":"%s","text":"%s","ts":%d}',
                        jsonEscape(jsonString(job, "id") or ""), jsonEscape(text), os.time()))
                    n = n + 1
                end
            end
        end
    end
    return n
end

--- This device announces itself as a backend (call periodically on the PC's emulator).
function VoiceCompose.announce(q_root, id, caps)
    QTsv.mkdirs(q_root .. "/.sync/backends")
    return writeFile(q_root .. "/.sync/backends/" .. id .. ".json", VoiceCompose.announcement(id, caps, os.time()))
end

---------------------------------------------------------------- one utterance

--- Composes one utterance. Returns { text = suggestion or nil, raw = ..., ipa = ..., missing = {...},
-- via = "backend:<id>" | "local" | "queued:<id>" }.
function VoiceCompose.compose(q_root, ipa, raw_text, opts)
    opts = opts or {}
    VoiceCompose.seed(q_root)
    local glossary, refs = VoiceCompose.load(q_root)
    local used = VoiceCompose.usedTerms(glossary, raw_text, ipa)
    local hits = VoiceCompose.matchRefs(refs, raw_text, ipa)
    local prompt = VoiceCompose.prompt(ipa, raw_text, used, hits)
    local result = { raw = raw_text, ipa = ipa, used = used, refs = hits }

    local announcements = {}
    for _, p in ipairs(listDir(q_root .. "/.sync/backends", "%.json$")) do announcements[#announcements + 1] = readAll(p) or "" end
    local backend = not opts.local_only and VoiceCompose.pickBackend(announcements, "llm", os.time())
    local text
    if backend and backend ~= opts.self_id then
        local id = string.format("%s-%d-%04d", opts.self_id or "dev", os.time(), math.random(0, 9999))
        QTsv.mkdirs(q_root .. "/.sync/jobs")
        writeFile(q_root .. "/.sync/jobs/" .. id .. ".json", VoiceCompose.jobJson(id, opts.self_id or "", prompt, os.time()))
        result.via = "queued:" .. id
        result.job = id
    else
        text = (opts.ask or VoiceCompose.askLocal)(prompt)
        result.via = "local"
    end
    if text then
        local ok, missing = VoiceCompose.check(text, used, hits)
        result.missing = missing
        if ok then result.text = text end
    end
    return result
end

--- Keeps raw and clean side by side (Q/voice/composed/<device>.jsonl).
function VoiceCompose.record(q_root, device, r)
    -- every Persian word he said or accepted gets one record with its vowels (Q/voice/lexicon.tsv)
    local ok_v, Vocalize = pcall(require, "apps/kos/vocalize")
    if ok_v then pcall(Vocalize.recordText, q_root, (r.raw or "") .. " " .. (r.text or "")) end
    QTsv.mkdirs(q_root .. "/voice/composed")
    local f = io.open(q_root .. "/voice/composed/" .. (device or "device") .. ".jsonl", "ab")
    if not f then return end
    f:write(string.format('{"ts":%d,"ipa":"%s","raw":"%s","text":"%s","via":"%s","accepted":%s}\n',
        os.time(), jsonEscape(r.ipa or ""), jsonEscape(r.raw or ""), jsonEscape(r.text or ""),
        jsonEscape(r.via or ""), r.accepted and "true" or "false"))
    f:close()
end

---------------------------------------------------------------- KOReader UI

VoiceCompose.pending = {}   -- job id -> { raw, ipa } waiting for the backend's answer

local function deviceId()
    local ok, Speech = pcall(require, "apps/kos/speech")
    return (ok and Speech.deviceId and Speech.deviceId()) or "device"
end

--- Shows a suggestion; Accept writes it into the focused input (or the clipboard).
function VoiceCompose.suggest(q_root, r)
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    local ok_cb, ConfirmBox = pcall(require, "ui/widget/confirmbox")
    if not (ok_ui and ok_cb) then return end
    UIManager:show(ConfirmBox:new{
        text = r.text,
        ok_text = "Write it",
        cancel_text = "Keep raw",
        ok_callback = function()
            r.accepted = true
            local ok_vl, VL = pcall(require, "apps/kos/voicelyrics")
            if ok_vl and VL.inject then VL.inject(r.text) end
            VoiceCompose.record(q_root, deviceId(), r)
        end,
        cancel_callback = function() VoiceCompose.record(q_root, deviceId(), r) end,
    })
end

local function info(text)
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    local ok_im, InfoMessage = pcall(require, "ui/widget/infomessage")
    if ok_ui and ok_im then UIManager:show(InfoMessage:new{ text = text, timeout = 3 }) end
end

--- "Write what I meant": the last thing he said (IPA stream + latest transcript line), tidied.
function VoiceCompose.tidyLast(q_root)
    local ok_s, IpaStream = pcall(require, "apps/kos/ipastream")
    local ipa = ok_s and IpaStream.lastUtterance(IpaStream.state, true) or ""
    local ok_vl, VL = pcall(require, "apps/kos/voicelyrics")
    local raw = ok_vl and VL.lastLyric and VL.lastLyric() or ""
    if ipa == "" and (raw or "") == "" then info("Nothing heard yet."); return end
    local r = VoiceCompose.compose(q_root, ipa, raw, { self_id = deviceId() })
    if r.job then
        VoiceCompose.pending[r.job] = r
        info("Sent to the PC backend; the text comes back here.")
    elseif r.text then
        VoiceCompose.suggest(q_root, r)
    else
        VoiceCompose.record(q_root, deviceId(), r)
        info(#(r.missing or {}) > 0 and ("The tidy text dropped your terms (" .. table.concat(r.missing, ", ") .. "); kept raw.")
            or "No language model answered (local 127.0.0.1:8080 or a PC backend).")
    end
end

local last_backend_tick = 0

--- Call periodically (voice wave tick): answers from the backend, and serving jobs when this
-- device is a backend (setting "voice_backend", e.g. the PC's emulator).
function VoiceCompose.tick(q_root)
    for id, r in pairs(VoiceCompose.pending) do
        local text = readAll(q_root .. "/.sync/jobs/" .. id .. ".result.json")
        if text then
            VoiceCompose.pending[id] = nil
            r.text = jsonString(text, "text")
            local ok, missing = VoiceCompose.check(r.text or "", r.used or {}, r.refs or {})
            r.missing = missing
            if ok and r.text then VoiceCompose.suggest(q_root, r) else r.text = nil; VoiceCompose.record(q_root, deviceId(), r) end
        end
    end
    local s = rawget(_G, "G_reader_settings")
    if s and s:isTrue("voice_backend") and os.time() - last_backend_tick >= 30 then
        last_backend_tick = os.time()
        VoiceCompose.announce(q_root, deviceId(), { "llm", "ipa-heavy" })
        pcall(VoiceCompose.serveJobs, q_root)
    end
end

return VoiceCompose
