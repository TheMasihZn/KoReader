-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Music as text (apps/kos/music.lua): reading, the changes and their inverses, MIDI there and back, the sound's frequencies.
    luajit tests/kos/musictest.lua            the cases of functions/musicLanguage.function too, when they are there
    luajit tests/kos/musictest.lua write      makes the .output of the function again
]]
package.path = "frontend/?.lua;" .. package.path
local Music = require("apps/kos/music")
local JSON = require("apps/kos/qstate")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local function near(a, b, by, what) check(math.abs(a - b) <= by, what .. ": " .. a .. " instead of " .. b) end
local function head(more) return "---record\ntype: music\n" .. (more or "") .. "---\n" end
local function pieceOf(name)
    local f = assert(io.open("plugins/music.koplugin/pieces/" .. name .. ".music", "rb"))
    local s = f:read("*a")
    f:close()
    return assert(Music.read(s))
end

---------------------------------------------------------------- pitches
local set = { koron = 50, A4 = 440, tonic = -900 }
for text, cents in pairs{ A4 = 0, a = 0, C4 = -900, ["do"] = -900, ["دو"] = -900, sol4 = -200, ["سل۴"] = -200, ["سی‌بمل4"] = 100, Bb4 = 100,
    Bk4 = 150, ["سی‌کرن"] = 150, Fs4 = -350, ["فاسری4"] = -350, ["F#4"] = -300, ["فادیز۴"] = -300, A5 = 1200, ["3/2"] = -900 + 701.9550009,
    ["880hz"] = 1200, ["C4^-14"] = -914, ["ر"] = -700, ["re"] = -700 } do
    near(Music.pitch(text, set) or 1e9, cents, 1e-6, text)
end
for _, text in ipairs{ "H4", "", "C#x", "0/3", "hz", "C4^x" } do check(not Music.pitch(text, set), "no pitch: " .. text) end
for cents = -4000, 4000, 25 do near(Music.pitch(Music.name(cents, 50), set), cents, 1e-6, "name of " .. cents) end
near(Music.pitch(Music.name(-37.25), set), -37.25, 1e-6, "name with cents")

---------------------------------------------------------------- what is refused, and where
for _, c in ipairs{
    { "a: C4 D4 |\na: E4 | F4 |", "line 5: a bar has 1 beats, not 3" }, { "a: C4 D4 E4 F4 |", "line 4: a bar has 4 beats, not 3" },
    { "a: [ C4", "line 4: a [ without ]" }, { "a: C4 ]", "line 4: a ] without [" }, { "a: X4", "line 4: no pitch: X4" },
    { "a (kazoo): C4", "line 4: no such sound: kazoo" }, { "C4 D4", "line 4: a line begins with the name of its voice and a colon" },
    { "a: C4:0", "line 4: no note: C4:0" }, { "a: 3/2", "line 4: a ratio needs a tonic: 3/2" }, { "", "no notes" },
    { "a: [ [ [ C4 ]x999 ]x999 ]x999", "line 4: too many notes" }, { "a: C4:600 C4:600", nil }, { "a: C4:900 C4:900", "longer than 10 minutes" },
} do
    local p, why = Music.read("---record\nmeter: 3/4\n---\n" .. c[1])
    if c[2] then check(not p and why == c[2], c[1] .. ": " .. tostring(why)) else check(not p == not nil or why, c[1]) end
end
check(not Music.read("---record\ntype: chat\n---\na: C4"), "another type of record")

---------------------------------------------------------------- times
local p = assert(Music.read(head("tempo: 60\n") .. "a: C4:1/3 D4:1/3 E4:1/3 | @120 F4 G4\nb: -:1 A3:0.5\n# a remark"))
local seen = {}
for _, x in ipairs(p.notes) do seen[Music.name(x.cents)] = x end
near(seen.F4.start, 1, 1e-12, "three thirds are one beat")
near(seen.G4.start, 1.5, 1e-12, "faster after @120")
near(seen.A3.stop, 1.25, 1e-12, "a tempo holds for every voice")
near(assert(Music.read(head("tempo: 60\n") .. "a: C4 @120 D4", { tempo = 30 })).seconds, 3, 1e-9, "another tempo keeps the proportions")

