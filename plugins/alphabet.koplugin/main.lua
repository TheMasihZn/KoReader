-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Alphabet app: draw with your own alphabet (apps/kos/magiccharset.lua).

Write: draw one stroke at a time; each is recognised and added to the row. A shape that is not a character
yet shows as "?" (hold the row to name it). Run evaluates the row as a program (postfix: operators after
their characters); Send gives its meaning to the computer: "cmd:…" lines go through the Home input line
(open apps, search, bots, when), plain text is put together and sent the same way.
New character: draw the same shape three times, then type what it means, or pick any action of UniOS
(apps/kos/actions.lua) from a list. The thumb area (apps/kos/thumbinput.lua) reads the same characters.
Words: every word typed on a keyboard appears by itself, as the line of a finger gliding over its keys, kept as a Fourier
series (apps/kos/wordsigns.lua, wordicons.lua). Its terms can be changed here, or the word drawn by hand; then it stays so.
File: <home>/kosMagic/magic.jsonl, the same format as the magicCharset repo (Python reads it too).
]]
local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local Controls = require("apps/kos/ui/controls")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local Home = require("apps/kos/home")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local Actions = require("apps/kos/actions")
local MC = require("apps/kos/magiccharset")
local ThumbInput = require("apps/kos/thumbinput")
local WordIcons = require("apps/kos/wordicons")
local WordSigns = require("apps/kos/wordsigns")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = require("device").screen

local AlphabetApp = WidgetContainer:extend{ name = "kosAlphabet", is_doc_only = false }

--- What a character stands for, as a person reads it.
local function meaningText(record)
    local out = {}
    for i, m in ipairs(record.meaning) do
        local id = m:match("^do:(.+)$")
        local a = id and Actions.get(id)
        out[i] = a and a.title or m
    end
    return table.concat(out, "; ")
end

local function dot(bb, x, y, r, color)
    bb:paintRect(math.floor(x - r), math.floor(y - r), 2 * r + 1, 2 * r + 1, color)
end

local function line(bb, x1, y1, x2, y2, r, color)
    local n = math.max(1, math.floor(math.max(math.abs(x2 - x1), math.abs(y2 - y1)) / math.max(1, r)))
    for i = 0, n do dot(bb, x1 + (x2 - x1) * i / n, y1 + (y2 - y1) * i / n, r, color) end
end

--- A glyph (32 points in 0..255) drawn into a box.
local function drawGlyph(bb, g, x, y, size, r, color)
    if #g == 0 then return end
    local k = (size - 2 * r - 2) / 255
    for i = 2, #g do
        line(bb, x + r + 1 + g[i - 1][1] * k, y + r + 1 + g[i - 1][2] * k, x + r + 1 + g[i][1] * k, y + r + 1 + g[i][2] * k, r, color)
    end
    dot(bb, x + r + 1 + g[1][1] * k, y + r + 1 + g[1][2] * k, r + 1, color) -- where the pen starts
end

---------------------------------------------------------------- the pad

local Pad = InputContainer:extend{ width = 300, height = 300, on_stroke = nil, row = nil, hint = "" }

function Pad:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local range = function() return self.dimen end
    self.ges_events = {
        PadTouch = { GestureRange:new{ ges = "touch", range = range } },
        PadPan = { GestureRange:new{ ges = "pan", range = range } },
        PadRelease = { GestureRange:new{ ges = "pan_release", range = range } },
        PadTap = { GestureRange:new{ ges = "tap", range = range } },
        -- The strokes themselves come from ThumbInput.capture, with every point; these are for a device where
        -- its hook is missing. A fast stroke is a swipe there, without its path: a straight line.
        PadSwipe = { GestureRange:new{ ges = "swipe", range = range } },
    }
    self.ink = nil
    self:listen()
    Pad.owner = self
end

function Pad:getSize() return self.dimen end

--- One pad is open at a time: a new one takes the place of the one before.
function Pad:listen()
    if Pad.stop then Pad.stop() end
    Pad.stop = ThumbInput.capture{
        inside = function(x, y)
            local r = self.dimen
            return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h and ThumbInput.inFront(self.show_parent)
        end,
        done = function(points)
            local ink = {}
            for i, p in ipairs(points) do ink[i] = { p[1] - self.dimen.x, p[2] - self.dimen.y } end
            self.ink = ink
            self:finish()
        end,
    }
