-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
SwipeType: swipe typing and word suggestions for UniOS's own keyboard, sharing what it learns
with the phone keyboard (IntellijCommunityAndroid keyboard/ime: SwipeDecoder, WordModel).

Same algorithm and the same files as the phone keyboard, so a word learnt in one is known in
the other:

    base words   assets/keyboard/words/<lang>.tsv in the APK (MainActivity.keyboardWordsFile),
                 else Q/keyboard/words-<lang>.tsv
    learnt       Q/keyboard/words-<lang>.events, append only, one change per line:
                     +<TAB>word              written and left alone: gains USE
                     -<TAB>wrong<TAB>right   a suggestion corrected: wrong loses FIX_LOSS, right gains FIX_GAIN
    settings     Q/keyboard/settings.json  {"learn_from_speech": false}
                 true: the words in Q/voice/transcript.jsonl also count (off by default: it holds
                 other people's speech too). They are counted when the words load, never saved.

Pure parts (decode, Model) are tested by tools/corridor/swipetype_test.lua.
]]

local SwipeType = {}

SwipeType.SAMPLES = 32
SwipeType.USE, SwipeType.FIX_LOSS, SwipeType.FIX_GAIN = 1.0, 3.0, 2.0
SwipeType.LANGS = { en = true, fa = true, de = true, it = true }

local function baseWeight(count) return math.log(1 + count) * 2 end
SwipeType.baseWeight = baseWeight

---------------------------------------------------------------- utf8 helpers

local function chars(s)
    local out = {}
    for c in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end
SwipeType.chars = chars

local LOWER = {}
for c = 65, 90 do LOWER[string.char(c)] = string.char(c + 32) end
for up, low in ("ÄäÖöÜüÀàÈèÉéÌìÒòÙù"):gmatch("([\194-\244][\128-\191]*)([\194-\244][\128-\191]*)") do LOWER[up] = low end
local function lower(c) return LOWER[c] or c end
SwipeType.lower = lower

local NOT_LETTER = {}
for c in ("،؛؟«»٫٬۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩…—–“”‘’€£§°·×÷"):gmatch("[\194-\244][\128-\191]*") do NOT_LETTER[c] = true end
--- Is this one character a letter (for words)?
function SwipeType.isLetter(c)
    if not c or c == "" then return false end
    if #c == 1 then return c:match("^%a$") ~= nil or c == "'" end
    if c == "\u{200C}" then return true end -- ZWNJ inside Persian words
    return not NOT_LETTER[c]
end

---------------------------------------------------------------- the word model

local Model = {}
Model.__index = Model
SwipeType.Model = Model

function Model.new(events_path)
    return setmetatable({ weight = {}, by_first = {}, events = events_path }, Model)
end

