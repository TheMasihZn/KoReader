-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Live state: a window on the one active state of everything said (apps/kos/livestate.lua).

Three pictures of the same frame:
  * Sphere   the state as an arrow on the unit sphere, its path so far, and its newest words as points
  * Codes    the encoding: one row of 51 cells per word, and the sum below
  * Numbers  the state vector itself, 51 bars, with the frame before it as outlines, and its qubit 0

Sentences come from the microphone (Voice wave, "Write everything I say") or are typed here. "Example" plays a short
story on a separate state that is not saved.
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local FrameContainer = require("ui/widget/container/framecontainer")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LiveState = require("apps/kos/livestate")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local BD = require("ui/bidi")
local T = require("ffi/util").template
local Screen = Device.screen

local Plugin = WidgetContainer:extend{ name = "livestate", is_doc_only = false }

local EXAMPLE = {
    "hello big world", "سلام دنیای بزرگ", "go back two words and replace it with شهر", "please open the book",
    "delete big", "go back three words and run that", "undo",
}

local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local function gray(v) return Blitbuffer.Color8(v) end
--- Red for what changed, blue for negative numbers; greys on a screen without colour.
local function tint(r, g, b, fallback)
    if Screen:isColorEnabled() then return Blitbuffer.ColorRGB32(r, g, b, 0xFF) end
    return gray(fallback)
end

---------------------------------------------------------------- drawing

local Picture = InputContainer:extend{ st = nil, win = nil, dimen = nil }

function Picture:init()
    self.ges_events = {
        Pan = { GestureRange:new{ ges = "pan", range = self.dimen } },
        PanRelease = { GestureRange:new{ ges = "pan_release", range = self.dimen } },
    }
end

function Picture:getSize() return self.dimen end

function Picture:rect(bb, x, y, w, h, color)
    x, y, w, h = math.floor(x), math.floor(y), math.max(1, math.floor(w)), math.max(1, math.floor(h))
    if Screen:isColorEnabled() then
        bb:paintRectRGB32(x, y, w, h, color:getColorRGB32())
    else
        bb:paintRect(x, y, w, h, color)
    end
end