end

function Pad:onCloseWidget()
    if Pad.stop and Pad.owner == self then Pad.stop() Pad.stop, Pad.owner = nil, nil end
end

function Pad:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local w, h = self.dimen.w, self.dimen.h
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_WHITE)
    bb:paintBorder(x, y, w, h, 1, Blitbuffer.Color8(0x90))
    -- the row of characters written so far, along the top
    local cell = math.floor(math.min(w / 10, h / 5))
    for i, it in ipairs(self.row or {}) do
        local cx = x + 4 + (i - 1) * (cell + 4)
        if cx + cell > x + w then break end
        drawGlyph(bb, it.glyph, cx, y + 4, cell, 1, it.id and Blitbuffer.COLOR_BLACK or Blitbuffer.Color8(0x80))
    end
    bb:paintRect(x, y + cell + 8, w, 1, Blitbuffer.Color8(0xD0))
    -- the stroke being drawn
    local ink = self.ink
    if ink and #ink > 0 then
        for i = 2, #ink do line(bb, x + ink[i - 1][1], y + ink[i - 1][2], x + ink[i][1], y + ink[i][2], 2, Blitbuffer.COLOR_BLACK) end
        dot(bb, x + ink[1][1], y + ink[1][2], 2, Blitbuffer.COLOR_BLACK)
    end
end

function Pad:local_(pos) return { pos.x - self.dimen.x, pos.y - self.dimen.y } end

function Pad:onPadTouch(_, ges)
    self.ink = { self:local_(ges.pos) }
    return true
end

function Pad:onPadPan(_, ges)
    self.ink = self.ink or {}
    if ges.relative and #self.ink == 0 then
        self.ink[1] = { ges.pos.x - ges.relative.x - self.dimen.x, ges.pos.y - ges.relative.y - self.dimen.y }
    end
    self.ink[#self.ink + 1] = self:local_(ges.pos)
    UIManager:setDirty(self.show_parent, "fast", self.dimen)
    return true
end

function Pad:finish()
    local ink = self.ink
    self.ink = nil
    if ink and #ink >= 2 and self.on_stroke then self.on_stroke(ink) end
    UIManager:setDirty(self.show_parent, "ui", self.dimen)
end

function Pad:onPadRelease() self:finish() return true end
local DIRS = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 },
    northeast = { 0.7071, -0.7071 }, northwest = { -0.7071, -0.7071 }, southeast = { 0.7071, 0.7071 }, southwest = { -0.7071, 0.7071 } }

function Pad:onPadSwipe(_, ges)
    local d = DIRS[ges.direction or ""]
    if not d then return true end
    local a = self:local_(ges.pos)
    local len = ges.distance or 0
    self.ink = { a, { a[1] + d[1] * len, a[2] + d[2] * len } }
    self:finish()
    return true
end

function Pad:onPadTap(_, ges)
    -- a tap is a dot: a stroke of one point (a valid character shape too)
    self.ink = { self:local_(ges.pos), self:local_(ges.pos) }
    self:finish()
    return true
end

---------------------------------------------------------------- the app

function AlphabetApp:alphabet() return ThumbInput.alphabet() end -- luacheck: ignore 212

function AlphabetApp:say(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 3 })
end

