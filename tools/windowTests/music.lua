-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The Music program: shown, stepped, played with a pretended player, set, and a MIDI file opened from Files.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local Sound = require("apps/kos/sound")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

local played, stopped = {}, 0
Sound._device = { play = function(path, ms) played[#played + 1] = { path, ms } return true end, stop = function() stopped = stopped + 1 end }

--- A button or a text of the front window by its words.
local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function window() return W.list[#W.list] end
local function press(words)
    local b = find(window(), words)
    check(b and b.callback, "button " .. words)
    if b and b.callback then b.callback() end
end

local app
for _, a in ipairs(Registry:getApps()) do if a.id == "music" then app = a end end
check(app, "in the list of programs")
Registry:launch(app, { force = true })
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
add(1, function()
    check(find(window(), "Ode to Joy"), "title")
    check(find(window(), "329.63 Hz"), "E4 has 329.63 Hz")
    shot("start")
    press("Step") press("Step") press("Step")
    check(find(window(), "392.00 Hz"), "the third next moment is G4")
    press("Reset")
    press("Play")
end)
add(4, function()
    check(#played == 1 and played[1][2] == 0, "played once from the beginning: " .. #played)
    local f = played[1] and io.open(played[1][1], "rb")
    check(f and f:read(4) == "RIFF", "a sound file")
    if f then f:close() end
    check(find(window(), "Pause"), "it plays")
    shot("playing")
    local before = stopped
    press("Pause")
    check(stopped == before + 1, "pause is silence")
    press("Parameters")
end)
add(1, function()
    shot("parameters")
    press("Formulas")
    window():close(true)
    local Music = require("apps/kos/music")
    local text = "---record\ntype: music\ntitle: Test\ntempo: 60\n---\na (flute): C4 Ek4:3 | G4+C5:2\n"
    local f = io.open("/tmp/windowTests/test.mid", "wb")
    f:write((Music.midi(Music.read(text))))
    f:close()
    local choice = require("apps/kos/filehandlers"):choices("/tmp/windowTests/test.mid")[1]
    check(choice and choice.id == "app:music", "Music opens MIDI files")
    if choice then choice.open() end
end)
add(1, function()
    check(find(window(), "Test"), "the MIDI file is shown")
    press("Step")
    check(find(window(), "Ek4"), "with its quarter tone")
    shot("midi")
    press("Play")
end)
add(3, function()
    local before = stopped
    window():close(true)
    check(stopped > before, "closing is silence")
    log(n .. " checks, " .. failed .. " failed")
    io.stderr:write(n .. " checks, " .. failed .. " failed\n")
    UIManager:quit(0)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("ERROR", err) UIManager:quit(1) return end
        go()
    end)
end
go()
