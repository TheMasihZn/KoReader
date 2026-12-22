--[[--
Keeps the parts of the window that no widget lays out in the theme's background colour.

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
    local col, rgb = ScreenFill.color(fb.night_mode)
    if not col then return end
    local w, h = bb:getWidth(), bb:getHeight()
    if rgb and bb.paintRectRGB32 then
        bb:paintRectRGB32(0, 0, w, h, col)
    else
        bb:paintRect(0, 0, w, h, col)
    end
end

function ScreenFill.install(fb)
    if not fb or fb._screenfill then return end
    fb._screenfill = true
    for _, name in ipairs({ "setViewport", "resize" }) do
        local orig = fb[name]
        if type(orig) == "function" then
            fb[name] = function(self, ...)
                local r1, r2 = orig(self, ...)
                pcall(ScreenFill.paint, self)
                return r1, r2
            end
        end
    end
end

return ScreenFill
