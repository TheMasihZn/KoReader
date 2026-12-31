-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Music in the system's language: a text that people write and read, and what sounds when.
Pure Lua, no screen, no files. Behaviour and cases: functions/music.function.

    local piece = Music.read(text)          -- or nil + "line 7: …"
    piece.notes                             -- { from =, len = (beats, exact), cents = (from A4), voice =, start =, stop = (s), hz = }
    Music.changes(piece)                    -- each note as a change (+1) and its inverse (-1), in the order of time
    Music.sounding(piece, seconds)          -- the sum of the changes until then: the notes that sound
    Music.write(piece)                      -- the text again
    Music.midi(piece), Music.fromMidi(bytes)
    Music.wav(piece, rate)                  -- sound, 16 bits, one channel

The text is a record (apps/kos/recordheader.lua) of the type "music":

    ---record
    type: music
    title: Little song in Shur
    tempo: 80
    meter: 4/4
    ---
    setar (string): G4 Ak4:1/2 Bb4:1/2 C5 Bb4 | [ Ak4 G4 ]x2
    ney (flute, 60%): G3+D4:4 | -:4

A beat is a quarter note. A pitch is a name (letters, do re mi, دو ر می), a ratio to the tonic (3/2), or a frequency
(440hz). k = koron, s = sori. ^-14 after a name shifts it by cents. Times are fractions and stay exact.
]]
local RecordHeader = require("apps/kos/recordheader")

local Music = {}

Music.MAX_NOTES = 20000
Music.MAX_SECONDS = 600
Music.A4 = 440
Music.KORON = 50 -- cents; Vaziri's quarter tone. A piece can say another number, because singers do.

---------------------------------------------------------------- exact times: fractions { n, d }

local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
local function frac(n, d)
    local g = gcd(math.abs(n), d)
    return { n / g, d / g }
end
local function add(a, b) return frac(a[1] * b[2] + b[1] * a[2], a[2] * b[2]) end
local function sub(a, b) return frac(a[1] * b[2] - b[1] * a[2], a[2] * b[2]) end
local function value(a) return a[1] / a[2] end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] end
local function show(a) return a[2] == 1 and ("%d"):format(a[1]) or ("%d/%d"):format(a[1], a[2]) end
local function readFrac(s)
    local n, d = s:match("^(%d+)/(%d+)$")
    if not n then
        local whole, part = s:match("^(%d+)%.(%d+)$")
        if whole and #part <= 4 then n, d = whole .. part, 10 ^ #part else n, d = s:match("^%d+$"), 1 end
    end
    n, d = tonumber(n), tonumber(d)
    if n and d > 0 and n <= 1e6 and d <= 1e4 then return frac(n, d) end
end
Music.fraction = readFrac

---------------------------------------------------------------- pitches

