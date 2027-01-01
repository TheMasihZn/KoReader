-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The touchpad with the person's own keys in the free middle of the split keyboard
(masih 2026-12-23: the custom keys of IntelliJ's touchpad belong there, so that the
keyboards and the touchpads become one).

    finger moves       the text cursor, one place for each 12 dp, one direction at a time
    tap, tap and drag  selects from where the cursor was
    a key              copy, cut, paste, select all, undo the last deletion, cursor keys, own text …

The keys are the ones of IntelliJ's touchpad, in the same text format (function touchLayout): both
read settings/touchpad.keys in KOReader's folder; without it, the default keys. Keys that
mean nothing in a text field here (Run, Ctrl+S …) are left out. Nothing is painted between the
keys, so what is under the keyboard stays visible.

VirtualKeyboard owns the place and the touches: setGapWidget (ui/widget/virtualkeyboard.lua).
Setting keyboard_gap_pad = false turns it off. The functions marked pure carry no device code
(tools/corridor/gappad_test.lua, function gapPad).
]]

local GapPad = {
    STEP = 12,          -- dp of finger for one place of the cursor
    KEY_W = 48, KEY_H = 40, KEY_GAP = 4, -- dp, whole steps of the quantum (12, 10 and 1)
    KEYS_SHARE = 0.55,  -- the keys take at most this much of the height, the finger needs the rest
    MIN_W = 120, MIN_H = 120, -- dp; a smaller middle stays empty
    DRAG_S = 0.5,       -- a drag that starts this soon after a tap selects
    DEFAULT = "[buttons]\nUndo = keys:ctrl+z\nCopy = keys:ctrl+c\nPaste = keys:ctrl+v\n⌨ = app:keyboard\n",
}

---------------------------------------------------------------- pure

