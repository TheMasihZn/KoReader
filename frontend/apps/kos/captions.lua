-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What masih says, written on every page (masih 2026-12-26: "every page I go into must have the text of what I say").

Until now spoken text showed only on the old Overview start page (plugins/overview.koplugin), so on the desktop,
in Files, a book or any program the screen stayed empty. Captions lies over every window, like subtitles: the last
sentence Whisper wrote (Q/voice/transcript.jsonl, apps/kos/voicelyrics.lua) and the words being said right now
(Q/voice/partial.txt), in a card only as large as its text, at the bottom, above the window bar, the taskbar and the
keyboard. It goes away SHOW_S seconds after the last word. It never takes a touch: touches go to what is under it.

    Captions.update()            called by the voice wave after each poll; shows, changes or hides the card
    Captions.enabled()           setting kos_voice_captions, default on
    Captions.text(st, max_chars) pure: what the card says for a VoiceLyrics state
    Captions.place(sw, bottom, w, h, gap)  pure: where the card goes

Tested by tools/corridor/captions_test.lua.
]]

local Captions = {
    SHOW_S = 8,        -- seconds the card stays after the last change
    MAX_CHARS = 180,   -- longer text keeps its end (the newest words), cut at a word
    MAX_W = 0.86,      -- share of the screen's width the card may take
}

local widget -- the card while it is shown
local shown_text, last_sig

local function setting(key, default)
    if G_reader_settings == nil then return default end
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

function Captions.enabled()
    return setting("kos_voice_captions", true) ~= false
end

---------------------------------------------------------------- pure

local function chars(s)
    local out = {}
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end

