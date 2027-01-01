-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Music: the screen of apps/kos/music.lua. The piece as bars over time (higher = higher pitch), what sounds now with its
name, frequency and ratio, and the sound itself. Opens .music and .mid files; a MIDI file is translated first.
]]
local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local LatexArt = require("apps/kos/latexart")
local Music = require("apps/kos/music")
local SimWindow = require("apps/kos/simwindow")
local Sound = require("apps/kos/sound")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local time = require("ui/time")
local logger = require("logger")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "music", is_doc_only = false }

local PIECES = { "odeToJoy", "shur", "justIntonation" }
local NAMES = { odeToJoy = _("Ode to Joy"), shur = _("Shur"), justIntonation = _("Ratios"), file = _("My file") }

local folder -- of the pieces that come along
local cfg = { piece = NAMES.odeToJoy, tempo = 112, A4 = 440, koron = 50 }
local text -- of the piece that is shown
local own -- { text =, path = } of a file that was opened

local function say(message) UIManager:show(InfoMessage:new{ text = message }) end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

--- The text of a file, translated when it is MIDI. nil + why.
local function load(path)
    local s = readFile(path)
    if not s then return nil, _("The file can't be read.") end
    if s:sub(1, 4) == "MThd" then
        local piece, why = Music.fromMidi(s)
        if not piece then return nil, why end
        s = Music.write(piece)
    end
    local piece, why = Music.read(s)
    if not piece then return nil, why end
    return s, piece
end

--- Takes a text: tempo, A4 and koron become what it says.
local function take(s, piece)
    text = s
    cfg.tempo, cfg.A4, cfg.koron = piece.tempos[1].bpm, piece.A4, piece.koron
end

local function choose()
    for _i, id in ipairs(PIECES) do
        if cfg.piece == NAMES[id] then
            local s, piece = load(folder .. "/pieces/" .. id .. ".music")
            if s then take(s, piece) end
            return
        end
    end
    if own then take(own.text, Music.read(own.text)) end
end

local function make(at)
    if not text then choose() end
    local piece = assert(Music.read(text, cfg))
    return { piece = piece, t = at or 0, part = 0 }
end

---------------------------------------------------------------- sound

-- the sound is made a little at a time, so the window stays alive; job is replaced when something else is asked for
local job

local function silence(sim)
    job = nil
    sim.since, sim.waiting = nil, nil
    Sound.stop()
end

local function start(sim)
    local mine = {}
    job = mine
    local function run()
        sim.waiting = nil
        sim.since, sim.from = time.now(), sim.t
        sim.sounds = sim.wav and Sound.play(sim.wav, math.floor(sim.t * 1000)) or false
    end
    if sim.t >= sim.piece.seconds then sim.t = 0 end
    if sim.wav then return run() end
    sim.waiting = true
    local maker = coroutine.create(function()
        local last = time.now()
        return Music.wav(sim.piece, sim.piece.seconds > 60 and 22050 or 44100, function()
            if time.now() - last > time.ms(30) then
                coroutine.yield()
                last = time.now()
            end
        end)
    end)
    local function go()
        if job ~= mine then return end
        local ok, wav = coroutine.resume(maker)
        if not ok then logger.warn("Music:", wav) return run() end
        if coroutine.status(maker) ~= "dead" then return UIManager:scheduleIn(0.005, go) end
        local path = DataStorage:getDataDir() .. "/cache/music.wav"
        local f = io.open(path, "wb")
        if f then
            f:write(wav)
            f:close()
            sim.wav = path
        end
        run()
    end
    go()
end

local function advance(sim)
    if not sim.since then return false end -- the sound is still being made
    sim.t = sim.from + time.to_s(time.now() - sim.since)
    if sim.t >= sim.piece.seconds then -- from the beginning again
        sim.t = 0
        start(sim)
    end
end

--- To the next moment at which something changes.
local function step(sim)
    for _i, c in ipairs(Music.changes(sim.piece)) do
        if c.by == 1 and c.at > sim.t + 1e-6 then
            sim.t = c.at
            if sim.since then start(sim) end
            return
        end
    end
    sim.t = 0
end

---------------------------------------------------------------- picture

local SPAN = 12 -- seconds that are shown at once

