-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
Flat, on the grid (apps/kos/ui/quantum.lua, ui/grid.lua), drawn with the painter of apps/kos/winstyle.lua; a line in
Persian runs from right to left, so there the word being said stands at its left end. It lies above the bars and an
open keyboard and moves with them. A touch in it stays in it; touches beside it go on to the windows.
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

--- Is the text written from right to left (Persian, Arabic, Hebrew): its first strong letter decides.
function ListenWindow.rtl(s)
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b = c:byte(1)
        if b >= 0xD6 and b <= 0xDF then return true end            -- U+0590 … U+07FF
        if b == 0xEF and c:byte(2) and c:byte(2) >= 0xAD and c:byte(2) <= 0xBB then return true end -- presentation forms
        if c:match("^%a$") or (b >= 0xC3 and b < 0xD6) then return false end
    end
    return false
end

--- The tail of `s` that is at most `max` characters, with … in front when cut (the newest words matter).
function ListenWindow.tail(s, max)
    local chars = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = c end
    if #chars <= max then return s end
    return "…" .. table.concat(chars, "", #chars - max + 2)
end

---------------------------------------------------------------- the window

function ListenWindow.engine()
    local f = io.open(require("apps/kos/qfractal").here() .. "/voice/engine.txt", "rb")
    if not f then return "Whisper" end
    local name = (f:read("*l") or ""):match("^%s*(.-)%s*$")
    f:close()
    return name ~= "" and name or "Whisper"
end

function ListenWindow.enabled()
    return not (G_reader_settings and G_reader_settings:isFalse("kos_listen_window"))
end

function ListenWindow.isOpen() return ListenWindow.widget ~= nil end

local SIZE, SMALL = 18, 14 -- letters: the line being said and the others, the head and the sounds

--- Cuts `str` from its start until it is at most `w` pixels wide in painter `p` (… in front).
local function fitTail(p, str, w, opts)
    if str == "" or p:measure(str, opts) <= w then return str end
    local n = 0
    for _ in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
    local lo, hi = 1, n -- the most characters that fit
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if p:measure(ListenWindow.tail(str, mid), opts) <= w then lo = mid else hi = mid - 1 end
    end
    return ListenWindow.tail(str, lo)
end

--- Opens the window. `opts.state` = VoiceLyrics.state, `opts.on_close` = called after it closed,
-- `opts.yielded` = fn() true while another app has the microphone.
function ListenWindow.open(opts)
    if ListenWindow.widget then return ListenWindow.widget end
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local Widget = require("ui/widget/widget")
    local Style = require("apps/kos/winstyle")
    local Grid = require("apps/kos/ui/grid")
    local Screen = require("device").screen
    local _ = require("gettext")
    opts = opts or {}

    local W = Widget:extend{ name = "listen_window", toast = true }
    local w = W:new{ on_close = opts.on_close }

    --- Where it lies and how large: whole cells wide, its lines in whole rows, above the bars and the keyboard.
    function w:place()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local ok, Captions = pcall(require, "apps/kos/captions")
        local bottom = ok and Captions.bottomLimit and Captions.bottomLimit(sh) or sh
        local pad = Style.pad()
        self.width = math.min(Grid.down(sw - 2 * pad), Style.q(13))
        local p = Style.painter(nil, 0, 0, self)
        self.line_h = Grid.up(p:lineHeight{ size = SIZE })
        self.small_h = Grid.up(p:lineHeight{ size = SMALL })
        local st = opts.state or {}
        self.view = ListenWindow.view(st.lines, st.interim, 4)
        local ok_ipa, Ipa = pcall(require, "apps/kos/ipastream")
        self.ipa = ok_ipa and G_reader_settings and G_reader_settings:isTrue("voice_ipa_stream") and Ipa.text(Ipa.state, 200) or ""
        local rows = #self.view.past + 1
        local h = self.small_h + rows * self.line_h + (self.ipa:match("%S") and self.small_h or 0) + 2 * pad
        self.dimen = Geom:new{ x = Grid.near(math.floor((sw - self.width) / 2)), y = math.max(0, Grid.down(bottom - pad - h)),
            w = self.width, h = h }
    end

    function w:getSize() return Geom:new{ w = 0, h = 0 } end -- a notice: the windows below keep their size

    function w:paintTo(bb)
        if not self.dimen then self:place() end
        local d, pad = self.dimen, Style.pad()
        local p = Style.painter(bb, d.x, d.y, self)
        local c = p.c
        self.hits = {}
        p:rect(0, 0, d.w, d.h, c.bar) -- flat: no card, no round frame
        local inner, x0 = d.w - 2 * pad, pad
        local v = self.view
        local yielded = opts.yielded and opts.yielded()
        local head = (yielded and _("Another app has the microphone") or (v.live and _("Listening…") or _("Listening")))
            .. "  ·  " .. ListenWindow.engine()
        local ic = Style.size(16)
        local close_w = Style.q(1)
        p:text(head, x0, pad, inner - close_w, c.text2, { size = SMALL, middle = self.small_h })
        p:icon("close", d.w - pad - math.floor((close_w + ic) / 2), pad + math.floor((self.small_h - ic) / 2), ic)
        self.close_area = { x = d.x + d.w - pad - close_w, y = d.y, w = close_w + pad, h = pad + self.small_h }
        local y = pad + self.small_h
        local whole = table.concat(v.past, " ") .. " " .. v.before .. v.word
        local rtl = ListenWindow.rtl(whole)
        local align = rtl and "right" or "left"
        for _, line in ipairs(v.past) do
            p:text(fitTail(p, line, inner, { size = SIZE }), x0, y, inner, c.pill, { size = SIZE, align = align, middle = self.line_h })
            y = y + self.line_h
        end
        -- the line being said: the word gets its room first, the words before it what is left
        local bold = { size = SIZE, bold = true }
        local word_w = v.word ~= "" and math.min(inner, p:measure(v.word, bold) + 2 * Style.dp(4)) or 0
        local gap = v.word ~= "" and Style.dp(4) or 0
        local before = fitTail(p, (v.before:gsub("%s+$", "")), inner - word_w - gap, { size = SIZE })
        local before_w = before ~= "" and p:measure(before, { size = SIZE }) or 0
        if before == "" and v.word == "" then
            p:text(_("Say something…"), x0, y, inner, c.pill, { size = SIZE, align = align, middle = self.line_h })
        else
            -- left to right: [before][word] from the left; right to left: [word][before] ending at the right
            local start = rtl and (x0 + inner - before_w - gap - word_w) or x0
            local wx = rtl and start or (start + before_w + gap)
            local bx = rtl and (start + word_w + gap) or start
            if before ~= "" then p:text(before, bx, y, before_w, c.text, { size = SIZE, middle = self.line_h }) end
            if v.word ~= "" then
                p:rect(wx, y + Style.dp(2), word_w, self.line_h - 2 * Style.dp(2), c.accent)
                p:text(fitTail(p, v.word, word_w, bold), wx, y, word_w, c.card, { size = SIZE, bold = true, align = "center", middle = self.line_h })
            end
        end
        y = y + self.line_h
        if self.ipa:match("%S") then -- the fast layer: the sounds as IPA, as they are heard
            p:text("/" .. fitTail(p, self.ipa, inner - Style.dp(12), { size = SMALL }) .. "/", x0, y, inner, c.text2,
                { size = SMALL, middle = self.small_h })
        end
    end

    -- UIManager hands every touch to a notice first; true together with owns_touch keeps it from the windows below.
    function w:onGesture(ges)
        self.owns_touch = false
        if type(ges) ~= "table" or not ges.pos or not self.dimen or not ges.pos:intersectWith(self.dimen) then return false end
        self.owns_touch = true
        local a = self.close_area
        if ges.ges == "tap" and a and ges.pos.x >= a.x and ges.pos.x < a.x + a.w and ges.pos.y >= a.y and ges.pos.y < a.y + a.h then
            UIManager:nextTick(ListenWindow.close)
        end
        return true
    end

    --- The keyboard opened, closed or moved, or the screen changed: the window goes above it again.
    function w:onKeyboardPlacementChanged() UIManager:nextTick(ListenWindow.refresh) end
    function w:onScreenResize() UIManager:nextTick(ListenWindow.refresh) end
    function w:onSetDimensions() UIManager:nextTick(ListenWindow.refresh) end

    w:place()
    ListenWindow.widget = w
    UIManager:show(w, "ui", w.dimen)
    return w
end

--- New words, or the keyboard moved: placed and drawn again.
function ListenWindow.refresh()
    local w = ListenWindow.widget
    if not w then return end
    local UIManager = require("ui/uimanager")
    local old = w.dimen
    w:place()
    if old and (old.y ~= w.dimen.y or old.h ~= w.dimen.h or old.x ~= w.dimen.x) then UIManager:setDirty("all", "ui", old) end
    UIManager:setDirty(w, "ui", w.dimen)
end

function ListenWindow.close()
    local w = ListenWindow.widget
    if not w then return end
    ListenWindow.widget = nil
    local UIManager = require("ui/uimanager")
    UIManager:close(w)
    UIManager:setDirty("all", "ui", w.dimen)
    if w.on_close then pcall(w.on_close) end
end

return ListenWindow