function AlphabetApp:askMeaning(title, done)
    local d
    d = InputDialog:new{ title = title, input_hint = _("a · hello · op:join · cmd:open gemma"), buttons = {{
        { text = _("Cancel"), callback = function() UIManager:close(d) end },
        { text = _("Save"), is_enter_default = true, callback = function()
            local v = d:getInputText(); UIManager:close(d)
            local meaning = {}
            for part in v:gmatch("[^;]+") do
                part = part:gsub("^%s+", ""):gsub("%s+$", "")
                if part ~= "" then meaning[#meaning + 1] = part end
            end
            if #meaning > 0 then done(meaning) end
        end },
    }, {
        { text = _("Pick what it does…"), callback = function()
            UIManager:close(d)
            Actions.pick(title, function(a) done({ Actions.meaning(a.id) }) end)
        end },
    }} }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- What the row asks the computer to do: command lines one by one, the rest as one line of text.
function AlphabetApp:send(items)
    local A = self:alphabet()
    local text, cmds = {}, {}
    for _i, act in ipairs(A:actions(items)) do
        if act:match("^cmd:") then cmds[#cmds + 1] = act:sub(5)
        elseif act:match("^do:") then
            local done, why = Actions.run(act:sub(4))
            if not done then self:say(why) end
            cmds.ran = true
        elseif not act:match("^op:") then text[#text + 1] = act end
    end
    if #text > 0 then cmds[#cmds + 1] = table.concat(text, "") end
    local ok, PluginLoader = pcall(require, "pluginloader")
    local home = ok and PluginLoader:getPluginInstance("applauncher")
    if not home or not home.runInput then
        self:say(_("Home is not loaded, so there is nowhere to send this."))
        return
    end
    for _i, c in ipairs(cmds) do home:runInput(c) end
    if #cmds == 0 and not cmds.ran then self:say(_("This row has no meaning to send yet.")) end
end

---------------------------------------------------------------- the list

-- One character: its drawing, what it means, how it is drawn as 32 coloured cells (red = x, green = y, blue = order), so
-- that a picture of the screen holds the whole shape, and how near a drawing must come.
local Row = InputContainer:extend{ width = 300, record = nil, on_tap = nil }

function Row:init()
    self.size = Screen:scaleBySize(44)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.size + Screen:scaleBySize(8) }
    self.ges_events = { RowTap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end

function Row:getSize() return self.dimen end
function Row:onRowTap() self.on_tap(self.record) return true end

function Row:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local r, pad = self.record, Screen:scaleBySize(8)
    drawGlyph(bb, r.glyph, x + pad, y + math.floor(pad / 2), self.size, 1, Blitbuffer.COLOR_BLACK)
    local left = x + 2 * pad + self.size
    local room = self.width - (left - x) - pad
    local text = TextWidget:new{ text = meaningText(r), face = Font:getFace("cfont", 16), max_width = room }
    text:paintTo(bb, left, y + math.floor(pad / 2))
    local ty = y + math.floor(pad / 2) + text:getSize().h
    text:free()
    local note = TextWidget:new{ text = T(_("within %1 %"), math.floor(r.tolerance * 100 + 0.5)), face = Font:getFace("cfont", 12) }
    local cell = math.max(1, math.floor((room - note:getSize().w - pad) / MC.N))
    local h = Screen:scaleBySize(10)
    for i, c in ipairs(MC.toColors(r.glyph)) do
        bb:paintRectRGB32(left + (i - 1) * cell, ty + math.floor((note:getSize().h - h) / 2), cell, h, Blitbuffer.ColorRGB32(c[1], c[2], c[3], 0xFF))
    end
    note:paintTo(bb, left + MC.N * cell + pad, ty)
    note:free()
end

-- One word: its character as an icon, the word below. A dot marks those the user changed or drew.
local WordCell = InputContainer:extend{ size = 92, record = nil, on_tap = nil }

function WordCell:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.size, h = self.size }
    self.ges_events = { CellTap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end

function WordCell:getSize() return self.dimen end
function WordCell:onCellTap() self.on_tap() return true end

function WordCell:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local text = TextWidget:new{ text = self.record.word .. (self.record.own and " •" or ""), face = Font:getFace("cfont", 14), max_width = self.size - 8 }
    local t = text:getSize()
    local icon = self.size - t.h - Screen:scaleBySize(8)
    local file = WordIcons.file(self.record)
    if file then require("apps/kos/winstyle").paintIcon(bb, file, x + math.floor((self.size - icon) / 2), y + Screen:scaleBySize(4), icon) end
    text:paintTo(bb, x + math.floor((self.size - t.w) / 2), y + self.size - t.h)
    text:free()
end

function AlphabetApp:showCharacters()
    local A = self:alphabet()
    local W = WordIcons.words()
    local win
    local page = 1
    local function tapped(r)
        local d
        local function button(text, fn) return { { text = text, callback = function() UIManager:close(d) fn() end } } end
        d = ButtonDialog:new{ title = meaningText(r), buttons = {
            button(_("Change what it does"), function()
                self:askMeaning(_("What does this character mean?"), function(meaning) A:redefine(r.id, meaning) win:refresh() end)
            end),
            button(_("Forget it"), function() A:retire(r.id) win:refresh() end),
        } }
        UIManager:show(d)
    end
    local function drawn(w, width)
        local group = VerticalGroup:new{ align = "left" }
        for _i, r in ipairs(A:list()) do table.insert(group, Row:new{ width = width, record = r, on_tap = tapped, show_parent = w }) end
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 14), width = width, text = (#A:list() == 0
            and _("No characters yet.") or _("The coloured cells are the shape itself, from its start to its end. The percentage says how far a drawing may be from it."))
            .. "\n\n" .. _("Operators: op:reverse op:mirror op:flip op:turn op:join op:blend. A row runs in postfix order: the characters, then the operator.")
            .. "\n" .. T(_("File: %1"), A.path) })
        return group
    end
    local show = "words"
    local unwatch = WordIcons.watch(function() if win and show == "words" then page = 1 win:refresh() end end)
    win = AppWindow:open{ title = _("My characters"), on_close = unwatch, build = function(w, width, height)
        local group = VerticalGroup:new{ align = "left" }
        local list = W:list()
        local function tab(id, text)
            return { text = text, enabled = show ~= id, callback = function() show = id win:refresh() end }
        end
        table.insert(group, ButtonTable:new{ width = width, show_parent = w, buttons = { {
            tab("words", T(_("Words (%1)"), #list)), tab("drawn", T(_("Drawn by me (%1)"), #A:list())),
        } } })
        if show == "drawn" then table.insert(group, drawn(w, width)) return group end
        local note = TextBoxWidget:new{ face = Font:getFace("infont", 14), width = width, text = #list > 0
            and _("The newest first. Tap a word to change its character.")
            or _("Type a word on your keyboard and its character appears here: the line of a finger gliding over the keys.") }
        local cell = Screen:scaleBySize(92)
        local columns = math.max(1, math.floor(width / cell))
        local reader = ButtonTable:new{ width = width, show_parent = w, buttons = { {
            { text = _("Read a picture…"), enabled = #list > 0, callback = function() self:choosePicture() end },
        } } }
        local function buttons(pages)
            return ButtonTable:new{ width = width, show_parent = w, buttons = { {
                { text = "‹", enabled = page > 1, callback = function() page = page - 1 win:refresh() end },
                { text = WordIcons.isOn() and _("New words: on") or _("New words: off"), callback = function()
                    WordIcons.setOn(not WordIcons.isOn())
                    win:refresh()
                end },
                { text = "›", enabled = page < pages, callback = function() page = page + 1 win:refresh() end },
            } } }
        end
        local rest = height - group[1]:getSize().h - note:getSize().h - reader:getSize().h - buttons(1):getSize().h
        local rows = math.max(1, math.floor(rest / cell))
        local pages = math.max(1, math.ceil(#list / (rows * columns)))
        page = math.min(page, pages)
        local from = (page - 1) * rows * columns
        for y = 0, math.min(rows, math.ceil((#list - from) / columns)) - 1 do
            local line = HorizontalGroup:new{}
            for x = 1, columns do
                local r = list[from + y * columns + x]
                if r then
                    table.insert(line, WordCell:new{ record = r, size = cell, show_parent = w,
                        on_tap = function() self:showWord(r.word, function() win:refresh() end) end })
                end
            end
            table.insert(group, line)
        end
        table.insert(group, note)
        table.insert(group, reader)
        table.insert(group, buttons(pages))
        return group
    end }
end

---------------------------------------------------------------- one word

--- The word's character, large, with its Fourier terms to change. done() after a change.
function AlphabetApp:showWord(word, done)
    local W = WordIcons.words()
    local r = W:get(word)
    if not r then return end
    local base, how = WordSigns.fromForm(r.base or r.form), WordSigns.readHow(r.how)
    how.terms = math.min(how.terms, #base)
    how.term, how.much = 1, how.strength[1] or 100
    local touched, win, panel, big = false, nil, nil, nil
    local function keep()
        if touched then W:change(word, how) touched = false end
        if done then done() end
    end
    local function again(record) -- drawn anew or taken back
        r, base, how = record, WordSigns.fromForm(record.base or record.form), WordSigns.readHow(record.how)
        how.terms, how.term, how.much, touched, panel = #base, 1, 100, false, nil
        win:refresh()
        if done then done() end
    end
    local function changed(key, value)
        if key == "term" then
            how.much = how.strength[value] or 100
            panel = nil
            win:refresh()
            return
        elseif key == "much" then how.strength[how.term] = value end
        touched = true
        UIManager:setDirty(win, "fast", big.dimen)
    end
    local function build(w, width, height)
        local group = VerticalGroup:new{ align = "left" }
        local bar = ButtonTable:new{ width = width, show_parent = w, buttons = { {
            { text = _("Draw it myself"), callback = function() self:drawWord(word, again) end },
            { text = _("As it was"), callback = function() again(W:change(word, {})) end },
        }, {
            { text = _("Icon of a program…"), callback = function()
                if touched then r = W:change(word, how) touched = false end
                self:useAsIcon(r)
            end },
            { text = _("Forget it"), callback = function()
                W:forget(word)
                touched = false
                w:close()
            end },
        } } }
        local terms = {}
        for k = 1, #base do terms[k] = k end
        local rest = height - bar:getSize().h
        panel = Controls.new{ width = width, height = math.floor(rest * 0.55), state = how, changed = changed, show_parent = w, specs = {
            { key = "angle", name = _("Angle"), unit = "°", type = "angle" },
            { key = "corners", name = _("Rounder corners"), min = 0, max = 100, step = 1 },
            { key = "width", name = _("Width"), unit = "%", min = 30, max = 250, step = 1 },
            { key = "terms", name = _("Fourier terms"), min = 1, max = #base, step = 1 },
            { key = "term", name = _("One term"), options = terms },
            { key = "much", name = _("Its strength"), unit = "%", min = -200, max = 300, step = 5 },
        } }
        big = Widget:new{ dimen = Geom:new{ x = 0, y = 0, w = width, h = math.min(width, rest - panel:getSize().h) } }
        function big:getSize() return self.dimen end
        function big:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            local wide, high = self.dimen.w, self.dimen.h
            bb:paintRect(x, y, wide, high, Blitbuffer.COLOR_WHITE)
            local p = WordSigns.draw(WordSigns.changed(base, how), 160)
            local x0, y0, x1, y1 = 0, 0, 0, 0
            for _i, q in ipairs(p) do x0, x1, y0, y1 = math.min(x0, q[1]), math.max(x1, q[1]), math.min(y0, q[2]), math.max(y1, q[2]) end
            local pen = Screen:scaleBySize(3)
            local k = math.min((wide - 8 * pen) / math.max(1, x1 - x0), (high - 8 * pen) / math.max(0.05, y1 - y0))
            local ox, oy = x + wide / 2 - k * (x0 + x1) / 2, y + high / 2 - k * (y0 + y1) / 2
            for i = 2, #p do
                line(bb, ox + k * p[i - 1][1], oy + k * p[i - 1][2], ox + k * p[i][1], oy + k * p[i][2], math.floor(pen / 2), Blitbuffer.COLOR_BLACK)
            end
        end
        table.insert(group, big)
        table.insert(group, panel)
        table.insert(group, bar)
        return group
    end
    win = AppWindow:open{ title = r.word, on_close = keep, build = build }
end

---------------------------------------------------------------- a picture with characters

function AlphabetApp:choosePicture()
    require("apps/kos/winexplorer").choose({ mode = "open", title = _("Read a picture"),
        extensions = { "png", "jpg", "jpeg", "webp", "gif", "bmp", "svg" } }, function(paths) if paths[1] then self:readPicture(paths[1]) end end)
end

--- Shows the picture and the words whose characters are in it (apps/kos/wordread.lua), one after the other as they are found.
function AlphabetApp:readPicture(path)
    local WordRead = require("apps/kos/wordread")
    local RenderImage = require("ui/renderimage")
    local ok, bb = pcall(RenderImage.renderImageFile, RenderImage, path)
    if not ok or not bb then self:say(_("This picture can't be opened.")) return end
    local w, h = bb:getWidth(), bb:getHeight()
    local k = math.min(1, 1000 / math.max(w, h)) -- more tells nothing new and takes longer
    if k < 1 then
        w, h = math.max(1, math.floor(w * k)), math.max(1, math.floor(h * k))
        bb = RenderImage:scaleBlitBuffer(bb, w, h, true)
    end
    local grey = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    grey:fill(Blitbuffer.COLOR_WHITE) -- what is transparent is paper
    if bb:getType() == Blitbuffer.TYPE_BBRGB32 or bb:getType() == Blitbuffer.TYPE_BB8A then grey:alphablitFrom(bb, 0, 0, 0, 0, w, h)
    else grey:blitFrom(bb, 0, 0, 0, 0, w, h) end
    bb:free()

    local found, state, win = {}, _("Looking for characters…"), nil
    local open = true
    local task = coroutine.create(function()
        local page = WordRead.page(WordIcons.words(), w, h, WordRead.ink(w, h, function(x, y) return grey:getPixel(x, y).a end), function(done, all)
            state = T(_("Reading %1 of %2"), done, all)
            coroutine.yield()
        end)
        local known = 0
        for _i, hit in ipairs(page) do known = known + (hit.word and 1 or 0) end
        found = page
        state = #page == 0 and _("No line was found in this picture.") or T(_("%1 of %2 characters read."), known, #page)
    end)
    local function go()
        if not open then return end
        local fine, why = coroutine.resume(task)
        if not fine then state = tostring(why) end
        win:refresh()
        if coroutine.status(task) ~= "dead" then UIManager:scheduleIn(0.01, go) end
    end
    win = AppWindow:open{ title = _("Read a picture"), on_close = function() open = false UIManager:unschedule(go) grey:free() end, build = function(window, width, height)
        local group = VerticalGroup:new{ align = "left" }
        local text = WordRead.text(found)
        local bar = ButtonTable:new{ width = width, show_parent = window, buttons = { {
            { text = _("Copy"), enabled = text ~= "", callback = function()
                require("device").input.setClipboardText(text)
                self:say(_("Copied."), 1)
            end },
            { text = _("Another picture…"), callback = function() window:close() self:choosePicture() end },
        } } }
        local words = TextBoxWidget:new{ face = Font:getFace("cfont", 20), width = width, text = text ~= "" and text or " " }
        local note = TextBoxWidget:new{ face = Font:getFace("infont", 14), width = width, text = state .. "\n"
            .. _("It reads only words whose character is in your list, each as one line that touches no other. Anything else is shown as ?.") }
        local rest = height - bar:getSize().h - words:getSize().h - note:getSize().h
        local fit = math.min(width / w, math.max(Screen:scaleBySize(80), rest) / h, 1)
        table.insert(group, require("ui/widget/imagewidget"):new{ image = grey, image_disposable = false,
            width = math.max(1, math.floor(w * fit)), height = math.max(1, math.floor(h * fit)) })
        table.insert(group, words)
        table.insert(group, note)
        table.insert(group, bar)
        return group
    end }
    UIManager:scheduleIn(0.1, go)
end

function AlphabetApp:drawWord(word, done) -- luacheck: ignore 212
    local win
    win = AppWindow:open{ title = T(_("Draw “%1”"), word), build = function(w, width, height)
        return Pad:new{ width = width, height = height, row = {}, show_parent = w, on_stroke = function(ink)
            local r = WordIcons.words():drawn(word, ink)
            if r then w:close() done(r) end
        end }
    end }
    return win
end

function AlphabetApp:useAsIcon(record) -- luacheck: ignore 212
    local items, menu = {}, nil
    for _i, app in ipairs(require("apps/kos/appregistry"):getApps()) do
        items[#items + 1] = { text = app.title, callback = function()
            WordIcons.useFor(record, app)
            UIManager:close(menu)
        end }
    end
    menu = require("ui/widget/menu"):new{ title = T(_("“%1” becomes the icon of"), record.word), item_table = items,
        covers_fullscreen = true, is_borderless = true }
    UIManager:show(menu)
end


---------------------------------------------------------------- the window

function AlphabetApp:launchApp()
    local A = self:alphabet()
    local row = {}
    local enrol = nil -- { samples = {} } while a new character is being drawn
    local status = _("Draw a character. Not one yet? Tap New character and draw it three times.")
    local win

    local function onStroke(ink)
        if enrol then
            enrol.samples[#enrol.samples + 1] = ink
            if #enrol.samples < 3 then
                status = T(_("New character: drawing %1 of 3. Draw the same shape again."), #enrol.samples + 1)
                win:refresh()
                return
            end
            local glyph, why = A:check(enrol.samples)
            local samples = enrol.samples
            enrol = nil
            if not glyph then
                status = why
                win:refresh()
                return
            end
            self:askMeaning(_("What does this character mean?"), function(meaning)
                local r, err = A:enroll(samples, meaning)
                status = r and T(_("Character %1 = %2"), r.id, meaningText(r)) or err
                win:refresh()
            end)
            return
        end
        local g = MC.normalize(ink)
        local hit = A:recognize(g)
        row[#row + 1] = hit and A:item(hit.id) or { id = nil, glyph = g, meaning = {}, expr = "?" }
        status = hit and T(_("%1 → %2"), hit.id, meaningText(hit)) or _("? not in your alphabet yet (Name it).")
        win:refresh()
    end

    local function build(w, width, height)
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width, text = status })
        local head_h = group[1]:getSize().h
        local names = {}
        for i, it in ipairs(row) do names[i] = it.id and it.meaning[1] and meaningText(it) or it.id and tostring(it.id) or "?" end
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width,
            text = #row > 0 and table.concat(names, "  ") or " " })
        table.insert(group, ButtonTable:new{ width = width, show_parent = w, buttons = {
            {
                { text = _("Run"), enabled = #row > 0, callback = function()
                    local out, err = A:run(row)
                    if not out then status = err else
                        row = out
                        local exprs = {}
                        for i, it in ipairs(out) do exprs[i] = (it.id and tostring(it.id) or "?") .. " = " .. (it.expr or "") end
                        status = T(_("Result (a row again): %1"), table.concat(exprs, ", "))
                    end
                    win:refresh()
                end },
                { text = _("Send"), enabled = #row > 0, callback = function() self:send(row) end },
                { text = _("Undo"), enabled = #row > 0, callback = function() table.remove(row) win:refresh() end },
                { text = _("Clear"), enabled = #row > 0, callback = function() row = {} win:refresh() end },
            },
            {
                { text = enrol and _("Cancel new") or _("New character"), callback = function()
                    if enrol then enrol = nil; status = _("Cancelled.") else
                        enrol = { samples = {} }
                        status = _("New character: drawing 1 of 3.")
                    end
                    win:refresh()
                end },
                { text = _("Name the last ?"), enabled = #row > 0 and row[#row].id == nil, callback = function()
                    local it = row[#row]
                    self:askMeaning(_("What does this character mean?"), function(meaning)
                        local r = A:name(it.glyph, meaning)
                        row[#row] = A:item(r.id)
                        status = T(_("Character %1 = %2"), r.id, meaningText(r))
                        win:refresh()
                    end)
                end },
                { text = _("My characters"), callback = function() self:showCharacters() end },
            },
        } })
        -- the room to draw in is what the lines and buttons leave
        local rest = head_h + group[2]:getSize().h + group[3]:getSize().h
        table.insert(group, 2, Pad:new{ width = width, height = math.max(120, height - rest), row = row, on_stroke = onStroke, show_parent = w })
        return group
    end
    win = AppWindow:open{ title = _("Alphabet"), build = build }
end

return AlphabetApp
