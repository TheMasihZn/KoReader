-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Voice notes: voice messages like Telegram's (apps/kos/voicenotes.lua). Bubbles with a ▶ button, the waveform, the length,
the time and what was said; at the bottom the microphone: hold to record, let go to keep, slide left to throw away,
slide up to keep recording without holding (■ ends it).
]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local VoiceNotes = require("apps/kos/voicenotes")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local Screen = Device.screen

local App = WidgetContainer:extend{ name = "voicenotes", is_doc_only = false }

local GREY = Blitbuffer.COLOR_GRAY
local DARK = Blitbuffer.COLOR_BLACK
local LIGHT = Blitbuffer.COLOR_LIGHT_GRAY
local BUBBLE = Blitbuffer.gray and Blitbuffer.gray(0.08) or Blitbuffer.COLOR_WHITE

local function dp(n) return Quantum.scale(n) end

local function text(t, x, y, bb, size, color, bold)
    local face = Font:getFace("cfont", size)
    RenderText:renderUtf8Text(bb, x, y + face.size, face, t, true, bold, color or DARK)
end

-- the bars of a waveform, `played` 0..1 of them dark
local function paintWave(bb, x, y, w, h, wave, played)
    local n = #wave
    if n == 0 then return end
    local step = w / n
    local bw = math.max(1, math.floor(step * 0.6))
    for i, v in ipairs(wave) do
        local bh = math.max(dp(2), math.floor(h * v / 31))
        local bx = x + math.floor((i - 1) * step)
        local dark = (i - 0.5) / n <= (played or 0)
        bb:paintRect(bx, y + math.floor((h - bh) / 2), bw, bh, dark and DARK or GREY)
    end
end

---------------------------------------------------------------- one bubble

local Bubble = InputContainer:extend{ note = nil, width = 0, playing = nil, app = nil }

function Bubble:init()
    local pad = Size.padding.large
    self.btn = dp(40)
    self.wave_h = dp(30)
    self.inner_w = self.width - 2 * pad
    local words = self.note.text
    if words == nil then words = _("writing what was said…") elseif words == "" then words = _("(no words heard)") end
    self.words = TextBoxWidget:new{ text = words, face = Font:getFace("cfont", 17), width = self.inner_w,
        auto_para_direction = true, -- Persian starts at the right
        fgcolor = self.note.text and DARK or GREY, bgcolor = BUBBLE }
    self.h = pad + self.btn + Size.padding.default + self.words:getSize().h + pad
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.h }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end

function Bubble:getSize() return Geom:new{ w = self.width, h = self.h } end

function Bubble:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local pad = Size.padding.large
    bb:paintRoundedRect(x, y, self.width, self.h, BUBBLE, Size.radius.window)
    bb:paintBorder(x, y, self.width, self.h, Size.border.thin, LIGHT, Size.radius.window)
    -- ▶ / ■
    local bx, by, r = x + pad, y + pad, math.floor(self.btn / 2)
    require("apps/kos/winstyle").circle(bb, bx + r, by + r, r, DARK)
    local playing = self.app:isPlaying(self.note)
    if playing then
        local s = math.floor(r * 0.7)
        bb:paintRect(bx + r - math.floor(s / 2), by + r - math.floor(s / 2), s, s, Blitbuffer.COLOR_WHITE)
    else
        local s = math.floor(r * 0.8)
        for i = 0, s do -- a triangle pointing right
            local half = math.floor((s - i) / 2)
            bb:paintRect(bx + r - math.floor(s / 3) + i, by + r - half, 1, 2 * half + 1, Blitbuffer.COLOR_WHITE)
        end
    end
    -- waveform, played part dark
    local wx = bx + self.btn + pad
    local ww = x + self.width - pad - wx
    local played = playing and self.app:playedShare() or 0
    paintWave(bb, wx, by, ww, self.wave_h, self.note.wave, playing and played or 1)
    local info = VoiceNotes.duration(self.note.ms) .. "   " .. ((self.note.at or ""):match("T(%d%d:%d%d)") or "")
    text(info, wx, by + self.wave_h, bb, 13, GREY)
    self.words:paintTo(bb, x + pad, by + self.btn + Size.padding.default)
