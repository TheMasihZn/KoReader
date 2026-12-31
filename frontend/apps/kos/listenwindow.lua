--[[--
ListenWindow: a tap on the microphone (the four voice dots) opens a small window that writes what is said like
Spotify's lyrics: the lines said before above and dimmed, the line being said below, the word being said marked
(masih 2026-12-31).

It writes what any speech engine writes, so the engine can be exchanged without touching the window:
    Q/voice/partial.txt        the words being said right now (overwritten while one speaks)
    Q/voice/transcript.jsonl   one finished sentence a line, {"text": ...}
    Q/voice/engine.txt         optional, first line: the engine's name (shown in the window); without it "Whisper"
Today Whisper (ready-made, inside the APK) writes them; our own fast model is to write the same files.
When the IPA stream is on (voice_ipa_stream), a last small row shows the sounds as IPA as they are heard: the fast
layer (Allosaurus today, IpaNet once trained: the newest *.uipa in Q/.q/models/ipa/ wins), before the words follow.

The microphone keeps listening as before (always on); the window only shows. If listening was switched off, the
window switches it on while it is open and off again when it closes. No timer of its own: the voice wave plugin
reads the files while it listens and calls ListenWindow.refresh().
Setting kos_listen_window (on unless false).
]]
local ListenWindow = {}

