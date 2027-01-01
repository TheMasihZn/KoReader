-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Shows a .md file as a page, the way IntelliJ previews it: headings, tables, coloured code, links, and texts in a fire (```animation).
A long piece of code is one line until it is tapped. Only what is on the screen is drawn, so long pages open at once.

    DocPage.open(path, subtitle)     a window; a link to another .md opens in the same one
Links: other.md, other.md#heading, #heading, app:<id> (a program of UniOS), https://…
The picture is Markdown.blocks (apps/kos/markdown.lua), the fire AnimatedText (apps/kos/animatedtext.lua).
]]
local AnimatedText = require("apps/kos/animatedtext")
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HtmlBoxWidget = require("ui/widget/htmlboxwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Markdown = require("apps/kos/markdown")
local Grid = require("apps/kos/ui/grid")
local Quantum = require("apps/kos/ui/quantum")
local SeekBar = require("apps/kos/ui/seekbar")
local Style = require("apps/kos/winstyle")
local Seen = require("apps/kos/ui/seen")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

local DocPage = {}

local FOLD = 24       -- lines of code that are shown without a tap
local PIECE = 60      -- lines of code in one block
local COPY = 300000   -- bytes; Android refuses a much longer clipboard

local function hex(rgb)
    rgb = Style.trueRGB(rgb)
    return ("#%02x%02x%02x"):format(rgb[1], rgb[2], rgb[3])
end

local function css()
    local dark, c = Style.dark(), Style.palette(Style.dark())
    local seen = { accent = c.accent, stroke = c.stroke,
        ground = c.button, keyword = dark and { 207, 142, 109 } or { 0, 51, 179 }, string = dark and { 106, 171, 115 } or { 6, 125, 23 },
        comment = dark and { 150, 155, 165 } or { 140, 140, 140 }, number = dark and { 42, 172, 184 } or { 23, 80, 235 } } -- IntelliJ's own
    return Markdown.css(function(name)
        if name == "text" then return "#000000" end -- turned round at night, like all text
        return hex(seen[name] or c[name] or c.text)
    end)
end

---------------------------------------------------------------- the page

local View = InputContainer:extend{ width = 0, height = 0, page = nil }

function View:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local range = function() return self.dimen end
    for name, ges in pairs{ DocTap = "tap", DocPan = "pan", DocPanRelease = "pan_release", DocSwipe = "swipe" } do
        self.ges_events[name] = { GestureRange:new{ ges = ges, range = range } }
    end
    self.pad = Quantum.scale(14)
    self.inner = math.max(1, math.min(self.width - 2 * self.pad, Quantum.scale(900))) -- a line that is still easy to read
    self.left = math.floor((self.width - self.inner) / 2)
    self.css, self.size = css(), Font:getFace("cfont", 16).size
    self.row = Quantum.rows(1)
    self:layout()
end

function View:getSize() return self.dimen end

function View:box(block)
    if block.box then return block.box end
    local html = block.html or "<pre>" .. table.concat(block.lines, "\n") .. "</pre>"
    local box = HtmlBoxWidget:new{ dimen = Geom:new{ x = 0, y = 0, w = self.inner, h = 200000 } }
    box:setContent(html, self.css, self.size, false, false, self.page.folder)
    block.h = box:getSinglePageHeight() or 0
    if block.h == 0 and html:find("%S") then block.h = self.row end
    box.dimen.h = math.max(1, block.h)
    block.box = box
    return box
end

--- What stands where. A block of code is one row, or, when it is open, a row and its pieces.
function View:layout()
    self:free()
    local list = {}
    for _i, b in ipairs(self.page.blocks) do
        if b.code then
            local long = #b.code > FOLD
            if long then list[#list + 1] = { fold = b, h = self.row } end
            if not long or b.open then
                for i = 1, #b.code, PIECE do
                    list[#list + 1] = { lines = { unpack(b.code, i, math.min(#b.code, i + PIECE - 1)) } }
                end
            end
        elseif b.animation then
            b.made = b.made or AnimatedText.new(DocPage.options(b, self.page.folder)) or false
            if b.made then list[#list + 1] = { animation = b.made, h = b.made:height(self.inner) } end
        else
            list[#list + 1] = { html = b.html, anchor = b.anchor }
        end
    end
    local y, gap = self.pad, Quantum.scale(6)
    for i, b in ipairs(list) do
        if not b.h then
            self:box(b)
            b.box:free() -- its height is known now; it is made again when it is seen
            b.box = nil
        end
        b.y = y
        y = y + b.h + ((b.lines and list[i + 1] and list[i + 1].lines or b.fold and b.fold.open) and 0 or gap)
    end
    self.list, self.total = list, y + self.pad
    self:to(self.page.at)
end

function View:to(at)
    self.page.at = math.max(0, math.min(math.max(0, self.total - self.height), math.floor(at + 0.5)))
end

function View:scroll(at)
    local before = self.page.at
    self:to(at)
    if self.page.at ~= before then UIManager:setDirty(self.page.window, "ui", self.dimen) end
end

function View:anchor(name)
    for _i, b in ipairs(self.list) do if b.anchor == name then return b.y - self.pad end end
end

function View:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self.page.view = self -- a window may build twice and show the first
    bb:paintRect(x, y, self.width, self.height, Blitbuffer.COLOR_WHITE)
    local at, low = self.page.at, self.page.at + self.height
    self.moving = false
    for _i, b in ipairs(self.list) do
        if b.y + b.h <= at or b.y >= low then
            if b.box then b.box:free() b.box = nil end
            if b.animation then b.animation:free() end
        else
            local top = math.max(0, at - b.y)
            local h = math.min(b.h - top, low - b.y - top)
            local bx, by = x + self.left, y + b.y + top - at
            if b.fold then self:fold(bb, b, bx, by, top, h)
            elseif b.animation then
                self.moving = true
                if top == 0 and h == b.h then b.animation:paint(bb, bx, by, self.inner, b.h)
                else -- a part of it: painted aside first
                    local whole = Blitbuffer.new(self.inner, b.h, bb:getType())
                    whole:fill(Blitbuffer.COLOR_WHITE)
                    b.animation:paint(whole, 0, 0, self.inner, b.h)
                    bb:blitFrom(whole, bx, by, 0, top, self.inner, h)
                    whole:free()
                end
            else
                local box = self:box(b)
                box:_render()
                bb:blitFrom(box.bb, bx, by, 0, top, self.inner, h)
            end
        end
    end
end

function View:fold(bb, b, x, y, top, h)
    local TextWidget = require("ui/widget/textwidget")
    local t = TextWidget:new{ face = Font:getFace("cfont", 14), bold = true, max_width = self.inner, fgcolor = Style.color(Style.palette(Style.dark()).accent),
        text = (b.fold.open and "▾ " or "▸ ") .. #b.fold.code .. " " .. _("lines") .. (b.fold.lang ~= "" and " · " .. b.fold.lang or "") }
    if top == 0 and h == b.h then t:paintTo(bb, x, y + math.floor((b.h - t:getSize().h) / 2)) end
    t:free()
end

function View:at(pos)
    local y = pos.y - self.dimen.y + self.page.at
    for _i, b in ipairs(self.list) do
        if y >= b.y and y < b.y + b.h then return b, pos.x - self.dimen.x - self.left, y - b.y end
    end
end

function View:onDocTap(_arg, ges)
    local b, x, y = self:at(ges.pos)
    if not b then return true end
    if b.fold then
        b.fold.open = not b.fold.open
        self:layout()
        UIManager:setDirty(self.page.window, "ui", self.dimen)
    elseif b.html then
        local ok, link = pcall(HtmlBoxWidget.getLinkByPosition, self:box(b), { x = x, y = y })
        if ok and link and link.uri then self.page:follow(link.uri) end
    end
    return true
end

function View:onDocPan(_arg, ges)
    self.from = self.from or self.page.at
    self:scroll(self.from - ges.relative.y)
    return true
end

function View:onDocPanRelease() self.from = nil return true end

function View:onDocSwipe(_arg, ges)
    local from = self.from
    self.from = nil
    if ges.direction == "north" or ges.direction == "south" then
        local d = ges.distance * (ges.direction == "north" and 1 or -1)
        self:scroll((from or self.page.at) + math.max(math.abs(d), self.height * 0.6) * (d > 0 and 1 or -1))
        return true
    end
    return false
end

function View:free()
    for _i, b in ipairs(self.list or {}) do
        if b.box then b.box:free() b.box = nil end
        if b.animation then b.animation:free() end
    end
end
View.onCloseWidget = View.free

---------------------------------------------------------------- the window

--- What an ```animation block asks for. formula = fire, or the name of a file in <Q>/formulas or beside the page.
function DocPage.options(block, folder)
    local o = block.options
    local function number(key, low, high, default) return math.max(low, math.min(high, math.floor(tonumber(o[key]) or default))) end
    local out = { text = block.animation, heat = number("heat", 1, 9, 5), n = number("n", 8, 48, 32), outline = number("outline", 1, 20, 3) }
    if o.formula and o.formula ~= "fire" and not o.formula:find("/", 1, true) then
        for _i, dir in ipairs{ folder, require("apps/kos/qfractal").here() .. "/formulas" } do
            local text = util.readFromFile(dir .. "/" .. o.formula .. ".formulas", "rb")
            local f = text and require("apps/kos/formulafield").read(text)
            if f then
                out.formula = f
                local ok = pcall(require("apps/kos/animator").fire, out.n, out.heat, f)
                if ok then break end
                out.formula = nil
            end
        end
    end
    return out
end

local Page = {}
Page.__index = Page

function Page:read(path)
    local text = util.readFromFile(path, "rb")
    if not text then return false end
    self.path, self.folder, self.text = path, path:match("^(.*)/") or ".", text
    self.blocks, self.at, self.title = Markdown.blocks(text), 0, path:match("[^/]*$")
    for _i, b in ipairs(self.blocks) do if b.level == 1 then self.title = b.title:gsub("[`*]", "") break end end
    return true
end

function Page:show()
    local bar = self.window.title_bar
    self.window.title = self.title
    if bar and bar.setTitle then bar:setTitle(self.title, true) end
    self.window:refresh()
end

function Page:go(path, anchor)
    if path ~= self.path then
        local before = { path = self.path, at = self.at }
        if not self:read(path) then
            return UIManager:show(require("ui/widget/infomessage"):new{ text = _("There is no such page:") .. "\n" .. path })
        end
        self.past[#self.past + 1] = before
        self.subtitle = nil
        self:show()
    elseif anchor then
        self.past[#self.past + 1] = { path = path, at = self.at }
    end
    local y = anchor and self.view:anchor(anchor)
    if y then self.view:scroll(y) end
end

function Page:back()
    local before = table.remove(self.past)
    if not before then return end
    if before.path == self.path then return self.view:scroll(before.at) end
    if self:read(before.path) then self.at = before.at self:show() end
end

function Page:follow(uri)
    local app = uri:match("^app:(.+)$")
    if app then return Style.open(require("apps/kos/appregistry").app(app) or { id = app }) end
    if uri:find("^%a[%w+.-]*:") then
        local Device = require("device")
        if uri:find("^https?:") and Device:canOpenLink() then return Device:openLink(uri) end
        return UIManager:show(require("ui/widget/infomessage"):new{ text = uri })
    end
    uri = util.urlDecode(uri)
    local file, anchor = uri:match("^([^#]*)#?(.*)$")
    file = file:gsub("^%./", "")
    local path = file == "" and self.path or file:sub(1, 1) == "/" and file or self.folder .. "/" .. file
    if anchor == "" then anchor = nil end
    if path:find("%.md$") or path == self.path then return self:go(path, anchor) end
    local ui = package.loaded["apps/reader/readerui"] and require("apps/reader/readerui").instance or require("apps/filemanager/filemanager").instance
    if ui then require("apps/filemanager/filemanagerutil").openFile(ui, path) end
end

function Page:copy()
    local InfoMessage = require("ui/widget/infomessage")
    if #self.text > COPY then
        return UIManager:show(InfoMessage:new{ text = _("This page is too long for the clipboard. Give the AI the file itself:") .. "\n" .. self.path })
    end
    require("device").input.setClipboardText(self.text)
    UIManager:show(require("ui/widget/notification"):new{ text = _("The whole page is copied, with its source code.") })
end

function Page:openWith()
    local OpenFile, rows = require("apps/kos/openfile"), {}
    for _i, how in ipairs{ "ide", "text", "android" } do
        local c = OpenFile.choice(how, self.path)
        if c then rows[#rows + 1] = { text = c.title, callback = c.open } end
    end
    rows[#rows + 1] = { text = _("Show this page when UniOS starts"), callback = function() G_reader_settings:saveSetting("kos_docs_start", self.path) end }
    rows[#rows + 1] = { text = _("Start without a page"), callback = function() G_reader_settings:saveSetting("kos_docs_start", false) end }
    require("apps/kos/contextmenu").show{ title = self.path, items = rows }
end

--- The fire has 24 frames a second and is seen as often as the screen shows pictures (apps/kos/ui/pictures.lua).
function Page:tick()
    if self.closed then return end
    local w = self.window
    -- only what is seen burns
    if not Seen.now(w) then
        self.clock:stand()
        return Seen.wait(w, self.again)
    end
    if not (self.view and self.view.moving) then
        self.clock:stand()
        return UIManager:scheduleIn(0.5, self.again)
    end
    local n, part = self.clock:next()
    for _i, b in ipairs(self.view.list) do if b.animation and b.animation.picture then
        for _k = 1, n do b.animation:step() end
        b.animation:between(part)
        local d, top = self.view.dimen, b.y - self.at
        UIManager:setDirty(w, "ui", Geom:new{ x = d.x, y = d.y + math.max(0, top), w = d.w, h = math.max(1, math.min(d.h, top + b.h) - math.max(0, top)) })
    end end
    self.clock:computed(n)
    UIManager:scheduleIn(0, self.painted) -- after the painting
end

function DocPage.open(path, subtitle)
    local page = setmetatable({ past = {}, subtitle = subtitle }, Page)
    if not page:read(path) then
        return UIManager:show(require("ui/widget/infomessage"):new{ text = _("There is no such page:") .. "\n" .. path })
    end
    page.clock = require("apps/kos/ui/pictures").clock{ frames = 24, between = true }
    page.again = function() page:tick() end
    page.painted = function() UIManager:scheduleIn(page.clock:painted(), page.again) end
    page.window = require("apps/kos/appwindow"):open{
        title = page.title, subtitle = subtitle, edge = true,
        build = function(win, width, height)
            page.window = win
            local inset = Grid.inset() -- the row begins where the text does
            local buttons = require("ui/widget/buttontable"):new{ width = math.max(1, width - 2 * inset), show_parent = win, buttons = {{
                { text = _("Back"), means = "back", enabled_func = function() return #page.past > 0 end, callback = function() page:back() end },
                { text = _("Pages"), means = "contents", callback = function() page:go(require("apps/kos/docs").folder() .. "/README.md") end },
                { text = _("Copy"), means = "copy", callback = function() page:copy() end },
                { text = _("Open"), means = "open", callback = function() page:openWith() end },
            }} }
            local line = Quantum.scale(20)
            local view
            local ok, err = pcall(function() view = View:new{ width = width, height = math.max(1, height - buttons:getSize().h - line), page = page } end)
            if not ok then logger.warn("DocPage", err) error(err) end
            page.view = view
            local seek = SeekBar.forText{ width = width, height = line, show_parent = win, enable = true, scroll = function(ratio)
                view:scroll(ratio * view.total - view.height / 2)
            end }
            local paint = seek.paintTo
            function seek:paintTo(bb, x, y)
                self:set(page.at / view.total, (page.at + view.height) / view.total)
                paint(self, bb, x, y)
            end
            return require("ui/widget/verticalgroup"):new{ align = "left", grid = false, view, seek, -- the page takes what is left: no row more than there is room
                require("ui/widget/horizontalgroup"):new{ require("ui/widget/horizontalspan"):new{ width = inset }, buttons } }
        end,
        on_close = function()
            page.closed = true
            UIManager:unschedule(page.again)
            Seen.forget(page.again)
            UIManager:unschedule(page.painted)
            if page.view then page.view:free() end
        end,
    }
    UIManager:scheduleIn(0.05, page.again)
    return page
end

return DocPage
