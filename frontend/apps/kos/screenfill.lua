-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Keeps the parts of the window that no widget lays out in the theme's background colour.

Also: KOReader's setViewport filled the buffer white and pushed it to the screen at once, so
every keyboard dock/undock (tapping a text field) showed a white screen for up to a second;
ScreenFill.install replaces it with a quiet one (see quietSetViewport).

Why: the framebuffer fills its whole buffer with white every time the viewport changes
(keyboard docking, pop-up / split window resize on the Fold) and a resized buffer starts out
blank. Widgets only repaint inside the viewport, so the strip outside it (for example the space
under the Overview search bar when the window's aspect ratio is smaller than the space Android
gives it) stayed white and flashed on every full refresh. Here the whole buffer is painted with
the theme background right after those calls, before anything is shown.

    ScreenFill.install(Screen)      -- once, from the Android device init
    ScreenFill.color()              -- the background colour (Blitbuffer colour)
]]

local ScreenFill = {}

local function blitbuffer()
    local ok, BB = pcall(require, "ffi/blitbuffer")
    return ok and BB or nil
end

--- The theme background: the bottom of the Material backdrop gradient (what the Overview paints
-- next to these strips), or plain white for the classic style.
function ScreenFill.color(night_mode)
    local BB = blitbuffer()
    local white = BB and BB.COLOR_WHITE
    local ok_t, Theme = pcall(require, "apps/kos/theme")
    local theme = ok_t and G_reader_settings and Theme.default() or {}
    if theme.style == "classic" then return white end
    -- the gradient of ui/sky.lua goes under the finished page, wherever that is white, by day and by night
    local ok_s, Sky = pcall(require, "apps/kos/ui/sky")
    if ok_s and Sky.active() then return white end
    local ok_m, Material = pcall(require, "apps/kos/material")
    if not ok_m then return white end
    local ok_k, kit = pcall(Material.surfaceKit, {
        dark = night_mode == true or theme.invert == true,
        contrastMode = theme.contrastMode or "balanced",
        grayTint = theme.grayTint or "cool",
        elevation = theme.elevation or 2,
    })
    if not ok_k or not kit then return white end
    local ok_c, col = pcall(Material.toColor, kit.bg_bot or kit.bg, night_mode == true)
    if ok_c and col then return col, true end
    return white
end

--- Paints the whole window buffer (inside and outside the viewport) with the theme background.
-- Inside, widgets repaint anyway; outside, nothing else ever does.
function ScreenFill.paint(fb)
    local bb = fb.full_bb or fb.bb
    if not bb then return end
    ScreenFill.paintRects(fb, { { 0, 0, bb:getWidth(), bb:getHeight() } })
end

--- Pure: the strips of a w x h buffer around the viewport vp (up to four rectangles {x, y, w, h}).
function ScreenFill.outside(w, h, vp)
    local rects = {}
    local function add(x, y, rw, rh) if rw > 0 and rh > 0 then rects[#rects + 1] = { x, y, rw, rh } end end
    add(0, 0, w, vp.y)                                   -- above
    add(0, vp.y + vp.h, w, h - vp.y - vp.h)              -- below
    add(0, vp.y, vp.x, vp.h)                             -- left
    add(vp.x + vp.w, vp.y, w - vp.x - vp.w, vp.h)        -- right
    return rects
end

function ScreenFill.paintRects(fb, rects)
    local bb = fb.full_bb or fb.bb
    if not bb then return end
    local col, rgb = ScreenFill.color(fb.night_mode)
    if not col then return end
    for _, r in ipairs(rects) do
        if rgb and bb.paintRectRGB32 then
            bb:paintRectRGB32(r[1], r[2], r[3], r[4], col)
        else
            bb:paintRect(r[1], r[2], r[3], r[4], col)
        end
    end
end

--- KOReader's fb:setViewport without its white fill and its immediate full refresh.
-- Those two showed a blank white screen every time a keyboard docked or undocked (tapping a
-- text field), until the windows were laid out again for the new size (up to a second).
-- Here the last picture stays on screen, only the strips outside the new viewport get the
-- theme background, and the windows' own repaint (UIManager "full") shows the new layout.
local function quietSetViewport(self, viewport)
    local size = self.screen_size
    if size and (viewport.x < 0 or viewport.x > size.w or viewport.y < 0 or viewport.y > size.h
            or viewport.w < 0 or viewport.x + viewport.w > size.w
            or viewport.h < 0 or viewport.y + viewport.h > size.h) then
        error("fb:setViewport() bad viewport")
    end
    if not self.full_bb then self.full_bb = self.bb end
    self.bb = self.full_bb:viewport(viewport.x, viewport.y, viewport.w, viewport.h)
    self.viewport = viewport
    pcall(ScreenFill.paintRects, self,
        ScreenFill.outside(self.full_bb:getWidth(), self.full_bb:getHeight(), viewport))
end

--- Before a resize: back to the whole buffer. KOReader's resize replaces only `bb`, so a viewport
-- (the docked keyboard, Dock.setReserve) kept showing the old buffer after folding or rotating.
function ScreenFill.dropViewport(fb)
    if not fb.full_bb then return end
    fb.bb = fb.full_bb
    fb.full_bb = nil
    fb.viewport = nil
end

--- KOReader's fb:resize without its white picture. It fills the new buffer with white and shows it
-- at once, so UniOS was white until every window was laid out anew (the phone's keyboard opening or
-- closing, rotating). Here the last picture stays, on the theme background, until the new one is drawn.
local function quietResize(orig, self, ...)
    ScreenFill.dropViewport(self)
    local show, old = self._updateWindow, nil
    local own = rawget(self, "_updateWindow")
    if type(show) == "function" then
        self._updateWindow = function() end
        if self.bb and self.bb.copy and self.bb:getRotation() == 0 then old = self.bb:copy() end
    end
    local ok, r1, r2 = pcall(orig, self, ...)
    self._updateWindow = own
    if not ok then error(r1, 0) end
    if self.screen_size and self.getRawSize then self.screen_size = self:getRawSize() end
    pcall(ScreenFill.paint, self)
    if old then
        -- another width is another layout: the old picture would only be a cut-off piece
        if old:getWidth() == self.bb:getWidth() then
            pcall(self.bb.blitFrom, self.bb, old, 0, 0, 0, 0, old:getWidth(), math.min(old:getHeight(), self.bb:getHeight()))
        end
        old:free()
    end
    if type(show) == "function" then show(self) end
    return r1, r2
end

function ScreenFill.install(fb)
    if not fb or fb._screenfill then return end
    fb._screenfill = true
    local orig_vp = fb.setViewport
    if type(orig_vp) == "function" then
        fb.setViewport = function(self, viewport, ...)
            local bb = self.full_bb or self.bb
            -- a buffer that can't make a viewport (tests, other backends): KOReader's own, then paint
            if not (bb and type(bb.viewport) == "function") or G_reader_settings and
                    G_reader_settings:isTrue("screenfill_classic_viewport") then
                local r1, r2 = orig_vp(self, viewport, ...)
                pcall(ScreenFill.paint, self)
                return r1, r2
            end
            return quietSetViewport(self, viewport)
        end
    end
    local orig_resize = fb.resize
    if type(orig_resize) == "function" then
        fb.resize = function(self, ...) return quietResize(orig_resize, self, ...) end
    end
end

return ScreenFill
