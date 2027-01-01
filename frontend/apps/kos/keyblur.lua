-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
KeyBlur: what lies behind the keys of a keyboard that stands over the windows is seen blurred, as through frosted glass.

masih, 2027-01-01: only behind the keys. Where the keyboard has no key it is transparent, and a touch there goes to what lies under it.

masih, 2026-12-30: a blur of n %, from 0 to 100, adjustable as finely as one likes; no other mechanism, and nothing is stored,
everything is rendered in real time. So there is no copy of the page here: whenever the keyboard or something under it is painted, the
windows under it paint themselves again, and their picture is blurred in its place on the screen (kernel/qcore/src/blur.rs).

    KeyBlur.install()                 once, when the UI is up
    KeyBlur.on()                      is what the keyboard covers seen blurred now?
    KeyBlur.strength()                0 … 100, also with fractions; KeyBlur.set(n) changes it at once
    KeyBlur.paint(bb, rect)           blurs a rectangle of a Blitbuffer in place
    KeyBlur.cells(keyboard)           what can be touched, on the screen: { x, y, w, h, box = number of the half it belongs to }
    KeyBlur.holes(box, cells)         pure: the rectangles of a box where no cell is
    KeyBlur.passes(keyboard, ges)     does this touch go through the keyboard?
    KeyBlur.sigma(n, dp)              pure: the width of the blur in pixels

settings/keyboard_blur holds the strength as text, so that Android's windows (Blur.kt, the one-hand pad) use the same.
Without the kernel, and on screens without colour, the keyboard keeps its paper.
]]

local KeyBlur = { DEFAULT = 60, WIDEST = 24 } -- WIDEST: dp at 100 %

local function uiManager() return require("ui/uimanager") end

--- Fine at the weak end, where letters are just about to become unreadable: the width grows with the square.
function KeyBlur.sigma(n, dp)
    n = math.max(0, math.min(100, n)) / 100
    return KeyBlur.WIDEST * dp * n * n
end

local function file() return require("datastorage"):getSettingsDir() .. "/keyboard_blur" end

--- pure: a strength from what was typed or stored, or nil.
function KeyBlur.number(text)
    local n = tonumber((tostring(text):gsub(",", "."):gsub("[%s%%]", "")))
    return n and n == n and math.max(0, math.min(100, n)) or nil
end

function KeyBlur.strength()
    if not KeyBlur.now then
        local f = io.open(file())
        KeyBlur.now = f and KeyBlur.number(f:read("*a")) or KeyBlur.DEFAULT
        if f then f:close() end
    end
    return KeyBlur.now
end

function KeyBlur.set(n)
    n = KeyBlur.number(n)
    if not n then return end
    KeyBlur.now = n
    local f = io.open(file() .. ".new", "w")
    if f then
        f:write(string.format("%.6g", n))
        f:close()
        os.rename(file() .. ".new", file())
    end
    uiManager():setDirty("all", "ui")
end

local function kernel()
    if KeyBlur.run == nil then
        local ok, run = pcall(function() return require("apps/kos/qcore").blur() end)
        KeyBlur.run = ok and run or false
    end
    return KeyBlur.run
end

--- Is this a screen whose pixels can be blurred: four bytes each, not turned?
local function usable(bb)
    return bb:getType() == require("ffi/blitbuffer").TYPE_BBRGB32 and bb:getRotation() == 0
end

--- The central setting "Blur" (Quick settings). Off: nobody computes a blur; where one would be, there is one plain colour (Style.unmade).
function KeyBlur.allowed() return G_reader_settings:nilOrTrue("kos_blur") end

function KeyBlur.on()
    local KbdPlace = require("apps/kos/kbdplace")
    return KbdPlace.overlays() and KbdPlace.slot == nil
        and G_reader_settings:nilOrTrue("kos_win_look") and usable(require("device").screen.bb) and (not KeyBlur.allowed() or kernel()) and true or false
end

