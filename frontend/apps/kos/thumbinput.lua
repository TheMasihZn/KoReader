-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The thumb area: the user draws once, around the place the thumb reaches without effort, and from then on everything can be
done there. Asked for by masih, 2026-12-23. In words: functions/thumbInput.function.

    The area is a line drawn around that place, or the arc on which the thumb turns while the hand holds still: its edge is then the last
    line of the page (masih, 2026-12-31, 11:17) and the keys that lie under the thumb stand in it.

    draw a character      it is compared with the user's own characters (apps/kos/magiccharset.lua, app "Alphabet"); the
                          nearest one within its tolerance counts, however fast or large it was drawn. It stands for text,
                          an operation on characters, a line for the start screen, or any action (apps/kos/actions.lua).
    pause and go on       the next character, without lifting the finger
    stay, then push       a pointing stick like the red one of ThinkPad keyboards (apps/kos/pointer.lua)
    knock on the back     a click where the pointer is; twice: a double click. A tap in the area does the same.
    the ring around it    functions like on the bezel of a watch (apps/kos/thumbring.lua)
    tap                   goes to what lies below: the area is nearly transparent

What a touch means is decided in apps/kos/thumbtouch.lua, shapes and places in apps/kos/thumbshape.lua; both are pure.

    ThumbInput.install()         once at start (reader.lua), before DragShape.install()
    ThumbInput.setOn(on), ThumbInput.shown(), ThumbInput.setup()
    ThumbInput.area(w, h)        the area on a screen of that size, as points, or nil
    ThumbInput.capture{ inside = fn(x, y), done = fn(points) }  -> end it   every point of a touch, for drawing pads

Settings: kos_thumb_on, kos_thumb_areas = { last = "904x2316", ["904x2316"] = { w, h, points = "x,y x,y …" } }; the
outline is also written to keyboard_reach_area for the keyboard that lies in the same place (apps/kos/reachkeys.lua).
]]

local Quantum = require("apps/kos/ui/quantum")
local Actions = require("apps/kos/actions")
local MC = require("apps/kos/magiccharset")
local Pointer = require("apps/kos/pointer")
local ThumbRing = require("apps/kos/thumbring")
local ThumbShape = require("apps/kos/thumbshape")
local ThumbTouch = require("apps/kos/thumbtouch")
local _ = require("gettext")
local T = require("ffi/util").template

local ThumbInput = { TICK = 0.016, SAID = 2.5 }

local layer = { name = "ThumbInput", toast = true, invisible = true } -- not a window: UIManager never counts it as one
local plan          -- what is where now, see layout()
local machine, slot_of_touch
local captures = {} -- drawing pads and the first drawing of the area
local setup_mode    -- text shown while the area is drawn, or nil
local row = {}      -- characters drawn while no text field is open
local said          -- { text, glyph }: what the last character was
local highlighted   -- number of the function under the finger
local window        -- the area inside a window: { rect, win }
local alphabet
local kept = {}     -- what is under them: area = { bb, x, y, w, h, screen }, pointer = the same (with the area in it)
local pointer_only  -- nothing but the pointer has moved since the last repaint

local function UI() return require("ui/uimanager") end
local function Dev() return require("device") end
local function Screen() return Dev().screen end
local function dp(n) return Quantum.scale(n) end
local function now() local time = require("ui/time") return time.to_ms(time.monotonic()) end
local function geom(r) return require("ui/geometry"):new{ x = r.x, y = r.y, w = r.w, h = r.h } end

---------------------------------------------------------------- the user's area

local function pack(points)
    local t = {}
    for i, p in ipairs(points) do t[i] = p[1] .. "," .. p[2] end
    return table.concat(t, " ")
end

