-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A window is as large as what is in it needs, not as large as the screen (functions/fitWindows.function).

masih, 2026-12-26: "measure the space around it, and open the window so that it uses only the space it needs: an empty
window is not full screen, it has just the room its text takes when it is drawn naturally."

Programs do nothing for it. A window first builds its content in the whole space. Content that fills the space (a picture,
a long list, a page of text) gets the whole screen as before. Content that ends early gets a window of its own height:

    Fit.place(area, natural, opts)   where such a window goes, or nil: the content fills the space
        area     { x, y, w, h }, the space there is
        natural  { w = (nil = as wide as useful), h }, the content with everything around it
        opts     gap (to the edges, the same on all sides), min_w, max_w, n (windows that float already), step, any = true (also when it nearly fills it)
    Fit.widths(area, gap, max_w)     the widths to try, the narrow one first
    Fit.again(area, was, natural)    the same window with another height: its lower edge and its middle stay

The window stands at the bottom, where the thumb is; its bar is the last row there (ui/place.lua).
Used by: app windows (appwindow.lua, workspace.lua), lists (widget/menu.lua), texts (widget/textviewer.lua).
Setting kos_fit_windows = false: everything fills the screen as before.
All of it is pure except Fit.enabled and Fit.area; tested in tools/corridor/fit_test.lua.
]]

local Fit = {
    SHARE = 0.8, -- with more than this of the height the rest of the space would be of no use: the whole screen
}

function Fit.enabled()
    return G_reader_settings:nilOrTrue("kos_fit_windows") and G_reader_settings:nilOrTrue("kos_win_look")
end

--- The space for a small window: the screen without the taskbar, which stays to be seen under it.
function Fit.area()
    local Screen = require("device").screen
    local ok, NavBar = pcall(require, "apps/kos/navbar")
    local bar = ok and NavBar.enabled() and NavBar.height() or 0
    return { x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() - bar }
end

function Fit.widths(area, gap, max_w)
    local full = area.w - 2 * gap
    if not max_w or max_w >= full then return { full } end
    return { math.floor(max_w), full }
end

function Fit.fits(area, h) return h <= area.h * Fit.SHARE end

function Fit.place(area, natural, opts)
    opts = opts or {}
    local gap = opts.gap or 0
    if not opts.any and not Fit.fits(area, natural.h) then return nil end
    local most = math.min(area.w - 2 * gap, opts.max_w or math.huge)
    local w = math.floor(math.max(math.min(opts.min_w or 0, most), math.min(natural.w or most, most)))
    local h = math.ceil(natural.h)
    -- the next window stands higher, so that no bar is hidden; when it gets too high it starts at the bottom again
    local free = math.max(0, area.h - 2 * gap - h)
    local up = (opts.n or 0) * (opts.step or 0)
    if up > free then up = free > 0 and (opts.step or 0) <= free and up % free or 0 end
    return { x = area.x + math.floor((area.w - w) / 2), y = area.y + area.h - gap - h - up, w = w, h = h }
end

function Fit.again(area, was, natural)
    local w, h = natural.w or was.w, math.min(math.ceil(natural.h), area.h)
    return { x = was.x + (was.w - w) / 2, y = math.max(area.y, was.y + was.h - h), w = w, h = h } -- not rounded here: again and again it would wander off
end

return Fit