--- pure: the end of `s`, at most max_chars characters, starting at a word ("…" in front when cut)
function Captions.tail(s, max_chars)
    local cs = chars(s)
    if #cs <= max_chars then return s end
    local from = #cs - max_chars + 1
    for i = from, math.min(#cs, from + 24) do
        if cs[i] == " " then from = i + 1 break end
    end
    return "…" .. table.concat(cs, "", from)
end

--- pure: the card's text for a VoiceLyrics state: the last sentence, and below it the words being said now.
-- nil when there is nothing.
function Captions.text(st, max_chars)
    max_chars = max_chars or Captions.MAX_CHARS
    if not st then return nil end
    local last = st.lines and st.lines[#st.lines] and st.lines[#st.lines].text or nil
    local now = st.interim
    if now and (now == "" or now:match("^[…%. ✎]*$")) then now = nil end -- "…" and "… ✎" only mean "listening"
    if not last and not now then return nil end
    if last and now then return Captions.tail(last, math.floor(max_chars / 2)) .. "\n" .. Captions.tail(now, math.floor(max_chars / 2)) end
    return Captions.tail(last or now, max_chars)
end

--- pure: the card's place: centred, its bottom `gap` above `bottom`, kept on screen
function Captions.place(sw, bottom, w, h, gap)
    gap = gap or 0
    local x = math.floor((sw - w) / 2)
    local y = math.max(0, bottom - gap - h)
    return { x = math.max(0, x), y = y, w = w, h = h }
end

--- pure: a signature of what the state shows, to see changes
function Captions.signature(st)
    if not st then return "" end
    local n = st.lines and #st.lines or 0
    return n .. "\0" .. (n > 0 and st.lines[n].text or "") .. "\0" .. (st.interim or "")
end

---------------------------------------------------------------- live

local function UI() return require("ui/uimanager") end

-- The lowest y the card may reach: above the window bar and taskbar, and above a keyboard that is open.
local function bottomLimit(sh)
    local bottom = sh
    local oka, area = pcall(function() return require("apps/kos/windows").workArea() end)
    if oka and area then bottom = math.min(bottom, area.y + area.h) end -- above the taskbar, wherever the title bars are
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if ok then
        local okl, lift = pcall(KbdPlace.lift)
        if okl and lift then bottom = math.min(bottom, sh - lift) end
        local place = KbdPlace.get()
        if place.visible and place.rect and place.rect.y < bottom then
            local top = place.rect.y
            if place.halves then -- split or apart: above the higher half
                top = math.min(place.halves.left.y, place.halves.right.y)
            end
            bottom = math.min(bottom, top)
        end
    end
    return bottom
end
Captions.bottomLimit = bottomLimit -- the lyrics window (apps/kos/listenwindow.lua) lies there too

local function build(text)
    local Screen = require("device").screen
    local Blitbuffer = require("ffi/blitbuffer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local Font = require("ui/font")
    local Size = require("ui/size")
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local max_w = math.floor(sw * Captions.MAX_W)
    local face = Font:getFace("cfont", 19)
    local pad = Size.padding.large
    -- as wide as the text needs, never wider than MAX_W
    local RenderText = require("ui/rendertext")
    local need_w = 1
    for line in (text .. "\n"):gmatch("(.-)\n") do
        need_w = math.max(need_w, RenderText:sizeUtf8Text(0, sw, face, line, true, false).x + 4)
    end
    local box = TextBoxWidget:new{ text = text, face = face, width = math.min(max_w - 2 * pad, need_w), alignment = "center",
        auto_para_direction = true, -- a Persian sentence keeps its full stop at its left end
        fgcolor = Blitbuffer.COLOR_BLACK, bgcolor = Blitbuffer.COLOR_WHITE }
    local frame = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE, color = Blitbuffer.COLOR_LIGHT_GRAY, bordersize = Size.border.thin,
        radius = Size.radius.window, padding = pad, margin = 0, box,
    }
    local size = frame:getSize()
    local r = Captions.place(sw, bottomLimit(sh), size.w, size.h, Size.padding.large)
    local Geom = require("ui/geometry")
    local w = require("ui/widget/container/widgetcontainer"):new{
        dimen = Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h },
        toast = true,          -- above every window; events pass through to them
        name = "voice_captions",
        frame,
    }
    w.paintTo = function(self, bb, x, y)
        self.dimen.x, self.dimen.y = r.x, r.y
        self[1]:paintTo(bb, x + r.x, y + r.y)
    end
    w.handleEvent = function() return false end -- never takes a touch
    w.onCloseWidget = function() frame:free() end
    return w
end

function Captions.hide()
    UI():unschedule(Captions.hide)
    if not widget then return end
    local d = widget.dimen
    UI():close(widget, "ui", d)
    UI():setDirty("all", "ui", d)
    widget, shown_text = nil, nil
end

--- Shows, changes or hides the card after the voice wave read new speech. st: VoiceLyrics.state (default).
function Captions.update(st)
    if not Captions.enabled() then return Captions.hide() end
    local lw = package.loaded["apps/kos/listenwindow"]
    if lw and lw.isOpen() then return Captions.hide() end -- the lyrics window shows it already
    if not st then
        local ok, VL = pcall(require, "apps/kos/voicelyrics")
        st = ok and VL.state or nil
    end
    local sig = Captions.signature(st)
    if sig == last_sig then return end
    local first = last_sig == nil
    last_sig = sig
    if first and st and #(st.lines or {}) == 0 and not st.interim then return end
    local text = Captions.text(st)
    if not text then return Captions.hide() end
    local StatusLine = require("apps/kos/statusline")
    if StatusLine.visible() then -- in the fixed line above the taskbar: nothing lies over the page
        Captions.hide()
        return StatusLine.say(text, Captions.SHOW_S, "voice")
    end
    if text ~= shown_text then
        local old = widget
        widget = build(text)
        shown_text = text
        if old then
            local d = old.dimen
            UI():close(old)
            UI():setDirty("all", "ui", d)
        end
        UI():show(widget, "ui", widget.dimen)
    end
    UI():unschedule(Captions.hide)
    UI():scheduleIn(Captions.SHOW_S, Captions.hide)
end

--- The keyboard opened or moved: the card goes above it.
function Captions.relayout()
    if not widget or not shown_text then return end
    local text = shown_text
    shown_text = nil
    local old = widget
    widget = build(text)
    shown_text = text
    UI():close(old)
    UI():setDirty("all", "ui", old.dimen)
    UI():show(widget, "ui", widget.dimen)
end

return Captions
