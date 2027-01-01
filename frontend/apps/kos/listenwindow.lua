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

It is scrolled by voice (masih 2027-01-01): "up", "scroll down", "up two lines", "go to the top", "go to the end", in
Persian, English, German and Italian. Only a sentence made of nothing but such words is an order, and only while the
window is open; it is carried out and not written (VoiceLyrics.ingest). Looking back, sentences are shown whole, in as
many rows as they need, and stay where they are while new ones arrive; going down past the last one follows the speech
again. Own words or sounds for it: voice buttons builtin:up and builtin:down (apps/kos/voicecommands.lua).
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

---------------------------------------------------------------- pure: scrolled by voice

local ROWS = 4 -- rows of text in the window

local function set(s)
    local out = {}
    for w in s:gmatch("%S+") do out[w] = true end
    return out
end
-- As VoiceCommands.normalize leaves them: small letters, no accents, آ as ا.
local UP = set("up upward upwards higher بالا بالاتر hoch rauf oben su sopra")
local DOWN = set("down downward downwards lower پایین پایینتر runter unten giu sotto")
local TOP = set("top start beginning اول ابتدا anfang inizio")
local END = set("end bottom اخر اخرش انتها ende fine")
local GO = set("scroll go move back برو بریم بیا ببر برگرد اسکرول geh scrolle vai scorri") -- top and end need one of these
local ONE = set("line row bit little خط سطر کم کمی یکم ذره خورده zeile bisschen riga poco") -- without a number: one row
local FILLER = set("please lines rows more a to the لطفا کن رو را به تر بیار یه nach zum zeilen bitte ein un po righe alla al in")
local NUMBERS = {}
for i, s in ipairs({ "one یک ein eine una", "two دو zwei due", "three سه drei tre", "four چهار vier quattro", "five پنج funf cinque",
    "six شش شیش sechs sei", "seven هفت sieben sette", "eight هشت acht otto", "nine نه neun nove", "ten ده zehn dieci" }) do
    for w in s:gmatch("%S+") do NUMBERS[w] = i end
end

--- A spoken sentence as an order to scroll: rows to go (up is positive), math.huge = to the top, -math.huge = to the
-- end, nil = ordinary speech. Without a number one "up" goes as far as the window is high, less the row one was at.
function ListenWindow.order(text)
    local norm = require("apps/kos/voicecommands").normalize(text)
    for d = 0, 9 do -- Persian and Arabic digits
        norm = norm:gsub("\219" .. string.char(176 + d), tostring(d)):gsub("\217" .. string.char(160 + d), tostring(d))
    end
    local way, times, number, one, go, far = nil, 0, nil, false, false, nil
    for w in norm:gmatch("%S+") do
        local dir = UP[w] and 1 or DOWN[w] and -1
        local n = NUMBERS[w] or tonumber(w:match("^%d+$"))
        if dir then
            if way and way ~= dir then return nil end -- "up, down": not clear
            way, times = dir, times + 1
        elseif TOP[w] or END[w] then
            if far then return nil end
            far = TOP[w] and math.huge or -math.huge
        elseif n then
            if number then return nil end
            number = n
        elseif ONE[w] then one = true
        elseif GO[w] then go = true
        elseif not FILLER[w] then return nil end
    end
    if far then return go and not number and (not way or way * far > 0) and far or nil end
    if not way or number == 0 then return nil end
    return way * (number or one and 1 or times * (ROWS - 1))
end

local function lineText(l) return type(l) == "table" and l.text or l end

local function indexOf(lines, line)
    for i = #lines, 1, -1 do if lines[i] == line then return i end end
end