function KeyBlur.paint(bb, r)
    local run = not KeyBlur.allowed() or kernel()
    if not run or not usable(bb) then return false end
    local x0, y0 = math.max(0, math.floor(r.x)), math.max(0, math.floor(r.y))
    local x1, y1 = math.min(bb:getWidth(), math.ceil(r.x + r.w)), math.min(bb:getHeight(), math.ceil(r.y + r.h))
    if x1 <= x0 or y1 <= y0 then return false end
    if run == true then bb:paintRectRGB32(x0, y0, x1 - x0, y1 - y0, require("apps/kos/winstyle").unmade()) return true end
    local dp = require("device").screen:getDPI() / 160
    run(bb, x0, y0, x1 - x0, y1 - y0, KeyBlur.sigma(KeyBlur.strength(), dp))
    return true
end

---------------------------------------------------------------- where the keys are

-- The buttons in a row of widgets that paints itself at x, y. An empty place for a word is no button.
local function buttons(w, x, y, add)
    local size = w:getSize()
    if w.callback or w.is_key then
        if w.enabled ~= false then add(x, y, size.w, size.h) end
    elseif w._offsets then -- HorizontalGroup
        for i, child in ipairs(w) do
            local o = w._offsets[i]
            local top = w.align == "center" and math.floor((size.h - o.y) / 2) or w.align == "bottom" and size.h - o.y or 0
            buttons(child, x + o.x, y + top, add)
        end
    elseif type(w[1]) == "table" and w[1].getSize then
        local inner, centred = w[1]:getSize(), w.dimen and w.dimen.w and w.paintTo == require("ui/widget/container/centercontainer").paintTo
        buttons(w[1], x + (centred and math.floor((w.dimen.w - inner.w) / 2) or 0), y + (centred and math.floor((w.dimen.h - inner.h) / 2) or 0), add)
    end
end