--- pure: the lines under [buttons] as { label, action, icon }; nil when a line can't be read.
function GapPad.parse(text)
    local items, part = {}, nil
    for raw in (text .. "\n"):gmatch("(.-)\r?\n") do
        local line = raw:match("^%s*(.-)%s*$")
        if line == "[strip]" or line == "[buttons]" then
            part = line
        elseif line ~= "" then
            local label, action = line:match("^(.-) = (.*)$")
            if not part or not label or label == "" then return nil end
            local icon
            while true do -- places and icon stand at the end, in any order
                local cut, name = action:match("^(.*) #icon:(%S+)$")
                if cut then
                    action, icon = cut, name
                else
                    cut = action:match("^(.*) @wide [%d.]+,[%d.]+$") or action:match("^(.*) @side [%d.]+,[%d.]+$")
                    if not cut then break end
                    action = cut
                end
            end
            if not action:find(":", 1, true) then return nil end
            if part == "[buttons]" then
                items[#items + 1] = { label = label:match("^%s*(.-)%s*$"), action = action:match("^%s*(.-)%s*$"), icon = icon }
            end
        end
    end
    return items
end

local ALIAS = { control = "ctrl", ctl = "ctrl", ["return"] = "enter", bksp = "backspace", delete = "del", escape = "esc",
    pageup = "pgup", pagedown = "pgdn" }
-- chord -> what it does to the text field
local CHORDS = {
    ["ctrl+a"] = "all", ["ctrl+c"] = "copy", ["ctrl+x"] = "cut", ["ctrl+v"] = "paste", ["ctrl+z"] = "undo",
    left = "left", right = "right", up = "up", down = "down", home = "home", ["end"] = "end",
    ["shift+left"] = "select left", ["shift+right"] = "select right", ["shift+up"] = "select up",
    ["shift+down"] = "select down", ["shift+home"] = "select home", ["shift+end"] = "select end",
    ["ctrl+left"] = "wordleft", ["ctrl+right"] = "wordright", ["ctrl+home"] = "top", ["ctrl+end"] = "bottom",
    pgup = "pageup", pgdn = "pagedown", backspace = "backspace", del = "del", ["ctrl+backspace"] = "delword",
    enter = "type \n", tab = "type     ", space = "type  ", plus = "type +", esc = "hide",
}

--- pure: what a key does here, as a list of steps ("copy", "select left", "type سلام" …), or nil
-- when the action means nothing in a text field of UniOS.
function GapPad.steps(action)
    local kind, value = action:match("^%s*(.-):(.*)$")
    if not kind then return nil end
    kind = kind:lower()
    if kind == "text" then return value ~= "" and { "type " .. value } or nil end
    value = value:match("^%s*(.-)%s*$")
    if kind == "app" then return value:lower() == "keyboard" and { "hide" } or nil end
    if kind ~= "keys" then return nil end
    local steps = {}
    for chord in value:gmatch("%S+") do
        local names = {}
        for name in chord:lower():gmatch("[^+]+") do names[#names + 1] = ALIAS[name] or name end
        local step = CHORDS[table.concat(names, "+")]
        if not step then
            -- one character, typed as it is written
            local _, letters = chord:gsub("[^\128-\191]", "")
            if letters ~= 1 or chord == "+" then return nil end
            step = "type " .. chord
        end
        steps[#steps + 1] = step
    end
    return #steps > 0 and steps or nil
end

--- pure: rectangles for the first keys that fit, in rows from the top, each row centred.
function GapPad.place(n, w, h, dp)
    local kw, kh, gap = GapPad.KEY_W * dp, GapPad.KEY_H * dp, GapPad.KEY_GAP * dp
    local per_row = math.max(1, math.floor((w - gap) / (kw + gap)))
    local rows = math.floor((h * GapPad.KEYS_SHARE - gap) / (kh + gap))
    n = math.min(n, per_row * math.max(0, rows))
    local rects = {}
    for i = 0, n - 1 do
        local row = math.floor(i / per_row)
        local in_row = math.min(per_row, n - row * per_row)
        local left = (w - in_row * kw - (in_row - 1) * gap) / 2
        rects[#rects + 1] = { x = math.floor(left + (i % per_row) * (kw + gap)), y = math.floor(gap + row * (kh + gap)),
            w = math.floor(kw), h = math.floor(kh) }
    end
    return rects
end

--- pure: whole cursor steps in the way (x, y) travelled so far, one direction at a time.
-- @return "left"|"right"|"up"|"down" or nil, how many, the way that is left (x, y)
function GapPad.walk(x, y, step)
    if math.abs(x) >= math.abs(y) then
        local n = math.floor(math.abs(x) / step)
        if n == 0 then return nil, 0, x, y end
        return x < 0 and "left" or "right", n, x < 0 and x + n * step or x - n * step, 0
    end
    local n = math.floor(math.abs(y) / step)
    if n == 0 then return nil, 0, x, y end
    return y < 0 and "up" or "down", n, 0, y < 0 and y + n * step or y - n * step
end

local ICONS = { all = "all", copy = "copy", cut = "cut", paste = "paste", undo = "undo", hide = "keyboard" }

--- pure: name of the key's icon, or nil for its label.
function GapPad.iconOf(item, steps)
    if item.icon == "none" then return nil end
    return item.icon or (#steps == 1 and ICONS[steps[1]]) or nil
end

---------------------------------------------------------------- settings

function GapPad.enabled() return G_reader_settings:nilOrTrue("keyboard_gap_pad") end

function GapPad.file() return require("datastorage"):getSettingsDir() .. "/touchpad.keys" end

--- The keys that mean something here: { label, steps, icon }.
function GapPad.keys()
    local text
    local f = io.open(GapPad.file(), "rb")
    if f then text = f:read("*a") f:close() end
    local items = text and GapPad.parse(text) or GapPad.parse(GapPad.DEFAULT)
    local keys = {}
    for _, item in ipairs(items) do
        local steps = GapPad.steps(item.action)
        if steps then keys[#keys + 1] = { label = item.label, steps = steps, icon = GapPad.iconOf(item, steps) } end
    end
    return keys
end

---------------------------------------------------------------- the text field

local Field = {}
Field.__index = Field

local function clipboard() return require("device").input end

--- The selection (first, last character), or nil. It ends as soon as the text or the field changes.
function Field:selection()
    local box = self.box
    if not self.anchor or self.anchor_text ~= box.text or self.anchor == box.charpos then return nil end
    return math.min(self.anchor, box.charpos), math.max(self.anchor, box.charpos) - 1
end

function Field:startSelection()
    if self.anchor and self.anchor_text == self.box.text then return end
    self.anchor, self.anchor_text = self.box.charpos, self.box.text
end

function Field:clearSelection()
    if not self.anchor then return end
    self.anchor = nil
    self:showSelection()
end

--- Marks the selected characters in the field, as a long press would.
function Field:showSelection()
    local view = self.box.text_widget
    view = view and view.text_widget or view
    if not (view and view.vertical_string_list) then return end
    local first, last = self:selection()
    local rects
    if first then
        local top = view.virtual_line_num
        local bottom = math.min(#view.vertical_string_list, top + view.lines_per_page - 1)
        local get = view.use_xtext and view.getXtextHighlightRects or view.getNonXtextHighlightRects
        rects = get(view, first, last, top, bottom)
    end
    if not rects and not view.highlight_rects then return end
    view.highlight_text_selection = true
    view.highlight_rects = rects
    view:_updateLayout(false)
    require("ui/uimanager"):setDirty(self.box.parent or "all", "ui")
end

function Field:hidden() return self.box.text_type == "password" end

function Field:copy()
    if self:hidden() then return false end
    local box = self.box
    local first, last = self:selection()
    if not first then first, last = box:getStringPos() end -- the line, like IntelliJ
    if last < first then return false end
    clipboard().setClipboardText(table.concat(box.charlist, "", first, last))
    return first, last
end

function Field:deleteSelection()
    local first, last = self:selection()
    if not first then return false end
    self.anchor = nil
    self.box:delSelection(first, last)
    return true
end

--- The start of the word before the cursor, or the end of the one after it.
function Field:wordEdge(dir)
    local chars, pos = self.box.charlist, self.box.charpos
    local function gap(i) return chars[i]:find("^[%s.,;:!?]$") ~= nil end
    if dir < 0 then
        while pos > 1 and gap(pos - 1) do pos = pos - 1 end
        while pos > 1 and not gap(pos - 1) do pos = pos - 1 end
    else
        while pos <= #chars and gap(pos) do pos = pos + 1 end
        while pos <= #chars and not gap(pos) do pos = pos + 1 end
    end
    return pos
end

local MOVES = {
    left = function(f) f.box:leftChar() end, right = function(f) f.box:rightChar() end,
    up = function(f) f.box:upLine() end, down = function(f) f.box:downLine() end,
    home = function(f) f.box:goToStartOfLine() end, ["end"] = function(f) f.box:goToEndOfLine() end,
    top = function(f) f.box:goToHome() end, bottom = function(f) f.box:goToEnd() end,
    pageup = function(f) f.box:scrollUp() end, pagedown = function(f) f.box:scrollDown() end,
    wordleft = function(f) f.box:moveCursorToCharPos(f:wordEdge(-1)) end,
    wordright = function(f) f.box:moveCursorToCharPos(f:wordEdge(1)) end,
}

--- One step of GapPad.steps, except "hide".
function Field:run(step)
    local box = self.box
    local move = MOVES[step] or MOVES[step:match("^select (.+)$") or ""]
    if move then
        if #box.charlist == 0 then return end
        if MOVES[step] then self:clearSelection() else self:startSelection() end
        move(self)
        if not MOVES[step] then self:showSelection() end
    elseif step == "all" then
        if #box.charlist == 0 then return end
        box:goToEnd()
        self.anchor, self.anchor_text = 1, box.text
        self:showSelection()
    elseif step == "copy" then
        self:copy()
    elseif step == "cut" then
        if box.readonly then return end
        local first, last = self:copy()
        if first then
            self.anchor = nil
            box:delSelection(first, last)
        end
    elseif step == "paste" then
        local text = clipboard().getClipboardText()
        if text and text ~= "" then
            self:deleteSelection()
            box:addChars(text)
        end
    elseif step == "undo" then
        self.anchor = nil
        box:undoLastDeletion()
    elseif step == "backspace" or step == "del" then
        if not self:deleteSelection() then
            if step == "del" then box:delNextChar() else box:delChar() end
        end
    elseif step == "delword" then
        if not self:deleteSelection() then box:delWord(true) end
    else
        local text = step:match("^type (.*)$")
        if text then
            self:deleteSelection()
            box:addChars(text)
        end
    end
end

GapPad.Field = Field

---------------------------------------------------------------- the widget

local Pad

local function padClass()
    if Pad then return Pad end
    local Widget = require("ui/widget/widget")
    local Style = require("apps/kos/winstyle")
    local UIManager = require("ui/uimanager")
    local time = require("ui/time")
    Pad = Widget:extend{ keyboard = nil }

    function Pad:setTarget(inputbox)
        if not self.field or self.field.box ~= inputbox then
            self.field = setmetatable({ box = inputbox }, Field)
        end
    end

    function Pad:setSize(w, h)
        self.w, self.h = w, h
        self.keys, self.rects, self.strip_y = GapPad.keys(), {}, nil
        local dp = Style.dp(100) / 100
        if w >= GapPad.MIN_W * dp and h >= GapPad.MIN_H * dp then
            self.rects = GapPad.place(#self.keys, w, h, Style.size(4) / 4)
            self.on = true
            self.strip_y = h - self:stripH()
            for _, r in ipairs(self.rects) do r.y = r.y + self.strip_y end
        else
            self.on = false
        end
    end

    -- The strip of the keys, as wide as the pad, at its lower edge. Above it the picture under the keyboard is
    -- shown bent, and runs into the gap from above without a break.
    function Pad:stripH()
        local last = self.on and self.rects[#self.rects]
        return last and math.min(self.h, last.y - (self.strip_y or 0) + last.h + Style.size(GapPad.KEY_GAP)) or 0
    end

    --- What the pad hides, for apps/kos/lensview.lua: what the keyboard covers is bent into the rest, and
    -- touches there reach it. A drag that starts on the strip still moves the text cursor.
    function Pad:covers()
        local d, h = self.dimen, self:stripH()
        local out = d and h > 0 and { { x = d.x, y = d.y + self.strip_y, w = self.w, h = h } } or {}
        if self.above and GapPad.above then out[#out + 1] = self.above end
        return out
    end

    function Pad:paintTo(bb, x, y)
        if not self.on then return end
        local p = Style.painter(bb, x, y)
        if not self.keyboard.glass and require("apps/kos/lensview").active() then -- else two pictures would mix between the keys
            bb:paintRect(x, y + (self.strip_y or 0), self.w, self:stripH(), require("ffi/blitbuffer").COLOR_WHITE)
        end
        self.above = nil
        if GapPad.above then -- something else shares the room (the small picture of the endless table): { paint(bb, x, y, w, h) -> its place, touch(ges) }
            self.above = GapPad.above:paint(bb, x, y, self.w, self.strip_y - Style.size(GapPad.KEY_GAP))
        end
        local radius, icon = Style.size(8), Style.dp(20)
        for i, r in ipairs(self.rects) do
            local key = self.keys[i]
            if i == self.pressed then p:card(r.x, r.y, r.w, r.h, radius, p.c.pressed) end -- flat otherwise
            local file = key.icon and "resources/icons/mdlight/kos.key." .. key.icon .. ".svg"
            if file and require("libs/libkoreader-lfs").attributes(file, "mode") == "file" then
                Style.paintIcon(bb, file, x + r.x + math.floor((r.w - icon) / 2), y + r.y + math.floor((r.h - icon) / 2), icon)
            else
                p:text(key.label, r.x + Style.dp(2), r.y, r.w - Style.dp(4), p.c.text, { size = 13, align = "center", middle = r.h })
            end
        end
    end

    function Pad:keyAt(pos)
        local x, y = pos.x - self.dimen.x, pos.y - self.dimen.y
        for i, r in ipairs(self.rects) do
            if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then return i end
        end
    end

    function Pad:press(i)
        self.pressed = i
        UIManager:setDirty(self.keyboard, function() return "ui", self.dimen end)
        UIManager:scheduleIn(0.12, function()
            if self.pressed ~= i then return end
            self.pressed = nil
            UIManager:setDirty(self.keyboard, function() return "ui", self.dimen end)
        end)
        for _, step in ipairs(self.keys[i].steps) do
            if step == "hide" then self.keyboard:onCloseWithKey() return end
            self.field:run(step)
        end
    end

    function Pad:drag(ges)
        if not self.from then
            self.from = { x = 0, y = 0 }
            self.way_x, self.way_y = 0, 0
            self.selecting = self.tapped ~= nil and time.to_number(time.now() - self.tapped) < GapPad.DRAG_S
            self.tapped = nil
            if self.selecting then self.field.anchor = nil else self.field:clearSelection() end
        end
        local at = ges.relative or { x = 0, y = 0 }
        self.way_x, self.way_y = self.way_x + at.x - self.from.x, self.way_y + at.y - self.from.y
        self.from.x, self.from.y = at.x, at.y
        local dir, n
        dir, n, self.way_x, self.way_y = GapPad.walk(self.way_x, self.way_y, Style.dp(GapPad.STEP))
        if not dir then return end
        local step = self.selecting and "select " .. dir or dir
        for _ = 1, n do self.field:run(step) end
    end

    function Pad:handleEvent(event)
        if event.handler ~= "onGesture" or not self.on or not self.field then return false end
        local ges = event.args[1]
        local kind = ges.ges
        local at, m = ges.start_pos or ges.pos, self.above
        if m and GapPad.above and (self.on_above or at.x >= m.x and at.x < m.x + m.w and at.y >= m.y and at.y < m.y + m.h) then
            self.on_above = kind == "pan" or kind == "hold_pan" or kind == "inward_pan" or kind == "outward_pan" or nil
            return GapPad.above:touch(ges)
        end
        if kind == "pan" then
            self:drag(ges)
        elseif kind == "pan_release" or kind == "swipe" then
            -- a quick movement arrives as pans and ends as a swipe: the pans have moved the cursor
            self.from = nil
        elseif kind == "tap" or kind == "double_tap" then
            self.from = nil
            local i = self:keyAt(ges.pos)
            if i then self:press(i) else self.tapped = time.now() end
        end
        return true -- nothing that starts on the touchpad belongs to the keys around it
    end
    return Pad
end

--- Gives the keyboard its touchpad, or takes it away (the setting, no room, a field without text).
function GapPad.attach(keyboard)
    local on = GapPad.enabled()
    if on and not keyboard.gap_widget then
        keyboard.gap_widget = padClass():new{ keyboard = keyboard, show_parent = keyboard }
        keyboard.gap_widget.is_gap_pad = true
    elseif not on and keyboard.gap_widget and keyboard.gap_widget.is_gap_pad then
        keyboard.gap_widget = nil
    end
end

return GapPad
