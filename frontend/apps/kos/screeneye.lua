-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one that always reads along: a second user on the same screen, with a pointer and a keyboard of its own.

    ScreenEye.setOn(true / false), ScreenEye.isOn()     off until the user switches it on; a small eye shows while it is on
    ScreenEye.propose{ kind = "tap", on = entry }       also "hold", "drag" (`to` = entry) and "type" (`text`): asks first
    ScreenEye.heard(text)                               "press Save", "drag A to B", "type hello into Search"
    ScreenEye.confirm(), ScreenEye.refuse()             the two buttons under the thumb

It reads after a window was painted anew, never while nothing changes: apps/kos/screentext.lua says what stands there,
texts and things without text. Its pointer goes over what is new, with a blue frame around what it reads. What needs the
person gets a red frame: errors, questions, and words the person told it to watch for. When the language model of the
phone is running already, it is asked too. Nothing it reads leaves the phone or is written down, and password fields
are never read.

It may point at everything, but it presses, drags and types only after a finger pressed Confirm. A touch made by a program
(apps/kos/inputlayer.lua, also the knock on the back of the phone) never counts as that finger. What can't be undone is
said on the question; whether it happens is the person's decision. It sees UniOS's own windows, not other Android apps.
]]

local Quantum = require("apps/kos/ui/quantum")
local _ = require("gettext")
local T = require("ffi/util").template
local ScreenText = require("apps/kos/screentext")

local ScreenEye = {
    AFTER = 0.8,       -- s after the last repaint
    STEPS = 40,        -- things read of one screen
    BOOK_LINES = 4,    -- lines of a book read at once
    ASK_AGAIN = 20,    -- s between two questions to the model
    EXPIRES = 30,      -- s until a question to the person goes away
}

local function UI() return require("ui/uimanager") end
local function Screen() return require("device").screen end
local function dp(n) return Quantum.scale(n) end
local function marks() return require("apps/kos/screenmarks") end
local function normalize(s) return require("apps/kos/voicecommands").normalize(s) end
local function notify(text) UI():show(require("ui/widget/notification"):new{ text = text, timeout = 3 }) end

---------------------------------------------------------------- pure

local function keyOf(e) return e.kind .. "|" .. (e.text or e.icon or (e.password and "password") or "") end