function Picture:line(bb, x1, y1, x2, y2, width, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(1, math.floor(math.max(math.abs(dx), math.abs(dy))))
    for i = 0, n do self:rect(bb, x1 + dx * i / n - width / 2, y1 + dy * i / n - width / 2, width, width, color) end
end

function Picture:dot(bb, x, y, r, color)
    for dy = -r, r do
        local dx = math.sqrt(r * r - dy * dy)
        self:rect(bb, x - dx, y + dy, 2 * dx + 1, 1, color)
    end
end

function Picture:arrow(bb, x1, y1, x2, y2, width, color)
    self:line(bb, x1, y1, x2, y2, width, color)
    local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    if len < width * 3 then return end
    local ux, uy, h = (x2 - x1) / len, (y2 - y1) / len, width * 4
    for _i, s in ipairs({ -1, 1 }) do
        self:line(bb, x2, y2, x2 - h * (ux * 0.87 - s * uy * 0.5), y2 - h * (uy * 0.87 + s * ux * 0.5), width, color)
    end
end

function Picture:text(bb, x, y, text, size, color, align, max)
    local w = TextWidget:new{ text = text, face = Font:getFace("infont", size), fgcolor = color or BLACK, max_width = max }
    local s = w:getSize()
    if align == "right" then x = x - s.w elseif align == "center" then x = x - s.w / 2 end
    w:paintTo(bb, math.floor(x), math.floor(y))
    w:free()
    return s.w, s.h
end

--- The points on the sphere between two of its points, on the shortest way.
local function arc(a, b)
    local out, n = {}, 16
    for i = 0, n do
        local p, len = {}, 0
        for k = 1, 3 do p[k] = a[k] * (n - i) + b[k] * i; len = len + p[k] * p[k] end
        len = math.sqrt(len)
        if len > 1e-9 then out[#out + 1] = { p[1] / len, p[2] / len, p[3] / len } end
    end
    return out
end

--- The frames around the one shown, as state vectors: the last is the one shown.
local function path(L, count)
    local at, out = L.pos, {}
    for phi = math.max(0, at - count), at do
        L:seek(phi)
        local v = {}
        for i = 1, #L.sum do v[i] = L.sum[i] end
        out[#out + 1] = v
    end
    L:seek(at)
    return out
end

function Picture:sphere(bb, x, y, w, h)
    local st, L = self.st, self.st.L
    local dp = Screen:scaleBySize(1)
    local r = math.min(w, h) / 2 - 22 * dp
    local cx, cy = x + w / 2, y + h / 2
    local ca, sa, cb, sb = math.cos(st.yaw), math.sin(st.yaw), math.cos(st.pitch), math.sin(st.pitch)
    local function P(p, k)
        local a, b = p[1] * ca + p[2] * sa, p[2] * ca - p[1] * sa
        local up, depth = p[3] * cb - b * sb, p[3] * sb + b * cb
        k = k or 1
        return cx + a * r * k, cy - up * r * k, depth < 0 -- the last: on the side facing you
    end
    -- the net: outline, three parallels, four meridians
    local function ring(f)
        local px, py
        for i = 0, 48 do
            local qx, qy, near = P(f(i * math.pi / 24))
            if px then self:line(bb, px, py, qx, qy, 1, gray(near and 0xA8 or 0xDD)) end
            px, py = qx, qy
        end
    end
    for _i, z in ipairs({ -0.6, 0, 0.6 }) do
        local c = math.sqrt(1 - z * z)
        ring(function(a) return { c * math.cos(a), c * math.sin(a), z } end)
    end
    for i = 0, 3 do
        local m = i * math.pi / 4
        ring(function(a) return { math.cos(a) * math.cos(m), math.cos(a) * math.sin(m), math.sin(a) } end)
    end
    local px, py
    for i = 0, 72 do
        local qx, qy = cx + r * math.cos(i * math.pi / 36), cy + r * math.sin(i * math.pi / 36)
        if px then self:line(bb, px, py, qx, qy, dp, gray(0x70)) end
        px, py = qx, qy
    end

    -- the newest words of the state
    local changed = {}
    local f = L.frames[L.pos]
    for i = 1, f and #f.new or 0 do changed[f.at + i] = true end
    for i = math.max(1, #L.words - 11), #L.words do
        local p = LiveState.to3(LiveState.embed(L.words[i].n))
        if p then
            local qx, qy, near = P(p)
            local color = changed[i] and tint(0xC6, 0x28, 0x28, 0x40) or gray(near and 0x40 or 0xA0)
            self:dot(bb, qx, qy, 3 * dp, color)
            self:text(bb, qx + 5 * dp, qy - 8 * dp, L.words[i].w, 13, gray(near and 0x30 or 0x90), nil, math.max(20 * dp, x + w - qx - 6 * dp))
        end
    end

    -- the state: where it was, and where it is
    local way = path(L, 12)
    local last
    for i, v in ipairs(way) do
        local p = LiveState.to3(v)
        if p and last then
            local newest = i == #way
            local color = newest and tint(0xC6, 0x28, 0x28, 0x60) or gray(0x90)
            local ax, ay
            for _i, q in ipairs(arc(last, p)) do
                local qx, qy = P(q)
                if ax then self:line(bb, ax, ay, qx, qy, newest and 2 * dp or dp, color) end
                ax, ay = qx, qy
            end
        end
        last = p
    end
    if last then last = { P(last) } end
    if last then self:arrow(bb, cx, cy, last[1], last[2], 3 * dp, BLACK) end
    self:dot(bb, cx, cy, 2 * dp, BLACK)
end

local function strongest(v)
    local m = 1e-9
    for i = 1, #v do m = math.max(m, math.abs(v[i])) end
    return m
end

function Picture:letters(bb, x, y, w, h)
    local L = self.st.L
    local dp = Screen:scaleBySize(1)
    local row, label = 20 * dp, math.min(w * 0.28, 110 * dp)
    local cell = (w - label - 8 * dp) / LiveState.DIM
    local function cells(v, top)
        local m = strongest(v)
        for i = 1, #v do
            local k = math.abs(v[i]) / m
            local c = gray(0xF2)
            if k > 0.02 then
                local fade = math.floor(255 * (1 - (0.2 + 0.8 * k)))
                c = v[i] > 0 and gray(fade) or tint(fade, math.floor(fade * 0.6 + 80), 0xE0, math.floor(140 + fade * 0.4))
            end
            self:rect(bb, x + label + (i - 1) * cell, top + 2 * dp, cell - 1, row - 4 * dp, c)
        end
    end
    local fit = math.max(1, math.floor(h / row) - 3)
    local from = math.max(1, #L.words - fit + 1)
    local f = L.frames[L.pos]
    for i = from, #L.words do
        local top = y + (i - from) * row
        local new = f and i > f.at and i <= f.at + #f.new
        self:text(bb, x + label - 6 * dp, top, L.words[i].w, 13, new and tint(0xC6, 0x28, 0x28, 0x00) or gray(0x40), "right", label - 10 * dp)
        cells(LiveState.embed(L.words[i].n), top)
    end
    local top = y + (#L.words - from + 1) * row + 8 * dp
    self:rect(bb, x + 4 * dp, top - 4 * dp, w - 8 * dp, 1, gray(0x80))
    self:text(bb, x + label - 6 * dp, top, from > 1 and T(_("sum of %1"), #L.words) or _("sum"), 13, BLACK, "right", label - 10 * dp)
    cells(L.sum, top)
    self:text(bb, x + w / 2, top + row + 4 * dp, LiveState.vectorKind() == "meaning"
        and _("Words that mean similar things have similar codes (Gemma).") or _("The code follows the spelling of a word, not its meaning."), 12, gray(0x60), "center", w - 8 * dp)
end

function Picture:numbers(bb, x, y, w, h)
    local L = self.st.L
    local dp = Screen:scaleBySize(1)
    local way = path(L, 1)
    local now, was = LiveState.unit(way[#way]), #way > 1 and LiveState.unit(way[1]) or nil
    local qh = math.min(h * 0.42, 150 * dp)
    local bh = h - qh - 12 * dp
    local mid, step = y + bh / 2, (w - 12 * dp) / LiveState.DIM
    self:rect(bb, x + 6 * dp, mid, w - 12 * dp, 1, gray(0x80))
    if now then
        local m = math.max(strongest(now), was and strongest(was) or 0)
        for i = 1, #now do
            local left, len = x + 6 * dp + (i - 1) * step, now[i] / m * (bh / 2 - 6 * dp)
            self:rect(bb, left + 1, len > 0 and mid - len or mid, step - 2, math.max(1, math.abs(len)),
                len >= 0 and gray(0x30) or tint(0x30, 0x70, 0xD0, 0x90))
            if was then
                local before = was[i] / m * (bh / 2 - 6 * dp)
                self:rect(bb, left, mid - before - dp, step, 2 * dp, tint(0xC6, 0x28, 0x28, 0x60))
            end
        end
    end
    -- qubit 0 of the 51D Bloch procedure; real amplitudes, so it lies in the x-z plane
    local narrow = w < 340 * dp
    local r = math.min(qh / 2 - 14 * dp, narrow and w * 0.11 or w)
    local cx, cy = x + r + (narrow and 8 or 30) * dp, y + h - qh / 2
    local px, py
    for i = 0, 48 do
        local qx, qy = cx + r * math.cos(i * math.pi / 24), cy + r * math.sin(i * math.pi / 24)
        if px then self:line(bb, px, py, qx, qy, dp, gray(0x90)) end
        px, py = qx, qy
    end
    self:text(bb, cx, cy - r - 15 * dp, "|0⟩", 12, gray(0x40), "center")
    self:text(bb, cx, cy + r - 1 * dp, "|1⟩", 12, gray(0x40), "center")
    local b, len, s = LiveState.bloch(L.sum)
    if b then self:arrow(bb, cx, cy, cx + b[1] * r, cy - b[3] * r, 2 * dp, BLACK) end
    local tx, ty = cx + r + (narrow and 8 or 24) * dp, y + h - qh + 8 * dp
    local lines = {
        T(_("|S| = %1   (%2 words)"), string.format("%.2f", LiveState.length(L.sum) / LiveState.SCALE), #L.words),
        was and now and T(_("turned %1° by this frame"), string.format("%.1f", LiveState.angle(way[1], way[2]))) or _("no direction before this frame"),
        b and T(_("qubit 0: r = %1, S(ρ) = %2 bit"), string.format("%.2f", len), string.format("%.2f", s)) or "",
    }
    for _i, line in ipairs(lines) do
        if line ~= "" then
            local _w, lh = self:text(bb, tx, ty, line, narrow and 10 or 14, BLACK, nil, x + w - tx - 6 * dp)
            ty = ty + lh + 2 * dp
        end
    end
end

function Picture:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local w, h = self.dimen.w, self.dimen.h
    bb:paintRect(x, y, w, h, WHITE)
    if #self.st.L.frames == 0 and self.st.view ~= "sphere" then
        self:text(bb, x + w / 2, y + h / 2, _("Nothing said yet"), 16, gray(0x60), "center")
    else
        self[self.st.view](self, bb, x, y, w, h)
    end
    bb:paintBorder(x, y, w, h, 1, gray(0xA0))
end

function Picture:onPan(_args, ges)
    if self.st.view ~= "sphere" then return false end
    local dx, dy = ges.relative.x or 0, ges.relative.y or 0
    local st = self.st
    st.yaw = st.yaw - (dx - (self._px or 0)) * 3 / self.dimen.w
    st.pitch = math.max(-1.5, math.min(1.5, st.pitch - (dy - (self._py or 0)) * 3 / self.dimen.h))
    self._px, self._py = dx, dy
    UIManager:setDirty(self.win, "ui", self.dimen)
    return true
end

function Picture:onPanRelease()
    self._px, self._py = nil, nil
    return self.st.view == "sphere"
end

---------------------------------------------------------------- words about a frame

local NOTES = {
    tooFarBack = _("There aren't that many words yet, so nothing changed."),
    notFound = _("Those words are not in the state, so nothing changed."),
    nothingToUndo = _("There is nothing to undo."),
}
local VERDICTS = { good = _("good"), bad = _("bad"), other = _("other") }

local function describe(f)
    if not f then return _("Empty state. Speak, or type a sentence.") end
    if f.kind == "note" then return NOTES[f.note] or "" end
    if f.kind == "snapshot" or f.kind == "mark" then return T(_("Snapshot: %1"), VERDICTS[f.verdict] or _("other")) end
    if f.kind == "run" then
        if f.ran then return T(_("Ran: %1"), f.run) end
        if f.ran == false then return T(_("Asked to run “%1”, but no voice button has that name."), f.run) end
        return T(_("Asked to run: %1"), f.run)
    end
    local old, new = BD.wrap(LiveState.join(f.old)), BD.wrap(LiveState.join(f.new))
    if f.kind == "undo" then return T(_("Undid step %1"), f.of or "?") end
    if #f.old > 0 and #f.new > 0 then return T(_("Changed “%1” to “%2”"), old, new) end
    if #f.old > 0 then return T(_("Took out “%1”"), old) end
    return T(_("Added “%1”"), new)
end

---------------------------------------------------------------- the window

function Plugin:launchApp()
    local store = LiveState.today()
    local st = { L = store.live, view = "sphere", yaw = 0.5, pitch = 0.35, playing = false }
    local win, closed
    local why -- there are no vectors by meaning: "nofile", "notgguf", "othermodel"

    local function refresh() if win and not closed then win:refresh() end end
    local function follow() -- the store makes a new object when another device wrote or a new state began
        if not st.demo then
            store = LiveState.today()
            st.L = store.live
        end
        refresh()
    end

    local Seen = require("apps/kos/ui/seen")
    local play
    function play()
        if closed or not st.playing then return end
        if not Seen.now(win) then return Seen.wait(win, play) end
        if st.demo and st.L.pos == #st.L.frames and EXAMPLE[st.demo] then
            st.L:hear(EXAMPLE[st.demo])
            st.demo = st.demo + 1
        elseif st.L.pos < #st.L.frames then
            st.L:seek(st.L.pos + 1)
        end
        if st.L.pos == #st.L.frames and not (st.demo and EXAMPLE[st.demo]) then st.playing = false end
        refresh()
        if st.playing then UIManager:scheduleIn(1.2, play) end
    end
    local function step(by)
        st.playing = false
        UIManager:unschedule(play)
        Seen.forget(play)
        st.L:seek(by and st.L.pos + by or #st.L.frames)
        refresh()
    end

    local function heard() if not st.demo then follow() end end
    LiveState.listen(heard)

    -- what is being said right now, and what other devices wrote
    local function rightNow()
        local ok, Lyrics = pcall(require, "apps/kos/voicelyrics")
        if ok and Lyrics.state.interim then return Lyrics.state.interim end
        local oki, Ipa = pcall(require, "apps/kos/ipastream")
        local text = oki and Ipa.text(Ipa.state, 24) or ""
        return text ~= "" and "/" .. text .. "/" or nil
    end
    local ticks = 0
    local tick
    function tick()
        if closed then return end
        if not Seen.now(win) then return Seen.wait(win, tick) end
        -- the model may still be being unpacked from the APK
        if ticks % 15 == 0 and LiveState.vectorKind() == "spelling" then
            local kind
            kind, why = LiveState.findVectors()
            if kind == "meaning" then refresh() end
        end
        ticks = ticks + 1
        local now = rightNow()
        if not st.demo and store:sync() then
            follow()
        elseif now ~= st.now then
            st.now = now
            refresh()
        end
        UIManager:scheduleIn(2, tick)
    end

    local function typeSentence()
        local d
        d = InputDialog:new{ title = _("Say it in writing"), input_hint = _("go back two words and replace it with …"), buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Add"), is_enter_default = true, callback = function()
                local text = d:getInputText()
                UIManager:close(d)
                if not text:match("%S") then return end
                if st.demo then
                    st.L:hear(text)
                    refresh()
                else
                    LiveState.said(text)
                end
            end },
        }} }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function snapshot()
        local d
        local row = {}
        for _i, v in ipairs({ "good", "bad", "other" }) do
            row[#row + 1] = { text = VERDICTS[v], callback = function()
                UIManager:close(d)
                if st.demo then st.L:snapshot(v) else store:snapshot(v) end
                follow()
            end }
        end
        d = ButtonDialog:new{ title = _("Snapshot of this moment. It is…"), title_align = "center", buttons = { row } }
        UIManager:show(d)
    end

    local function build(w, width, height)
        local pad = 0 -- the window has a margin
        local L = st.L
        L:seek(L.pos) -- adds the state up again when its vectors changed
        local f = L.frames[L.pos]
        local rows = {
            {}, {
                { text = "◀", enabled = L.pos > 0, callback = function() step(-1) end },
                { text = st.playing and _("Pause") or _("Play"), enabled = #L.frames > 0, callback = function()
                    st.playing = not st.playing
                    UIManager:unschedule(play)
                    Seen.forget(play)
                    if st.playing then
                        if L.pos == #L.frames and not (st.demo and EXAMPLE[st.demo]) then L:seek(0) end
                        play()
                    else
                        refresh()
                    end
                end },
                { text = "▶", enabled = L.pos < #L.frames, callback = function() step(1) end },
                { text = _("Now"), enabled = L.pos < #L.frames, callback = function() step() end },
            }, {
                { text = _("Type…"), callback = typeSentence },
                { text = _("Undo"), enabled = #L.frames > 0, callback = function()
                    if st.demo then L:undo("") else store:undo() end
                    follow()
                end },
                { text = _("Snapshot"), enabled = #L.frames > 0, callback = snapshot },
                { text = _("New"), enabled = #L.frames > 0 and not st.demo, callback = function() store:fresh(); follow() end },
                { text = st.demo and _("My state") or _("Example"), callback = function()
                    st.playing = false
                    UIManager:unschedule(play)
                    Seen.forget(play)
                    if st.demo then
                        st.demo = nil
                        follow()
                    else
                        st.demo, st.L, st.playing = 1, LiveState.new(), true
                        play()
                    end
                end },
            },
        }
        for _i, v in ipairs({ { "sphere", _("Sphere") }, { "letters", _("Codes") }, { "numbers", _("Numbers") } }) do
            rows[1][#rows[1] + 1] = { text = (st.view == v[1] and "● " or "") .. v[2], callback = function()
                st.view = v[1]
                refresh()
            end }
        end
        local buttons = ButtonTable:new{ buttons = rows, width = width, show_parent = w, zero_sep = true }
        local face, line = Font:getFace("infont", 15), Screen:scaleBySize(22)
        local function row(text) return TextWidget:new{ text = text, face = face, max_width = width - 2 * pad } end
        local info = VerticalGroup:new{ align = "left",
            row(T(_("φ = %1 of %2"), L.pos, #L.frames) .. (st.demo and "  ·  " .. _("example, not saved") or "") .. "  ·  " .. describe(f)),
            row(f and f.say and f.say ~= "" and "« " .. BD.wrap(f.say) .. " »" or " "),
            row(st.now and not st.demo and T(_("hearing: %1"), st.now) or LiveState.vectorKind() == "meaning"
                and _("Vectors: by meaning, from Gemma") or why == "othermodel" and _("Vectors: by spelling (this model file is not Gemma 3 1B)")
                or _("Vectors: by spelling (Gemma is not on this device yet)")),
        }
        local text_h = line * 3
        local pic_h = math.max(Screen:scaleBySize(120), height - buttons:getSize().h - info:getSize().h - text_h - 3 * pad)
        local words = #L.words > 40 and "… " .. LiveState.join({ unpack(L.words, #L.words - 39) }) or L:text()
        return VerticalGroup:new{ align = "left",
            Picture:new{ st = st, win = w, dimen = Geom:new{ w = width, h = pic_h } },
            FrameContainer:new{ bordersize = 0, margin = 0, padding = pad, VerticalGroup:new{ align = "left",
                info,
                TextBoxWidget:new{ text = words ~= "" and words or " ", face = Font:getFace("infont", 17), width = width - 2 * pad,
                    height = text_h, height_overflow_show_ellipsis = true, auto_para_direction = true },
            } },
            buttons,
        }
    end

    win = AppWindow:open{ title = _("Live state"), build = build, on_close = function()
        closed = true
        st.playing = false
        UIManager:unschedule(play)
        Seen.forget(play)
        UIManager:unschedule(tick)
        LiveState.unlisten(heard)
        st.L:seek(#st.L.frames)
    end }
    UIManager:scheduleIn(0.2, tick) -- after the window is drawn
end

return Plugin