local function words(s)
    local out = {}
    for w in tostring(s or ""):gmatch("%S+") do out[#out + 1] = w end
    return out
end

---------------------------------------------------------------- pure

--- What the window shows: { past = {lines, oldest first}, before, word, after, live }.
-- `lines` = finished sentences ({text=...} or strings), `interim` = the words being said or nil, `n` = lines shown.
-- While someone speaks, the last line is the words being said and the last word is marked (the one being said);
-- otherwise the last finished sentence stands there unmarked.
function ListenWindow.view(lines, interim, n)
    n = math.max(1, n or 4)
    local texts = {}
    for _, l in ipairs(lines or {}) do
        local t = type(l) == "table" and l.text or l
        if type(t) == "string" and t:match("%S") then texts[#texts + 1] = t end
    end
    local v = { past = {}, before = "", word = "", after = "", live = false }
    local current
    if interim and interim:match("%S") then
        current = interim
        v.live = true
    else
        current = table.remove(texts)
    end
    for i = math.max(1, #texts - (n - 2)), #texts do v.past[#v.past + 1] = texts[i] end
    if current then
        local w = words(current)
        if v.live and #w > 0 then
            v.word = table.remove(w)
            v.before = table.concat(w, " ")
            if v.before ~= "" then v.before = v.before .. " " end
        else
            v.before = table.concat(w, " ")
        end
    end
    return v
end

--- The tail of `s` that is at most `max` characters, with … in front when cut (the newest words matter).
function ListenWindow.tail(s, max)
    local chars = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = c end
    if #chars <= max then return s end
    return "…" .. table.concat(chars, "", #chars - max + 2)
end

---------------------------------------------------------------- the window

local function qRoot()
    return (G_reader_settings and G_reader_settings:readSetting("q_root")) or "/sdcard/Q"
end

function ListenWindow.engine()
    local f = io.open(qRoot() .. "/voice/engine.txt", "rb")
    if not f then return "Whisper" end
    local name = (f:read("*l") or ""):match("^%s*(.-)%s*$")
    f:close()
    return name ~= "" and name or "Whisper"
end

function ListenWindow.enabled()
    return not (G_reader_settings and G_reader_settings:isFalse("kos_listen_window"))
end

function ListenWindow.isOpen() return ListenWindow.widget ~= nil end

--- Opens the window. `opts.state` = VoiceLyrics.state, `opts.on_close` = called after it closed,
-- `opts.yielded` = fn() true while another app has the microphone.
function ListenWindow.open(opts)
    if ListenWindow.widget then return ListenWindow.widget end
    local Device = require("device")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local TextWidget = require("ui/widget/textwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local Widget = require("ui/widget/widget")
    local Blitbuffer = require("ffi/blitbuffer")
    local _ = require("gettext")
    local Screen = Device.screen
    opts = opts or {}

    local W = Widget:extend{ name = "listen_window", toast = true }
    local w = W:new{}
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local width = math.min(sw - Screen:scaleBySize(24), Screen:scaleBySize(520))
    local pad = Screen:scaleBySize(10)
    local inner = width - 2 * pad
    local fs = 20
    local face, bold = Font:getFace("cfont", fs), Font:getFace("cfont", fs)
    local small = Font:getFace("cfont", 14)
    -- the theme's colours (apps/kos/winstyle.lua), not white
    local ok_st, Style = pcall(require, "apps/kos/winstyle")
    local function col(name, fallback)
        if not ok_st then return fallback end
        local ok, c = pcall(function() return Style.color(Style.palette(Style.dark())[name]) end)
        return ok and c or fallback
    end
    local max_chars = math.max(8, math.floor(inner / (Screen:scaleBySize(fs) * 0.52)))

    function w:build()
        local st = opts.state or {}
        local v = ListenWindow.view(st.lines, st.interim, 4)
        local yielded = opts.yielded and opts.yielded()
        local head = (yielded and _("Another app has the microphone") or (v.live and _("Listening…") or _("Listening")))
            .. "  ·  " .. ListenWindow.engine()
        local close = TextWidget:new{ text = "✕", face = small, fgcolor = col("text", Blitbuffer.COLOR_BLACK) }
        local head_w = TextWidget:new{ text = head, face = small, fgcolor = col("text2", Blitbuffer.COLOR_DARK_GRAY),
            max_width = inner - close:getSize().w - pad }
        local group = VerticalGroup:new{ align = "left",
            HorizontalGroup:new{ head_w, require("ui/widget/horizontalspan"):new{ width = inner - head_w:getSize().w - close:getSize().w }, close },
            VerticalSpan:new{ width = Screen:scaleBySize(4) },
        }
        self.close_w = close
        for _, line in ipairs(v.past) do
            group[#group + 1] = TextWidget:new{ text = ListenWindow.tail(line, max_chars), face = face,
                fgcolor = col("pill", Blitbuffer.COLOR_GRAY), max_width = inner }
        end
        local before = ListenWindow.tail(v.before, math.max(1, max_chars - #v.word))
        local row = HorizontalGroup:new{ align = "center" }
        if before ~= "" then row[#row + 1] = TextWidget:new{ text = before, face = face, max_width = inner, fgcolor = col("text", Blitbuffer.COLOR_BLACK) } end
        if v.word ~= "" then -- the word being said: bold, on a light mark
            row[#row + 1] = FrameContainer:new{ bordersize = 0, padding = 0, padding_left = 2, padding_right = 2,
                background = col("accent", Blitbuffer.COLOR_LIGHT_GRAY),
                TextWidget:new{ text = v.word, face = bold, bold = true, fgcolor = col("card", Blitbuffer.COLOR_BLACK) } }
        end
        if #row == 0 then row[1] = TextWidget:new{ text = _("Say something…"), face = face, fgcolor = col("pill", Blitbuffer.COLOR_GRAY) } end
        group[#group + 1] = row
        -- the fast layer: the sounds as IPA, as they are heard (when the IPA stream is on); text follows a moment later
        local ok_ipa, Ipa = pcall(require, "apps/kos/ipastream")
        local ipa = ok_ipa and G_reader_settings and G_reader_settings:isTrue("voice_ipa_stream") and Ipa.text(Ipa.state, 200) or ""
        if ipa:match("%S") then
            group[#group + 1] = TextWidget:new{ text = "/" .. ListenWindow.tail(ipa, max_chars - 2) .. "/", face = small,
                fgcolor = col("text2", Blitbuffer.COLOR_DARK_GRAY), max_width = inner }
        end
        self.frame = FrameContainer:new{ radius = Screen:scaleBySize(10), bordersize = Screen:scaleBySize(1),
            padding = pad, width = width, background = col("card", Blitbuffer.COLOR_WHITE),
            color = col("stroke", Blitbuffer.COLOR_DARK_GRAY), group }
        local size = self.frame:getSize()
        -- above the bottom bar and a docked keyboard, centred: as large as its lines need
        local bottom = sh - Screen:scaleBySize(120)
        self.dimen = Geom:new{ x = math.floor((sw - size.w) / 2), y = math.max(0, bottom - size.h), w = size.w, h = size.h }
    end

    function w:getSize() return Geom:new{ w = 0, h = 0 } end -- a toast: the windows below keep their size

    function w:paintTo(bb)
        if self.frame then self.frame:paintTo(bb, self.dimen.x, self.dimen.y) end
    end

    function w:onGesture(ges)
        if type(ges) ~= "table" or not ges.pos or not self.dimen then return false end
        if not ges.pos:intersectWith(self.dimen) then return false end -- everything else goes on to the windows
        if ges.ges == "tap" then
            local c = self.close_w and self.close_w:getSize()
            if c and ges.pos.x >= self.dimen.x + self.dimen.w - c.w - 3 * pad and ges.pos.y <= self.dimen.y + c.h + 3 * pad then
                ListenWindow.close()
            end
        end
        return true
    end

    w.on_close = opts.on_close
    w:build()
    ListenWindow.widget = w
    UIManager:show(w)
    return w
end

--- New words: draw the window again (the voice wave plugin calls it after it read the files).
function ListenWindow.refresh()
    local w = ListenWindow.widget
    if not w then return end
    local UIManager = require("ui/uimanager")
    local old = w.dimen
    w:build()
    if old then UIManager:setDirty(nil, "ui", old) end
    UIManager:setDirty(w, "ui", w.dimen)
end

function ListenWindow.close()
    local w = ListenWindow.widget
    if not w then return end
    ListenWindow.widget = nil
    local UIManager = require("ui/uimanager")
    UIManager:close(w, "ui", w.dimen)
    if w.on_close then pcall(w.on_close) end
end

return ListenWindow