end

function Bubble:onTap(_, ges)
    local pad = Size.padding.large
    local in_button = ges.pos.x < self.dimen.x + pad + self.btn + pad and ges.pos.y < self.dimen.y + pad + self.btn + pad
    if in_button or true then self.app:togglePlay(self.note) end -- the whole bubble plays, the button is only the sign
    return true
end

function Bubble:free() if self.words then self.words:free() end end

---------------------------------------------------------------- the microphone

local Mic = InputContainer:extend{ width = 0, app = nil }

function Mic:init()
    self.h = dp(104)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.h }
    local range = function() return self.app.state ~= "idle" and Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } or self:button() end
    self.ges_events = {}
    for _, g in ipairs({ "touch", "tap", "pan", "hold_pan", "pan_release", "hold_release", "swipe", "hold" }) do
        self.ges_events["G_" .. g] = { GestureRange:new{ ges = g, range = range } }
        self["onG_" .. g] = function(me, _, ges) return me.app:micGesture(g, ges) end
    end
end

function Mic:getSize() return Geom:new{ w = self.width, h = self.h } end

function Mic:button()
    local r = dp(30)
    return Geom:new{ x = self.dimen.x + math.floor(self.width / 2) - r, y = self.dimen.y + dp(10), w = 2 * r, h = 2 * r }
end

function Mic:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local app = self.app
    local b = self:button()
    local cx, cy, r = b.x + math.floor(b.w / 2), b.y + math.floor(b.h / 2), math.floor(b.w / 2)
    if app.state == "idle" then
        require("apps/kos/winstyle").circle(bb, cx, cy, r, DARK)
        -- a microphone: a capsule and its stand
        local cw, ch = math.floor(r * 0.42), math.floor(r * 0.8)
        bb:paintRoundedRect(cx - math.floor(cw / 2), cy - math.floor(ch * 0.7), cw, ch, Blitbuffer.COLOR_WHITE, math.floor(cw / 2))
        bb:paintRect(cx - 1, cy + math.floor(ch * 0.35), 3, math.floor(r * 0.3), Blitbuffer.COLOR_WHITE)
        bb:paintRect(cx - math.floor(cw * 0.7), cy + math.floor(ch * 0.35) + math.floor(r * 0.3), math.floor(cw * 1.4), 3, Blitbuffer.COLOR_WHITE)
        local hint = _("Hold to record")
        local tw = RenderText:sizeUtf8Text(0, self.width, Font:getFace("cfont", 14), hint).x
        text(hint, x + math.floor((self.width - tw) / 2), b.y + b.h + dp(2), bb, 14, GREY)
        return
    end
    -- recording: ● time, the live waveform, and the way out
    local grow = math.floor(r * (1 + (app.level or 0) / 31 * 0.35))
    require("apps/kos/winstyle").circle(bb, cx, cy, grow, DARK)
    if app.state == "locked" then
        local s = math.floor(r * 0.6)
        bb:paintRect(cx - math.floor(s / 2), cy - math.floor(s / 2), s, s, Blitbuffer.COLOR_WHITE) -- ■
    end
    local pad = Size.padding.large
    -- left of the button: ● time and the live waveform; right of it: the way out
    local side = math.floor(self.width / 2) - math.floor(r * 1.35) - 2 * pad
    text("● " .. VoiceNotes.duration(app.rec_ms or 0), x + pad, cy - dp(22), bb, 17, DARK, true)
    if side > 0 then paintWave(bb, x + pad, cy + dp(4), side, dp(22), app.live or {}, 1) end
    local face = Font:getFace("cfont", 14)
    local lines = app.state == "locked" and { _("■ ends it") } or { _("‹ slide left: cancel"), _("⌃ slide up: lock") }
    for i, hint in ipairs(lines) do
        local tw = RenderText:sizeUtf8Text(0, self.width, face, hint).x
        text(hint, x + self.width - pad - tw, cy - dp(22) + (i - 1) * dp(20), bb, 14, GREY)
    end