local function unpackPoints(s)
    local out = {}
    for x, y in tostring(s):gmatch("(-?[%d.]+),(-?[%d.]+)") do out[#out + 1] = { tonumber(x), tonumber(y) } end
    return out
end

function ThumbInput.area(w, h)
    local areas = G_reader_settings:readSetting("kos_thumb_areas")
    local a = areas and (areas[w .. "x" .. h] or areas[areas.last or ""])
    if not a then return nil end
    return ThumbShape.toScreen(unpackPoints(a.points), a, { w = w, h = h })
end

function ThumbInput.saveArea(points, w, h)
    local areas = G_reader_settings:readSetting("kos_thumb_areas") or {}
    areas.last = w .. "x" .. h
    areas[areas.last] = { w = w, h = h, points = pack(points) }
    G_reader_settings:saveSetting("kos_thumb_areas", areas)
    local share = {}
    for i, p in ipairs(points) do
        share[i] = { math.floor(p[1] / w * 1e4 + 0.5) / 1e4, math.floor(p[2] / h * 1e4 + 0.5) / 1e4 }
    end
    G_reader_settings:saveSetting("keyboard_reach_area", { kind = "polygon", points = share })
end

function ThumbInput.isOn() return G_reader_settings:isTrue("kos_thumb_on") end

---------------------------------------------------------------- what is where

-- Is this window in front, so that touches on it are meant for it?
local function inFront(win)
    local stack = UI()._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not w.toast then return w == win or (win.workspace ~= nil and w == win.workspace) end
    end
    return false
end

local function keyboard()
    local K = package.loaded["apps/kos/kbdplace"]
    local k = K and K.get()
    return k and k.visible and k or nil
end

--- Is the area on the screen now?
function ThumbInput.shown()
    if setup_mode or not ThumbInput.isOn() then return false end
    if window then return inFront(window.win) end
    local k = keyboard()
    return not (k and k.mode == "reach") and G_reader_settings:has("kos_thumb_areas")
end

local function face(size) return require("ui/font"):getFace("cfont", size) end
local function textWidget(text, size, bold, max_width)
    return require("ui/widget/textwidget"):new{ text = text, face = face(size), bold = bold, padding = 0, max_width = max_width }
end

local function iconFile(item)
    local lfs = require("libs/libkoreader-lfs")
    local f = item.icon_file and item.icon_file() or item.icon and "resources/icons/mdlight/" .. item.icon .. ".svg"
    return f and lfs.attributes(f, "mode") == "file" and f or nil
end

-- A button is as large as its icon, its text and the space around them, never smaller.
local function measure(item)
    local t = textWidget(item.text, 11, false, dp(96))
    local s = t:getSize()
    t:free()
    item.text_w, item.text_h = s.w, s.h
    item.file = iconFile(item)
    local pad, icon = dp(5), item.file and dp(20) or 0
    item.icon_size = icon
    return { math.max(dp(40), math.max(icon, s.w) + 2 * pad), math.max(dp(36), icon + s.h + 2 * pad) }
end

local function layout()
    local w, h = Screen():getWidth(), Screen():getHeight()
    local k = keyboard()
    local free = h
    if k and k.rect and not window and k.mode ~= "floating" and k.rect.w > w / 2 then free = math.max(dp(160), math.min(h, k.rect.y)) end
    local r = window and window.rect
    local NavBar = require("apps/kos/navbar")
    local bar = NavBar.enabled() and NavBar.height() or 0
    local key = table.concat({ w, h, free, bar, r and table.concat({ r.x, r.y, r.w, r.h }, ",") or "" }, " ")
    if plan and plan.key == key then return plan end
    local shape, room
    if window then
        local own = ThumbInput.area(w, h) or ThumbShape.smooth({ { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } })
        room = r
        local side = math.min(dp(64), math.floor(math.min(r.w, r.h) / 4))
        shape = ThumbShape.into(own, { x = r.x + side, y = r.y + side, w = r.w - 2 * side, h = r.h - 2 * side })
    else
        shape = ThumbInput.area(w, h)
        if free < h then shape = ThumbShape.toScreen(shape, { w = w, h = h }, { w = w, h = free }) end
        -- the buttons never cover the taskbar; the area itself lies where it was drawn
        room = { x = 0, y = 0, w = w, h = math.min(free, h - bar) }
    end
    local b = ThumbShape.bounds(shape)
    local function place(items)
        local sizes = {}
        for i, item in ipairs(items) do sizes[i] = item.size or measure(item) item.size = sizes[i] end
        return ThumbShape.ring(shape, sizes, room, dp(6))
    end
    local items = ThumbRing.shownItems(function(list) return #place(list) end)
    local slots = {}
    for i, rect in ipairs(place(items)) do slots[i] = { rect = rect, item = items[i] } end
    local all = { x = b.x - 2, y = b.y - 2, w = b.w + 4, h = b.h + 4 }
    for _i, s in ipairs(slots) do all = require("apps/kos/dragshape").union(all, s.rect) end
    local rows = {}
    for y = math.max(0, b.y), math.min(free, b.y + b.h) - 1 do
        for _i, s in ipairs(ThumbShape.spans(shape, y + 0.5)) do
            rows[#rows + 1] = { math.floor(s[1]), y, math.ceil(s[2]) - math.floor(s[1]) }
        end
    end
    local border = ThumbShape.even(shape, math.max(1, math.floor((b.w + b.h) * 1.6 / math.max(1, dp(1)))))
    plan = { key = key, shape = shape, bounds = b, slots = slots, rows = rows, border = border,
        rect = require("apps/kos/dragshape").clip(all, w, h) }
    return plan
end

---------------------------------------------------------------- drawing

local function sayText()
    if said then return said.text end
    if #row == 0 then return nil end
    local out = {}
    for i, it in ipairs(row) do out[i] = it.meaning[1] and (it.meaning[1]:gsub("^%a+:", "")) or "?" end
    return table.concat(out, "")
end

local function paintIcon(bb, file, x, y, size)
    require("apps/kos/winstyle").paintIcon(bb, file, x, y, size)
end

local function paintSlot(bb, s, hot)
    local BB = require("ffi/blitbuffer")
    local r, item = s.rect, s.item
    bb:lightenRect(r.x, r.y, r.w, r.h, 0.92)
    local content = item.icon_size + item.text_h
    local y = r.y + math.floor((r.h - content) / 2)
    if item.file then paintIcon(bb, item.file, r.x + math.floor((r.w - item.icon_size) / 2), y, item.icon_size) end
    local t = textWidget(item.text, 11, item.offered, r.w)
    t:paintTo(bb, r.x + math.floor((r.w - t:getSize().w) / 2), y + item.icon_size)
    t:free()
    if hot then bb:invertRect(r.x, r.y, r.w, r.h)
    elseif item.offered then bb:paintBorder(r.x, r.y, r.w, r.h, math.max(1, dp(1)), BB.COLOR_BLACK) end
end

--- A character (32 points in 0..255) in a box. Also for the app "Alphabet".
function ThumbInput.paintGlyph(bb, g, x, y, size, width, color)
    local k = (size - width) / 255
    local half = math.floor(width / 2)
    for i = 2, #g do
        local x1, y1, x2, y2 = g[i - 1][1] * k, g[i - 1][2] * k, g[i][1] * k, g[i][2] * k
        local n = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1)) / math.max(1, half)))
        for j = 0, n do
            bb:paintRect(math.floor(x + x1 + (x2 - x1) * j / n), math.floor(y + y1 + (y2 - y1) * j / n), width, width, color)
        end
    end
