--[[--
LiveState: everything said is one append-only stream, and UniOS keeps ONE active state of it.

Later speech can be an instruction about earlier speech ("go back three words and run that", "برو ۳ کلمه قبل و با
سلام عوض کن"). The stream is never edited. Each sentence becomes a frame, and a frame holds only what changed:

    frame = { phi = n, kind = "add"|"replace"|"delete"|"run"|"undo"|"snapshot"|"note",
              at = 0-based word position, old = { words taken out }, new = { words put in }, say = "the sentence", ... }

    state(φ) = state(φ−1) + ∂(φ)        and exactly        state(φ−1) = state(φ) − ∂(φ)

The state is a vector as well: every word has a 51-dimensional vector (51 as in the 51D Bloch procedure), and the
state vector is their sum. Its direction, S · 1/|S|, is one point on the unit sphere. Word vectors are whole numbers,
so taking a change away gives back the previous state without rounding error.

Word vectors follow meaning when Gemma's file is on the device (apps/kos/gemmavectors.lua, LiveState.findVectors). Without it
they are made from the letter groups of the word (hashed, as in fastText), so words that are written alike lie close.

    local L = LiveState.new()
    L:hear("hello big world")                   -- frame "add"
    L:hear("go back two words and replace it with small")
    L:text()  -> "hello small world"
    L:seek(1)                                    -- look at an earlier frame; hear() always continues at the newest
    LiveState.parse(tokens) -> instruction or nil

On disk the changes are QState lines (apps/kos/qstate.lua), append-only, one stream per day:

    Q/.q/state/speech/<day>/<device>.jsonl
    {"phi":8,"by":"fold","cmd":8,"op":"splice","path":"speech.words","at":3,"old":["cat"],"new":["dog"],"kind":"replace","say":"no, dog"}

Each device writes its own file and reads all of them, so the devices share one state. A new state also begins by
itself when the present one has LiveState.LONGEST words, so that listening all day stays light.

Everything down to "the state of this device" is plain Lua, tested by tools/corridor/livestate_test.lua.
Saved as a function, to write it in another language: functions/liveState.function. Change both together.
]]

local LiveState = {}
LiveState.__index = LiveState

LiveState.DIM = 51
LiveState.SCALE = 1000 -- length of a word vector, in whole units

local VC
local function normalize(s)
    if not VC then
        local ok, m = pcall(require, "apps/kos/voicecommands")
        VC = ok and m or dofile("frontend/apps/kos/voicecommands.lua")
    end
    return VC.normalize(s)
end

---------------------------------------------------------------- words

--- Text -> { { w = as said, n = normalized }, ... }
function LiveState.tokens(text)
    local out = {}
    for raw in tostring(text or ""):gmatch("%S+") do
        local n = normalize(raw)
        if n:find(" ", 1, true) then
            for part in n:gmatch("%S+") do out[#out + 1] = { w = part, n = part } end
        elseif n ~= "" then
            local w = raw:gsub("^[%.,;:!%?\"'%(%)%[%]]+", ""):gsub("[%.,;:!%?\"'%(%)%[%]]+$", "")
            for _, p in ipairs({ "،", "؛", "؟", "«", "»", "…" }) do w = w:gsub(p, "") end
            out[#out + 1] = { w = w ~= "" and w or n, n = n }
        end
    end
    return out
end

local NUMBERS = {}
for i, row in ipairs({
    { "یک", "یه", "one", "a" }, { "دو", "two" }, { "سه", "three" }, { "چهار", "چار", "four" }, { "پنج", "five" },
    { "شش", "شیش", "six" }, { "هفت", "seven" }, { "هشت", "eight" }, { "نه", "nine" }, { "ده", "ten" },
}) do
    for _, w in ipairs(row) do NUMBERS[w] = i end
end
local DIGITS = { ["۰"] = 0, ["۱"] = 1, ["۲"] = 2, ["۳"] = 3, ["۴"] = 4, ["۵"] = 5, ["۶"] = 6, ["۷"] = 7, ["۸"] = 8, ["۹"] = 9,
    ["٠"] = 0, ["١"] = 1, ["٢"] = 2, ["٣"] = 3, ["٤"] = 4, ["٥"] = 5, ["٦"] = 6, ["٧"] = 7, ["٨"] = 8, ["٩"] = 9 }

function LiveState.number(w)
    if not w then return nil end
    if NUMBERS[w] then return NUMBERS[w] end
    for k, v in pairs(DIGITS) do w = w:gsub(k, tostring(v)) end
    local n = w:match("^%d+$") and tonumber(w)
    return n and n > 0 and n or nil
end

---------------------------------------------------------------- instructions

local function set(s)
    local t = {}
    for w in s:gmatch("%S+") do t[normalize(w)] = true end
    return t
end

local WORD = set("کلمه کلمه‌ی کلمات کلمه‌ها word words")
local BACK = set("قبل قبلی قبلتر عقب عقبتر پیش back ago earlier before")
local LAST = set("آخر آخری last")
local GO = set("go برو برگرد بیا")
local RETURN = set("برگرد")                                      -- "go back" in one word
local RUN = set("اجرا run execute")
local DELETE = set("پاک پاکش حذف حذفش delete remove erase")
local REPLACE = set("جایگزین جاگزین جایگزینش عوض عوضش replace change swap")
local SAY = set("بگو بنویس say write")
local WITH = set("با with to by")
local HELPER = set("کن بکن کنید بکنید کنیم بکنیم بده بذار بزار please")
local OBJ = set("رو را")                                        -- marks the thing before it
local THAT = set("اون اونو این اینو همون همونو فلان فلانو آن it that this them those the")
local JOIN = set("و and then بعد بعدش")
local MARK = set("نه no برو برگرد go")                          -- an instruction can start here inside a sentence
local LEAD = set("نه no مثلا بیا well sorry ببخشید actually not")

local function slice(t, a, b)
    local out = {}
    for i = a, b or #t do out[#out + 1] = t[i] end
    return out
end

local function strip(t, ...)
    local a, b = 1, #t
    local function filler(w)
        for _, s in ipairs({ HELPER, OBJ, THAT, JOIN }) do if s[w.n] then return true end end
        return false
    end
    while a <= b and filler(t[a]) do a = a + 1 end
    while b >= a and filler(t[b]) do b = b - 1 end
    return slice(t, a, b)
end

local function find(t, s, from)
    for i = from or 1, #t do if s[t[i].n] then return i end end
end

--- Finds "3 words back" / "برو ۳ کلمه قبل" / "last two words" / "کلمه آخر".
-- Returns count, whole (true: all of those words, false: the one word that far back), first, last token index.
local function reference(t)
    for i = 1, #t do
        if WORD[t[i].n] then
            local a, b = i, i
            local n = t[i - 1] and LiveState.number(t[i - 1].n)
            if n then a = i - 1 end
            local after, before = t[b + 1], t[a - 1]
            local whole
            if after and LAST[after.n] then b, whole = b + 1, true
            elseif t[i - 1] and LAST[t[i - 1].n] then a, whole, n = i - 1, true, 1
            elseif before and LAST[before.n] then a, whole = a - 1, true
            elseif after and BACK[after.n] then b, whole = b + 1, false
            elseif before and BACK[before.n] then a, whole = a - 1, false
            elseif after and GO[after.n] and t[b + 2] and BACK[t[b + 2].n] then b, whole = b + 2, false -- دو کلمه برو عقب
            elseif n and (after and RETURN[after.n]) then b, whole = b + 1, false
            elseif n and (before and RETURN[before.n]) then whole = false
            end
            if whole ~= nil then
                local p = t[a - 1]
                if p and (GO[p.n] or p.n == "the") then a = a - 1 end
                return n or 1, whole, a, b
            end
        end
    end
end

local UNDO = {}
for _, s in ipairs({ "undo", "undo that", "برگردون", "برگردان", "اینو برگردون", "آخری رو برگردون", "تغییر آخر رو برگردون" }) do
    UNDO[normalize(s)] = true
end

--- Reads one instruction. Tokens -> { op, back, whole, target, with } or nil when it is ordinary speech.
function LiveState.parse(t)
    local a = 1
    while t[a] and LEAD[t[a].n] and #t > a do a = a + 1 end
    t = slice(t, a)
    local all = {}
    for i, w in ipairs(t) do all[i] = w.n end
    if UNDO[table.concat(all, " ")] then return { op = "undo" } end

    local back, whole, ra, rb = reference(t)
    -- a reference counts as an instruction only at the start: "I said it two words back in my talk" is speech
    if back and ra <= 2 then
        local rest = slice(t, rb + 1)
        for i = ra - 1, 1, -1 do table.insert(rest, 1, t[i]) end
        local v = find(rest, REPLACE)
        if v then
            local w = find(rest, WITH)
            if not w then return nil end
            local with = {}
            for i = w + 1, #rest do if i ~= v then with[#with + 1] = rest[i] end end
            with = strip(with)
            return #with > 0 and { op = "replace", back = back, whole = whole, with = with } or nil
        end
        v = find(rest, SAY)
        if v then
            local with = strip(slice(rest, v + 1))
            return #with > 0 and { op = "replace", back = back, whole = whole, with = with } or nil
        end
        v = find(rest, DELETE)
        if v then return { op = "delete", back = back, whole = whole } end
        v = find(rest, RUN)
        if v then
            table.remove(rest, v)
            local target = strip(rest)
            return { op = "run", back = back, whole = whole, target = #target > 0 and target or nil }
        end
        return nil
    end

    -- "به جای X بگو Y", "instead of X say Y"
    local first = t[1] and t[1].n
    if (first == "به" and t[2] and t[2].n == normalize("جای")) or (first == "instead" and t[2] and t[2].n == "of") then
        local v = find(t, SAY)
        if v and v > 3 and v < #t then
            return { op = "replace", target = strip(slice(t, 3, v - 1)), with = strip(slice(t, v + 1)) }
        end
        return nil
    end
    local v = find(t, REPLACE)
    if v == 1 then -- replace X with Y
        local w = find(t, WITH, 3)
        if w and w < #t then return { op = "replace", target = strip(slice(t, 2, w - 1)), with = strip(slice(t, w + 1)) } end
    elseif v and v >= 5 and (v == #t or (v == #t - 1 and HELPER[t[#t].n])) then -- X رو با Y عوض کن
        local o = find(t, OBJ)
        if o and o > 1 and t[o + 1] and WITH[t[o + 1].n] and v > o + 2 then
            return { op = "replace", target = slice(t, 1, o - 1), with = slice(t, o + 2, v - 1) }
        end
    end
    v = find(t, DELETE)
    if v == 1 and #t > 1 then return { op = "delete", target = strip(slice(t, 2)) } end
    if v and v >= 3 and (v == #t or (v == #t - 1 and HELPER[t[#t].n])) and OBJ[t[v - 1].n] then
        return { op = "delete", target = slice(t, 1, v - 2) }
    end
end

---------------------------------------------------------------- vectors

local cache, cached = {}, 0
local generation = 0 -- grows when the source of the vectors changes; a state then adds up its sum again
LiveState.source = nil -- { word = fn(self, word) -> DIM numbers of length 1, or nil }; nil: vectors by spelling

--- Takes the word vectors from `source` (apps/kos/gemmavectors.lua), or from the spelling when it is nil.
function LiveState.useVectors(source)
    if source == LiveState.source then return end
    LiveState.source = source
    cache, cached, generation = {}, 0, generation + 1
end

--- What the vectors follow now: "meaning" or "spelling".
function LiveState.vectorKind() return LiveState.source and "meaning" or "spelling" end

--- Looks for the model on this device. Takes about a sixth of a second on a computer, so only a window that shows
-- vectors asks for it. Returns the kind, and why it is not "meaning": "nofile", "notgguf" or "othermodel".
function LiveState.findVectors(q_root)
    if LiveState.source then return "meaning" end
    local ok, source, why = pcall(function()
        return require("apps/kos/gemmavectors").find(q_root or (G_reader_settings and G_reader_settings:readSetting("q_root")) or "/sdcard/Q")
    end)
    if ok and source then LiveState.useVectors(source) end
    return LiveState.vectorKind(), ok and why or "failed"
end

local function whole(v, len)
    for i = 1, LiveState.DIM do v[i] = math.floor(v[i] * (1 / len) * LiveState.SCALE + 0.5) end
    return v
end

local function remember(n, v)
    if cached > 5000 then cache, cached = {}, 0 end
    cache[n], cached = v, cached + 1
    return v
end

--- The vector of a word: whole numbers, length SCALE. By meaning with a source, else by spelling. A word that
-- the source does not know gets its spelling vector.
function LiveState.embed(n)
    local v = cache[n]
    if v then return v end
    if LiveState.source then
        local ok, by_meaning = pcall(LiveState.source.word, LiveState.source, n)
        if ok and by_meaning then return remember(n, whole(by_meaning, 1)) end
    end
    local chars = { "^" }
    for ch in n:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    chars[#chars + 1] = "$"
    v = {}
    for i = 1, LiveState.DIM do v[i] = 0 end
    for size = 2, 3 do
        for i = 1, #chars - size + 1 do
            local gram, h = table.concat(chars, "", i, i + size - 1), 5381
            for k = 1, #gram do h = (h * 33 + gram:byte(k)) % 4294967296 end
            h = (h * 69069 + 1) % 4294967296 -- one more mixing step, so that near grams land far apart
            local d = math.floor(h / 65536) % LiveState.DIM + 1
            v[d] = v[d] + ((h % 65536) >= 32768 and 1 or -1)
        end
    end
    local len = 0
    for i = 1, LiveState.DIM do len = len + v[i] * v[i] end
    if len == 0 then v[1], len = 1, 1 end
    return remember(n, whole(v, math.sqrt(len)))
end

function LiveState.length(v)
    local s = 0
    for i = 1, #v do s = s + v[i] * v[i] end
    return math.sqrt(s)
end

--- v · 1/|v|, or nil for the zero vector (nothing said yet has no direction).
function LiveState.unit(v)
    local l = LiveState.length(v)
    if l == 0 then return nil end
    local out = {}
    for i = 1, #v do out[i] = v[i] * (1 / l) end
    return out
end

--- Angle between two vectors in degrees.
function LiveState.angle(a, b)
    local u, w = LiveState.unit(a), LiveState.unit(b)
    if not u or not w then return nil end
    local d = 0
    for i = 1, #u do d = d + u[i] * w[i] end
    return math.deg(math.acos(math.max(-1, math.min(1, d))))
end

-- 51 fixed directions spread evenly over the ordinary sphere, one per dimension (the "Snapshot sphere" picture).
local AXES
local function axes()
    if AXES then return AXES end
    AXES = {}
    for i = 1, LiveState.DIM do
        local z = 1 - (i - 0.5) * 2 / LiveState.DIM
        local r, a = math.sqrt(1 - z * z), i * 2.399963
        AXES[i] = { r * math.cos(a), r * math.sin(a), z }
    end
    return AXES
end

--- The picture of a 51-dimensional direction on the sphere you can see: { x, y, z } of length 1, or nil.
-- It is a projection: two different directions can land close together.
function LiveState.to3(v)
    local x, y, z = 0, 0, 0
    for i, a in ipairs(axes()) do x, y, z = x + v[i] * a[1], y + v[i] * a[2], z + v[i] * a[3] end
    local l = math.sqrt(x * x + y * y + z * z)
    if l < 1e-9 then return nil end
    return { x / l, y / l, z / l }
end

--- The 51D Bloch procedure: 51 -> 64 amplitudes on 6 qubits, all but qubit 0 traced out.
-- Returns the Bloch vector of qubit 0 { x, y, z }, its length and the entropy S(ρ) in bits.
function LiveState.bloch(v)
    local u = LiveState.unit(v)
    if not u then return nil end
    local p0, off = 0, 0
    for i = 1, 64, 2 do
        local a, b = u[i] or 0, u[i + 1] or 0
        p0, off = p0 + a * a, off + a * b
    end
    local x, z = 2 * off, 2 * p0 - 1
    local r = math.min(1, math.sqrt(x * x + z * z))
    local s = 0
    for _, l in ipairs({ (1 + r) / 2, (1 - r) / 2 }) do if l > 1e-12 then s = s - l * math.log(l) / math.log(2) end end
    return { x, 0, z }, r, s
end

---------------------------------------------------------------- the one active state

function LiveState.new()
    local v = {}
    for i = 1, LiveState.DIM do v[i] = 0 end
    return setmetatable({ words = {}, sum = v, frames = {}, pos = 0, generation = generation }, LiveState)
end

local function shift(self, words, sign)
    for _, w in ipairs(words) do
        local e = LiveState.embed(w.n)
        for i = 1, #e do self.sum[i] = self.sum[i] + sign * e[i] end
    end
end

local function splice(self, at, take, put)
    local new = slice(self.words, 1, at)
    for _, w in ipairs(put) do new[#new + 1] = w end
    for i = at + #take + 1, #self.words do new[#new + 1] = self.words[i] end
    self.words = new
    shift(self, take, -1)
    shift(self, put, 1)
end

--- Shows the state as it was after frame `phi`, by adding or taking away the changes in between.
function LiveState:seek(phi)
    if self.generation ~= generation then -- the vectors come from somewhere else now
        for i = 1, LiveState.DIM do self.sum[i] = 0 end
        shift(self, self.words, 1)
        self.generation = generation
    end
    phi = math.max(0, math.min(#self.frames, phi))
    while self.pos < phi do
        local f = self.frames[self.pos + 1]
        splice(self, f.at, f.old, f.new)
        self.pos = self.pos + 1
    end
    while self.pos > phi do
        local f = self.frames[self.pos]
        splice(self, f.at, f.new, f.old)
        self.pos = self.pos - 1
    end
end

--- Adds a frame at the end. An older frame is never changed.
function LiveState:push(f)
    self:seek(#self.frames)
    f.phi = #self.frames + 1
    f.at, f.old, f.new = f.at or #self.words, f.old or {}, f.new or {}
    self.frames[f.phi] = f
    self:seek(f.phi)
    return f
end

--- The last place where the words `target` stand in `words` (default: the state), 0-based, or nil.
function LiveState:where(target, words)
    words = words or self.words
    for i = #words - #target, 0, -1 do
        local same = #target > 0
        for k = 1, #target do if words[i + k].n ~= target[k].n then same = false; break end end
        if same then return i end
    end
end

--- The state before frame f minus after it, as a new frame. The newest change not yet undone.
function LiveState:undo(say)
    local undone = {}
    for i = #self.frames, 1, -1 do
        local f = self.frames[i]
        if f.kind == "undo" and f.of then undone[f.of] = true
        elseif (#f.old > 0 or #f.new > 0) and not undone[i] then
            return self:push({ kind = "undo", of = i, at = f.at, old = f.new, new = f.old, say = say })
        end
    end
    return self:push({ kind = "note", say = say, note = "nothingToUndo" })
end

function LiveState:apply(ins, say)
    if ins.op == "undo" then return self:undo(say) end
    local at, count
    if ins.back then
        if ins.back > #self.words then return self:push({ kind = "note", say = say, note = "tooFarBack" }) end
        at, count = #self.words - ins.back, ins.whole and ins.back or 1
    end
    if ins.op == "run" then
        -- "that" is what stands from there to the end
        local target = ins.target or slice(self.words, at + 1)
        return self:push({ kind = "run", say = say, run = LiveState.join(target) })
    end
    if ins.target then
        at, count = self:where(ins.target), #ins.target
        if not at then return self:push({ kind = "note", say = say, note = "notFound" }) end
    end
    return self:push({ kind = ins.op, say = say, at = at, old = slice(self.words, at + 1, at + count), new = ins.with or {} })
end

--- One finished sentence. Returns the frames it made (words said before an instruction are a frame of their own).
function LiveState:hear(say)
    self:seek(#self.frames)
    local t = LiveState.tokens(say)
    if #t == 0 then return {} end
    for i = 1, #t do
        if i == 1 or MARK[t[i].n] then
            local ins = LiveState.parse(slice(t, i))
            -- naming words that were never said is ordinary speech ("delete old files")
            if ins and ins.target and ins.op ~= "run" and not self:where(ins.target)
                    and not self:where(ins.target, slice(t, 1, i - 1)) then ins = nil end
            if ins then
                local out = {}
                if i > 1 then out[1] = self:push({ kind = "add", say = say, new = slice(t, 1, i - 1) }) end
                out[#out + 1] = self:apply(ins, say)
                return out
            end
        end
    end
    return { self:push({ kind = "add", say = say, new = t }) }
end

--- Marks this moment. verdict: "good", "bad" or "other". Changes nothing.
function LiveState:snapshot(verdict)
    return self:push({ kind = "snapshot", verdict = verdict, say = "" })
end

function LiveState.join(words)
    local out = {}
    for i, w in ipairs(words) do out[i] = w.w end
    return table.concat(out, " ")
end

function LiveState:text() return LiveState.join(self.words) end

---------------------------------------------------------------- on disk

LiveState.PATH = "speech.words"
LiveState.LONGEST = 500

local function texts(words)
    local out = {}
    for i, w in ipairs(words) do out[i] = w.w end
    return out
end

--- One word per entry, whatever the entry holds, so that positions stay right.
local function words(list)
    local out = {}
    for i, w in ipairs(list) do out[i] = { w = tostring(w), n = normalize(tostring(w)) } end
    return out
end

--- The present state from a QState store. With two devices speaking at once a change can land beside words its
-- writer did not know; as in QState, what really stood there counts.
function LiveState.fromStore(q)
    local L, by_id = LiveState.new(), {}
    for _, r in ipairs(q.hist) do
        local f = { id = r.cmd .. "/" .. r.by, kind = r.kind or r.op, say = r.say, note = r.note, verdict = r.verdict, t = r.t }
        if r.op == "start" then
            L, by_id = LiveState.new(), {}
        elseif r.op == "splice" and r.path == LiveState.PATH then
            f.at = math.min(r.at, #L.words)
            f.old = slice(L.words, f.at + 1, math.min(f.at + #r.old, #L.words))
            f.new = words(r.new)
            f.of = r.undoes and by_id[r.undoes]
            by_id[f.id] = L:push(f).phi
        elseif r.op == "set" and r.path == "speech.run" and type(r.new) == "table" then
            f.run = tostring(r.new.words or "")
            L:push(f)
        elseif r.op == "mark" or (r.op == "set" and r.path == "speech.note") then
            L:push(f)
        end
    end
    return L
end

local Store = {}
Store.__index = Store

--- opts: { dir =, instance =, clock = } as in QState.open.
function LiveState.open(fs, opts)
    local ok, QState = pcall(require, "apps/kos/qstate")
    if not ok then QState = dofile("frontend/apps/kos/qstate.lua") end
    local s = setmetatable({ q = QState.open(fs, opts) }, Store)
    s.live, s.read = LiveState.fromStore(s.q), #s.q.hist
    return s
end

--- Takes in what other devices added. Returns true when there was something.
function Store:sync()
    self.q:refresh()
    if #self.q.hist == self.read then return false end
    self.live, self.read = LiveState.fromStore(self.q), #self.q.hist
    return true
end

local function write(self, f)
    local change
    if f.kind == "snapshot" then
        change = { op = "mark", path = "speech." .. f.phi }
    elseif f.kind == "run" or f.kind == "note" then
        change = { op = "set", path = "speech." .. f.kind, new = { phi = self.q.phi + 1, words = f.run } }
    else
        change = { op = "splice", path = LiveState.PATH, at = f.at, remove = #f.old, new = texts(f.new) }
    end
    local of = f.of and self.live.frames[f.of]
    local recs = self.q:commit({ change }, { kind = f.kind, say = f.say ~= "" and f.say or nil, note = f.note,
        verdict = f.verdict, undoes = of and of.id })
    local r = recs[1]
    if r then f.id, f.t = r.cmd .. "/" .. r.by, r.t end
    self.read = self.read + #recs
end

local function keep(self, frames)
    for _, f in ipairs(frames) do write(self, f) end
    if #self.q.hist ~= self.read then self:sync() end -- another device wrote in between
    return frames
end

function Store:said(text)
    self:sync()
    self.live:seek(#self.live.frames) -- a window may be looking at an older frame
    if #self.live.words >= LiveState.LONGEST then self:fresh() end
    return keep(self, self.live:hear(text))
end
function Store:snapshot(verdict) self:sync(); return keep(self, { self.live:snapshot(verdict) }) end
function Store:undo() self:sync(); return keep(self, { self.live:undo("") }) end

--- Starts an empty state. The old one stays in the log.
function Store:fresh()
    self.q:commit({ { op = "start" } })
    self.live, self.read = LiveState.fromStore(self.q), #self.q.hist
end

---------------------------------------------------------------- the state of this device

local listeners, today = {}, {}

local function qRoot(q_root)
    return q_root or (G_reader_settings and G_reader_settings:readSetting("q_root")) or "/sdcard/Q"
end

local function files()
    local lfs = require("libs/libkoreader-lfs")
    return {
        read = function(path, offset)
            local f = io.open(path, "rb")
            if not f then return nil end
            f:seek("set", offset or 0)
            local text = f:read("*a")
            f:close()
            return text
        end,
        append = function(path, text)
            local f = assert(io.open(path, "ab"))
            f:write(text)
            f:close()
        end,
        mkdir = function(path) require("util").makePath(path) end,
        size = function(path) return lfs.attributes(path, "size") end,
        list = function(dir)
            local out = {}
            if lfs.attributes(dir, "mode") == "directory" then
                for name in lfs.dir(dir) do out[#out + 1] = name end
                table.sort(out)
            end
            return out
        end,
    }
end

--- This device's name, the same as in its IPA stream.
local function instance()
    local ok, Ipa = pcall(require, "apps/kos/ipastream")
    local stream = ok and Ipa.path() or nil
    local name = stream and stream:match("([^/]+)%.stream$") or require("device").model or "device"
    return (name:gsub("[^%w%.%-]+", "-"))
end

-- also for the chronicle of signals (apps/kos/executor.lua)
LiveState.qRoot, LiveState.files, LiveState.instance = qRoot, files, instance

--- Today's store, opened the first time it is asked for.
function LiveState.today(q_root)
    local dir = qRoot(q_root) .. "/.q/state/speech/" .. os.date("%Y-%m-%d")
    if today.dir ~= dir then
        today = { dir = dir, store = LiveState.open(files(), { dir = dir, instance = instance(),
            clock = function() return os.time() * 1000 end }) }
    end
    return today.store
end

local function tell(frames) for fn in pairs(listeners) do pcall(fn, frames) end end
function LiveState.listen(fn) listeners[fn] = true end
function LiveState.unlisten(fn) listeners[fn] = nil end
LiveState.tell = tell

--- A finished sentence from the microphone or the keyboard: joins the state, is logged, and "run that" is run.
-- What can be run are the voice buttons (Q/voice/commands.json) and triggers, with their own "are you sure".
function LiveState.said(text, q_root)
    local frames = LiveState.today(q_root):said(text)
    for _, f in ipairs(frames) do
        if f.kind == "run" and f.run ~= "" then
            local ok, Commands = pcall(require, "apps/kos/voicecommands")
            if ok and not Commands.state.learning then
                local done, handled = pcall(Commands.handle, f.run, {}, qRoot(q_root))
                f.ran = done and handled or false
            end
        end
    end
    tell(frames)
    return frames
end

return LiveState