--- What of `list` was not in the screen before (a set of keys). -> new ones, and the set of this screen.
function ScreenEye.news(list, before)
    local out, now = {}, {}
    for _i, e in ipairs(list) do
        local k = keyOf(e)
        if not before[k] and not now[k] then out[#out + 1] = e end
        now[k] = true
    end
    return out, now
end

--- Pure: without what lies on Home (window number `home`) behind another window: its names and pictures are always the same.
function ScreenEye.front(list, home)
    local out = {}
    for _i, e in ipairs(list) do if e.window ~= home then out[#out + 1] = e end end
    return #out > 0 and out or list
end

--- What is read together, and for how long: { { x, y, w, h, seconds }, … }.
function ScreenEye.steps(list)
    local out = {}
    local group
    for _i, e in ipairs(list) do
        local r = e.button or e
        local n = e.text and ScreenText.length(e.text) or 4
        if e.kind == "book" and group and group.lines < ScreenEye.BOOK_LINES and math.abs(e.y - (group.y + group.h)) < e.h * 1.5 then
            local x2, y2 = math.max(group.x + group.w, r.x + r.w), math.max(group.y + group.h, r.y + r.h)
            group.x, group.y = math.min(group.x, r.x), math.min(group.y, r.y)
            group.w, group.h, group.lines, group.n = x2 - group.x, y2 - group.y, group.lines + 1, group.n + n
        else
            group = { x = r.x, y = r.y, w = r.w, h = r.h, lines = 1, n = n }
            out[#out + 1] = group
            if e.kind ~= "book" then group = nil end
        end
    end
    while #out > ScreenEye.STEPS do table.remove(out) end
    for _i, s in ipairs(out) do s.seconds = math.max(0.12, math.min(0.6, s.n / 200)) end
    return out
end

local ERRORS = { "error", "failed", "failure", "warning", "could not", "cannot", "خطا", "ناموفق", "هشدار", "نشد", "fehler", "fehlgeschlagen", "errore", "attenzione" }
local FINAL = { "delete", "erase", "remove", "reset", "send", "pay", "buy", "format", "uninstall", "overwrite", "publish", "حذف", "پاک", "بفرست", "ارسال", "پرداخت",
    "خرید", "löschen", "senden", "bezahlen", "elimina", "cancella", "invia", "paga" }

local function has(text, words)
    text = " " .. normalize(text) .. " "
    for _i, w in ipairs(words) do
        w = normalize(w)
        if w ~= "" and text:find(" " .. w .. " ", 1, true) then return w end
    end
end

--- Does pressing something with this text do what can't be taken back?
function ScreenEye.isFinal(text) return text ~= nil and has(text, FINAL) ~= nil end

--- The first thing that needs the person, and why: "watch", "error" or "question".
function ScreenEye.attention(list, watch, seen)
    local found, why, value
    for _i, e in ipairs(list) do
        if e.text and e.kind ~= "field" and not (seen and seen[keyOf(e)]) then
            local reason, v
            if has(e.text, watch or {}) then reason, v = "watch", 3
            elseif e.kind ~= "book" and has(e.text, ERRORS) then reason, v = "error", 2
            elseif e.kind == "text" and (e.text:find("%?%s*$") or e.text:find("؟%s*$")) then reason, v = "question", 1 end
            if v and (not value or v > value) then found, why, value = e, reason, v end
        end
    end
    return found, why
end

-- { kind, pattern, name first?, … }; matched against the normalized sentence.
local ORDERS = {
    { "drag", "^drag (.+) onto (.+)$" }, { "drag", "^drag (.+) to (.+)$" }, { "drag", "^(.+) رو بکش روی (.+)$" },
    { "drag", "^(.+) را بکش روی (.+)$" }, { "drag", "^(.+) رو ببر روی (.+)$" }, { "drag", "^zieh (.+) auf (.+)$" }, { "drag", "^trascina (.+) su (.+)$" },
    { "type", "^type (.+) into (.+)$" }, { "type", "^توی (.+) بنویس (.+)$", swap = true }, { "type", "^schreib (.+) in (.+)$" }, { "type", "^scrivi (.+) in (.+)$" },
    { "hold", "^long press (.+)$" }, { "hold", "^روی (.+) نگه دار$" },
    { "tap", "^press on (.+)$" }, { "tap", "^press (.+)$" }, { "tap", "^click on (.+)$" }, { "tap", "^click (.+)$" }, { "tap", "^tap on (.+)$" }, { "tap", "^tap (.+)$" },
    { "tap", "^بزن روی (.+)$" }, { "tap", "^روی (.+) بزن$" }, { "tap", "^کلیک کن روی (.+)$" }, { "tap", "^روی (.+) کلیک کن$" }, { "tap", "^(.+) رو بزن$" },
    { "tap", "^(.+) را بزن$" }, { "tap", "^drück auf (.+)$" }, { "tap", "^drück (.+)$" }, { "tap", "^klick auf (.+)$" }, { "tap", "^premi (.+)$" },
}

--- "press Save" -> "tap", "save"; "drag a to b" -> "drag", "a", "b"; "type x into y" -> "type", "y", "x".
function ScreenEye.order(text)
    local said = normalize(text)
    for _i, o in ipairs(ORDERS) do
        local pattern = o[2]:gsub("ü", normalize("ü"))
        local a, b = said:match(pattern)
        if a then
            if o[1] == "type" and not o.swap then a, b = b, a end
            return o[1], a, b
        end
    end
end

--- What was to be typed, spelled as it was said: `part` is a normalized piece of `text`.
function ScreenEye.asSaid(text, part)
    local words, want = {}, {}
    for w in tostring(text):gmatch("%S+") do words[#words + 1] = w end
    for w in part:gmatch("%S+") do want[#want + 1] = w end
    for i = 1, #words - #want + 1 do
        local same = true
        for j = 1, #want do if normalize(words[i + j - 1]) ~= want[j] then same = false break end end
        if same then return table.concat(words, " ", i, i + #want - 1) end
    end
    return part
end

--- The text field a person means: the one that shows this name, or the one nearest below or beside it.
function ScreenEye.field(list, name)
    local fields = {}
    for _i, e in ipairs(list) do if e.kind == "field" and not e.password then fields[#fields + 1] = e end end
    for _i, f in ipairs(fields) do if f.text and (" " .. normalize(f.text) .. " "):find(" " .. name .. " ", 1, true) then return f end end
    local by = ScreenText.named(list, name)
    local best, distance
    for _i, f in ipairs(by and fields or {}) do
        local d = math.abs(f.y - by.y) + math.abs(f.x - by.x) / 4
        if not distance or d < distance then best, distance = f, d end
    end
    return best
end

---------------------------------------------------------------- its pointer and its colours

local function around(r)
    local d = dp(3)
    return { x = math.max(0, r.x - d), y = math.max(0, r.y - d), w = r.w + 2 * d, h = r.h + 2 * d }
end

local function frame(id, r, color)
    local M = marks()
    local a = around(r)
    M.set(id, { x = a.x, y = a.y, w = a.w, h = a.h, paint = function(bb, m) M.frame(bb, m, math.max(2, dp(2)), M.color(color)) end })
end

local function arrow(x, y, color)
    local M = marks()
    local size = dp(20)
    M.set("eye.arrow", { x = x, y = y, w = math.floor(size * 0.72) + 2, h = size + 1, paint = function(bb, m)
        M.arrow(bb, m.x, m.y, size, M.color(color))
    end })
end

local function note(id, text, r)
    local M = marks()
    local W, H = Screen():getWidth(), Screen():getHeight()
    local tw = M.text(text, 15, nil, W - dp(40))
    local size, pad = tw:getSize(), dp(6)
    local w, h = size.w + 2 * pad, size.h + 2 * pad
    local x = math.max(dp(4), math.min(W - w - dp(4), r.x))
    local y = r.y + r.h + dp(8)
    if y + h > H - dp(60) then y = math.max(0, r.y - h - dp(8)) end
    M.set(id, { x = x, y = y, w = w, h = h, paint = function(bb, m)
        M.rect(bb, m.x, m.y, m.w, m.h, require("ffi/blitbuffer").COLOR_WHITE)
        M.frame(bb, m, math.max(1, dp(1)), M.color("red"))
        tw:paintTo(bb, m.x + pad, m.y + pad)
    end })
end

-- An eye at the right edge, for as long as it is on. A finger on it switches the reader off.
local function sign()
    local M = marks()
    local w, h = dp(30), dp(20)
    M.set("eye.sign", { x = Screen():getWidth() - w, y = math.floor(Screen():getHeight() * 0.3), w = w, h = h,
        paint = function(bb, m)
            local BB = require("ffi/blitbuffer")
            M.rect(bb, m.x, m.y, m.w, m.h, BB.COLOR_WHITE)
            local cx, cy, a, b = m.x + m.w / 2, m.y + m.h / 2, m.w * 0.4, m.h * 0.34
            for i = -math.floor(a), math.floor(a) do
                local y = b * (1 - (i / a) ^ 2)
                M.rect(bb, math.floor(cx + i), math.floor(cy - y), 1, math.max(1, dp(1)), M.color("blue"))
                M.rect(bb, math.floor(cx + i), math.floor(cy + y), 1, math.max(1, dp(1)), M.color("blue"))
            end
            local r = math.floor(b * 0.6)
            for i = -r, r do
                local half = math.floor(math.sqrt(r * r - i * i))
                M.rect(bb, math.floor(cx) - half, math.floor(cy) + i, 2 * half + 1, 1, M.color("blue"))
            end
        end,
        touch = function(ges)
            if ges.ges ~= "tap" or require("apps/kos/inputlayer").acting then return end
            ScreenEye.setOn(false)
            notify(_("The reader is off."))
        end })
end

---------------------------------------------------------------- reading

local before, attended, going, model_at = {}, {}, nil, 0
local unread -- `before` of a reading that is not at its end yet
local question -- what it asks the person now

function ScreenEye.isOn() return G_reader_settings:isTrue("kos_eye_on") end
function ScreenEye.watchWords() return G_reader_settings:readSetting("kos_eye_watch") or {} end

local function rest()
    if going then UI():unschedule(going) going = nil end
    if unread then before, unread = unread, nil end -- disturbed while reading: what it had not come to is still new
    if question then return end
    for _i, id in ipairs{ "eye.frame", "eye.arrow", "eye.need", "eye.note" } do marks().clear(id) end
end

local WHY = {
    watch = _("One of the words you watch for."),
    error = _("Something went wrong here."),
    question = _("This waits for your answer."),
    model = _("The model says this needs you."),
}

local function need(e, why)
    if question then return end
    attended[keyOf(e)] = true
    local r = e.button or e
    frame("eye.need", r, "red")
    arrow(r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2), "red")
    note("eye.note", WHY[why], r)
    going = rest
    UI():scheduleIn(8, going)
end

-- A question to the model on the phone, in a process of its own: { pid, fd }.
local asked
local function askModel(list)
    local LocalModel = require("apps/kos/localmodel")
    if asked or os.time() - model_at < ScreenEye.ASK_AGAIN or LocalModel.state() ~= "ready" then return end
    model_at = os.time()
    local numbered, entries, size = {}, {}, 0
    for _i, e in ipairs(list) do
        if e.text and e.kind ~= "field" and size < 3000 then
            entries[#entries + 1] = e
            numbered[#numbered + 1] = #entries .. ". " .. e.text:sub(1, 200)
            size = size + #numbered[#numbered]
        end
    end
    if #entries < 2 then return end
    local body = require("json").encode({ max_tokens = 4, temperature = 0, messages = { { role = "user",
        content = "These lines are on a phone's screen:\n" .. table.concat(numbered, "\n")
            .. "\n\nIs there a line the person must react to now, such as an error, a deadline or a question to them? Answer only with its number, or 0 if there is none." } } })
    local util = require("ffi/util")
    local pid, fd = util.runInSubProcess(function(_pid, out)
        local http, ltn12 = require("socket.http"), require("ltn12")
        local sink = {}
        local ok, code = http.request{ url = LocalModel.ENDPOINT, method = "POST",
            headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#body) },
            source = ltn12.source.string(body), sink = ltn12.sink.table(sink) }
        local answer = ""
        if ok and code == 200 then
            local fine, data = pcall(require("json").decode, table.concat(sink))
            answer = fine and data.choices and data.choices[1] and data.choices[1].message.content or ""
        end
        util.writeToFD(out, tostring(answer), true)
    end, true)
    if not pid then return end
    asked = { pid = pid, fd = fd, till = os.time() + 60 }
    local function look()
        local done = util.isSubProcessDone(asked.pid)
        if not done and os.time() < asked.till then return UI():scheduleIn(0.5, look) end
        if not done then util.terminateSubProcess(asked.pid) end
        local answer = util.readAllFromFD(asked.fd) or ""
        asked = nil
        local e = entries[tonumber(answer:match("%d+")) or 0]
        if e and ScreenEye.isOn() and before[keyOf(e)] and not attended[keyOf(e)] then rest() need(e, "model") end
    end
    UI():scheduleIn(0.5, look)
end

local function look()
    going = nil
    if not ScreenEye.isOn() or question then return end
    local list = ScreenText.scan()
    local new
    unread = before
    new, before = ScreenEye.news(list, before)
    if #new == 0 then unread = nil return end
    local home
    for n, entry in ipairs(UI()._window_stack) do if entry.widget.name == "kos_desktop" then home = n end end
    local steps = ScreenEye.steps(ScreenEye.front(new, home))
    local i = 0
    local function step()
        going = nil
        i = i + 1
        local s = steps[i]
        if s then
            frame("eye.frame", s, "blue")
            arrow(s.x + math.min(dp(12), math.floor(s.w / 2)), s.y + math.floor(s.h / 2), "blue")
            going = step
            UI():scheduleIn(s.seconds, step)
            return
        end
        unread = nil
        marks().clear("eye.frame")
        marks().clear("eye.arrow")
        local e, why = ScreenEye.attention(new, ScreenEye.watchWords(), attended)
        if e then need(e, why) else askModel(new) end
    end
    step()
end

local function changed()
    if not ScreenEye.isOn() then return end
    local M = marks().get("eye.sign")
    if not M or M.x + M.w ~= Screen():getWidth() then sign() end -- at start, and when the phone was turned
    rest()
    if question then return end
    going = look
    UI():scheduleIn(ScreenEye.AFTER, look)
end

--- At start (reader.lua) and by setOn: listens to repaints. While it is off this costs one check of a setting.
function ScreenEye.install()
    if ScreenEye.installed then return end
    ScreenEye.installed = true
    marks().onWindows(changed)
end

function ScreenEye.setOn(on)
    ScreenEye.install()
    if on then
        G_reader_settings:makeTrue("kos_eye_on")
        before, attended = {}, {}
        changed()
    else
        ScreenEye.refuse()
        G_reader_settings:delSetting("kos_eye_on")
        rest()
        marks().clear("eye.sign")
        ScreenText.free()
        before = {}
    end
end

---------------------------------------------------------------- asking before it acts

local function middle(e)
    local r = e.button or e
    return math.floor(r.x + r.w / 2), math.floor(r.y + r.h / 2)
end

local function nameOf(e) return e.text and e.text ~= "" and e.text or e.icon and ScreenText.iconName(e.icon) or "?" end

local function describe(p)
    if p.kind == "tap" then return T(_("Press “%1”?"), nameOf(p.on))
    elseif p.kind == "hold" then return T(_("Long press “%1”?"), nameOf(p.on))
    elseif p.kind == "drag" then return T(_("Drag “%1” to “%2”?"), nameOf(p.on), nameOf(p.to)) end
    return T(_("Type “%1” here?"), p.text)
end

local function ended()
    if not question then return end
    UI():unschedule(ScreenEye.refuse)
    question = nil
    local Ring = require("apps/kos/thumbring")
    Ring.withdraw("eye.yes")
    Ring.withdraw("eye.no")
    for _i, id in ipairs{ "eye.yes", "eye.no", "eye.to" } do marks().clear(id) end
    rest()
end

function ScreenEye.refuse() ended() return true end

-- The two buttons without a thumb area: bottom right, above the taskbar.
local function panel()
    local M = marks()
    local BB = require("ffi/blitbuffer")
    local ok, bar = pcall(function() return require("apps/kos/navbar").height() end)
    local h, gap = dp(52), dp(8)
    local right, y = Screen():getWidth() - gap, Screen():getHeight() - (ok and bar or 0) - gap - h
    for _i, b in ipairs{ { "eye.yes", _("Confirm"), "confirm", true }, { "eye.no", _("No"), "refuse" } } do
        local tw = M.text(b[2], 20, b[4] and BB.COLOR_WHITE or BB.COLOR_BLACK)
        local size = tw:getSize()
        local w = size.w + dp(36)
        right = right - w
        M.set(b[1], { x = right, y = y, w = w, h = h, paint = function(bb, m)
            M.rect(bb, m.x, m.y, m.w, m.h, b[4] and BB.COLOR_BLACK or BB.COLOR_WHITE)
            M.frame(bb, m, math.max(2, dp(2)), BB.COLOR_BLACK)
            tw:paintTo(bb, m.x + math.floor((m.w - size.w) / 2), m.y + math.floor((m.h - size.h) / 2))
        end, touch = function(ges) if ges.ges == "tap" then ScreenEye[b[3]]() end end })
        right = right - gap
    end
end

function ScreenEye.propose(p)
    if not ScreenEye.isOn() or not p.on or (p.kind == "drag" and not p.to) or (p.kind == "type" and not p.text) then return false end
    ended()
    rest()
    question = p
    local text = describe(p)
    if ScreenEye.isFinal(nameOf(p.on)) or p.to and ScreenEye.isFinal(nameOf(p.to)) then text = text .. " " .. _("This can't be undone.") end
    local r = p.on.button or p.on
    frame("eye.need", r, "red")
    local x, y = middle(p.on)
    arrow(x, y, "red")
    if p.to then frame("eye.to", p.to.button or p.to, "blue") end
    note("eye.note", text, r)
    local Ring = require("apps/kos/thumbring")
    if Ring.offer{ id = "eye.yes", text = _("Confirm"), icon = "kos.win.tick", callback = ScreenEye.confirm } then
        Ring.offer{ id = "eye.no", text = _("No"), icon = "kos.menu.close", callback = ScreenEye.refuse }
    else
        panel()
    end
    UI():scheduleIn(ScreenEye.EXPIRES, ScreenEye.refuse)
    return true
end

-- The same thing at the same place, as the screen is now.
local function still(list, e)
    for _i, o in ipairs(list) do
        if keyOf(o) == keyOf(e) and o.window == e.window and math.abs(o.x - e.x) <= 4 and math.abs(o.y - e.y) <= 4 then return o end
    end
end

function ScreenEye.confirm()
    local IL = require("apps/kos/inputlayer")
    local p = question
    if not p or IL.acting then return false end -- only a finger can confirm
    ended()
    local list = ScreenText.scan()
    local on, to = still(list, p.on), p.to and still(list, p.to)
    if not on or (p.to and not to) then
        notify(_("The screen has changed. Nothing was pressed."))
        return true
    end
    local x, y = middle(on)
    if p.kind == "drag" then
        local x2, y2 = middle(to)
        IL.drag(x, y, x2, y2, "reader")
    elseif p.kind == "type" then
        IL.tap(x, y, "reader")
        UI():scheduleIn(0.3, function()
            local widget = on.field
            if widget and widget.addChars then widget:addChars(p.text) IL.trace("reader", "type", #p.text .. " chars", "ok")
            else IL.type(p.text, "reader") end
        end)
    else
        IL[p.kind](x, y, "reader")
    end
    return true
end

--- A sentence that asks for something on the screen. -> true when it was one.
function ScreenEye.heard(text)
    if not ScreenEye.isOn() then return false end
    local kind, name, other = ScreenEye.order(text)
    if not kind then return false end
    local list = ScreenText.scan()
    if kind == "type" then
        local f = ScreenEye.field(list, name)
        return f and ScreenEye.propose{ kind = "type", on = f, text = ScreenEye.asSaid(text, other) } or false
    end
    local on, several = ScreenText.named(list, name)
    local to, more
    if kind == "drag" then to, more = ScreenText.named(list, other) end
    several = several or more
    if several then
        rest()
        for i = 1, math.min(2, #several) do frame(i == 1 and "eye.need" or "eye.frame", several[i].button or several[i], "red") end
        note("eye.note", T(_("“%1” is here %2 times. Say more of its name."), several == more and other or name, #several), several[1].button or several[1])
        going = rest
        UI():scheduleIn(8, going)
        return true
    end
    if not on or (kind == "drag" and not to) then return false end
    return ScreenEye.propose{ kind = kind, on = on, to = to }
end

function ScreenEye._state() return question, going, before end -- for tools/windowTests/point.lua

return ScreenEye