--- Where the window stands after `by` rows up (negative: down). A place is { line = one of `lines`, row = its row }, the
-- lowest row shown; nil = it follows the speech. rowsOf(text) -> the rows a sentence is shown in, at least one.
function ListenWindow.move(lines, at, by, rowsOf, n)
    n = n or ROWS
    if #lines == 0 or by == -math.huge then return nil end
    local i = at and indexOf(lines, at.line)
    local r = i and at.row
    if not i then
        if by < 0 then return nil end
        i = #lines
        r = #rowsOf(lineText(lines[i]))
    end
    r = math.min(r, #rowsOf(lineText(lines[i])))
    local function down()
        if r < #rowsOf(lineText(lines[i])) then r = r + 1 return true end
        if i == #lines then return false end
        i, r = i + 1, 1
        return true
    end
    local function up()
        if r > 1 then r = r - 1 return true end
        if i == 1 then return false end
        i = i - 1
        r = #rowsOf(lineText(lines[i]))
        return true
    end
    if by < 0 then
        for _ = 1, -by do if not down() then break end end
        if i == #lines and r == #rowsOf(lineText(lines[i])) then return nil end
        return { line = lines[i], row = r }
    end
    local top = by == math.huge
    for _ = 1, top and 0 or by do if not up() then top = true break end end
    if not top then -- the window stays full
        local i0, r0 = i, r
        for _ = 1, n - 1 do if not up() then top = true break end end
        i, r = i0, r0
    end
    if top then
        i, r = 1, 1
        for k = 1, n - 1 do
            if not down() then -- all of it fits: nothing to scroll, unless following shows a sentence cut
                if k == #lines then return nil end
                break
            end
        end
    end
    return { line = lines[i], row = r }
end

--- The rows shown at a place, oldest first: { { text, rtl }, … }; nil when its sentence is gone.
function ListenWindow.rowsAt(lines, at, rowsOf, n)
    local i = at and indexOf(lines, at.line)
    if not i then return nil end
    local out, last = {}, at.row
    while i >= 1 and #out < (n or ROWS) do
        local text = lineText(lines[i])
        local rows = rowsOf(text)
        for r = math.min(last or #rows, #rows), 1, -1 do
            if #out < (n or ROWS) then table.insert(out, 1, { text = rows[r], rtl = ListenWindow.rtl(text) }) end
        end
        i, last = i - 1, nil
    end
    return out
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

--- Breaks a sentence into rows of at most `w` pixels, between words.
local function wrap(p, str, w, opts)
    local rows, row = {}, nil
    for _i, word in ipairs(words(str)) do
        local longer = row and row .. " " .. word or word
        if row and p:measure(longer, opts) > w then
            rows[#rows + 1] = row
            row = word
        else
            row = longer
        end
    end
    rows[#rows + 1] = row or ""
    return rows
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
    local w = W:new{ on_close = opts.on_close, lines = function() return opts.state and opts.state.lines or {} end }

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
        self.view = ListenWindow.view(st.lines, st.interim, ROWS)
        self.rowsOf = function(text) return wrap(p, text, self.width - 2 * pad, { size = SIZE }) end
        self.rows = ListenWindow.rowsAt(st.lines or {}, self.at, self.rowsOf, ROWS)
        if not self.rows then self.at = nil end -- following the speech
        local ok_ipa, Ipa = pcall(require, "apps/kos/ipastream")
        self.ipa = ok_ipa and G_reader_settings and G_reader_settings:isTrue("voice_ipa_stream") and Ipa.text(Ipa.state, 200) or ""
        local rows = self.rows and #self.rows or #self.view.past + 1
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
            .. "  ·  " .. (self.rows and _("earlier, “down” goes on") or ListenWindow.engine())
        local ic = Style.size(16)
        local close_w = Style.q(1)
        p:text(head, x0, pad, inner - close_w, c.text2, { size = SMALL, middle = self.small_h })
        p:icon("close", d.w - pad - math.floor((close_w + ic) / 2), pad + math.floor((self.small_h - ic) / 2), ic)
        self.close_area = { x = d.x + d.w - pad - close_w, y = d.y, w = close_w + pad, h = pad + self.small_h }
        local y = pad + self.small_h
        local whole = table.concat(v.past, " ") .. " " .. v.before .. v.word
        local rtl = ListenWindow.rtl(whole)
        local align = rtl and "right" or "left"
        for _i, row in ipairs(self.rows or {}) do -- scrolled back: all to be read, so none dimmed
            p:text(fitTail(p, row.text, inner, { size = SIZE }), x0, y, inner, c.text,
                { size = SIZE, align = row.rtl and "right" or "left", middle = self.line_h })
            y = y + self.line_h
        end
        for _i, line in ipairs(self.rows and {} or v.past) do
            p:text(fitTail(p, line, inner, { size = SIZE }), x0, y, inner, c.pill, { size = SIZE, align = align, middle = self.line_h })
            y = y + self.line_h
        end
        -- the line being said: the word gets its room first, the words before it what is left
        local bold = { size = SIZE, bold = true }
        local word_w = v.word ~= "" and math.min(inner, p:measure(v.word, bold) + 2 * Style.dp(4)) or 0
        local gap = v.word ~= "" and Style.dp(4) or 0
        local before = fitTail(p, (v.before:gsub("%s+$", "")), inner - word_w - gap, { size = SIZE })
        local before_w = before ~= "" and p:measure(before, { size = SIZE }) or 0
        if self.rows then
            y = y - self.line_h -- no line being said
        elseif before == "" and v.word == "" then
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

--- Scrolls by `by` rows (up is positive, math.huge = to the top). Returns true while the window is open.
function ListenWindow.scroll(by)
    local w = ListenWindow.widget
    if not w then return false end
    w.at = ListenWindow.move(w.lines(), w.at, by, w.rowsOf, ROWS)
    ListenWindow.refresh()
    return true
end

--- A finished sentence: true when it was an order to scroll the open window, which is then carried out.
function ListenWindow.hear(text)
    local by = ListenWindow.widget and ListenWindow.order(text)
    return by and ListenWindow.scroll(by) or false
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