end

local function paintArea(bb)
    local BB = require("ffi/blitbuffer")
    local p = layout()
    if not window then for _i, r in ipairs(p.rows) do bb:lightenRect(r[1], r[2], r[3], 1, 0.08) end end
    local t = math.max(1, dp(1))
    for _i, q in ipairs(p.border) do
        bb:paintRect(math.floor(q[1]), math.floor(q[2]), t, t, BB.COLOR_DARK_GRAY)
    end
    for i, s in ipairs(p.slots) do paintSlot(bb, s, i == highlighted) end
    local text = sayText()
    if text then
        local pad, b = dp(6), p.bounds
        local glyph = said and said.glyph
        local size = glyph and dp(26) or 0
        local w = textWidget(text, 15, false, math.max(dp(40), b.w - 6 * pad - size))
        local s = w:getSize()
        local gw = glyph and size + pad or 0
        local bw, bh = s.w + gw + 2 * pad, math.max(s.h, size) + 2 * pad
        local x = math.floor(b.x + (b.w - bw) / 2)
        local y = math.floor(b.y + b.h * 0.16)
        bb:lightenRect(x, y, bw, bh, 0.86)
        if glyph then ThumbInput.paintGlyph(bb, glyph, x + pad, y + math.floor((bh - size) / 2), size, math.max(2, dp(2)), BB.COLOR_BLACK) end
        w:paintTo(bb, x + pad + gw, y + math.floor((bh - s.h) / 2))
        w:free()
    end
end

