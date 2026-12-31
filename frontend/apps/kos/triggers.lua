-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Triggers: one layer for every way you can tell the phone to do something.

A trigger is { modality, pattern, do }:
    modality  where the symbols come from: "voice", "camera", "motion", "wifi", "touch", … (any name)
    pattern   a sequence of symbols, e.g. { "blink", "blink", "blink" }, "blink×3",
              "tap long tap", or a number in any base: { base = 3000, code = 4242, len = 2 }
    do        what to run; the same kinds as voice buttons (builtin:…, dispatcher:…, app:…, event:…)

Adapters turn a sensor into symbols and push them into one stream with Triggers.emit(modality,
symbol). A symbol is a string ("blink", "shake", a spoken word) or a number (a digit of a code
in base N: 3 blinks, a morse-like code in base 10 or 20, or 3000 different gestures/sounds).
Symbols of one modality that come closer together than `gap` seconds (default 1.2) form a
sequence; a pause ends it. When a sequence equals a pattern the trigger runs; if a longer
pattern could still follow (blink×1 vs blink×3) it waits for the pause first.
So a private "language" of commands that only you know is just a set of patterns, always on.

Stored in Q/triggers.json:
    [ { "modality": "camera", "pattern": "blink×3", "do": "dispatcher:show_search" },
      { "modality": "motion", "pattern": "shake shake", "do": "builtin:dictation" },
      { "modality": "voice",  "pattern": "ta ti ta", "do": "app:org.example" },
      { "modality": "camera", "base": 20, "code": 137, "len": 2, "do": "event:Home" } ]
Voice buttons (Q/voice/commands.json, apps/kos/voicecommands.lua) keep working: they are the
voice adapter's single-sentence form; their words also reach this stream, so spoken sequences work.

Adapters (interfaces only, no sensors here; see doc/corridor/triggers.md):
    Triggers.adapters.camera.feedEye(open, t)   -> emits "blink" for a short close/open
    Triggers.adapters.motion.feedAccel(g, t)    -> emits "shake" above a threshold
    Triggers.adapters.voice.feedWords(text, t)  -> emits each normalized word
Pure parts (parsePattern, toDigits, fromDigits, Stream) are tested by tools/corridor/triggers_test.lua.
]]

local Triggers = {}

Triggers.DEFAULT_GAP = 1.2

---------------------------------------------------------------- patterns

--- Digits of n in base `base`, most significant first, padded to len.
function Triggers.toDigits(n, base, len)
    assert(base and base >= 2, "base must be >= 2")
    n = math.floor(n or 0)
    local out = {}
    repeat
        table.insert(out, 1, n % base)
        n = math.floor(n / base)
    until n == 0
    while len and #out < len do table.insert(out, 1, 0) end
    return out
end

function Triggers.fromDigits(digits, base)
    local n = 0
    for _, d in ipairs(digits) do n = n * base + d end
    return n
end

