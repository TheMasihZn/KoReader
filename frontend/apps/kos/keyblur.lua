-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
KeyBlur: what lies behind a keyboard that stands over the windows is seen blurred, as through frosted glass.

masih, 2026-12-30: a blur of n %, from 0 to 100, adjustable as finely as one likes; no other mechanism, and nothing is stored,
everything is rendered in real time. So there is no copy of the page here: whenever the keyboard or something under it is painted, the
windows under it paint themselves again, and their picture is blurred in its place on the screen (kernel/qcore/src/blur.rs).

    KeyBlur.install()                 once, when the UI is up
    KeyBlur.on()                      is what the keyboard covers seen blurred now?
    KeyBlur.strength()                0 … 100, also with fractions; KeyBlur.set(n) changes it at once
    KeyBlur.paint(bb, rect, spans)    blurs a rectangle of a Blitbuffer in place; spans: x0, x1 for each row, for another shape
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

--- The bent or squeezed picture (apps/kos/lensview.lua) and the blur are never used together.
--- The central setting "Blur" (Quick settings). Off: nobody computes a blur; where one would be, there is one plain colour (Style.unmade).
function KeyBlur.allowed() return G_reader_settings:nilOrTrue("kos_blur") end

function KeyBlur.on()
    local KbdPlace = require("apps/kos/kbdplace")
    return KbdPlace.overlays() and KbdPlace.slot == nil and not require("apps/kos/lensview").enabled()
        and G_reader_settings:nilOrTrue("kos_win_look") and usable(require("device").screen.bb) and (not KeyBlur.allowed() or kernel()) and true or false
end

function KeyBlur.paint(bb, r, spans)
    local run = not KeyBlur.allowed() or kernel()
    if not run or not usable(bb) then return false end
    local x0, y0 = math.max(0, math.floor(r.x)), math.max(0, math.floor(r.y))
    local x1, y1 = math.min(bb:getWidth(), math.ceil(r.x + r.w)), math.min(bb:getHeight(), math.ceil(r.y + r.h))
    if x1 <= x0 or y1 <= y0 then return false end
    if run == true then
        local colour = require("apps/kos/winstyle").unmade()
        if not spans then bb:paintRectRGB32(x0, y0, x1 - x0, y1 - y0, colour) end
        for i = 0, spans and y1 - y0 - 1 or -1 do
            local from, to = math.max(0, spans[2 * i]), math.min(x1 - x0, spans[2 * i + 1])
            if to > from then bb:paintRectRGB32(x0 + from, y0 + i, to - from, 1, colour) end
        end
        return true
    end
    local dp = require("device").screen:getDPI() / 160
    run(bb, x0, y0, x1 - x0, y1 - y0, KeyBlur.sigma(KeyBlur.strength(), dp), spans)
    return true
end

--- The rectangles a keyboard lies on.
function KeyBlur.rects(keyboard)
    local h, bent = keyboard.halves_rect, keyboard.bent and require("apps/kos/bendkeys").spans(keyboard)
    if not h then return bent or { keyboard.placement_rect } end
    local all, pad = bent or { h.left, h.right }, keyboard.gap_widget
    for _, r in ipairs(keyboard.gap_rect and pad and pad.covers and pad:covers() or {}) do all[#all + 1] = r end -- own keys between the halves
    return all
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
    for _, child in ipairs(widget) do if type(child) == "table" then KeyBlur.clear(child) end end
end

-- Where a window paints, or nil when that is not known.
local function place(w)
    if w.covers_fullscreen then return nil end
    return w.dialog_frame and w.dialog_frame.dimen or w.movable and w.movable.dimen
end

--- Before a painting. There is no copy of what is under the keyboard to put back, so when something there changes, or the keyboard
-- itself, all windows under it are painted again, down to the one that fills the screen. When only a dialog beside it changes,
-- such as the one that is typed into, the keyboard and what is under it stay as they are. Returns true then.
function KeyBlur.renew(stack, dirty, keyboard)
    if require("apps/kos/bendkeys").pulling(keyboard) then return false end -- it has a copy of what is under it
    local at, base = nil, 1
    for i = #stack, 1, -1 do
        if stack[i].widget == keyboard then at = i end
        if at and i < at and stack[i].widget.covers_fullscreen then base = i break end
    end
    if not at then return false end
    local touch, any, under = require("apps/kos/overlap").touch, false, dirty[keyboard] and true or false
    for i = base, at - 1 do
        local w = stack[i].widget
        -- a dirty window has those above it painted too
        if dirty[w] or any then
            any = true
            local r = place(w)
            if not (r and r.x and r.w) then under = true
            else for _, k in ipairs(KeyBlur.rects(keyboard)) do under = under or touch(r, k) end end
        end
    end
    if under and KeyBlur.allowed() then for i = base, at do dirty[stack[i].widget] = true end end
    return any and not under
end

function KeyBlur.install()
    if KeyBlur.installed then return end
    KeyBlur.installed = true
    local UIManager, VirtualKeyboard = uiManager(), require("ui/widget/virtualkeyboard")
    local paint, repaint, stays = VirtualKeyboard.paintTo, UIManager._repaint, nil
    VirtualKeyboard.paintTo = function(self, bb, ...)
        if self.glass and self.visible then
            if stays == self then return end
            if self.bent then require("apps/kos/bendkeys").under(self, bb) end
            for _, r in ipairs(KeyBlur.rects(self)) do KeyBlur.paint(bb, r, r.spans) end
        end
        return paint(self, bb, ...)
    end
    UIManager._repaint = function(self, ...)
        local keyboard = require("apps/kos/kbdplace").keyboard
        stays = keyboard and keyboard.visible and keyboard.glass and next(self._dirty)
            and KeyBlur.renew(self._window_stack, self._dirty, keyboard) and keyboard or nil
        local ok, err = pcall(repaint, self, ...)
        stays = nil
        if not ok then error(err, 0) end
    end
end

return KeyBlur