local SHARP = { [0] = "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
-- longest first, so that "do" is not D with something behind it
local NAMES = {
    { "sol", 7 }, { "do", 0 }, { "re", 2 }, { "mi", 4 }, { "fa", 5 }, { "la", 9 }, { "si", 11 },
    { "دو", 0 }, { "می", 4 }, { "فا", 5 }, { "سل", 7 }, { "لا", 9 }, { "سی", 11 }, { "ر", 2 },
    { "c", 0 }, { "d", 2 }, { "e", 4 }, { "f", 5 }, { "g", 7 }, { "a", 9 }, { "b", 11 },
}
local SIGNS = {
    { "koron", "k" }, { "sori", "s" }, { "کرن", "k" }, { "سری", "s" }, { "دیز", "#" }, { "بمل", "b" }, { "♯", "#" }, { "♭", "b" },
    { "#", "#" }, { "b", "b" }, { "k", "k" }, { "s", "s" },
}

--- Small letters, one kind of ی, ک and digits, no half spaces.
local function plain(s)
    s = s:lower():gsub("\226\128\140", ""):gsub("ي", "ی"):gsub("ك", "ک")
    s = s:gsub("\219([\176-\185])", function(c) return string.char(c:byte() - 128) end)
    return (s:gsub("\217([\160-\169])", function(c) return string.char(c:byte() - 112) end))
end

local function startsWith(s, list)
    for _, e in ipairs(list) do
        if s:sub(1, #e[1]) == e[1] then return e[2], s:sub(#e[1] + 1) end
    end
end

--- Cents above A4 (440 or what the piece says) of one pitch, or nil + why.
-- set = { koron = cents, tonic = cents or nil, A4 = Hz }
function Music.pitch(text, set)
    local s = plain(text)
    local hz = s:match("^([%d%.]+)hz$")
    if hz then
        hz = tonumber(hz)
        if hz and hz > 0 then return 1200 * math.log(hz / set.A4) / math.log(2) end
        return nil, "no frequency: " .. text
    end
    local over, under = s:match("^(%d+)/(%d+)$")
    if over then
        if tonumber(over) == 0 or tonumber(under) == 0 then return nil, "no ratio: " .. text end
        if not set.tonic then return nil, "a ratio needs a tonic: " .. text end
        return set.tonic + 1200 * math.log(over / under) / math.log(2)
    end
    local shift
    s, shift = s:match("^([^%^]+)%^?([%-%d%.]*)$")
    local half, rest = startsWith(s or "", NAMES)
    if not half then return nil, "no pitch: " .. text end
    local cents = half * 100
    while true do
        local sign, after = startsWith(rest, SIGNS)
        if not sign then break end
        cents = cents + (sign == "#" and 100 or sign == "b" and -100 or sign == "s" and set.koron or -set.koron)
        rest = after
    end
    local octave = rest == "" and 4 or tonumber(rest:match("^%-?%d$"))
    if not octave or (shift ~= "" and not tonumber(shift)) then return nil, "no pitch: " .. text end
    return cents + (octave - 4) * 1200 - 900 + (tonumber(shift) or 0)
end

--- The name of a pitch, nearest spelling first: C#4, Ek4, or with cents: C4^-14.
function Music.name(cents, koron)
    local function whole(c)
        local n = math.floor(c / 100 + 0.5)
        if math.abs(c - n * 100) < 1e-6 then return n + 9 end -- half tones above C4
    end
    local function spell(n, sign)
        return (SHARP[n % 12]:gsub("^%a", "%0" .. sign)) .. ("%d"):format(math.floor(n / 12) + 4)
    end
    local n = whole(cents)
    if n then return spell(n, "") end
    for _, e in ipairs({ { "k", koron or Music.KORON }, { "s", -(koron or Music.KORON) } }) do
        n = whole(cents + e[2])
        if n and #SHARP[n % 12] == 1 then return spell(n, e[1]) end
    end
    n = math.floor(cents / 100 + 0.5)
    return spell(n + 9, "") .. ("^%.10g"):format(cents - n * 100)
end

---------------------------------------------------------------- sounds

-- n = partials, fall = how fast the higher ones get weaker, ring = seconds until a note has 1/1000 left (nil: it is held)
Music.SOUNDS = {
    string = { n = 10, fall = 1.2, ring = 3, damp = 0.35, program = 24 },
    flute = { n = 3, fall = 2.6, program = 73, attack = 0.05 },
    organ = { n = 8, fall = 1.1, program = 19, attack = 0.03 },
    bell = { ratios = { 0.5, 1, 1.2, 1.5, 2, 2.67 }, fall = 0.8, ring = 5, damp = 0.3, program = 14 },
    drum = { ratios = { 1, 1.59, 2.14, 2.3, 2.65 }, fall = 0.6, ring = 0.35, damp = 0.4, program = 0 },
}
local KNOWN = {
    string = "string guitar piano harp setar tar santur oud corda chitarra pianoforte saite gitarre klavier سیم گیتار پیانو سهتار تار سنتور عود",
    flute = "flute ney flauto flöte نی فلوت",
    organ = "organ violin kamancheh organo violino orgel geige ارگ ویولن کمانچه",
    bell = "bell campana glocke زنگ",
    drum = "drum tombak daf tamburo trommel تنبک دف طبل",
}
local SOUND_OF = {}
for sound, words in pairs(KNOWN) do for w in words:gmatch("%S+") do SOUND_OF[w] = sound end end

function Music.sound(word) return SOUND_OF[plain(word):gsub("%s", "")] end

---------------------------------------------------------------- the text

--- Seconds at a beat, by the changes of tempo so far.
local function clock(piece)
    local tempos = piece.tempos
    table.sort(tempos, function(a, b)
        local x, y = value(a.at), value(b.at)
        if x ~= y then return x < y end
        return a.order < b.order
    end)
    local s = 0
    for i, t in ipairs(tempos) do
        local before = tempos[i - 1]
        if before then s = s + (value(t.at) - value(before.at)) * 60 / before.bpm end
        t.seconds = s
    end
    return function(beat)
        local b, i = value(beat), #tempos
        while i > 1 and value(tempos[i].at) > b do i = i - 1 end
        return tempos[i].seconds + (b - value(tempos[i].at)) * 60 / tempos[i].bpm
    end
end

local function order(a, b)
    local x, y = value(a.from), value(b.from)
    if x ~= y then return x < y end
    if a.voice ~= b.voice then return a.voice < b.voice end
    if a.cents ~= b.cents then return a.cents < b.cents end
    return value(a.len) < value(b.len)
end

--- Sorts the notes and gives them seconds and frequencies.
local function finish(piece)
    local at = clock(piece)
    table.sort(piece.notes, order)
    piece.beats, piece.seconds = { 0, 1 }, 0
    for _, n in ipairs(piece.notes) do
        local last = add(n.from, n.len)
        n.start, n.stop = at(n.from), at(last)
        n.hz = piece.A4 * 2 ^ (n.cents / 1200)
        if value(last) > value(piece.beats) then piece.beats = last end
        piece.seconds = math.max(piece.seconds, n.stop)
    end
    if #piece.notes == 0 then return nil, "no notes" end
    if #piece.notes > Music.MAX_NOTES then return nil, "too many notes" end
    if piece.seconds > Music.MAX_SECONDS then return nil, "longer than 10 minutes" end
    return piece
end

--- One voice's line: notes, rests, bars, groups. voice keeps its place (voice.now) from line to line.
local function line(piece, voice, text)
    local set = { koron = piece.koron, tonic = piece.tonic, A4 = piece.A4 }
    local words = {}
    for w in text:gsub("[%[|]", " %0 "):gsub("%]", " ]"):gmatch("%S+") do words[#words + 1] = w end
    local play

    local function one(w)
        if w == "|" then
            local long = sub(voice.now, voice.bar)
            if voice.barred and value(long) > 0 and not same(long, piece.bar) then
                return ("a bar has %s beats, not %s"):format(show(long), show(piece.bar))
            elseif value(long) > value(piece.bar) then
                return ("a bar has %s beats, not %s"):format(show(long), show(piece.bar))
            end
            voice.bar, voice.barred = voice.now, true -- the first bar may be shorter: an upbeat
            return
        end
        local bpm = w:match("^@(.+)$")
        if bpm then
            bpm = tonumber((plain(bpm)))
            if not bpm or bpm < 5 or bpm > 1000 then return "no tempo: " .. w end
            piece.tempos[#piece.tempos + 1] = { at = voice.now, bpm = bpm, order = #piece.tempos + 1 }
            return
        end
        local what, long = w:match("^([^:]+):?(.*)$")
        local len = long == "" and { 1, 1 } or readFrac(plain(long or "x"))
        if not what or not len or len[1] == 0 or w:sub(-1) == ":" then return "no note: " .. w end
        if what ~= "-" then
            for p in (what .. "+"):gmatch("([^%+]*)%+") do
                local cents, why = Music.pitch(p, set)
                if not cents then return why end
                if #piece.notes >= Music.MAX_NOTES then return "too many notes" end
                piece.notes[#piece.notes + 1] = { from = voice.now, len = len, cents = cents, voice = voice.index }
            end
        end
        voice.now = add(voice.now, len)
        if voice.now[2] > 1e6 or voice.now[1] > 1e9 then return "times that do not fit together: " .. w end
    end

    function play(first, last)
        local i = first
        while i <= last do
            if words[i] == "[" then
                local depth, close = 1, i
                while depth > 0 do
                    close = close + 1
                    if close > last then return "a [ without ]" end
                    if words[close] == "[" then depth = depth + 1 elseif words[close]:sub(1, 1) == "]" then depth = depth - 1 end
                end
                local times = tonumber(plain(words[close]):match("^%]x?(%d*)$") ~= "" and plain(words[close]):match("^%]x(%d+)$") or 1)
                if not times or times < 1 or times > 1000 then return "how often? " .. words[close] end
                for _ = 1, times do
                    local why = play(i + 1, close - 1)
                    if why then return why end
                end
                i = close
            else
                if words[i]:sub(1, 1) == "]" then return "a ] without [" end
                local why = one(words[i])
                if why then return why end
            end
            i = i + 1
        end
    end
    return play(1, #words)
end

local function newVoice(piece, name)
    local v = { index = #piece.voices + 1, name = name, sound = Music.sound(name) or "string", loud = 0.8,
        now = { 0, 1 }, bar = { 0, 1 } }
    piece.voices[v.index] = v
    return v
end

--- The piece of a text, or nil + why. other (optional) = { tempo =, A4 =, koron = } instead of what the text says;
-- with another tempo all tempo changes keep their proportions.
function Music.read(text, other)
    local header, body = RecordHeader.split(text)
    header = header or {}
    if header.type and header.type ~= "music" then return nil, "this is a record of the type " .. tostring(header.type) end
    local function number(key, default, low, high)
        local v = other and other[key] or header[key]
        if v == nil then return default end
        v = tonumber(v)
        return v and v >= low and v <= high and v or nil
    end
    local piece = { header = header, title = header.title and tostring(header.title) or "", voices = {}, notes = {},
        A4 = number("A4", Music.A4, 200, 900), koron = number("koron", Music.KORON, 0, 100) }
    local tempo = number("tempo", 100, 5, 1000)
    if not piece.A4 or not piece.koron or not tempo then return nil, "tempo, A4 or koron is not a usable number" end
    piece.tempos = { { at = { 0, 1 }, bpm = tempo, order = 1 } }
    local over, under = tostring(header.meter or "4/4"):match("^(%d+)/(%d+)$")
    if not over or tonumber(over) == 0 or tonumber(under) == 0 then return nil, "no meter: " .. tostring(header.meter) end
    piece.meter = over .. "/" .. under
    piece.bar = frac(over * 4, tonumber(under))
    if header.tonic then
        local why
        piece.tonic, why = Music.pitch(tostring(header.tonic), { koron = piece.koron, A4 = piece.A4 })
        if not piece.tonic then return nil, why end
    end
    local _, skipped = text:sub(1, #text - #body):gsub("\n", "")
    local by_name, count = {}, skipped
    for l in (body .. "\n"):gmatch("(.-)\r?\n") do
        count = count + 1
        if l:find("%S") and not l:find("^%s*#") then
            local name, notes = l:match("^%s*([^:]-)%s*:%s(.*)$")
            if not name or name == "" then return nil, ("line %d: a line begins with the name of its voice and a colon"):format(count) end
            local base, inside = name:match("^(.-)%s*%((.*)%)$")
            base = base or name
            local voice = by_name[base] or newVoice(piece, base)
            by_name[base] = voice
            for part in (inside or ""):gmatch("[^,،]+") do
                local percent = tonumber((plain(part):match("^%s*(%d+)%s*[%%٪]%s*$")))
                local sound = Music.sound(part)
                if percent and percent <= 100 then voice.loud = percent / 100
                elseif sound then voice.sound = sound
                else return nil, ("line %d: no such sound: %s"):format(count, part) end
            end
            local why = line(piece, voice, notes)
            if why then return nil, ("line %d: %s"):format(count, why) end
        end
    end
    local written = tonumber(header.tempo) or 100
    for i = 2, #piece.tempos do piece.tempos[i].bpm = piece.tempos[i].bpm * tempo / written end
    return finish(piece)
end

--- The text of a piece. Notes of one voice that overlap get lines of their own ("piano 2").
function Music.write(piece)
    local header = {}
    for k, v in pairs(piece.header or {}) do header[k] = v end
    header.type, header.title, header.meter = "music", piece.title ~= "" and piece.title or nil, piece.meter
    header.tempo, header.A4 = piece.tempos[1].bpm, piece.A4
    header.koron = piece.koron ~= Music.KORON and piece.koron or nil
    local out, taken = {}, {}
    for _, v in ipairs(piece.voices) do taken[v.name] = true end
    local tempos, late = {}, {} -- late: the tempo changes while a note of the line sounds
    for i = 2, #piece.tempos do tempos[#tempos + 1] = piece.tempos[i] end
    for _, v in ipairs(piece.voices) do
        local lanes, chords, last = {}, {}, nil
        for _, n in ipairs(piece.notes) do
            if n.voice == v.index then
                last = nil
                for i = #chords, math.max(1, #chords - 16), -1 do
                    if same(chords[i].from, n.from) and same(chords[i].len, n.len) then last = chords[i] break end
                end
                if not last then
                    last = { from = n.from, len = n.len }
                    chords[#chords + 1] = last
                end
                last[#last + 1] = Music.name(n.cents, piece.koron)
            end
        end
        for _, c in ipairs(chords) do
            local lane
            for _, l in ipairs(lanes) do if value(l.now) <= value(c.from) then lane = l break end end
            if not lane then lane = { now = { 0, 1 } } lanes[#lanes + 1] = lane end
            lane[#lane + 1] = c
            lane.now = add(c.from, c.len)
        end
        for i, lane in ipairs(lanes) do
            local name = v.name
            if i > 1 then
                local k = i
                repeat name = v.name .. " " .. k k = k + 1 until not taken[name]
                taken[name] = true
            end
            local words, now, bar = {}, { 0, 1 }, piece.bar
            local function word(w, len) words[#words + 1] = w .. (same(len, { 1, 1 }) and "" or ":" .. show(len)) end
            local function barLine()
                if same(bar, now) then words[#words + 1] = "|" bar = add(bar, piece.bar) end
            end
            local function pause(till) -- cut at the bar lines
                while value(till) > value(now) do
                    barLine()
                    local to = value(bar) < value(till) and bar or till
                    word("-", sub(to, now))
                    now = to
                end
            end
            -- a tempo stands in the first line of all; a rest is cut where it changes
            local function rest(till)
                while tempos[1] and value(tempos[1].at) <= value(till) do
                    local t = table.remove(tempos, 1)
                    pause(t.at)
                    if same(t.at, now) then words[#words + 1] = ("@%.10g"):format(t.bpm) else late[#late + 1] = t end
                end
                pause(till)
            end
            for _, c in ipairs(lane) do
                rest(c.from)
                barLine()
                word(table.concat(c, "+"), c.len)
                now = add(now, c.len)
                if value(now) > value(bar) then bar = { 1e9, 1 } end -- a note over the bar line: no more bars in this line
            end
            out[#out + 1] = ("%s (%s, %d%%): %s"):format(name, v.sound, math.floor(v.loud * 100 + 0.5), table.concat(words, " "))
        end
    end
    for _, t in ipairs(late) do tempos[#tempos + 1] = t end
    if #tempos > 0 then -- a line that only counts
        table.sort(tempos, function(a, b) return value(a.at) < value(b.at) end)
        local words, now = {}, { 0, 1 }
        for _, t in ipairs(tempos) do
            if value(t.at) > value(now) then words[#words + 1] = "-:" .. show(sub(t.at, now)) now = t.at end
            words[#words + 1] = ("@%.10g"):format(t.bpm)
        end
        out[#out + 1] = "tempo: " .. table.concat(words, " ")
    end
    return RecordHeader.assemble(header, table.concat(out, "\n") .. "\n")
end

---------------------------------------------------------------- the state: what sounds now

--- Every note as a change and its inverse, in the order of time; an end comes before a beginning at the same moment.
function Music.changes(piece)
    local out = {}
    for i, n in ipairs(piece.notes) do
        out[#out + 1] = { at = n.start, beat = n.from, note = i, by = 1 }
        out[#out + 1] = { at = n.stop, beat = add(n.from, n.len), note = i, by = -1 }
    end
    table.sort(out, function(a, b)
        local x, y = value(a.beat), value(b.beat)
        if x ~= y then return x < y end
        if a.by ~= b.by then return a.by < b.by end
        return a.note < b.note
    end)
    return out
end

--- The notes that sound at a moment.
function Music.sounding(piece, seconds)
    local state, out = {}, {}
    for _, c in ipairs(Music.changes(piece)) do
        if c.at > seconds then break end
        state[c.note] = (state[c.note] or 0) + c.by
    end
    for i, n in ipairs(piece.notes) do if state[i] == 1 then out[#out + 1] = n end end
    return out
end

---------------------------------------------------------------- MIDI

local TICKS = 5040 -- of a beat: every division up to 10 is exact
local BEND = 200 -- cents of a full pitch wheel, as every player starts

local function be(n, bytes)
    local out = {}
    for i = bytes, 1, -1 do out[i] = string.char(n % 256) n = math.floor(n / 256) end
    return table.concat(out)
end
local function variable(n)
    local out = string.char(n % 128)
    n = math.floor(n / 128)
    while n > 0 do out = string.char(128 + n % 128) .. out n = math.floor(n / 128) end
    return out
end

--- A MIDI file, and how many notes had to be tuned wrongly because more than 15 tunings sound at once.
function Music.midi(piece)
    local channels, squeezed = {}, 0
    for c = 0, 15 do if c ~= 9 then channels[#channels + 1] = { c = c, till = -1, keys = {} } end end
    local tracks = {}
    for i, v in ipairs(piece.voices) do tracks[i] = { { 0, 0, "\255\3" .. variable(#v.name) .. v.name } } end
    local function tick(f) return math.floor(value(f) * TICKS + 0.5) end
    for _, n in ipairs(piece.notes) do
        local v = piece.voices[n.voice]
        local half = math.floor(n.cents / 100 + 0.5)
        local key = math.max(0, math.min(127, half + 69))
        local wheel = math.max(0, math.min(16383, 8192 + math.floor((n.cents - half * 100) / BEND * 8192 + 0.5)))
        local from, till = tick(n.from), tick(add(n.from, n.len))
        local program, track = Music.SOUNDS[v.sound].program, tracks[n.voice]
        local use
        if v.sound == "drum" then use = { c = 9, keys = {}, till = -1, program = program, wheel = wheel, drum = true } end
        for pass = 1, 2 do -- first a channel that is tuned like this already
            for _, c in ipairs(channels) do
                if use then break end
                if pass == 1 and c.program == program and c.wheel == wheel and (c.keys[key] or -1) <= from
                    or pass == 2 and c.till <= from then use = c end
            end
        end
        if not use then
            squeezed = squeezed + 1
            use = channels[1]
            for _, c in ipairs(channels) do if c.till < use.till then use = c end end
        end
        if use.program ~= program then track[#track + 1] = { from, 1, string.char(192 + use.c, program) } end
        if use.wheel ~= wheel and not (use.wheel == nil and wheel == 8192) then
            track[#track + 1] = { from, 2, string.char(224 + use.c, wheel % 128, math.floor(wheel / 128)) }
        end
        use.program, use.wheel, use.till = program, wheel, math.max(use.till, till)
        use.keys[key] = till
        track[#track + 1] = { from, 3, string.char(144 + use.c, key, math.max(1, math.floor(v.loud * 127 + 0.5))) }
        track[#track + 1] = { till, 0, string.char(128 + use.c, key, 0) }
    end
    local first = { { 0, 0, "\255\3" .. variable(#piece.title) .. piece.title } }
    local over, under = piece.meter:match("(%d+)/(%d+)")
    local power = math.log(tonumber(under)) / math.log(2)
    if math.abs(power - math.floor(power + 0.5)) < 1e-9 and tonumber(over) < 256 then
        first[#first + 1] = { 0, 1, "\255\88\4" .. string.char(tonumber(over), math.floor(power + 0.5), 24, 8) }
    end
    for _, t in ipairs(piece.tempos) do
        first[#first + 1] = { tick(t.at), 2, "\255\81\3" .. be(math.min(0xFFFFFF, math.floor(6e7 / t.bpm + 0.5)), 3) }
    end
    table.insert(tracks, 1, first)
    local out = { "MThd", be(6, 4), be(1, 2), be(#tracks, 2), be(TICKS, 2) }
    for _, track in ipairs(tracks) do
        for i, e in ipairs(track) do e[4] = i end
        table.sort(track, function(a, b)
            if a[1] ~= b[1] then return a[1] < b[1] end
            if (a[2] == 0) ~= (b[2] == 0) then return a[2] == 0 end -- ends first
            return a[4] < b[4]
        end)
        local bytes, now = {}, 0
        for i, e in ipairs(track) do bytes[i] = variable(e[1] - now) .. e[3] now = e[1] end
        bytes[#bytes + 1] = "\0\255\47\0"
        local data = table.concat(bytes)
        out[#out + 1] = "MTrk" .. be(#data, 4) .. data
    end
    return table.concat(out), squeezed
end

--- The piece of a MIDI file, or nil + why. Loudness is kept for each voice, not for each note.
function Music.fromMidi(bytes)
    local pos = 1
    local function byte()
        local b = bytes:byte(pos)
        if not b then error("the file ends too early", 0) end
        pos = pos + 1
        return b
    end
    local function number(n) local v = 0 for _ = 1, n do v = v * 256 + byte() end return v end
    local function long()
        local v = 0
        for _ = 1, 4 do
            local b = byte()
            v = v * 128 + b % 128
            if b < 128 then return v end
        end
        error("a number is too long", 0)
    end
    local ok, piece = pcall(function()
        if bytes:sub(1, 4) ~= "MThd" then error("not a MIDI file", 0) end
        pos = 5
        local size = number(4)
        local kind, count, division = number(2), number(2), number(2)
        pos = 9 + size
        if kind > 1 then error("a MIDI file with separate songs", 0) end
        if division >= 32768 or division == 0 then error("a MIDI file that counts film pictures, not beats", 0) end
        local p = { header = {}, title = "", voices = {}, notes = {}, tempos = {}, A4 = Music.A4, koron = Music.KORON,
            meter = "4/4", bar = { 4, 1 } }
        local loud, events, names = {}, {}, {}
        local track, final = 0, 0
        while track < count and pos <= #bytes do
            local id = bytes:sub(pos, pos + 3)
            pos = pos + 4
            local stop = number(4) + pos
            if id == "MTrk" then
                track = track + 1
                local now, status = 0, nil
                while pos < stop do
                    now = now + long()
                    local b = byte()
                    if b < 128 then pos = pos - 1 b = status or error("a message without a beginning", 0) end
                    if b == 255 then
                        local meta, n = byte(), long()
                        local data = bytes:sub(pos, pos + n - 1)
                        pos = pos + n
                        status = nil
                        if meta == 81 and n == 3 then
                            local us = data:byte(1) * 65536 + data:byte(2) * 256 + data:byte(3)
                            if us > 0 then
                                p.tempos[#p.tempos + 1] = { at = frac(now, division), bpm = tonumber(("%.6g"):format(6e7 / us)), order = #p.tempos + 1 }
                            end
                        elseif meta == 88 and n >= 2 and now == 0 and data:byte(1) > 0 then
                            p.meter = ("%d/%d"):format(data:byte(1), 2 ^ data:byte(2))
                            p.bar = frac(data:byte(1) * 4, 2 ^ data:byte(2))
                        elseif meta == 3 then
                            names[track] = names[track] or data
                            if track == 1 and p.title == "" then p.title = (data:gsub("%c", " ")) end
                        elseif meta == 47 then
                            pos = stop
                        end
                    elseif b == 240 or b == 247 then
                        local n = long() -- moves pos itself
                        pos = pos + n
                        status = nil
                    elseif b > 240 then
                        error("a message that does not belong in a file", 0)
                    else
                        status = b
                        local what = math.floor(b / 16)
                        local x = byte()
                        local y = (what == 12 or what == 13) and 0 or byte()
                        events[#events + 1] = { now, #events, track, what, b % 16, x, y }
                    end
                end
                final = math.max(final, now)
            end
            pos = stop
        end
        -- a channel belongs to the whole file, not to one track: so all tracks are played together
        table.sort(events, function(x, y)
            if x[1] ~= y[1] then return x[1] < y[1] end
            return x[2] < y[2]
        end)
        local voices, open, ch, used = {}, {}, {}, {}
        for c = 0, 15 do ch[c] = { program = 0, bend = 0, range = BEND } end
        local function voiceOf(t, c)
            local program = c == 9 and "drum" or ch[c].program
            local id = t .. " " .. program
            if not voices[id] then
                local base = (names[t] or ""):gsub("[%c:()#]", " "):gsub("^%s+", ""):gsub("%s+$", "")
                if base == "" then base = "voice" end
                local full, k = base, 2
                while used[full] do full = base .. " " .. k k = k + 1 end
                used[full] = true
                local v = newVoice(p, full)
                v.track = t
                v.sound = program == "drum" and "drum" or program >= 72 and program < 80 and "flute"
                    or program >= 8 and program < 16 and "bell"
                    or (program >= 16 and program < 24 or program >= 40 and program < 45 or program >= 48 and program < 72) and "organ"
                    or "string"
                voices[id] = v
            end
            return voices[id]
        end
        local function off(slot, now)
            local n = open[slot] and table.remove(open[slot], 1)
            if n and now > n.tick then
                n.len = frac(now - n.tick, division)
                p.notes[#p.notes + 1] = n
            end
        end
        local begun = 0
        for _, e in ipairs(events) do
            local now, t, what, c, x, y = e[1], e[3], e[4], e[5], e[6], e[7]
            local slot = c * 128 + x
            if what == 9 and y > 0 then
                begun = begun + 1
                if begun > Music.MAX_NOTES then error("too many notes", 0) end
                local v = voiceOf(t, c)
                open[slot] = open[slot] or {}
                table.insert(open[slot], { tick = now, from = frac(now, division), voice = v.index,
                    cents = (x - 69) * 100 + ch[c].bend / 8192 * ch[c].range })
                loud[v.index] = math.max(loud[v.index] or 0, y)
            elseif what == 8 or what == 9 then off(slot, now)
            elseif what == 12 then ch[c].program = x
            elseif what == 14 then ch[c].bend = y * 128 + x - 8192
            elseif what == 11 then
                if x == 101 or x == 100 then ch[c][x] = y
                elseif x == 6 and ch[c][101] == 0 and ch[c][100] == 0 then ch[c].range = y * 100 end
            end
        end
        for slot, list in pairs(open) do -- notes without an end stop with the file
            while #list > 0 do off(slot, final) end
        end
        -- the voices in the order of the tracks
        local place, by_track = {}, {}
        for i, v in ipairs(p.voices) do by_track[i] = v end
        table.sort(by_track, function(x, y)
            if x.track ~= y.track then return x.track < y.track end
            return x.index < y.index
        end)
        for i, v in ipairs(by_track) do place[v.index] = i end
        local louder = {}
        for i, v in pairs(loud) do louder[place[i]] = v end
        for i, v in ipairs(by_track) do v.index = i end
        for _, n in ipairs(p.notes) do n.voice = place[n.voice] end
        p.voices, loud = by_track, louder
        for i, v in pairs(loud) do p.voices[i].loud = math.floor(v / 1.27 + 0.5) / 100 end
        if not p.tempos[1] or p.tempos[1].at[1] > 0 then table.insert(p.tempos, 1, { at = { 0, 1 }, bpm = 120, order = 0 }) end
        return p
    end)
    if not ok then return nil, piece end
    return finish(piece)
end

---------------------------------------------------------------- sound

--- A WAV file: 16 bits, one channel. step (optional) is called again and again, so that a screen can stay alive.
function Music.wav(piece, rate, step)
    step = step or function() end
    rate = rate or 44100
    local total = math.ceil((piece.seconds + 0.5) * rate)
    local mix = {}
    for i = 1, total do mix[i] = 0 end
    local pi2, exp, cos, sin = 2 * math.pi, math.exp, math.cos, math.sin
    for _, n in ipairs(piece.notes) do
        step()
        local v = piece.voices[n.voice]
        local s = Music.SOUNDS[v.sound]
        local first = math.floor(n.start * rate + 0.5)
        local hold = math.max(1, math.floor((n.stop - n.start) * rate + 0.5))
        local release = math.floor(0.06 * rate)
        local count = math.min(hold + release, total - first)
        local attack = math.max(1, math.floor((s.attack or 0.004) * rate))
        local ratios = s.ratios
        local sum, parts = 0, {}
        for k = 1, ratios and #ratios or s.n do
            local r = ratios and ratios[k] or k
            local w = pi2 * n.hz * r / rate
            if w < math.pi * 0.9 then
                local weight = 1 / k ^ s.fall
                sum = sum + weight
                parts[#parts + 1] = { w, weight, s.ring and exp(-6.9 * (1 + s.damp * (k - 1)) / (s.ring * rate)) or 1 }
            end
        end
        for _, part in ipairs(parts) do
            -- a wave that dies away: each value from the two before it
            local w, keep = part[1], part[3]
            local a, b = 2 * keep * cos(w), -keep * keep
            local y1, y2 = 0, -sin(w) / keep
            local gain = part[2] / sum * v.loud
            for i = 0, count - 1 do
                local y = i == 0 and 0 or a * y1 + b * y2
                if i > 0 then y2 = y1 y1 = y end
                local shape = i < attack and i / attack or 1
                if i >= hold then shape = shape * (1 - (i - hold) / release) end
                mix[first + i + 1] = mix[first + i + 1] + y * gain * shape
            end
        end
    end
    local peak = 0
    for i = 1, total do
        local x = mix[i]
        if x > peak then peak = x elseif -x > peak then peak = -x end
    end
    local scale = 32767 * math.min(0.9 / math.max(peak, 1e-9), 1)
    local out, piecewise, n = {}, {}, 0
    local char, floor = string.char, math.floor
    for i = 1, total do
        local x = floor(mix[i] * scale + 0.5) % 65536
        piecewise[n + 1], piecewise[n + 2] = char(x % 256), char(floor(x / 256))
        n = n + 2
        if n == 4096 or i == total then
            out[#out + 1] = table.concat(piecewise, "", 1, n)
            n = 0
            step()
        end
    end
    local function le(x, bytes) local t = {} for i = 1, bytes do t[i] = char(x % 256) x = floor(x / 256) end return table.concat(t) end
    local data = table.concat(out)
    return "RIFF" .. le(36 + #data, 4) .. "WAVEfmt " .. le(16, 4) .. le(1, 2) .. le(1, 2) .. le(rate, 4) .. le(rate * 2, 4)
        .. le(2, 2) .. le(16, 2) .. "data" .. le(#data, 4) .. data
end

return Music