end

-- the list: a swipe down shows older notes, a swipe up newer ones (as when scrolling a chat)
local ListArea = InputContainer:extend{ app = nil }

function ListArea:init()
    self.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } } }
end

function ListArea:onSwipe(_, ges)
    local dir = ges and ges.direction
    if dir ~= "south" and dir ~= "north" then return false end
    local app = self.app
    local skip = VoiceNotes.scroll(#(app.notes or {}), app.first or 1, app.last or 0, app.skip or 0, dir == "south")
    if skip == (app.skip or 0) then return true end
    app.skip = skip
    if app.win then app.win:refresh() end
    return true
end

---------------------------------------------------------------- the program

function App:launchApp()
    local AppWindow = require("apps/kos/appwindow")
    self.state = "idle"
    self.skip = 0
    self.win = AppWindow:open{
        title = _("Voice notes"),
        build = function(win, width, height) return self:build(width, height) end,
        on_close = function() self:closed() end,
    }
end

function App:build(width, height)
    self.width = width
    self.mic = Mic:new{ width = width, app = self }
    local notes = VoiceNotes.list()
    self.notes = notes
    local group = VerticalGroup:new{ align = "right" }
    local hint_h = dp(24)
    local room = height - self.mic.h - Size.padding.large - hint_h
    local bw = math.min(width - 2 * Size.padding.large, math.max(dp(260), math.floor(width * 0.8)))
    -- bubbles are made only when the page asks for their height (a long list costs nothing)
    local made = {}
    local heights = setmetatable({}, {
        __index = function(_, i)
            if not notes[i] then return nil end
            if not made[i] then
                made[i] = Bubble:new{ note = notes[i], width = bw, app = self }
                if notes[i].text == nil then require("apps/kos/ui/loading").start(made[i].words, { parent = self.window, painting = true }) end
            end
            return made[i].h + Size.padding.default
        end })
    local first, last, skip = VoiceNotes.page(heights, room, self.skip or 0, #notes)
    self.skip, self.first, self.last = skip, first, last
    local shown, used = {}, 0
    for i = first, last do shown[#shown + 1] = made[i] used = used + heights[i] end
    for i, b in pairs(made) do if i < first or i > last then b:free() end end
    local older = first > 1 and string.format(_("⌄ swipe down: %d older"), first - 1) or ""
    local newer = skip > 0 and string.format(_("⌃ swipe up: %d newer"), skip) or ""
    table.insert(group, TextBoxWidget:new{ text = older .. ((older ~= "" and newer ~= "") and "   ·   " or "") .. newer,
        face = Font:getFace("cfont", 14), width = width, alignment = "center",
        fgcolor = GREY, height = hint_h })
    if #notes == 0 then
        table.insert(group, VerticalSpan:new{ width = math.max(0, room - dp(60)) })
        table.insert(group, TextBoxWidget:new{ text = _("No voice notes yet. Hold the microphone below and speak."),
            face = Font:getFace("cfont", 17), width = width, alignment = "center", fgcolor = GREY })
    else
        table.insert(group, VerticalSpan:new{ width = math.max(0, room - used) })
        for _, b in ipairs(shown) do
            table.insert(group, b)
            table.insert(group, VerticalSpan:new{ width = Size.padding.default })
        end
    end
    table.insert(group, VerticalSpan:new{ width = Size.padding.large })
    local list = ListArea:new{ app = self, group }
    local wrap = VerticalGroup:new{ align = "center", list, self.mic }
    self:watchText()
    return wrap
end

function App:redraw() if self.win and require("apps/kos/ui/seen").now(self.win) then UIManager:setDirty(self.win, "fast") end end

---------------------------------------------------------------- recording

local function notice(t) UIManager:show(require("ui/widget/notification"):new{ text = t }) end

function App:micGesture(kind, ges)
    local rel = ges.relative or { x = 0, y = 0 }
    local action, state = VoiceNotes.gesture(kind, rel.x, rel.y, self.state, Screen:getDPI() / 25.4)
    if action == "start" then
        local r = VoiceNotes.start()
        if r ~= 2 then
            state = "idle"
            if r == 1 then notice(_("Allow the microphone, then hold again."))
            elseif r == -1 then notice(_("The microphone is not allowed. Android Settings > Apps > UniOS > Permissions."))
            elseif r == 0 then notice(_("A voice note is already being recorded."))
            else notice(_("This UniOS can't record voice notes yet (it needs UniOS 84 or newer).")) end
        else
            self.live, self.level, self.rec_ms = {}, 0, 0
            self.state = state
            self:poll()
        end
    elseif action == "cancel" then
        VoiceNotes.cancel()
        notice(_("Voice note thrown away"))
    elseif action == "keep" then
        local path = VoiceNotes.stop()
        self.skip = 0 -- a new note: back to the newest
        if not path then notice(_("Too short: hold the microphone while you speak.")) end
    end
    if self.state ~= state then
        self.state = state
        if state == "idle" then
            UIManager:unschedule(self._poll)
            if self.win then self.win:refresh() end
        end
        self:redraw()
    end
    return true
end

function App:poll()
    self._poll = self._poll or function() self:poll() end
    if self.state == "idle" then return end
    local ms, level = VoiceNotes.progress()
    if ms then
        self.rec_ms, self.level = ms, level
        table.insert(self.live, level)
        while #self.live > 48 do table.remove(self.live, 1) end
        self:redraw()
    end
    UIManager:scheduleIn(0.1, self._poll)
end

-- Whisper writes the text a few seconds after a note is kept: look again until every note has its words, at most a
-- minute after the last note: when UniOS was closed meanwhile, the words never come.
function App:watchText()
    self._watch = self._watch or function()
        self.watching = nil
        if self.win and self.state == "idle" then self.win:refresh() end
    end
    if self.watching then return end
    local newest = self.notes and self.notes[#self.notes]
    if newest and newest.path ~= self.watch_for then self.watch_for, self.looks = newest.path, 0 end
    if (self.looks or 0) >= 30 then return end
    for _, n in ipairs(self.notes or {}) do
        if n.text == nil then
            self.watching = true
            self.looks = (self.looks or 0) + 1
            UIManager:scheduleIn(2, self._watch)
            return
        end
    end
end

---------------------------------------------------------------- playing

function App:playedShare()
    if not self.play_started then return 0 end
    local time = require("ui/time")
    local s = time.to_s(time.since(self.play_started)) * 1000 / math.max(1, self.playing.ms)
    return math.min(1, s)
end

-- by file: the list is read again while a note plays, so the same note can be another table
function App:isPlaying(note) return self.playing ~= nil and self.playing.path == note.path end

function App:togglePlay(note)
    local Sound = require("apps/kos/sound")
    UIManager:unschedule(self._tick or function() end)
    if self:isPlaying(note) then
        Sound.stop()
        self.playing, self.play_started = nil, nil
        return self:redraw()
    end
    if not Sound.play(note.wav, 0) then return notice(_("This device can't play it here.")) end
    self.playing, self.play_started = note, require("ui/time").now()
    self._tick = self._tick or function()
        if not self.playing then return end
        if self:playedShare() >= 1 then self.playing, self.play_started = nil, nil end
        self:redraw()
        if self.playing then UIManager:scheduleIn(0.1, self._tick) end
    end
    UIManager:scheduleIn(0.1, self._tick)
    self:redraw()
end

function App:closed()
    UIManager:unschedule(self._poll or function() end)
    UIManager:unschedule(self._tick or function() end)
    UIManager:unschedule(self._watch or function() end)
    if self.state ~= "idle" then VoiceNotes.cancel() end
    if self.playing then require("apps/kos/sound").stop() end
    self.state, self.playing, self.win = "idle", nil, nil
    self.watching, self.watch_for = nil, nil
end

return App