local function scene(sim)
    local p = sim.piece
    local low, high = math.huge, -math.huge
    for _i, n in ipairs(p.notes) do low, high = math.min(low, n.cents), math.max(high, n.cents) end
    low, high = low - 250, high + 250
    local span = math.min(SPAN, p.seconds)
    local from = math.floor(sim.t / span) * span
    local S = LatexArt.scene{ xmin = 0, xmax = 1, ymin = low, ymax = high }
    local function x(t) return 0.08 + (t - from) / span * 0.9 end
    for c = math.ceil((low + 900) / 1200) * 1200 - 900, high, 1200 do -- a line at every C
        S:line(0.08, c, 0.98, c, { gray = 0.8 })
        S:text(0.04, c, Music.name(c))
    end
    for _i, n in ipairs(p.notes) do
        if n.stop > from and n.start < from + span then
            local a, b = x(math.max(n.start, from)), x(math.min(n.stop, from + span))
            local now = n.start <= sim.t and n.stop > sim.t and (sim.since or sim.t > 0)
            local tall = (high - low) / 45
            S:rect(a, n.cents - tall / 2, math.max(b - a - 0.004, 0.003), tall, { fill = true, gray = now and 0 or 0.35 + 0.4 * (n.voice - 1) / #p.voices })
        end
    end
    S:line(x(sim.t), low, x(sim.t), high, { width = 2 })
    return S
end

local function formulas(sim)
    local p = sim.piece
    local lines = { p.title .. (p.header.by and " · " .. tostring(p.header.by) or "") }
    lines[2] = ("%d:%04.1f / %d:%04.1f · %.4g beats per minute%s"):format(math.floor(sim.t / 60), sim.t % 60,
        math.floor(p.seconds / 60), p.seconds % 60, p.tempos[1].bpm,
        sim.waiting and " · " .. _("making the sound…") or sim.since and not sim.sounds and " · " .. _("no sound on this device") or "")
    local now = Music.sounding(p, sim.t)
    for i = 1, math.min(#now, 4) do
        local n = now[i]
        lines[#lines + 1] = ("%s %s: %.4g·2^(%.5g/1200) = %.2f Hz%s"):format(p.voices[n.voice].name, Music.name(n.cents, p.koron), p.A4,
            n.cents, n.hz, i > 1 and (" · %.4f×%s"):format(n.hz / now[1].hz, Music.name(now[1].cents, p.koron)) or "")
    end
    if #now == 0 then lines[#lines + 1] = _("silence") end
    return lines
end

---------------------------------------------------------------- what can be set

local function specs()
    local options = {}
    for i, id in ipairs(PIECES) do options[i] = NAMES[id] end
    if own then options[#options + 1] = NAMES.file end
    return {
        { key = "piece", name = _("Piece"), options = options },
        { key = "tempo", name = _("Beats per minute"), min = 20, max = 300, step = 1 },
        { key = "A4", name = _("The note A4"), unit = "Hz", min = 400, max = 480, step = 1 },
        { key = "koron", name = _("How far a koron lowers"), unit = "cents", min = 20, max = 80, step = 1 },
    }
end

local function changed(sim, key)
    local playing, beat = sim.since or sim.waiting, sim.t / sim.piece.seconds
    silence(sim)
    if key == "piece" then choose() end
    local new = make()
    if key ~= "piece" then new.t = beat * new.piece.seconds end
    if playing then start(new) end
    return new
end

local function save(sim, extension, data)
    require("apps/kos/choosefile").choose({ mode = "save", title = _("Save as"), extensions = { extension },
        start = own and own.path, name = (sim.piece.title ~= "" and sim.piece.title:gsub("[/%c]", " ") or "piece") .. "." .. extension },
        function(paths)
            if not paths[1] then return end
            local f, err = io.open(paths[1], "wb")
            if f then f:write(data) f:close() end
            say(f and _("Saved: ") .. paths[1] or tostring(err))
        end)
end

local function open(path)
    local s, piece = load(path)
    if not s then return say(_("This is not music that can be read:") .. "\n" .. tostring(piece)) end
    own = { text = s, path = path }
    cfg.piece = NAMES.file
    take(s, piece)
    return true
end

local function window(fresh)
    local list = specs()
    SimWindow.open{
        id = "music", fresh = fresh,
        keep = function(sim) return { t = sim.t, text = own and own.text, path = own and own.path } end,
        again = function(sim, data) sim.t = math.max(0, math.min(sim.piece.seconds, data.t)) end,
        before = function(record) -- the piece first: it brings its own tempo, which the kept one then replaces
            local data = record.data or {}
            if data.text and Music.read(data.text) then own = { text = data.text, path = data.path } end
            list[1].options = specs()[1].options
            for _i, name in ipairs(list[1].options) do
                if name == record.values.piece then cfg.piece = name end
            end
            choose()
        end,
        title = _("Music"), make = make, advance = advance, step = step, scene = scene, formulas = formulas,
        params = list, values = cfg, changed = changed, paper = 5,
        time = {
            now = function(sim) return sim.t end, length = function(sim) return sim.piece.seconds end,
            say = function(t, length) return ("%d:%02d / %d:%02d"):format(math.floor(t / 60), t % 60, math.floor(length / 60), length % 60) end,
            go = function(sim, t, last)
                sim.playing = sim.playing or sim.since or sim.waiting -- quiet while the finger looks for the place
                if sim.since or sim.waiting then silence(sim) end
                sim.t = t
                if last and sim.playing then sim.playing = nil start(sim) end
            end,
        },
        played = function(sim, on) if on then start(sim) else silence(sim) end end,
        export = function(sim) return LatexArt.tikz(scene(sim)) end,
        actions = {
            { text = _("Open…"), means = "open", callback = function(_sim, set, stop)
                require("apps/kos/choosefile").choose({ mode = "open", title = _("Open music"), extensions = { "music", "mid", "midi" } },
                    function(paths)
                        if not paths[1] then return end
                        stop()
                        if open(paths[1]) then
                            list[1].options = specs()[1].options
                            set(make())
                        end
                    end)
            end },
            { text = _("Save as text"), means = "text", callback = function(sim) save(sim, "music", Music.write(sim.piece)) end },
            { text = _("Save as MIDI"), means = "music", callback = function(sim)
                local data, wrong = Music.midi(sim.piece)
                if wrong > 0 then say(("%d notes are out of tune in MIDI: it knows only 15 tunings at once."):format(wrong)) end
                save(sim, "mid", data)
            end },
        },
    }
end

function App:init()
    folder = self.path or "plugins/music.koplugin"
    local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
    if ok then
        FileHandlers:register{ id = "music", title = _("Music"), extensions = { "music", "mid", "midi" },
            open = function(file) self:openFile(file) end }
    end
end

function App:launchApp() window() end

function App:openFile(path) if open(path) then window(true) end end

return App