---------------------------------------------------------------- state: the changes and their inverses
for _, name in ipairs{ "odeToJoy", "shur", "justIntonation" } do
    local piece = pieceOf(name)
    local state, sum = {}, 0
    local changes = Music.changes(piece)
    for _, c in ipairs(changes) do
        state[c.note] = (state[c.note] or 0) + c.by
        sum = sum + c.by
        check(state[c.note] == 0 or state[c.note] == 1, name .. ": a note sounds once")
    end
    check(sum == 0 and #changes == 2 * #piece.notes, name .. ": all changes together are nothing")
    -- backwards: the state minus the change is the state before
    for i = #changes, 1, -1 do state[changes[i].note] = state[changes[i].note] - changes[i].by end
    for i = 1, #piece.notes do check(state[i] == 0, name .. ": back to silence") end
    for t = 0.05, piece.seconds, 0.73 do -- against a direct look at the notes
        local direct = 0
        for _, x in ipairs(piece.notes) do if x.start <= t and x.stop > t then direct = direct + 1 end end
        check(#Music.sounding(piece, t) == direct, name .. " at " .. t)
    end
end

---------------------------------------------------------------- there and back
local function same(a, b, cents, what)
    check(#a.notes == #b.notes, what .. ": as many notes")
    for i, x in ipairs(a.notes) do
        local y = b.notes[i] or {}
        if not y.from or x.from[1] ~= y.from[1] or x.from[2] ~= y.from[2] or x.len[1] ~= y.len[1] or x.len[2] ~= y.len[2]
            or math.abs(x.cents - y.cents) > cents or a.voices[x.voice].name ~= b.voices[y.voice].name then
            return check(false, what .. ": note " .. i)
        end
    end
    near(b.seconds, a.seconds, 1e-3, what .. ": as long")
end
for _, name in ipairs{ "odeToJoy", "shur", "justIntonation" } do
    local piece = pieceOf(name)
    local text = Music.write(piece)
    same(piece, assert(Music.read(text)), 1e-6, name .. " as text")
    check(Music.write(assert(Music.read(text))) == text, name .. ": writing again changes nothing")
    local midi, wrong = Music.midi(piece)
    check(wrong == 0, name .. ": every tuning fits")
    same(piece, assert(Music.fromMidi(midi)), 0.0125, name .. " as MIDI") -- half a step of the pitch wheel
end
-- voices that overlap themselves, a tempo that changes while notes sound, notes over the bar line
local hard = assert(Music.read(head("meter: 3/4\ntempo: 90\n") .. "a: C4:3 | -:1 @60 -:2\nb: E4:2 F4:2 G4:2\nb2: -:1/3 E4:2 F4"))
hard.notes[3].voice, hard.notes[2].voice = 1, 1
local again, why = Music.read(Music.write(hard))
check(again and #again.notes == #hard.notes, "overlapping notes: " .. tostring(why))
near(again and again.seconds or 0, hard.seconds, 1e-9, "tempo inside a note")
-- a file by hand: running status, note on with loudness 0 as an end, 96 ticks, tempo 500000, a note without an end
local hand = "MThd\0\0\0\6\0\0\0\1\0\96MTrk\0\0\0\28\0\255\81\3\7\161\32\0\144\60\100\96\60\0\0\64\100\129\64\64\0\0\67\100\96\255\47\0"
local h = assert(Music.fromMidi(hand))
check(#h.notes == 3 and h.tempos[1].bpm == 120, "MIDI by hand")
near(h.notes[2].stop, 1.5, 1e-9, "a time of two bytes")
for i = 1, #hand - 1 do Music.fromMidi(hand:sub(1, i)) end -- a cut file is an answer, never an error
check(not Music.fromMidi("RIFF"), "not MIDI")
local exclusive = "MThd\0\0\0\6\0\0\0\1\0\96MTrk\0\0\0\19\0\240\4\1\2\3\247\0\144\60\100\96\128\60\0\0\255\47\0"
near(assert(Music.fromMidi(exclusive)).notes[1].start, 0, 0, "a message for one instrument takes no time")

---------------------------------------------------------------- the sound: strength of a frequency (Goertzel)
local function strength(wav, rate, hz, from, to)
    local a, b, c = 0, 0, 2 * math.cos(2 * math.pi * hz / rate)
    for i = math.floor(from * rate), math.floor(to * rate) do
        local lo, hi = wav:byte(45 + 2 * i, 46 + 2 * i)
        local x = lo + 256 * hi
        if x >= 32768 then x = x - 65536 end
        a, b = x + c * a - b, a
    end
    return math.sqrt(math.max(0, a * a + b * b - c * a * b))
end
local rate = 22050
for text, hz in pairs{ A4 = 440, Ak4 = 440 * 2 ^ (-50 / 1200), ["Bk4"] = 440 * 2 ^ (150 / 1200), ["300hz"] = 300 } do
    local wav = Music.wav(assert(Music.read(head("tempo: 60\n") .. "a (organ): " .. text .. ":2")), rate)
    local best, at = 0, 0
    for cents = -100, 100, 5 do
        local s = strength(wav, rate, hz * 2 ^ (cents / 1200), 0.2, 1.8)
        if s > best then best, at = s, cents end
    end
    check(at == 0, text .. ": the sound is " .. at .. " cents off")
end
check(#Music.wav(assert(Music.read(head("tempo: 60\n") .. "a: C4:1")), 8000) == 44 + 2 * 12000, "length of the file")

---------------------------------------------------------------- the function's cases
local base = "functions/musicLanguage.function/musicLanguage"
local function answer(case)
    local piece, wrong = Music.read(case.text, case.other)
    if not piece then return { error = wrong } end
    local function round(x) return tonumber(("%.6f"):format(x)) end
    local out = { seconds = round(piece.seconds), notes = {}, text = Music.write(piece) }
    for i, x in ipairs(piece.notes) do
        out.notes[i] = { voice = piece.voices[x.voice].name, start = round(x.start), stop = round(x.stop), cents = round(x.cents), hz = round(x.hz) }
    end
    if case.at then
        out.sounding = {}
        for i, x in ipairs(Music.sounding(piece, case.at)) do out.sounding[i] = Music.name(x.cents, piece.koron) end
    end
    return out
end
local f = io.open(base .. ".input", "rb")
if f then
    local out = {}
    for case in f:lines() do out[#out + 1] = JSON.encode(answer(JSON.decode(case))) end
    f:close()
    check(#out > 0, "the function has cases")
    local made = table.concat(out, "\n") .. "\n"
    if arg[1] == "write" then
        local w = assert(io.open(base .. ".output", "wb"))
        w:write(made)
        w:close()
    else
        local o = assert(io.open(base .. ".output", "rb"))
        check(o:read("*a") == made, "the answers of the function")
        o:close()
    end
end
print(("music: %d checks, %d failed"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