function KeyBlur.cells(keyboard)
    local out, bent, n = {}, keyboard.bent, 0
    local function add(box, x, y, w, h) if w > 0 and h > 0 then out[#out + 1] = { x = x, y = y, w = w, h = h, box = box } end end
    for i, g in ipairs(keyboard.key_groups or {}) do
        local now = g.now and g.now() -- it was moved since it was laid out
        local ox, oy = now and now.x - g.x or 0, now and now.y - g.y or 0
        for _, k in ipairs(g.keys) do
            n = n + 1
            local r = bent and bent.rects[n] or k
            add(i, ox + r.x, oy + r.y, r.w, r.h)
        end
        local s = g.strip
        if s then buttons(s.widget, ox + s.x, oy + (bent and s.y or g.keys[1].y - s.h), function(...) add(i, ...) end) end
    end
    if not keyboard.stick_cap then
        local side = keyboard.stick_side == "right" and 2 or 1
        for _, r in ipairs{ keyboard:_stickRect() } do add(side, r.x, r.y, r.w, r.h) end
    end
    local pad = keyboard.gap_widget
    for _, r in ipairs(keyboard.gap_rect and pad and pad.covers and pad:covers() or {}) do add(3, r.x, r.y, r.w, r.h) end -- own keys between the halves
    return out
end

--- What is seen blurred, for apps/kos/ui/own.lua: none of it when the setting is off, because one plain colour hides what lies behind it.
function KeyBlur.rects(keyboard) return KeyBlur.allowed() and KeyBlur.cells(keyboard) or {} end

function KeyBlur.holes(box, cells)
    local edges, out = { box.y, box.y + box.h }, {}
    for _, c in ipairs(cells) do
        for _, y in ipairs{ c.y, c.y + c.h } do if y > box.y and y < box.y + box.h then edges[#edges + 1] = y end end
    end
    table.sort(edges)
    for i = 1, #edges - 1 do
        local y0, y1, row = edges[i], edges[i + 1], {}
        if y1 > y0 then
            for _, c in ipairs(cells) do if c.y <= y0 and c.y + c.h >= y1 then row[#row + 1] = c end end
            table.sort(row, function(a, b) return a.x < b.x end)
            local x = box.x
            for _, c in ipairs(row) do
                if c.x > x then out[#out + 1] = { x = x, y = y0, w = c.x - x, h = y1 - y0 } end
                x = math.max(x, c.x + c.w)
            end
            if x < box.x + box.w then out[#out + 1] = { x = x, y = y0, w = box.x + box.w - x, h = y1 - y0 } end
        end
    end
    return out
end

-- Blurs what is behind the keys: each half at once, so that no seam shows between two keys, and then what is seen where there is no key
-- is put back.
local function glaze(bb, keyboard)
    local cells = KeyBlur.cells(keyboard)
    if not KeyBlur.allowed() then
        for _, c in ipairs(cells) do KeyBlur.paint(bb, c) end
        return
    end
    local boxes, of = {}, {}
    local sw, sh = bb:getWidth(), bb:getHeight()
    for _, c in ipairs(cells) do
        local x0, y0, x1, y1 = math.max(0, math.floor(c.x)), math.max(0, math.floor(c.y)), math.min(sw, math.ceil(c.x + c.w)), math.min(sh, math.ceil(c.y + c.h))
        if x1 > x0 and y1 > y0 then
            local b = boxes[c.box] or { x0, y0, x1, y1 }
            boxes[c.box] = { math.min(b[1], x0), math.min(b[2], y0), math.max(b[3], x1), math.max(b[4], y1) }
            of[c.box] = of[c.box] or {}
            table.insert(of[c.box], { x = x0, y = y0, w = x1 - x0, h = y1 - y0 })
        end
    end
    local Blitbuffer = require("ffi/blitbuffer")
    for i, b in pairs(boxes) do
        local box = { x = b[1], y = b[2], w = b[3] - b[1], h = b[4] - b[2] }
        local clear = KeyBlur.holes(box, of[i])
        for _, h in ipairs(clear) do
            h.seen = Blitbuffer.new(h.w, h.h, bb:getType())
            h.seen:setInverse(bb:getInverse())
            h.seen:blitFrom(bb, 0, 0, h.x, h.y, h.w, h.h)
        end
        KeyBlur.paint(bb, box)
        for _, h in ipairs(clear) do
            bb:blitFrom(h.seen, h.x, h.y, 0, 0, h.w, h.h)
            h.seen:free()
        end
    end
end

local function on(cells, p)
    for _, c in ipairs(cells) do if p.x >= c.x and p.x < c.x + c.w and p.y >= c.y and p.y < c.y + c.h then return true end end
    return false
end

-- What a finger began goes on with whoever got its first touch, wherever it ends.
local ENDS = { pan_release = true, hold_release = true, hold_pan = true, swipe = true, multiswipe = true }

function KeyBlur.passes(keyboard, ges)
    if not keyboard.glass or not (ges and ges.pos) then return false end
    if package.loaded["apps/kos/lensview"] and require("apps/kos/lensview").passing then return true end -- a touch in the small picture
    if keyboard.passed_of == ges then return keyboard.passed end
    local pass
    if keyboard.half_drag or keyboard.stick_live or keyboard._sw_path or keyboard.grip or keyboard.bent and keyboard.bent.pulling then pass = false
    elseif ENDS[ges.ges] and keyboard.through ~= nil then pass = keyboard.through
    else
        pass = not on(KeyBlur.cells(keyboard), ges.start_pos or ges.pos)
        -- beside a key that was made small by hand, a fingertip still means the key
        if pass and keyboard.bent and require("apps/kos/bendkeys").near(keyboard, ges) ~= ges then pass = false end
    end
    if ges.ges == "pan" or ges.ges == "hold" or ges.ges == "hold_pan" then keyboard.through = pass else keyboard.through = nil end
    keyboard.passed_of, keyboard.passed = ges, pass
    return pass
end

--- A line round a key, by turning its colours round: the same once more takes it away, so nothing has to be painted again.
function KeyBlur.frame(bb, r, line)
    bb:invertRect(r.x, r.y, r.w, line)
    bb:invertRect(r.x, r.y + r.h - line, r.w, line)
    bb:invertRect(r.x, r.y + line, line, r.h - 2 * line)
    bb:invertRect(r.x + r.w - line, r.y + line, line, r.h - 2 * line)
end

--- Takes the paper off the buttons of a strip.
function KeyBlur.clear(widget)
    if widget.background and widget.background == require("ffi/blitbuffer").COLOR_WHITE then widget.background = nil end
    if widget._doFeedbackHighlight then widget.glass = true end
    if widget.alpha == false and widget.free then widget:free() widget.alpha = true end -- a picture's own paper
    for _, child in ipairs(widget) do if type(child) == "table" then KeyBlur.clear(child) end end
end

-- Where a window paints, or nil when that is not known.
local function place(w)
    if w.covers_fullscreen then return nil end
    return w.dialog_frame and w.dialog_frame.dimen or w.movable and w.movable.dimen
end

-- The places of the keys as one text. Without a blur the page is painted again only when one of them came or went.
local function cellsName(keyboard)
    local out = {}
    for _, c in ipairs(KeyBlur.cells(keyboard)) do out[#out + 1] = c.x .. "," .. c.y .. "," .. c.w .. "," .. c.h end
    return table.concat(out, " ")
end

--- Before a painting. There is no copy of what is under the keyboard to put back, so when something there changes, or the keyboard
-- itself, all windows under it are painted again, down to the one that fills the screen. When only a dialog beside it changes,
-- such as the one that is typed into, the keyboard and what is under it stay as they are. Returns true then.
-- The small picture (apps/kos/lensview.lua) has the untouched page: with it no window is painted for the keyboard.
function KeyBlur.renew(stack, dirty, keyboard, look)
    if require("apps/kos/bendkeys").pulling(keyboard) then return false end -- it has a copy of what is under it
    local at, base = nil, 1
    for i = #stack, 1, -1 do
        if stack[i].widget == keyboard then at = i end
        if at and i < at and stack[i].widget.covers_fullscreen then base = i break end
    end
    if not at then return false end
    local LensView = require("apps/kos/lensview")
    local page = LensView.covers(keyboard)
    local touch, any, under = require("apps/kos/overlap").touch, false, dirty[keyboard] and true or false
    local rects = page and { page } or KeyBlur.cells(keyboard)
    for i = base, at - 1 do
        local w = stack[i].widget
        -- a dirty window has those above it painted too
        if dirty[w] or any then
            any = true
            local r = place(w)
            if not (r and r.x and r.w) then under = true
            else for _, k in ipairs(rects) do under = under or touch(r, k) end end
        end
    end
    if under and not look and not page and (KeyBlur.allowed() or cellsName(keyboard) ~= keyboard.cells_name) then
        for i = base, at do dirty[stack[i].widget] = true end
    end
    return any and not under
end

--- Will this painting leave the keyboard and what is under it alone?
function KeyBlur.stays(keyboard)
    local UIManager = uiManager()
    return keyboard and keyboard.visible and keyboard.glass and next(UIManager._dirty)
        and KeyBlur.renew(UIManager._window_stack, UIManager._dirty, keyboard, true) or false
end

--- Before LensView.install: the small picture is drawn first, from the page as it is, and then the keys are blurred.
function KeyBlur.install()
    if KeyBlur.installed then return end
    KeyBlur.installed = true
    local UIManager, VirtualKeyboard = uiManager(), require("ui/widget/virtualkeyboard")
    local paint, repaint, stays = VirtualKeyboard.paintTo, UIManager._repaint, nil
    VirtualKeyboard.paintTo = function(self, bb, ...)
        if self.glass and self.visible then
            if self.bent then require("apps/kos/bendkeys").under(self, bb) end
            glaze(bb, self)
            if not KeyBlur.allowed() and bb == require("device").screen.bb then self.cells_name = cellsName(self) end
        end
        return paint(self, bb, ...)
    end
    KeyBlur.skips = function(keyboard) return stays == keyboard end
    UIManager._repaint = function(self, ...)
        local keyboard = require("apps/kos/kbdplace").keyboard
        if keyboard and keyboard.visible then require("apps/kos/ui/own").settle(self) end
        stays = keyboard and keyboard.visible and keyboard.glass and next(self._dirty)
            and KeyBlur.renew(self._window_stack, self._dirty, keyboard) and keyboard or nil
        local ok, err = pcall(repaint, self, ...)
        stays = nil
        if not ok then error(err, 0) end
    end
end

return KeyBlur
