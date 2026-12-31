-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Pointing and speaking together: "start here", the pointer moves, "up to here", and what is said next is a comment on
the text in between.

    Pointing.start()             begins to listen, while the setting kos_point_on and the sound stream are on
    Pointing.heard(record)       a sentence of the transcript { text, start, words } -> what is left of it to write, or nil
    Pointing.sound(hit)          a sentence known by its sound { id, from, to } was said: at once, before it is written
    Pointing.teach(id, tell)     the person says it three times; tell(count or "done" or "unlike" or "taken", like)
    Pointing.forget(id), Pointing.taught()
    Pointing.withPlaces(text)    a question for a language model, with the places the pointer was at while it was said

Two ways a sentence arrives. The launcher (koreaderapp voice/ipa/SoundSentences.kt) compares the sounds with the
person's own recordings, while they speak, and writes every hit to Q/voice/ipa/<device>.said.jsonl. The transcript comes
some seconds later: it carries the comments, and the few sentences below for whoever has taught none yet. What a sound
already did is not done twice.

"Here" is where the pointer stood longest while the sentence was said (apps/kos/pointertrail.lua).
Every comment is a line of Q/voice/comments.jsonl; in a book it is a highlight with a note as well.
Every sentence said while pointing is a line of Q/voice/pointing.jsonl.
]]

local Quantum = require("apps/kos/ui/quantum")
local _ = require("gettext")
local Trail = require("apps/kos/pointertrail")

local Pointing = {
    WAIT = 12000,      -- ms: a comment begins at most so long after "up to here"
    MORE = 4000,       -- ms: and its next sentence so long after the one before
    TAKE_BACK = 30000, -- ms: "never mind" takes the last comment back for so long
    SAME = 700,        -- ms: a sound and a written sentence so close are the same one
    LEAD = 3,          -- "from here" counts only within the first words: "it is far from here" is no order
}

---------------------------------------------------------------- pure: the sentences

local function normalize(s) return require("apps/kos/voicecommands").normalize(s) end

-- `whole`: only when nothing else is said in the sentence.
local PHRASES = {
    { id = "point.from", say = { "از اینجا", "از این جا", "start selecting here", "start selecting from here", "select from here",
        "start from here", "start here", "starting here", "from here", "ab hier", "von hier", "da qui" } },
    { id = "point.to", say = { "تا اینجا", "تا این جا", "up to here", "until here", "till here", "to here", "bis hierher", "bis hier", "fino a qui" } },
    { id = "point.word", whole = true, say = { "این کلمه", "این کلمه رو بگیر", "this word", "select this word", "dieses wort", "questa parola" } },
    { id = "point.copy", whole = true, say = { "کپی کن", "کپیش کن", "اینو کپی کن", "copy", "copy it", "copy this", "kopieren", "copia" } },
    { id = "point.cancel", whole = true, say = { "ولش کن", "بیخیال", "بی خیال", "never mind", "forget it", "vergiss es", "lascia stare" } },
}
-- Said along with the two: "from here, start selecting", "up to here, please".
local FILLER = {}
for w in ("شروع کن سلکت کردن انتخاب رو را بگیر select selecting start starting please bitte"):gmatch("%S+") do FILLER[w] = true end