--- Turns any pattern form into a list of symbols.
-- "blink×3" / "blink*3" / "blink x3" / "blink ×3" repeat; words separated by spaces; tables are copied;
-- { base=, code=, len= } becomes digits.
function Triggers.parsePattern(p)
    if type(p) == "table" then
        if p.base and p.code then return Triggers.toDigits(p.code, p.base, p.len) end
        local out = {}
        for i, s in ipairs(p) do out[i] = s end
        return out
    end
    local out = {}
    for tok in tostring(p or ""):gmatch("%S+") do
        local sym, n = tok:match("^(.-)×(%d+)$")
        if not sym then sym, n = tok:match("^(.-)%*(%d+)$") end
        if sym and sym ~= "" then
            for _ = 1, tonumber(n) do out[#out + 1] = sym end
        elseif not (tok:match("^x%d+$") or tok:match("^×%d+$")) then
            out[#out + 1] = tonumber(tok) or tok
        else
            -- " x3" after a word: repeat the previous symbol
            local times = tonumber(tok:match("%d+$"))
            local prev = out[#out]
            if prev ~= nil then for _ = 2, times do out[#out + 1] = prev end end
        end
    end
    return out
end

local function sameSeq(a, b, n)
    n = n or #b
    if #a < n then return false end
    for i = 1, n do if a[i] ~= b[i] then return false end end
    return true
end

--- Normalizes a trigger table: pattern list, gap, modality.
function Triggers.compile(t)
    local pattern = t.pattern
    if t.base and t.code then pattern = { base = t.base, code = t.code, len = t.len } end
    return {
        modality = t.modality or "voice",
        seq = Triggers.parsePattern(pattern),
        gap = tonumber(t.gap) or Triggers.DEFAULT_GAP,
        ["do"] = t["do"],
        title = t.title,
        source = t,
    }
end

---------------------------------------------------------------- the stream

--- A symbol stream with sequence matching. `run(trigger, seq)` is called when one fires.
local Stream = {}
Stream.__index = Stream
Triggers.Stream = Stream

function Stream.new(triggers, run)
    local s = setmetatable({ triggers = {}, run = run, buf = {}, last = {}, pending = {} }, Stream)
    for _, t in ipairs(triggers or {}) do s.triggers[#s.triggers + 1] = Triggers.compile(t) end
    return s
end

local function gapFor(self, modality)
    local g = Triggers.DEFAULT_GAP
    for _, t in ipairs(self.triggers) do
        if t.modality == modality and t.gap > g then g = t.gap end
    end
    return g
end

-- exact match, and whether some longer pattern of this modality starts with seq
local function lookup(self, modality, seq)
    local exact, longer
    for _, t in ipairs(self.triggers) do
        if t.modality == modality and #t.seq > 0 then
            if #t.seq == #seq and sameSeq(seq, t.seq) then exact = exact or t
            elseif #t.seq > #seq and sameSeq(t.seq, seq, #seq) then longer = true end
        end
    end
    return exact, longer
end

local function fire(self, modality, t)
    local seq = self.buf[modality]
    self.buf[modality] = {}
    self.pending[modality] = nil
    if self.run then self.run(t, seq) end
    return t
end

--- One symbol from an adapter at time t (seconds). Returns the trigger that fired, if any.
function Stream:emit(modality, symbol, t)
    t = t or os.time()
    local fired = self:tick(t, modality) -- a pause before this symbol ends the previous sequence
    local buf = self.buf[modality] or {}
    buf[#buf + 1] = symbol
    self.buf[modality] = buf
    self.last[modality] = t
    local exact, longer = lookup(self, modality, buf)
    if exact and not longer then return fire(self, modality, exact) end
    self.pending[modality] = exact -- may fire after the pause
    if not exact and not longer then
        -- no pattern starts like this: drop the oldest symbols until one could
        while #buf > 0 do
            table.remove(buf, 1)
            local e, l = lookup(self, modality, buf)
            if e and not l then return fire(self, modality, e) end
            if e or l then self.pending[modality] = e; break end
        end
    end
    return fired
end

--- Call now and then (or before each emit): a sequence whose pause is over runs its pending
-- trigger or is forgotten. Only `only` modality when given.
function Stream:tick(now, only)
    local fired
    for modality, last in pairs(self.last) do
        if (only == nil or only == modality) and now - last > gapFor(self, modality) then
            if self.pending[modality] then fired = fire(self, modality, self.pending[modality])
            else self.buf[modality] = {} end
            self.last[modality] = nil
        end
    end
    return fired
end

---------------------------------------------------------------- adapters (interfaces)

Triggers.adapters = {}

--- Camera: feed eye open/closed states (from any face/eye detector); a close shorter than
-- `max_blink` seconds then open again emits "blink". Longer closes emit "eyes_closed".
function Triggers.adapters.camera(emit, opts)
    opts = opts or {}
    local max_blink = opts.max_blink or 0.4
    local closed_at
    return {
        modality = "camera",
        feedEye = function(open, t)
            if not open and not closed_at then closed_at = t
            elseif open and closed_at then
                local d = t - closed_at
                closed_at = nil
                emit("camera", d <= max_blink and "blink" or "eyes_closed", t)
            end
        end,
    }
end

--- Motion: feed acceleration magnitude in g (gravity removed); above `threshold` emits "shake",
-- at most once per `debounce` seconds.
function Triggers.adapters.motion(emit, opts)
    opts = opts or {}
    local threshold, debounce, last = opts.threshold or 1.6, opts.debounce or 0.35, -math.huge
    return {
        modality = "motion",
        feedAccel = function(g, t)
            if g >= threshold and t - last >= debounce then
                last = t
                emit("motion", "shake", t)
            end
        end,
    }
end

--- Voice: each word of a finished sentence (normalized like voice buttons) is one symbol.
function Triggers.adapters.voice(emit, normalize)
    normalize = normalize or function(s) return s:lower() end
    return {
        modality = "voice",
        feedWords = function(text, t)
            for w in normalize(text or ""):gmatch("%S+") do emit("voice", w, t) end
        end,
    }
end

---------------------------------------------------------------- storage + runtime

function Triggers.path(q_root)
    return (q_root or "/sdcard/Q") .. "/triggers.json"
end

--- Reads Q/triggers.json (an array of trigger objects). Missing file: no triggers.
function Triggers.load(q_root, JsonPretty)
    local f = io.open(Triggers.path(q_root), "rb")
    if not f then return {} end
    local text = f:read("*a")
    f:close()
    if not JsonPretty then
        local ok, jp = pcall(require, "apps/kos/jsonpretty")
        JsonPretty = ok and jp or nil
    end
    local root = JsonPretty and JsonPretty.parse(text)
    local out = {}
    if not root or root.kind ~= "array" then return out end
    for _, node in ipairs(root.items or {}) do
        if node.kind == "object" then
            local t = {}
            for _, e in ipairs(node.entries) do
                local v = e.value
                if v.kind == "array" then
                    local list = {}
                    for _, it in ipairs(v.items or {}) do list[#list + 1] = it.value end
                    t[e.key] = list
                else
                    t[e.key] = v.value
                end
            end
            if t["do"] and (t.pattern or t.code) then out[#out + 1] = t end
        end
    end
    return out
end

--- The running stream (KOReader): triggers from Q/triggers.json, run like voice buttons.
function Triggers.stream(q_root)
    if Triggers._stream then return Triggers._stream end
    local list = Triggers.load(q_root)
    Triggers._stream = Stream.new(list, function(t)
        local ok, VC = pcall(require, "apps/kos/voicecommands")
        if ok then VC.run({ ["do"] = t["do"], title = t.title }, "", {}) end
    end)
    return Triggers._stream
end

--- What adapters call: Triggers.emit("camera", "blink").
function Triggers.emit(modality, symbol, t)
    return require("apps/kos/executor").input(modality, symbol, nil, nil, function()
        return Triggers.stream():emit(modality, symbol, t)
    end)
end

--- Runs triggers whose pause is over (call from any periodic loop; cheap when nothing waits).
function Triggers.tick(now)
    if Triggers._stream then return Triggers._stream:tick(now or os.time()) end
end

--- Forget the loaded triggers (after editing Q/triggers.json).
function Triggers.reload() Triggers._stream = nil end

return Triggers
