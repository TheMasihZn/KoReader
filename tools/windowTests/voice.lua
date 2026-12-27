-- Voice notes with a pretended recorder, and the captions of what is said over a window.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local VoiceNotes = require("apps/kos/voicenotes")
local Captions = require("apps/kos/captions")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

local root = OUT .. "/q-voice"
G_reader_settings:saveSetting("q_root", root)
os.execute("rm -rf '" .. root .. "'; mkdir -p '" .. root .. "/voice/notes/2026-12-27'")
local function note(name, ms, words)
    local wave = {}
    for i = 1, 64 do wave[i] = math.floor(15 + 14 * math.sin(i / 3)) end
    local h = io.open(root .. "/voice/notes/2026-12-27/" .. name .. ".json", "w")
    h:write('{"ms":' .. ms .. ',"wave":[' .. table.concat(wave, ",") .. '],"at":"2026-12-27T03:00:00+01:00","text":' .. words .. ',"lang":"fa"}\n')
    h:close()
end
note("030000", 7000, '"این یک پیام صوتی است."')
note("030100", 12000, '"The second note, a little longer, so that its words need more than a single line in the bubble."')

local calls = {}
VoiceNotes._device = {
    start = function() calls[#calls + 1] = "start" return 2 end,
    progress = function() return "1500 20" end,
    stop = function() calls[#calls + 1] = "stop" note("030200", 1500, "null") return root .. "/voice/notes/2026-12-27/030200.wav" end,
    cancel = function() calls[#calls + 1] = "cancel" end,
}
local app
for _, a in ipairs(Registry:getApps()) do if a.id == "voicenotes" then app = a end end
check(app, "in the list of programs")
Registry:launch(app, { force = true })
local function window() return W.list[#W.list] end
local function find(widget, test, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if test(widget) then return widget end
    for i = 1, #widget do local hit = find(widget[i], test, (depth or 0) + 1) if hit then return hit end end
end
local function mic() return find(window(), function(w) return w.button and w.app and w.app.mic == w end) end
local function bubbles()
    local c = 0
    find(window(), function(w) if w.note and w.words then c = c + 1 end end)
    return c
end
local Geom = require("ui/geometry")
local function touch(kind, dx, dy)
    local b = mic():button()
    local pos = Geom:new{ x = b.x + b.w / 2 + (dx or 0), y = b.y + b.h / 2 + (dy or 0), w = 0, h = 0 }
    mic():handleEvent(require("ui/event"):new("Gesture", { ges = kind, pos = pos, relative = { x = dx or 0, y = dy or 0 }, time = require("ui/time").now() }))
end
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
add(1, function()
    check(bubbles() == 2, "two notes: " .. bubbles())
    check(mic(), "the microphone")
    local d = window().dimen
    check(mic():button().y > d.y + d.h * 0.7, "the microphone is in the last row")
    shot("notes")
    touch("touch")
end)
add(0.5, function()
    check(calls[1] == "start" and mic().app.state == "holding", "holding records")
    shot("recording")
    touch("hold_release")
end)
add(0.5, function()
    check(calls[2] == "stop" and bubbles() == 3, "letting go keeps it: " .. bubbles())
    touch("touch")
    touch("pan", -Screen:getWidth() / 2, 0)
end)
add(0.5, function()
    check(calls[4] == "cancel" and mic().app.state == "idle", "sliding left throws it away")
    touch("touch")
    touch("pan", 0, -Screen:getHeight() / 3)
    check(mic().app.state == "locked", "sliding up locks")
    touch("pan_release", 0, -Screen:getHeight() / 3)
    check(mic().app.state == "locked", "letting go then changes nothing")
    shot("locked")
    touch("tap")
    check(mic().app.state == "idle" and calls[#calls] == "stop", "the button ends it")
    local st = { lines = {}, interim = nil }
    Captions.update(st)
    Captions.update{ lines = { { text = "هر صفحه‌ای که می‌روم باید متن حرفم را داشته باشد." } }, interim = "and now the next words" }
end)
add(0.5, function()
    local card, at
    for i, w in ipairs(UIManager._window_stack) do if w.widget.name == "voice_captions" then card, at = w.widget, i end end
    check(card and at == #UIManager._window_stack, "the words lie over every window")
    if card then
        check(card.dimen.x >= 0 and card.dimen.x + card.dimen.w <= Screen:getWidth() and card.dimen.y >= 0, "on the screen")
        local area = W.workArea()
        check(card.dimen.y + card.dimen.h <= area.y + area.h, "above the taskbar")
        check(card.dimen.h < Screen:getHeight() / 4, "only as large as its words")
    end
    shot("captions")
    Captions.hide()
    check(not card or not UIManager:isWidgetShown(card), "and go away")
end)
-- more notes than fit: a swipe through UniOS's own way for touches shows the older ones
local function swipe(direction)
    local d = window().dimen
    UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = "swipe", direction = direction, distance = 300,
        pos = Geom:new{ x = d.x + math.floor(d.w / 2), y = d.y + math.floor(d.h / 2), w = 0, h = 0 }, time = require("ui/time").now() }))
end
local function shown(name) return find(window(), function(w) return w.note and w.words and w.note.path:find(name, 1, true) end) end
add(0.5, function()
    for i = 1, 40 do note(("04%02d00"):format(i), 3000, '"Note number ' .. i .. '."') end
    window():refresh()
end)
add(0.5, function()
    check(shown("044000") and not shown("030000"), "the newest are shown first")
    swipe("south")
end)
add(0.5, function()
    check(not shown("044000"), "a swipe down goes to older ones")
    shot("older")
    for _ = 1, 40 do swipe("south") UIManager:forceRePaint() end
end)
add(0.5, function()
    check(shown("030000"), "down to the oldest")
    for _ = 1, 40 do swipe("north") UIManager:forceRePaint() end
end)
add(0.5, function() check(shown("044000"), "and back") end)
add(0.5, function()
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("FAIL", err) UIManager:quit(1) return end
        go()
    end)
end
go()
