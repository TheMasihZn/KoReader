--[[--
Alphabet app: draw with your own alphabet (apps/kos/magiccharset.lua).

Write: draw one stroke at a time; each is recognised and added to the row. A shape that is not a character
yet shows as "?" (hold the row to name it). Run evaluates the row as a program (postfix: operators after
their characters); Send gives its meaning to the computer: "cmd:…" lines go through the Home input line
(open apps, search, bots, when), plain text is put together and sent the same way.
New character: draw the same shape three times, then type what it means.
File: <home>/kosMagic/magic.jsonl, the same format as the magicCharset repo (Python reads it too).
]]
local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local Home = require("apps/kos/home")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local MC = require("apps/kos/magiccharset")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local AlphabetApp = WidgetContainer:extend{ name = "kosAlphabet", is_doc_only = false }

local function path()
    local d = Home.get() .. "/kosMagic"
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    return d .. "/magic.jsonl"
end

local function device()
    local ok, Device = pcall(require, "device")
    return ok and tostring(Device.model or "device") or "device"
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
        -- KOReader reports a fast stroke as a swipe, without its path: kept as a straight line
        -- from where it started, in its direction. Draw a little slower for curves.
        PadSwipe = { GestureRange:new{ ges = "swipe", range = range } },
    }
    self.ink = nil
end

function Pad:getSize() return self.dimen end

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

function AlphabetApp:alphabet()
    if not self.A then self.A = MC.Alphabet.new(path(), { device = device() }) end
    return self.A
end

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
    if #cmds == 0 then self:say(_("This row has no meaning to send yet.")) end
end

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
                status = r and T(_("Character %1 = %2"), r.id, table.concat(r.meaning, "; ")) or err
                win:refresh()
            end)
            return
        end
        local g = MC.normalize(ink)
        local hit = A:recognize(g)
        row[#row + 1] = hit and A:item(hit.id) or { id = nil, glyph = g, meaning = {}, expr = "?" }
        status = hit and T(_("%1 → %2"), hit.id, table.concat(hit.meaning, "; ")) or _("? not in your alphabet yet (Name it).")
        win:refresh()
    end

    local function build(w, width, height)
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width, text = status })
        local pad_h = math.max(120, height - 260)
        table.insert(group, Pad:new{ width = width, height = pad_h, row = row, on_stroke = onStroke, show_parent = w })
        local names = {}
        for i, it in ipairs(row) do names[i] = it.id and (it.meaning[1] or tostring(it.id)) or "?" end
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
                        status = T(_("Character %1 = %2"), r.id, table.concat(r.meaning, "; "))
                        win:refresh()
                    end)
                end },
                { text = _("My alphabet"), callback = function()
                    local lines = {}
                    for _i, r in ipairs(A:list()) do
                        lines[#lines + 1] = string.format("%d   %s   (tolerance %.2f)", r.id, table.concat(r.meaning, "; "), r.tolerance)
                    end
                    if #lines == 0 then lines[1] = _("No characters yet.") end
                    lines[#lines + 1] = ""
                    lines[#lines + 1] = _("Operators: op:reverse op:mirror op:flip op:turn op:join op:blend. A row runs in postfix order: the characters, then the operator.")
                    lines[#lines + 1] = T(_("File: %1"), path())
                    UIManager:show(require("ui/widget/textviewer"):new{ title = _("My alphabet"), text = table.concat(lines, "\n") })
                end },
            },
        } })
        return group
    end
    win = AppWindow:open{ title = _("Alphabet"), build = build }
end

return AlphabetApp