local spelled
local function phrases()
    if not spelled then
        spelled = {}
        for _i, p in ipairs(PHRASES) do
            for _j, s in ipairs(p.say) do
                local words = {}
                for w in normalize(s):gmatch("%S+") do words[#words + 1] = w end
                spelled[#spelled + 1] = { id = p.id, whole = p.whole, words = words }
            end
        end
        table.sort(spelled, function(a, b) return #a.words > #b.words end)
    end
    return spelled
end

--- Pure: "2026-12-23T04:05:06.789Z" as clock ms, or nil.
function Pointing.time(iso)
    if type(iso) == "number" then return iso end
    local y, m, d, H, M, S, rest = tostring(iso):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m <= 2 then y, m = y - 1, m + 12 end
    local days = 365 * y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + math.floor((153 * (m - 3) + 2) / 5) + d - 719469
    local ms = rest:match("^%.(%d+)")
    local sign, zh, zm = rest:match("([%+%-])(%d%d):?(%d%d)$")
    local zone = sign and (sign == "+" and 1 or -1) * (tonumber(zh) * 60 + tonumber(zm)) * 60 or 0
    return ((days * 86400 + tonumber(H) * 3600 + tonumber(M) * 60 + tonumber(S)) - zone) * 1000 + math.floor(tonumber("0." .. (ms or "0")) * 1000 + 0.5)
end

--- Pure: { { word, from, to }, … } for a transcript line; without word times they are spread over the sentence.
function Pointing.wordsOf(record)
    if type(record.words) == "table" and #record.words > 0 then return record.words end
    local list = {}
    for w in tostring(record.text or ""):gmatch("%S+") do list[#list + 1] = w end
    local from, to = Pointing.time(record.start), Pointing.time(record.ts)
    if not from then return {} end
    if not to or to <= from then to = from + #list * 350 end
    for i, w in ipairs(list) do
        list[i] = { w, from + (to - from) * (i - 1) / #list, from + (to - from) * i / #list }
    end
    return list
end

--- Pure: the sentence in parts, in the order they were said: { id, from, to, already } or { text, from, to }.
-- `known`: what was already done for a sound, { { id, from, to }, … }.
function Pointing.split(words, known)
    local tokens = {}
    for i, w in ipairs(words) do
        local by
        local mid = (w[2] + w[3]) / 2
        for _j, k in ipairs(known or {}) do if mid >= k.from - 200 and mid <= k.to + 200 then by = k end end
        for t in normalize(w[1]):gmatch("%S+") do tokens[#tokens + 1] = { t, word = i, by = by } end
    end
    -- sound and writing never agree on the time exactly: a phrase one of whose words lies in its sound is that sound, whole
    for i = 1, #tokens do
        for _j, p in ipairs(phrases()) do
            local by, fits = nil, i + #p.words - 1 <= #tokens
            for k = 1, fits and #p.words or 0 do
                local u = tokens[i + k - 1]
                if u[1] ~= p.words[k] or u.by and u.by.id ~= p.id then fits = false break end
                by = by or u.by
            end
            if fits and by then
                for k = i, i + #p.words - 1 do tokens[k].by = tokens[k].by or by end
                break
            end
        end
    end
    local out, open = {}, nil
    local after_order = false
    local function text(i)
        if not open then
            open = { first = tokens[i].word }
            out[#out + 1] = open
        end
        open.last = tokens[i].word
        after_order = false
    end
    local i = 1
    while i <= #tokens do
        local t = tokens[i]
        local step = 1
        if t.by then
            if not (out[#out] and out[#out].by == t.by) then
                out[#out + 1] = { id = t.by.id, from = t.by.from, to = t.by.to, by = t.by, already = true }
                open = nil
            end
            after_order = true
        else
            local hit
            for _j, p in ipairs(phrases()) do
                local n = #p.words
                local fits = i + n - 1 <= #tokens and (not p.whole or (i == 1 and n == #tokens))
                    and (p.id ~= "point.from" or i <= Pointing.LEAD)
                for k = 1, fits and n or 0 do
                    local u = tokens[i + k - 1]
                    if u.by or u[1] ~= p.words[k] then fits = false break end
                end
                if fits then hit = p break end
            end
            if hit then
                step = #hit.words
                out[#out + 1] = { id = hit.id, from = words[t.word][2], to = words[tokens[i + step - 1].word][3] }
                open, after_order = nil, true
            elseif not (after_order and FILLER[t[1]]) then
                text(i)
            end
        end
        i = i + step
    end
    for _j, p in ipairs(out) do
        if p.first then
            local list = {}
            for k = p.first, p.last do list[#list + 1] = words[k][1] end
            p.text = table.concat(list, " ")
            p.from, p.to = words[p.first][2], words[p.last][3]
        end
    end
    return out
end

---------------------------------------------------------------- where things are written

local function UI() return require("ui/uimanager") end
local function dp(n) return Quantum.scale(n) end
local function clock() local time = require("ui/time") return math.floor(time.to_ms(time.realtime())) end
local function root() return require("apps/kos/qfractal").here() end
local function reader()
    local ok, R = pcall(require, "apps/reader/readerui")
    return ok and R.instance or nil
end

local function write(name, record)
    local dir = root() .. "/voice"
    require("util").makePath(dir)
    local f, err = io.open(dir .. "/" .. name, "a")
    if not f then require("logger").warn("Pointing:", err) return false end
    f:write(require("json").encode(record), "\n")
    f:close()
    return true
end

local function say(text)
    UI():show(require("ui/widget/notification"):new{ text = text, timeout = 3 })
end

---------------------------------------------------------------- the selection

local begun -- { x, y, xp, page, window } where "from here" was said
local sel   -- { kind, text, at, till, comments, item … }
local last  -- the last comment, for "never mind"

local function marks() return require("apps/kos/screenmarks") end

local function flag(x, y)
    local M = marks()
    local h, w = dp(26), dp(14)
    M.set("point.from", { x = x - 1, y = y - h, w = w + 2, h = h + dp(4), paint = function(bb, r)
        local blue = M.color("blue")
        M.rect(bb, r.x, r.y, math.max(2, dp(2)), r.h, blue)
        for i = 0, w - 1 do -- a small flag
            local half = math.floor((w - i) * 0.45) + 1
            M.rect(bb, r.x + math.max(2, dp(2)) + i, r.y + math.floor(w * 0.45) + 1 - half, 1, half * 2, blue)
        end
    end })
end

-- A line of text beside the selection.
local function label(text, x, y)
    local M = marks()
    local BB = require("ffi/blitbuffer")
    local Screen = require("device").screen
    local W = Screen:getWidth()
    local tw = M.text(text, 15, nil, W - dp(40))
    local size, pad = tw:getSize(), dp(6)
    local w, h = size.w + 2 * pad, size.h + 2 * pad
    x = math.max(dp(4), math.min(W - w - dp(4), x - math.floor(w / 2)))
    y = y + dp(14)
    if y + h > Screen:getHeight() - dp(64) then y = math.max(0, y - h - dp(60)) end
    M.set("point.say", { x = x, y = y, w = w, h = h, paint = function(bb, r)
        M.rect(bb, r.x, r.y, r.w, r.h, BB.COLOR_WHITE)
        M.frame(bb, r, math.max(1, dp(1)), M.color("blue"))
        tw:paintTo(bb, r.x + pad, r.y + pad)
    end })
end

local function lines(list)
    local M = marks()
    for i, e in ipairs(list) do
        M.set("point.line" .. i, { x = e.x, y = e.y, w = e.w, h = e.h, paint = function(bb, r)
            bb:darkenRect(r.x, r.y, r.w, r.h, 0.2)
            M.rect(bb, r.x, r.y + r.h - math.max(2, dp(2)), r.w, math.max(2, dp(2)), M.color("blue"))
        end })
    end
end

local timer
local function dropSelection()
    if timer then UI():unschedule(timer) timer = nil end
    local s = sel
    sel = nil
    marks().clear("point.say")
    if not s then return end
    if s.kind == "book" then
        local r = reader()
        if r and r.highlight and r == s.reader then r.highlight:clear() end
    end
    for i = 1, s.count or 0 do marks().clear("point.line" .. i) end
end

local function later(ms, fn)
    if timer then UI():unschedule(timer) end
    timer = fn
    UI():scheduleIn(ms / 1000, fn)
end

--- What is at a place: the thing there, or the nearest one above or below it.
local function target(list, x, y)
    local ScreenText = require("apps/kos/screentext")
    local e = ScreenText.under(list, x, y)
    if e then return e end
    local best, distance
    for _i, o in ipairs(list) do
        local d = y < o.y and o.y - y or y - (o.y + o.h)
        if (o.text or o.kind == "field") and d <= dp(30) and x >= o.x - dp(30) and x <= o.x + o.w + dp(30)
            and (not distance or d <= distance) then best, distance = o, d end
    end
    return best
end

-- A place on the screen as a place in the open book.
local function inBook(r, e, x, y)
    return r.view:screenToPageTransform(require("ui/geometry"):new{ x = x - e.dx, y = y - e.dy, w = 0, h = 0 })
end

local function selectBook(r, a, b)
    local hl, doc = r.highlight, r.document
    if hl.view.highlight.disabled then return nil end
    local text
    if r.rolling then
        local first, second = a.word, b.word
        if first and second then
            if doc:compareXPointers(first.pos0, second.pos0) == -1 then first, second = second, first end
            text = doc:getTextFromXPointers(first.pos0, second.pos1, true)
            text = text and { text = text, pos0 = first.pos0, pos1 = second.pos1, sboxes = doc:getScreenBoxesFromPositions(first.pos0, second.pos1, true) }
        elseif a.page == b.page and a.pos and b.pos then
            text = doc:getTextFromPositions(a.pos, b.pos)
        end
    elseif a.pos and b.pos then
        if a.pos.page ~= b.pos.page then return nil, _("In a PDF, both places must be on the same page.") end
        text = doc:getTextFromPositions(a.pos, b.pos)
    end
    if not (text and text.text and text.text ~= "" and text.pos0) then return nil end
    hl.selected_text, hl.is_word_selection = text, false
    hl.hold_pos = b.pos or a.pos -- KOReader takes this selection for one of the finger, so it can clear it too
    if r.paging then r.view.highlight.temp[a.pos.page] = text.sboxes end
    UI():setDirty(r.dialog, "ui")
    return require("util").cleanupSelectedText(text.text)
end

local function spot(list, x, y)
    local s = { x = x, y = y, on = target(list, x, y) }
    local r = reader()
    if s.on and s.on.kind == "book" and r then
        s.reader = r
        s.pos = inBook(r, s.on, x, y)
        if r.rolling and s.pos then
            local w = r.document:getWordFromPosition(s.pos, true)
            s.word = w and w.pos0 and w.pos1 and w or nil
            s.page = r.document:getXPointer()
        end
    end
    return s
end

local function select(a, b, at)
    local ScreenText = require("apps/kos/screentext")
    local made, why
    if a.reader and a.reader == b.reader then
        a.reader.highlight:clear()
        made, why = selectBook(a.reader, a, b)
        made = made and { kind = "book", text = made, reader = a.reader }
    elseif a.on and b.on and a.on.widget and a.on.widget == b.on.widget and a.on.widget.onHoldStartText then
        local w, dx, dy = b.on.widget, b.on.dx, b.on.dy
        local Geom = require("ui/geometry")
        local function ges(p)
            -- the pointer may rest just beside the text
            local d = w.dimen
            return { pos = Geom:new{ x = math.max(d.x, math.min(d.x + d.w - 1, p.x - dx)), y = math.max(d.y + 1, math.min(d.y + d.h - 1, p.y - dy)) } }
        end
        -- without this a text doesn't work out which parts of its lines are selected
        local before = w.highlight_text_selection
        w.highlight_text_selection = true
        w:onHoldStartText(nil, ges(a))
        w:onHoldPanText(nil, ges(b))
        local shown = {}
        for i, r in ipairs(w.highlight_rects or {}) do
            shown[i] = { x = w.dimen.x + dx + r.x, y = w.dimen.y + dy + r.y, w = r.w, h = r.h }
        end
        w:onHoldReleaseText(function(text) made = { kind = "text", text = text, count = #shown } end, ges(b))
        if w:clearHighlight() then w:redrawHighlight() end
        w.highlight_text_selection = before
        if made then lines(shown) end
    end
    if not made and not why then
        local list = ScreenText.between(b.list, a, b)
        local all = {}
        for i, e in ipairs(list) do all[i] = e.text end
        if #all > 0 then
            made = { kind = "lines", text = table.concat(all, "\n"), count = #list }
            lines(list)
        end
    end
    if not made then return false, why or _("There is no text between these two places.") end
    made.at, made.till, made.comments = at, at + Pointing.WAIT, {}
    made.x, made.y = b.x, math.max(a.y, b.y)
    sel = made
    label(_("Selected. Say your comment."), made.x, made.y)
    later(Pointing.WAIT, function()
        marks().clear("point.say")
        -- the written comment follows some seconds after it was said; the selection waits for it
        later(45000, dropSelection)
    end)
    return true
end

local function source()
    local r = reader()
    if sel.kind == "book" and r then return r.document.file end
    local stack = UI()._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not w.toast and not w.invisible then return type(w.title) == "string" and w.title or w.name end
    end
end

local function comment(text, from, to)
    local s = sel
    s.comments[#s.comments + 1] = text
    local whole = table.concat(s.comments, " ")
    local record = { at = math.floor(from), source = source(), text = s.text, comment = text }
    if #s.comments > 1 then record.more = true end
    if s.kind == "book" then
        local hl = s.reader.highlight
        if not s.item then
            if hl.selected_text then
                hl.selected_text.note = whole
                local index = hl:saveHighlight()
                s.item = index and s.reader.annotation.annotations[index]
            end
        else
            s.item.note = whole
            for i, a in ipairs(s.reader.annotation.annotations) do
                if a == s.item then
                    s.reader:handleEvent(require("ui/event"):new("AnnotationsModified", { a, index_modified = i }))
                end
            end
        end
    end
    local kept = write("comments.jsonl", record)
    last = { reader = s.reader, item = s.item, at = clock(), from = record.at }
    s.till = to + Pointing.MORE
    if kept or s.item then
        label(require("ffi/util").template(_("Comment: %1"), whole), s.x, s.y)
    else
        label(_("The comment could not be saved."), s.x, s.y)
    end
    later(Pointing.MORE + 8000, dropSelection)
end

---------------------------------------------------------------- the orders

local function here(from, to)
    local p = Trail.rest(from, to)
    if not p then return nil end
    return p.x, p.y
end

local ORDERS = {}
function ORDERS.from(from, to)
    local x, y = here(from, to)
    if not x then return false, _("There is no pointer yet. Point with the thumb area's stick, or with a finger.") end
    dropSelection()
    local list = require("apps/kos/screentext").scan()
    begun = spot(list, x, y)
    flag(x, y)
    return true
end

ORDERS["to"] = function(from, to)
    if not begun then return false, _("Say “from here” first.") end
    local x, y = here(from, to)
    if not x then return false end
    local a = begun
    begun = nil
    marks().clear("point.from")
    dropSelection()
    local list = require("apps/kos/screentext").scan()
    local b = spot(list, x, y)
    b.list = list
    return select(a, b, to)
end

function ORDERS.word(from, to)
    local x, y = here(from, to)
    if not x then return false, _("There is no pointer yet. Point with the thumb area's stick, or with a finger.") end
    dropSelection()
    local list = require("apps/kos/screentext").scan()
    local a = spot(list, x, y)
    a.list = list
    return select(a, a, to)
end

function ORDERS.copy()
    if not sel then return false, _("Nothing is selected.") end
    require("device").input.setClipboardText(sel.text)
    dropSelection()
    say(_("Copied."))
    return true
end

function ORDERS.cancel()
    marks().clear("point.from")
    if last and clock() - last.at < Pointing.TAKE_BACK then
        local l = last
        last = nil
        if l.item and l.reader == reader() then
            for i, a in ipairs(l.reader.annotation.annotations) do
                if a == l.item then l.reader.highlight:deleteHighlight(i) break end
            end
        end
        write("comments.jsonl", { at = clock(), taken_back = l.from })
        say(_("The comment is taken back."))
    end
    begun = nil
    dropSelection()
    return true
end

local function action(name)
    return function()
        local now = clock()
        return ORDERS[name](now - 300, now)
    end
end

--- Pointing's own orders, among all others: also for a drawn character or the ring of the thumb area.
function Pointing.register()
    require("apps/kos/actions").register{ group = "point", title = _("Pointing"), list = {
        { "from", _("From here"), "kos.menu.go_to_next_location", _("Begins a selection where the pointer is."), action("from") },
        { "to", _("Up to here"), "kos.menu.go_to_previous_location", _("Selects the text up to the pointer. What you say next is a comment on it."), action("to") },
        { "word", _("This word"), "kos.menu.highlight_options", _("Selects the word under the pointer. What you say next is a comment on it."), action("word") },
        { "copy", _("Copy selection"), "kos.menu.copy", _("Copies what was selected by pointing."), action("copy") },
        { "cancel", _("Never mind"), "kos.menu.delete", _("Takes the last comment or the selection back."), action("cancel") },
    } }
end

local function run(id, from, to)
    local name = id:match("^point%.(.+)$")
    local ok, done, why
    if name and ORDERS[name] then ok, done, why = pcall(ORDERS[name], from, to)
    else ok, done, why = pcall(require("apps/kos/actions").run, id) end
    if not ok then require("logger").warn("Pointing:", id, done) return false end
    if done == false and why then say(why) end
    return done ~= false
end

---------------------------------------------------------------- what is heard

local done = {} -- sounds of the last minute: { id, from, to }

function Pointing.sound(hit)
    for _i, d in ipairs(done) do
        if d.id == hit.id and hit.from < d.to + Pointing.SAME and hit.to > d.from - Pointing.SAME then return false end
    end
    done[#done + 1] = hit
    while #done > 40 do table.remove(done, 1) end
    return run(hit.id, hit.from, hit.to)
end

local lesson -- { id, tell }
local spoken -- the last sentence said while pointing: { text, said, places, at }

local function keepPlaces(record, words)
    local from, to = words[1][2], words[#words][3]
    local at = Trail.at(to)
    -- the pointer counts when it moved for this sentence, not when it was left somewhere an hour ago
    if not at or (at.at < from - 5000) then return end
    local ScreenText = require("apps/kos/screentext")
    local ok, list = pcall(ScreenText.scan)
    local text, places = Trail.say(words, function(p)
        local e = ok and ScreenText.under(list, p.x, p.y)
        return e and e.text and (#e.text > 160 and e.kind .. " of " .. ScreenText.length(e.text) .. " letters" or e.kind .. " “" .. e.text .. "”")
    end)
    if places == "" then return end
    spoken = { text = record.text, said = text, places = places, at = to }
    write("pointing.jsonl", { at = math.floor(from), said = text, places = places })
end

function Pointing.withPlaces(text)
    if not spoken or clock() - spoken.at > 120000 or not text:find(spoken.text, 1, true) then return text end
    return text .. "\n\nWhile this was said, the person's pointer was at these places of the screen (pixels, ⟨n⟩ marks the moment):\n"
        .. spoken.said .. "\n" .. spoken.places
end

function Pointing.heard(record)
    if lesson then return nil end
    if not Pointing.isOn() then return record.text end
    local words = Pointing.wordsOf(record)
    if #words == 0 then return record.text end
    pcall(keepPlaces, record, words)
    local rest = {}
    local ordered = false
    local parts = Pointing.split(words, done)
    -- the written sentence is tidier than its single words
    if #parts == 1 and parts[1].text then parts[1].text = record.text end
    for _i, p in ipairs(parts) do
        if p.id then
            -- "up to here" without a beginning is an ordinary sentence
            if p.already then ordered = true
            elseif p.id == "point.to" and not begun or (p.id == "point.copy" or p.id == "point.cancel") and not (sel or begun or last)
                or p.id ~= "point.to" and p.id:find("^point%.[fw]") and not here(p.from, p.to) then
                local list = {}
                for _j, w in ipairs(words) do if w[2] >= p.from and w[3] <= p.to then list[#list + 1] = w[1] end end
                rest[#rest + 1] = table.concat(list, " ")
            else
                ordered = true
                run(p.id, p.from, p.to)
            end
        elseif sel and p.from >= sel.at - 300 and p.from <= sel.till then
            comment(p.text, p.from, p.to)
        else
            rest[#rest + 1] = p.text
        end
    end
    local text = table.concat(rest, " ")
    if not ordered and text ~= "" then
        local ok, Eye = pcall(require, "apps/kos/screeneye")
        if ok and Eye.heard(text) then return nil end
    end
    return text ~= "" and text or nil
end

---------------------------------------------------------------- the launcher's file of sounds

local function call(method, arg)
    local ok, out = pcall(function() return require("apps/kos/voicecommands").jniString(method, arg) end)
    return ok and out or nil
end
Pointing._call = call -- replaced by tests

function Pointing.isOn() return G_reader_settings:nilOrTrue("kos_point_on") end
function Pointing.canLearn() return G_reader_settings:isTrue("voice_ipa_stream") and (Pointing._call("soundSentences") ~= nil) end

function Pointing.taught()
    local out = {}
    for id, n in tostring(Pointing._call("soundSentences") or ""):gmatch("([^\t\n]+)\t(%d+)") do out[#out + 1] = { id = id, count = tonumber(n) } end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

function Pointing.teach(id, tell)
    if Pointing._call("soundTeach", id) ~= 1 then return false end
    lesson = { id = id, tell = tell }
    Pointing.start()
    return true
end
function Pointing.stopTeaching()
    if not lesson then return end
    lesson = nil
    Pointing._call("soundTeach", "")
end
function Pointing.forget(id) return Pointing._call("soundForget", id) == 1 end

local function line(text)
    local ok, r = pcall(require("json").decode, text)
    if not ok or type(r) ~= "table" then return end
    if r.teach then
        if not lesson or lesson.id ~= r.teach then return end
        local tell = lesson.tell
        if r.done then lesson = nil tell("done", r.done) elseif r.why then tell(r.why, r.like) else tell(r.n) end
    elseif r.id and r.from and r.to and not lesson and Pointing.isOn() then
        Pointing.sound({ id = r.id, from = r.from, to = r.to })
    end
end

local path, offset, polling
function Pointing.poll()
    path = path or Pointing._call("soundSaidFile")
    if not path or path == "" then path = nil return false end
    local size = require("libs/libkoreader-lfs").attributes(path, "size") or 0
    if not offset or size < offset then offset = size return true end -- what was said before is history
    if size == offset then return true end
    local f = io.open(path, "rb")
    if not f then return true end
    f:seek("set", offset)
    local chunk = f:read("*a") or ""
    f:close()
    local whole = chunk:match(".*()\n")
    if not whole then return true end
    offset = offset + whole
    for l in chunk:sub(1, whole):gmatch("[^\n]+") do line(l) end
    return true
end

local function tick()
    if not G_reader_settings:isTrue("voice_ipa_stream") or not (Pointing.isOn() or lesson) or not Pointing.poll() then polling = false return end
    local p = Trail.at(math.huge)
    local soon = lesson or begun or sel or p and clock() - p.at < 10000
    UI():scheduleIn(soon and 0.15 or 0.5, tick)
end

-- Without the stick, the finger points: where it last touched.
local function fingers()
    if Pointing.touching then return end
    Pointing.touching = true
    local IL, Pointer = require("apps/kos/inputlayer"), require("apps/kos/pointer")
    IL.listen(function(info)
        if info.kind ~= "gesture" or not info.x or IL.acting or not Pointing.isOn() then return end
        local p = Pointer.get()
        if not (p and p.visible) then Trail.moved(info.x, info.y, "touch") end
    end)
end

function Pointing.start()
    Pointing.register()
    if Pointing.isOn() then fingers() end
    if polling or not G_reader_settings:isTrue("voice_ipa_stream") then return end
    polling = true
    UI():scheduleIn(0.2, tick)
end

function Pointing._state() return begun, sel, last end -- for tools/windowTests/point.lua

return Pointing