local function paintSetup(bb)
    local box = require("ui/widget/textboxwidget"):new{ text = setup_mode, face = face(20), alignment = "center",
        width = math.floor(Screen():getWidth() * 0.8) }
    local pad = dp(16)
    local s = box:getSize()
    local r = { x = math.floor((Screen():getWidth() - s.w) / 2) - pad, y = dp(60), w = s.w + 2 * pad, h = s.h + 2 * pad }
    bb:lightenRect(r.x, r.y, r.w, r.h, 0.9)
    box:paintTo(bb, r.x + pad, r.y + pad)
    box:free()
end

function layer:handleEvent() return false end -- luacheck: ignore 212

local function restore(name)
    local k = kept[name]
    if not k then return end
    local bb = Screen().bb
    if k.screen == bb then bb:blitFrom(k.bb, k.x, k.y, 0, 0, k.w, k.h) end
    k.bb:free()
    kept[name] = nil
end

local function restoreAll() restore("pointer") restore("area") end

local function keep(name, bb, r)
    r = r and require("apps/kos/dragshape").clip(r, bb:getWidth(), bb:getHeight())
    if not r then return false end
    local copy = require("ffi/blitbuffer").new(r.w, r.h, bb:getType())
    copy:blitFrom(bb, 0, 0, r.x, r.y, r.w, r.h)
    kept[name] = { bb = copy, x = r.x, y = r.y, w = r.w, h = r.h, screen = bb }
    return true
end

function layer:paintTo(bb) -- luacheck: ignore 212
    local quick = pointer_only
    pointer_only = nil
    if quick then restore("pointer") else restoreAll() end
    if setup_mode then
        if keep("area", bb, { x = 0, y = 0, w = bb:getWidth(), h = math.floor(bb:getHeight() / 2) }) then paintSetup(bb) end
        return
    end
    if not quick and ThumbInput.shown() and keep("area", bb, layout().rect) then paintArea(bb) end
    if keep("pointer", bb, Pointer.rect()) then Pointer.paint(bb) end
end