function Model:add(word, w)
    if not word or word == "" then return end
    local had = self.weight[word]
    self.weight[word] = (had or 0) + w
    if not had then
        local first = lower(chars(word)[1])
        local list = self.by_first[first]
        if not list then list = {}; self.by_first[first] = list end
        list[#list + 1] = word
    end
end

--- "word<TAB>count" lines; # comments skipped.
function Model:loadBaseText(text)
    for line in tostring(text):gmatch("[^\n]+") do
        if line:sub(1, 1) ~= "#" then
            local w, c = line:match("^([^\t]+)\t(%d+)")
            if w then self:add(w, baseWeight(tonumber(c))) end
        end
    end
end

function Model:apply(line)
    local op, a, b = line:match("^([%+%-])\t([^\t\n]+)\t?([^\t\n]*)")
    if op == "+" then
        self:add(a, SwipeType.USE)
    elseif op == "-" and b ~= "" then
        if self.weight[a] then self.weight[a] = math.max(0, self.weight[a] - SwipeType.FIX_LOSS) end
        self:add(b, SwipeType.FIX_GAIN)
    end
end

function Model:loadEventsText(text)
    for line in tostring(text):gmatch("[^\n]+") do self:apply(line) end
end

function Model:record(line)
    self:apply(line)
    if self.events then
        local f = io.open(self.events, "ab")
        if f then f:write(line, "\n"); f:close() end
    end
end

--- The word was written and not corrected.
function Model:used(word)
    if word and word:match("%S") and not word:find("\t") then self:record("+\t" .. word) end
end

--- The suggestion `wrong` was replaced by `right`.
function Model:corrected(wrong, right)
    if wrong ~= right and right and right:match("%S") and not (wrong .. right):find("\t") then
        self:record("-\t" .. wrong .. "\t" .. right)
    end
end

function Model:weightOf(word) return self.weight[word] or 0 end

--- Completions of a typed prefix, best first.
function Model:complete(prefix, n)
    n = n or 3
    if not prefix or prefix == "" then return {} end
    local pc = chars(prefix)
    local lp = {}
    for i, c in ipairs(pc) do lp[i] = lower(c) end
    lp = table.concat(lp)
    local out = {}
    for _, w in ipairs(self.by_first[lower(pc[1])] or {}) do
        if #w > #prefix then
            local wc = chars(w)
            local head = {}
            for i = 1, #pc do head[i] = lower(wc[i] or "") end
            if table.concat(head) == lp then out[#out + 1] = w end
        end
    end
    table.sort(out, function(a, b) return self.weight[a] > self.weight[b] end)
    local top = {}
    for i = 1, math.min(n, #out) do top[i] = out[i] end
    return top
end

--- Counts the words of finished sentences in a transcript.jsonl text (learning from speech).
function Model:learnFromTranscript(text)
    for line in tostring(text):gmatch("[^\n]+") do
        local t = line:match('"text"%s*:%s*"(.-)"%s*[,}]')
        if t then
            for w in t:gmatch("[^%s%p،؛؟«»]+") do
                if self.weight[w] then self.weight[w] = self.weight[w] + SwipeType.USE end
            end
        end
    end
end

---------------------------------------------------------------- the decoder

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function pathLength(p)
    local s = 0
    for i = 2, #p do s = s + dist(p[i], p[i - 1]) end
    return s
end
SwipeType.pathLength = pathLength

local function resample(p, n)
    n = n or SwipeType.SAMPLES
    local total = pathLength(p)
    local out = { { x = p[1].x, y = p[1].y } }
    if total == 0 then
        for _ = 2, n do out[#out + 1] = { x = p[1].x, y = p[1].y } end
        return out
    end
    local step = total / (n - 1)
    local acc, i, prev = 0, 2, p[1]
    while i <= #p and #out < n do
        local cur = p[i]
        local d = dist(prev, cur)
        if acc + d >= step and d > 0 then
            local t = (step - acc) / d
            local q = { x = prev.x + t * (cur.x - prev.x), y = prev.y + t * (cur.y - prev.y) }
            out[#out + 1] = q
            prev, acc = q, 0
        else
            acc = acc + d
            prev = cur
            i = i + 1
        end
    end
    while #out < n do out[#out + 1] = { x = p[#p].x, y = p[#p].y } end
    return out
end

local function unitOf(keys)
    local s, n = 0, 0
    for _, k in pairs(keys) do s = s + k.w; n = n + 1 end
    return n > 0 and s / n or 1
end

--- Is this movement long enough to be swipe typing rather than a key's own swipe?
function SwipeType.isSwipe(keys, path)
    return pathLength(path) > unitOf(keys) * 1.2
end

local function nearKeys(keys, p, radius)
    local out = {}
    for c, k in pairs(keys) do
        if dist(k, p) <= radius then out[#out + 1] = c end
    end
    return out
end

local function idealPath(keys, word)
    local pts = {}
    for _, c in ipairs(chars(word)) do
        if c ~= "\u{200C}" and c ~= "'" then
            local k = keys[lower(c)]
            if not k then return nil end
            local last = pts[#pts]
            if not last or last.x ~= k.x or last.y ~= k.y then pts[#pts + 1] = { x = k.x, y = k.y } end
        end
    end
    if #pts == 0 then return nil end
    if #pts == 1 then pts[2] = { x = pts[1].x, y = pts[1].y } end
    return pts
end

--- keys: char -> {x, y, w}; path: list of {x, y}; model: Model. Returns up to n words, best first.
function SwipeType.decode(keys, path, model, n)
    n = n or 3
    if #path < 2 then return {} end
    local unit = unitOf(keys)
    local firsts = nearKeys(keys, path[1], unit * 1.1)
    local lasts = {}
    for _, c in ipairs(nearKeys(keys, path[#path], unit * 1.1)) do lasts[c] = true end
    local shape = resample(path)
    local dense = resample(path, 96)
    local len = pathLength(path)
    local scored = {}
    for _, first in ipairs(firsts) do
        for _, word in ipairs(model.by_first[first] or {}) do
            local wc = chars(word)
            if lasts[lower(wc[#wc])] then
                local ideal = idealPath(keys, word)
                if ideal then
                    local il = pathLength(ideal)
                    if il <= len * 1.8 + unit and len <= il * 1.8 + 2 * unit then
                        local near = true
                        for _, c in ipairs(ideal) do
                            local ok = false
                            for _, q in ipairs(dense) do
                                if dist(q, c) <= unit * 0.9 then ok = true; break end
                            end
                            if not ok then near = false; break end
                        end
                        if near then
                            local r = resample(ideal)
                            local s = 0
                            for i = 1, #r do s = s + dist(shape[i], r[i]) end
                            local d = s / #r / unit
                            scored[#scored + 1] = { word = word, score = -d * d * 4 + math.log(1 + model:weightOf(word)) }
                        end
                    end
                end
            end
        end
    end
    table.sort(scored, function(a, b) return a.score > b.score end)
    local out, seen = {}, {}
    for _, c in ipairs(scored) do
        if not seen[c.word] then seen[c.word] = true; out[#out + 1] = c.word end
        if #out >= n then break end
    end
    return out
end

---------------------------------------------------------------- runtime (KOReader)

SwipeType.models = {}

local function qRoot()
    return require("apps/kos/qfractal").here()
end

local function readFile(path)
    local f = path and io.open(path, "rb")
    if not f then return nil end
    local t = f:read("*a")
    f:close()
    return t
end

--- MainActivity.<method>(String) -> String over JNI; nil off Android or in an older launcher.
local function jniStringString(method, arg)
    local ok, a = pcall(require, "android")
    if not (ok and type(a) == "table" and a.app and a.jni and a.app.activity) then return nil end
    return a.jni:context(a.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, a.app.activity.clazz)
        local mid = env[0].GetMethodID(env, cls, method, "(Ljava/lang/String;)Ljava/lang/String;")
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        local js = env[0].NewStringUTF(env, arg)
        local r = env[0].CallObjectMethod(env, a.app.activity.clazz, mid, js)
        env[0].DeleteLocalRef(env, js)
        if r == nil then return nil end
        local str = jni:to_string(r)
        env[0].DeleteLocalRef(env, r)
        return str
    end)
end

--- The base word list: from the APK (via the launcher), else Q/keyboard/words-<lang>.tsv.
local function baseText(lang)
    local p = jniStringString("keyboardWordsFile", lang)
    local t = p and p ~= "" and readFile(p) or nil
    return t or readFile(qRoot() .. "/keyboard/words-" .. lang .. ".tsv")
        or readFile("data/keyboard/words/" .. lang .. ".tsv")
end

function SwipeType.learnFromSpeech()
    local t = readFile(qRoot() .. "/keyboard/settings.json") or ""
    return t:match('"learn_from_speech"%s*:%s*true') ~= nil
end

--- Writes Q/keyboard/settings.json (read by this keyboard and the phone keyboard).
function SwipeType.setLearnFromSpeech(on)
    local path = qRoot() .. "/keyboard/settings.json"
    require("util").makePath(qRoot() .. "/keyboard")
    local f = io.open(path .. ".tmp", "wb")
    if not f then return false end
    f:write(string.format('{"learn_from_speech": %s}\n', on and "true" or "false"))
    f:close()
    os.rename(path .. ".tmp", path)
    SwipeType.models = {} -- reload with or without speech
    return true
end

--- The model for a language, loaded once (nil when there is no word list).
function SwipeType.model(lang)
    lang = tostring(lang or ""):sub(1, 2)
    if not SwipeType.LANGS[lang] then return nil end
    local m = SwipeType.models[lang]
    if m ~= nil then return m or nil end
    local base = baseText(lang)
    if not base then SwipeType.models[lang] = false; return nil end
    require("util").makePath(qRoot() .. "/keyboard")
    local events = qRoot() .. "/keyboard/words-" .. lang .. ".events"
    m = Model.new(events)
    m:loadBaseText(base)
    m:loadEventsText(readFile(events) or "")
    if SwipeType.learnFromSpeech() then
        local t = readFile(qRoot() .. "/voice/transcript.jsonl")
        if t then m:learnFromTranscript(t:sub(-2 * 1024 * 1024)) end
    end
    SwipeType.models[lang] = m
    return m
end

return SwipeType
