-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one place for everything that comes and goes (masih 2026-12-29: "we only open what is stable, no temporary popups;
one piece is kept for banners and things that change; ALM always has a line").

One quantum high, right above the taskbar and always there, so no page moves when something is said. Two lines: messages,
and ALM's last answer. On a wide screen they stand side by side. Nothing lies over a page.
A message is bright while it is new, then grey until the next one comes. Tap it: all messages of this session.
ALM: tap for the whole answer (it stays until the next tap, here for a new one), hold for a new one.

    StatusLine.visible()                 is there a bar with this line? If not, messages open as they always did
    StatusLine.say(text, seconds, kind)  kind: nil = kept in the list; "work" = until done(text); "voice" = spoken words
    StatusLine.done(text, where)         the work is over
    StatusLine.takes(message)            does this InfoMessage go here instead of over the page?
    StatusLine.answer(answer, opts)      ALM's answer; opts as in almglance.lua
    StatusLine.height(), StatusLine.paint(p, w)     used by wintaskbar.lua
    StatusLine.place(w, h, wide, left), StatusLine.oneLine(text), StatusLine.tail(text, fits)     pure
Tested by tools/corridor/statusline_test.lua, tools/windowTests/statusline.lua.
]]

local StatusLine = { KEEP = 50 }

-- message = { text, new, kind }, alm = { answer, opts }, fade; each corridor has its own (apps/kos/corridor.lua)
StatusLine.now = {}

---------------------------------------------------------------- pure

--- The two places { x, y, w, h }: messages, ALM. `left`: the left hand holds the device, ALM is on its side.
function StatusLine.place(w, h, wide, left)
    if wide then
        local half = math.floor(w / 2)
        local a, b = { x = 0, y = 0, w = half, h = h }, { x = half, y = 0, w = w - half, h = h }
        if left then return b, a end
        return a, b
    end
    local half = math.floor(h / 2)
    return { x = 0, y = 0, w = w, h = half }, { x = 0, y = half, w = w, h = h - half }
end

function StatusLine.oneLine(text)
    return (tostring(text or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

--- The end of a text, whole words, as much as fits: of spoken words the newest are wanted. fits(text) -> true or false
function StatusLine.tail(text, fits)
    local rest = text
    while not fits(rest == text and text or "…" .. rest) do
        local shorter = rest:match("^%S+%s+(.+)$")
        if not shorter then break end
        rest = shorter
    end
    return rest == text and text or "…" .. rest
end

--- Does it begin with a letter that is written from right to left?
function StatusLine.rtl(text)
    local first = text:match("[A-Za-z\216-\219\214\215]")
    return first ~= nil and first:byte() >= 214
end

---------------------------------------------------------------- live

local function bar() return require("apps/kos/wintaskbar") end

function StatusLine.visible()
    local ok, on = pcall(function() return bar().enabled() and bar().onScreen() end)
    return ok and on or false
end

function StatusLine.height() return require("apps/kos/winstyle").q(1) end

function StatusLine.takes(m)
    return not m.height and not m.image and (m.timeout ~= nil or m:isWork()) and StatusLine.visible()
end

function StatusLine.say(text, seconds, kind)
    local UIManager = require("ui/uimanager")
    text = tostring(text or "")
    local now = StatusLine.now -- of this corridor; when the work is over, another one may be in front
    now.message = { text = StatusLine.oneLine(text), new = true, kind = kind }
    local message = now.message
    if not kind then
        local past = require("ui/widget/notification"):getPastMessages()
        table.insert(past, 1, os.date("%X: ") .. text)
        past[StatusLine.KEEP + 1] = nil
    end
    if StatusLine.now.fade then UIManager:unschedule(StatusLine.now.fade) StatusLine.now.fade = nil end
    if kind ~= "work" then
        StatusLine.now.fade = function()
            now.fade = nil
            message.new = false
            bar().repaint()
        end
        UIManager:scheduleIn(math.max(4, seconds or 0), StatusLine.now.fade)
    end
    bar().repaint()
    return now
end

--- where: what say() gave back.
function StatusLine.done(text, where)
    local now = where or StatusLine.now
    if now.message and now.message.kind == "work" and now.message.text == StatusLine.oneLine(text) then
        now.message = nil
        bar().repaint()
    end
end

function StatusLine.message() return StatusLine.now.message end

function StatusLine.answer(answer, opts)
    StatusLine.now.alm = { answer = answer, opts = opts }
    bar().repaint()
end

function StatusLine.lastAnswer() return StatusLine.now.alm end

local function showPast()
    local past = require("ui/widget/notification"):getPastMessages()
    require("ui/uimanager"):show(require("ui/widget/textviewer"):new{
        title = require("gettext")("Past notifications"), text = table.concat(past, "\n"), justified = false })
end

--- whole: on its card too
local function newAnswer(whole)
    require("ui/uimanager"):broadcastEvent(require("ui/event"):new("AlmGlance", whole))
end

--- Draws both lines at the top of the bar.
function StatusLine.paint(p, w)
    local Style = require("apps/kos/winstyle")
    local dp, c, h = Style.dp, p.c, StatusLine.height()
    w = require("apps/kos/ui/grid").down(w)
    local left = require("apps/kos/ui/focus").hand() == "left"
    local said, asks = StatusLine.place(w, h, w >= dp(600), left)
    local edge, look = Style.inset(), { size = 12 }
    local function line(r, text, colour, x, room, waiting)
        local rtl = StatusLine.rtl(text)
        if rtl then text = text .. "\226\128\143" end -- the mark that keeps a full stop at the left end
        p:text(text, r.x + x, r.y, room, colour, { size = look.size, middle = r.h, align = rtl and "right" or "left", waiting = waiting })
    end
    if StatusLine.now.message then
        local text, room = StatusLine.now.message.text, said.w - 2 * edge
        if StatusLine.now.message.kind == "voice" then text = StatusLine.tail(text, function(t) return p:measure(t, look) <= room end) end
        line(said, text, StatusLine.now.message.new and c.text or c.text2, edge, room, StatusLine.now.message.kind == "work")
    end
    if #require("ui/widget/notification"):getPastMessages() > 0 then p:hit(said.x, said.y, said.w, said.h, showPast).line = true end

    local icon = math.min(p:beside(look), asks.h) -- in the middle of its cell, no higher than the line; the words begin in the next cell
    for _i, app in ipairs(Style.apps()) do
        if app.id == "alm" then p:app(app, asks.x + math.floor((h - icon) / 2), asks.y + math.floor((asks.h - icon) / 2), icon) break end
    end
    local text = StatusLine.now.alm and StatusLine.oneLine(StatusLine.now.alm.answer.verdict .. " · " .. StatusLine.now.alm.answer.advice) or "ALM"
    local x = h + edge
    line(asks, text, c.text, x, asks.w - x - edge)
    p:hit(asks.x, asks.y, asks.w, asks.h, function()
        if not StatusLine.now.alm then return newAnswer() end
        local left = require("apps/kos/informative").left
        if left and left.name == "alm_glance" then return newAnswer(true) end -- its card was open: a new one in its stead
        require("apps/kos/almglance").open(StatusLine.now.alm.answer, StatusLine.now.alm.opts)
    end, function() newAnswer() end).line = true
end

return StatusLine