--- For apps/kos/ui/own.lua: what lies under this layer, kept to be put back.
function layer.keeps()
    local out = {}
    for _name, k in pairs(kept) do out[#out + 1] = k end
    return out
end
function layer.lift() pointer_only = nil restoreAll() end

-- The layer lies above all windows and the keyboard, and below the taskbar and messages.
local function stackPlace()
    local stack = UI()._window_stack
    local at
    for i, w in ipairs(stack) do
        if w.widget == layer then at = i
        elseif at and w.widget.is_keyboard then -- the keyboard that is always open came over it: it belongs under the pointer
            table.remove(stack, at)
            at = nil
            break
        end
    end
    -- the pointer is moved by the keyboard's stick too, also while there is no thumb area; its place is put back before the layer goes
    local want = ThumbInput.isOn() or setup_mode ~= nil or kept.pointer ~= nil or Pointer.rect() ~= nil
    if at and not want then
        table.remove(stack, at)
        return nil
    elseif want and not at and #stack > 0 then
        at = 1
        -- above the marks (apps/kos/screenmarks.lua), or the pointer would be under one until the next window is painted
        for i = #stack, 1, -1 do if not stack[i].widget.toast or stack[i].widget.is_keyboard or stack[i].widget.name == "ScreenMarks" then at = i + 1 break end end
        table.insert(stack, at, { x = 0, y = 0, widget = layer })
    end
    return at
end

--- Paints the layer again. `r`: the part of the screen that changes.
local function redraw(r, mode, only_pointer)
    if not r then return end
    local um = UI()
    if not only_pointer then pointer_only = nil
    elseif not um._dirty[layer] then pointer_only = true end
    if not stackPlace() then
        um:setDirty("all", mode or "ui", geom(r))
        return
    end
    um._dirty[layer] = true
    require("apps/kos/ui/own").quietly(um.setDirty, um, nil, mode or "ui", geom(r)) -- no window has changed
end

local function redrawAll(mode)
    if plan then redraw(plan.rect, mode) end
end

-- Before windows are painted, what the layer covers is put back, so that it is never painted over itself.
local function wrapRepaint()
    local um = UI()
    local repaint = um._repaint
    um._repaint = function(self, ...)
        require("apps/kos/ui/own").settle(self)
        if next(self._dirty) then
            local at = stackPlace()
            if at then
                local stack = self._window_stack
                -- what is below the layer decides, so look at it first
                local first = 1
                for i = at, 1, -1 do if stack[i].widget.covers_fullscreen then first = i break end end
                for i = first, at do
                    if self._dirty[stack[i].widget] then
                        if i < at then pointer_only = nil end
                        if pointer_only then break end
                        restoreAll()
                        self._dirty[layer] = true
                        break
                    end
                end
            end
        end
        return repaint(self, ...)
    end
end

---------------------------------------------------------------- characters

function ThumbInput.alphabet()
    if not alphabet then
        local dir = require("apps/kos/home").get() .. "/kosMagic"
        require("util").makePath(dir)
        alphabet = MC.Alphabet.new(dir .. "/magic.jsonl", { device = tostring(Dev().model or "device") })
    end
    return alphabet
end

local function hush() said = nil redrawAll() end
local function say(text, glyph)
    said = { text = text, glyph = glyph }
    UI():unschedule(hush)
    UI():scheduleIn(ThumbInput.SAID, hush)
    redrawAll()
end

local function tell(text)
    UI():show(require("ui/widget/notification"):new{ text = text })
end

local function runInput(text)
    local ok, PluginLoader = pcall(require, "pluginloader")
    local home = ok and PluginLoader:getPluginInstance("applauncher")
    if not (home and home.runInput) then return false end
    home:runInput(text)
    return true
end

local function focused() return require("apps/kos/voicelyrics").focusedInput() end

--- Does what a character stands for.
function ThumbInput.apply(record)
    local shown = {}
    for _i, m in ipairs(record.meaning) do
        local kind, what = m:match("^(%a+):(.+)$")
        if kind == "do" then
            local a = Actions.get(what)
            shown[#shown + 1] = a and a.title or what
            local ok, why = Actions.run(what)
            if not ok then tell(why or _("That didn't work.")) end
        elseif kind == "cmd" then
            shown[#shown + 1] = what
            runInput(what)
        elseif kind == "op" then
            local program = {}
            for i, it in ipairs(row) do program[i] = it end
            program[#program + 1] = ThumbInput.alphabet():item(record.id)
            local out, why = ThumbInput.alphabet():run(program)
            if out then row = out else tell(why) end
            shown[#shown + 1] = what
        else
            shown[#shown + 1] = m
            local input, owner = focused()
            if input then
                input:addChars(m)
                UI():setDirty(owner or input, "ui")
            else
                row[#row + 1] = ThumbInput.alphabet():item(record.id)
                break -- the item holds all its meanings
            end
        end
    end
    say(table.concat(shown, " "), record.glyph)
end

local written -- the word written last by its character: one erase takes it away whole

--- Writes a word whose character was drawn (apps/kos/wordsigns.lua).
function ThumbInput.write(record)
    local glyph, text = require("apps/kos/wordsigns").glyph(record.series), record.word .. " "
    local input, owner = focused()
    if input then
        input:addChars(text)
        written = { input = input, text = text }
        UI():setDirty(owner or input, "ui")
    else
        row[#row + 1] = { id = "word", glyph = glyph, meaning = { text }, expr = record.word }
    end
    say(record.word, glyph)
end

local function unwrite(input)
    local n = written and written.input == input and #require("util").splitToChars(written.text)
    local text = written and written.text
    written = nil
    if not n or input.charpos <= n or table.concat(input.charlist, "", input.charpos - n, input.charpos - 1) ~= text then return false end
    for _i = 1, n do input:delChar() end
    return true
end

--- The row of characters goes where a line typed on the start screen goes. false: there is none.
function ThumbInput.send()
    if #row == 0 then
        local input = focused()
        if input and input.enter_callback then input.enter_callback() return true end
        say(_("Nothing drawn yet"))
        return true
    end
    local text = {}
    for _i, m in ipairs(ThumbInput.alphabet():actions(row)) do
        if not m:match("^%a+:.") then text[#text + 1] = m end
    end
    row, said = {}, nil
    redrawAll()
    return #text == 0 or runInput(table.concat(text))
end

function ThumbInput.erase()
    local input, owner = focused()
    if input and #row == 0 then
        if not unwrite(input) then input:delChar() end
        UI():setDirty(owner or input, "ui")
    else
        row[#row] = nil
        said = nil
        redrawAll()
    end
    return true
end

function ThumbInput.openCharacters()
    local Registry = require("apps/kos/appregistry")
    for _i, app in ipairs(Registry:getApps()) do
        if app.id == "kosAlphabet" or app.id == "alphabet" then Registry:launch(app) return true end
    end
    return false
end

local function withdrawGuesses()
    for i = 1, 3 do ThumbRing.withdraw("guess" .. i) end
    ThumbRing.withdraw("new")
end

-- A drawing that is no character yet: the nearest ones and "New" stand in the ring for a while.
local function unknown(glyph)
    withdrawGuesses()
    ThumbRing.offer{ id = "new", text = _("New"), icon = "kos.win.new", callback = function()
        withdrawGuesses()
        Actions.pick(_("What does this drawing mean?"), function(a)
            local r = ThumbInput.alphabet():name(glyph, { Actions.meaning(a.id) })
            say(a.title, r.glyph)
        end)
        return true
    end }
    for i, e in ipairs(ThumbInput.alphabet():rank(glyph, 3)) do
        if e.likely >= 0.05 and e.distance < 2.5 * e.record.tolerance then
            local m = e.record.meaning[1] or "?"
            local id = m:match("^do:(.+)$")
            local a = id and Actions.get(id)
            ThumbRing.offer{ id = "guess" .. i, text = T(_("%1 (%2 %)"), a and a.title or m:gsub("^%a+:", ""), math.floor(e.likely * 100 + 0.5)),
                callback = function() withdrawGuesses() ThumbInput.apply(e.record) return true end }
        end
    end
    say(_("New sign?"), glyph)
    UI():unschedule(withdrawGuesses)
    UI():scheduleIn(8, withdrawGuesses)
end

-- The line of a word: the nearest is written, the next ones stand in the ring for a while and take its place.
local function readWord(points, glyph)
    local WordSigns = require("apps/kos/wordsigns")
    local hits = require("apps/kos/wordicons").words():find(points, 4)
    if not hits[1] then return false end
    local sure = hits[1].distance <= WordSigns.SURE
    if sure then
        withdrawGuesses()
        ThumbInput.write(hits[1].record)
    else unknown(glyph) end
    for i = 1, 3 do
        local hit = hits[sure and i + 1 or i]
        if hit then
            ThumbRing.offer{ id = "guess" .. i, text = hit.word, icon_file = function() return require("apps/kos/wordicons").file(hit.record) end, callback = function()
                withdrawGuesses()
                if sure then ThumbInput.erase() end
                ThumbInput.write(hit.record)
                return true
            end }
        end
    end
    UI():unschedule(withdrawGuesses)
    UI():scheduleIn(8, withdrawGuesses)
    return true
end

local function largeEnough(points)
    local b = ThumbShape.bounds(points)
    return math.max(b.w, b.h) >= dp(16)
end

local function read(points, sure)
    if not largeEnough(points) then return false end
    local glyph = MC.normalize(points)
    local hit = ThumbInput.alphabet():recognize(glyph)
    if hit then
        withdrawGuesses()
        ThumbInput.apply(hit)
        return true
    end
    -- only when the finger lifts: a pause may lie in the middle of a word
    if sure and readWord(points, glyph) then return true end
    if sure then unknown(glyph) end
    return false
end

--- A character drawn elsewhere, as with the eyes: does what it stands for. false: there is none like it.
function ThumbInput.drawn(points) return #points > 1 and read(points) end

---------------------------------------------------------------- touches

local function where(x, y)
    if not ThumbInput.shown() then return nil end
    local p = layout()
    local gap = dp(4)
    for i, s in ipairs(p.slots) do
        local r = s.rect
        if x >= r.x - gap and x < r.x + r.w + gap and y >= r.y - gap and y < r.y + r.h + gap then return i end
    end
    return ThumbShape.contains(p.shape, x, y) and "area" or nil
end

local listening = false
local function listen(on)
    if on == listening then return end
    listening = on
    Actions.android(on and "knockOn" or "knockOff")
end

--- A finger tapped the back of the phone (system/ThumbBridge.kt). Two of them are two clicks: a double click.
function ThumbInput.knock() return Pointer.click(1) end

local touched_at -- when a finger last came down or left: that shakes the phone too
function ThumbInput.knocked()
    local time = require("ui/time")
    if touched_at and time.monotonic() - touched_at < time.ms(150) then return false end
    return ThumbInput.knock()
end

local function gesture(name, x, y)
    UI():sendEvent(require("ui/event"):new("Gesture", { ges = name, time = require("ui/time").monotonic(),
        pos = require("ui/geometry"):new{ x = x, y = y, w = 0, h = 0 } }))
end

local running -- the items of the ring when the touch began: running one may change the ring
local function on(what, a, b)
    if what == "stroke" then read(a, true)
    elseif what == "pause" then return read(a, false)
    elseif what == "slot" then
        highlighted = a
        running = a and layout().slots[a] and layout().slots[a].item or nil
        redrawAll("fast")
    elseif what == "fire" then
        local item = running
        if item and (not b or item.again) then
            local ok, done, why = pcall(item.callback)
            if not ok then require("logger").warn("ThumbInput:", done) elseif done == false and why then tell(why) end
        end
    elseif what == "stick" then
        require("apps/kos/dragshape").dropTrail()
        local p = Pointer.get()
        if p then Pointer.moveTo(p.x, p.y, "stick")
        else Pointer.moveTo(math.floor(Screen():getWidth() / 2), math.floor(Screen():getHeight() / 2), "stick") end
    elseif what == "nudge" then Pointer.nudge(a, b, "stick")
    elseif what == "tap" then
        if not Pointer.click(1) then gesture("tap", a, b) end
    end
end

local function tick()
    if not machine or not machine.state then return end
    machine:tick(now())
    if machine.state then UI():scheduleIn(ThumbInput.TICK, tick) end
end

local function newMachine()
    return ThumbTouch.new({ rest = dp(5), dead = dp(3), reach = dp(48),
        top = math.max(Screen():getWidth(), Screen():getHeight()) * 0.9 }, on, where)
end

--- Every point of a touch that starts where inside(x, y) is true goes to done(points) when the finger lifts, and shows
-- as a trail meanwhile. With c.move(x, y) every point goes there at once, and there is no trail. Returns a function that ends it.
function ThumbInput.capture(c)
    table.insert(captures, 1, c)
    return function()
        for i, other in ipairs(captures) do if other == c then table.remove(captures, i) return end end
    end
end
ThumbInput.inFront = inFront

local function capturing(x, y)
    for _i, c in ipairs(captures) do if c.inside(x, y) then return c end end
end

local drawing -- { c, points }: a touch that belongs to a capture

local function position(detector, t)
    if Screen():getTouchRotation() == 0 then return t.x, t.y end
    local pos = require("ui/geometry"):new{ x = t.x, y = t.y, w = 0, h = 0 }
    pos = detector:adjustGesCoordinate({ ges = "pan", pos = pos }).pos
    return pos.x, pos.y
end

local function cancelTouch()
    if machine then machine:cancel() end
    if drawing and drawing.c.cancel then drawing.c.cancel() end
    slot_of_touch, drawing = nil, nil
end

-- -> true when the detector must not see this touch
local function take(detector, t, alone)
    if slot_of_touch == nil then
        if not alone or t.id == -1 or not (t.x and t.y) or detector:getContact(t.slot) or next(detector.active_contacts) then return false end
        local x, y = position(detector, t)
        local c = capturing(x, y)
        if c then drawing = { c = c, points = { { x, y } } }
        elseif machine:down(now(), x, y) then UI():scheduleIn(ThumbInput.TICK, tick)
        else return false end
        slot_of_touch = t.slot
        return true
    end
    if t.slot ~= slot_of_touch then return false end
    local x, y
    if t.x and t.y then x, y = position(detector, t) end
    if t.id == -1 then
        slot_of_touch = nil
        if drawing then
            local d = drawing
            drawing = nil
            UI():nextTick(function() d.c.done(d.points) end)
        else
            machine:up(now(), x, y)
        end
    elseif x and drawing then
        drawing.points[#drawing.points + 1] = { x, y }
        if drawing.c.move then drawing.c.move(x, y, drawing.points[1]) end
    elseif x then machine:move(now(), x, y) end
    return true
end

function ThumbInput.install()
    local input = Dev().input
    local detector = input and input.gesture_detector
    if not detector or detector._kos_thumb then return end
    detector._kos_thumb = true
    machine = newMachine()
    wrapRepaint()
    ThumbRing.onChange(function()
        local before = plan and plan.rect
        plan = nil
        if ThumbInput.shown() then
            layout()
            redraw(require("apps/kos/dragshape").union(before, plan.rect))
        end
    end)
    local last
    Pointer.onChange(function()
        local r = Pointer.rect()
        redraw(require("apps/kos/dragshape").union(last, r), "fast", true)
        last = r
        listen(r ~= nil)
    end)
    require("apps/kos/dragshape").trailWhere(function(x, y)
        if Screen():getTouchRotation() ~= 0 then x, y = position(detector, { x = x, y = y }) end
        local c = capturing(x, y)
        if c then return not c.move end
        return where(x, y) == "area"
    end)
    local feedEvent = detector.feedEvent
    local fingers = {}
    detector.feedEvent = function(self, tevs)
        if #captures == 0 and slot_of_touch == nil and not ThumbInput.isOn() then return feedEvent(self, tevs) end
        local others = {}
        for _i, t in ipairs(tevs) do
            if t.id == -1 or fingers[t.slot or 0] ~= t.id then touched_at = require("ui/time").monotonic() end
            fingers[t.slot or 0] = t.id
            local ok, taken = pcall(take, self, t, #tevs == 1)
            if not ok then
                require("logger").warn("ThumbInput:", taken)
                cancelTouch()
            end
            if not (ok and taken) then others[#others + 1] = t end
        end
        if #others == 0 then return {} end
        return feedEvent(self, others)
    end
    -- Three fingers, or a lost window: the touch is over.
    local dropContacts = detector.dropContacts
    detector.dropContacts = function(self, ...)
        cancelTouch()
        return dropContacts(self, ...)
    end
end

---------------------------------------------------------------- on, off, drawing the area

function ThumbInput.changed()
    local before = plan and plan.rect
    plan, highlighted = nil, nil
    if machine then machine:cancel() machine = newMachine() end
    if ThumbInput.shown() then layout() end
    redraw(require("apps/kos/dragshape").union(before, plan and plan.rect))
end

function ThumbInput.setOn(on_now)
    if on_now and not G_reader_settings:has("kos_thumb_areas") and not window then return ThumbInput.setup() end
    if on_now then G_reader_settings:makeTrue("kos_thumb_on")
    else
        Pointer.hide()
        G_reader_settings:delSetting("kos_thumb_on")
    end
    ThumbInput.changed()
end

--- The user draws the area. done(ok) afterwards.
function ThumbInput.setup(done)
    if setup_mode then return end
    Pointer.hide()
    setup_mode = _("Turn your thumb once from side to side as far as it goes, or draw a line around the place it reaches without effort.")
    local whole = { x = 0, y = 0, w = Screen():getWidth(), h = Screen():getHeight() }
    local finish
    finish = ThumbInput.capture{ inside = function() return true end, done = function(points)
        local shape = ThumbShape.smooth(ThumbShape.swept(points, whole.w, whole.h) or points)
        local b = ThumbShape.bounds(shape)
        if #shape == 0 or b.w < dp(90) or b.h < dp(90) then
            setup_mode = _("That is too small to draw characters in. Draw a line around the place your thumb reaches without effort.")
            redraw(whole)
            return
        end
        finish()
        setup_mode = nil
        ThumbInput.saveArea(shape, whole.w, whole.h)
        G_reader_settings:makeTrue("kos_thumb_on")
        plan = nil
        ThumbInput.changed()
        redraw(whole)
        if done then done(true) end
    end }
    redraw(whole)
    return function() finish() setup_mode = nil redraw(whole) end
end

--- The area inside a window (docked, floating, wherever the window goes). nil: back over everything.
function ThumbInput.inWindow(win, rect)
    if win and window and window.win == win and window.rect.x == rect.x and window.rect.y == rect.y
        and window.rect.w == rect.w and window.rect.h == rect.h then return end
    window = win and { win = win, rect = { x = rect.x, y = rect.y, w = rect.w, h = rect.h } } or nil
    UI():nextTick(ThumbInput.changed)
end

-- For tools/windowTests/thumb.lua.
function ThumbInput._plan()
    local p = layout()
    p.window = window ~= nil
    return p
end
function ThumbInput._row() said = nil return sayText() end

return ThumbInput
