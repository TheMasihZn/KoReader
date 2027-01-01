-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Windows 11 look of UniOS: colours, icons and a small drawing kit shared by the desktop
(windesktop.lua), the taskbar (wintaskbar.lua), the Start menu (winstart.lua) and the title bar.

No Windows code or artwork is used: the source of Windows is not public. Sizes and colours follow
Microsoft's published design guidance (8 dp corners for windows and flyouts, 4 dp for controls),
and the glyphs are Microsoft's own open "Fluent UI System Icons" (MIT, resources/icons/FLUENT_LICENSE),
turned into files by tools/winIcons.py. The wallpaper is drawn here.

    Style.enabled()                 setting kos_win_look (default on)
    Style.palette(dark)             named {r, g, b} colours
    Style.Panel:extend{ draw = function(self, p) … end }
        a widget that draws itself with p:rect, p:round, p:icon, p:text and marks touch areas
        with p:hit(x, y, w, h, tap, hold); taps go to the last area drawn under the finger

The top part is plain Lua and is tested without KOReader (tools/corridor/winlook_test.lua).
]]

local Quantum = require("apps/kos/ui/quantum")

local Style = {}

---------------------------------------------------------------- pure

function Style.enabled(settings)
    local s = settings or G_reader_settings
    if not s then return false end
    return s:nilOrTrue("kos_win_look")
end

-- What is grey, as it is painted: ui/sky.lua gives it the tone of the background. The colours are in apps/kos/theme.lua.
-- Flat (masih, 2026-12-29: "everything flat, no needless background"): bars, cards, fields, buttons and what is switched off have the
-- colour of the page. Only what is on (accent, on) or under a finger (pressed) has one of its own.
local LIGHT = {
    off = { 255, 255, 255 }, bar = { 255, 255, 255 }, card = { 255, 255, 255 },
    stroke = { 208, 211, 218 }, field = { 255, 255, 255 }, button = { 255, 255, 255 }, active = { 255, 255, 255 }, pressed = { 229, 229, 229 },
    text = { 27, 27, 27 }, text2 = { 93, 93, 93 }, pill = { 134, 138, 145 },
}
local DARK = {
    off = { 0, 0, 0 }, bar = { 0, 0, 0 }, card = { 0, 0, 0 },
    stroke = { 66, 66, 66 }, field = { 0, 0, 0 }, button = { 0, 0, 0 }, active = { 0, 0, 0 }, pressed = { 61, 61, 61 },
    text = { 255, 255, 255 }, text2 = { 200, 200, 200 }, pill = { 150, 150, 150 },
}
function Style.greys(dark) return dark and DARK or LIGHT end

local palettes = {}
--- The colours to paint with. From the theme: accent = its primary colour, opposite = secondary (the fire of what waits, the second curve
-- of a plot), on = tertiary (the ground of what is switched on).
function Style.palette(dark)
    local Theme = require("apps/kos/theme")
    local sky = package.loaded["apps/kos/ui/sky"]
    sky = sky ~= nil and sky.active()
    local theme, had = Theme.shown(dark == true), palettes[dark == true]
    if had and had.theme == theme and had.sky == sky then return had.colors end
    local function paint(rgb) return sky and Theme.paint(rgb, theme.middle, dark) or rgb end
    local c = { accent = paint(theme.primary), opposite = paint(theme.secondary), on = paint(theme.tertiary), unmade = paint(Theme.unmade(theme)) }
    for name, rgb in pairs(Style.greys(dark)) do c[name] = rgb end
    palettes[dark == true] = { theme = theme, sky = sky, colors = c }
    return c
end

--- Window buttons from left to right, and the order in which a narrow window leaves them out (first goes first;
-- close always stays). What is left out is still in the window's menu.
Style.CAPTION = { "apps", "pair", "opacity", "rotate", "swap", "split", "float", "zoomfit", "zoomout", "zoomin", "minimize", "maximize", "full", "close" }
Style.CAPTION_DROP = { "pair", "rotate", "swap", "opacity", "split", "maximize", "minimize", "zoomfit", "zoomout", "zoomin", "full", "apps", "float" }
Style.CAPTION_ICON = { apps = "view" } -- where the picture has another name

--- Which window buttons fit on a bar with `room` dp for them and the title. has = { float = true, … }.
-- Returns the names from left to right and the width of one button in dp. The title, which is what a finger
-- drags the window by, keeps at least 84 dp.
function Style.captionPlan(room, has)
    local names = {}
    for _, name in ipairs(Style.CAPTION) do if has[name] then names[#names + 1] = name end end
    -- The full screen with zoom isn't dragged by its bar: its title needs no more than the percent.
    room = math.max(0, room - (has.zoomfit and 60 or 84))
    local drop = 1
    while #names > 1 and #names * 40 > room and Style.CAPTION_DROP[drop] do
        for i, name in ipairs(names) do
            if name == Style.CAPTION_DROP[drop] then table.remove(names, i) break end
        end
        drop = drop + 1
    end
    return names, math.max(40, math.min(46, math.floor(room / math.max(1, #names))))
end

--- Default apps on the desktop, on the taskbar and first in Start. Changed by holding an app.
Style.DEFAULTS = {
    kos_win_desktop = { "files", "continue", "history", "alm", "qtodo", "gemma", "terminal", "texteditor", "settings" },
    kos_win_taskbar = { "files", "alm", "qtodo", "gemma", "terminal", "settings" },
}

function Style.pins(key, settings)
    local s = settings or G_reader_settings
    local saved = s and s:readSetting(key)
    return type(saved) == "table" and saved or Style.DEFAULTS[key]
end

function Style.isPinned(key, id, settings)
    for _, v in ipairs(Style.pins(key, settings)) do if v == id then return true end end
    return false
end

--- Adds or removes an app from a list of pins and saves it.
function Style.togglePin(key, id, settings)
    local s = settings or G_reader_settings
    local out, found = {}, false
    for _, v in ipairs(Style.pins(key, s)) do
        if v == id then found = true else out[#out + 1] = v end
    end
    if not found then out[#out + 1] = id end
    s:saveSetting(key, out)
    return not found
end

--- The apps behind a list of ids, in that order; ids of apps that aren't there are skipped.
function Style.pick(apps, ids)
    local by, out = {}, {}
    for _, a in ipairs(apps) do by[a.id] = by[a.id] or a end
    for _, id in ipairs(ids) do if by[id] then out[#out + 1] = by[id] end end
    return out
end

--- Each app once (the registry can list a built-in and a plugin under one id).
function Style.unique(apps)
    local seen, out = {}, {}
    for _, a in ipairs(apps) do
        if not seen[a.id] then seen[a.id] = true; out[#out + 1] = a end
    end
    return out
end

--- The last area in `hits` that contains the point (areas drawn later lie on top).
function Style.hitAt(hits, x, y, slop)
    for i = #hits, 1, -1 do
        local h = hits[i]
        if x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h then return h end
    end
    -- beside everything, but only just: the nearest one is meant (`slop` pixels at most)
    local best, least = nil, (slop or 0) ^ 2
    for i = #hits, 1, -1 do
        local h = hits[i]
        local dx, dy = math.max(h.x - x, 0, x - h.x - h.w + 1), math.max(h.y - y, 0, y - h.y - h.h + 1)
        local far = dx * dx + dy * dy
        if far < least then best, least = h, far end
    end
    return best
end

--- Heights where the five folds of the wallpaper begin at u (0..1, left to right).
function Style.wallpaperFolds(u)
    local edges = {}
    for i = 1, 5 do
        edges[i] = 0.98 - i * 0.075 - (0.34 - i * 0.03) * math.sin(math.pi * (u * 0.9 + 0.06 * i))
            + 0.05 * math.sin(6 * u + i * 1.3)
    end
    return edges
end

--- Colour of the wallpaper at height v (0..1) where the folds begin at e1..e5: light blue sky with folded ribbons
-- rising from below. Three numbers from 0 to 255, not rounded.
function Style.wallpaperColour(v, dark, e1, e2, e3, e4, e5)
    local r, g, b
    if dark then r, g, b = 10 + 4 * v, 16 + 14 * v, 32 + 34 * v
    else r, g, b = 214 - 64 * v, 230 - 40 * v, 247 - 15 * v end
    for i = 1, 5 do
        local d = v - (i == 1 and e1 or i == 2 and e2 or i == 3 and e3 or i == 4 and e4 or e5)
        if d > 0 then
            local shade = math.exp(-d * 5.5)     -- bright at the fold, deeper further in
            local cr, cg, cb = 18 + 70 * shade, 84 + 96 * shade, 190 + 60 * shade
            if dark then cr, cg, cb = cr * 0.45, cg * 0.45, cb * 0.62 end
            local a = math.min(1, d * 60) * (0.30 + 0.30 * shade)
            r, g, b = r + (cr - r) * a, g + (cg - g) * a, b + (cb - b) * a
        end
    end
    return r, g, b
end

--- Colour of the wallpaper at (u, v) in 0..1: the gradient that lies under everything.
function Style.wallpaperAt(u, v, dark, aspect)
    local c = require("apps/kos/ui/sky").at(u, v, dark, aspect)
    return math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5)
end

---------------------------------------------------------------- on the device

function Style.dark()
    local ok, Screen = pcall(function() return require("device").screen end)
    return ok and Screen.night_mode == true or false
end

-- One quantum = a row of a menu with its padding; inside it everything is whole steps (apps/kos/ui/quantum.lua).
function Style.q(n) return Quantum.rows(n) end
function Style.pad() return Quantum.padding() * Quantum.px() end
function Style.dp(n) return Quantum.scale(n) end
--- A length in whole q, as every key is (masih, 2026-12-29): what fits into `px`, or with `up` what has room for it.
function Style.whole(px, up)
    local q = require("apps/kos/ui/quantum").px()
    return math.max(1, up and math.ceil(px / q - 0.001) or math.floor(px / q + 0.001)) * q
end
function Style.size(n) return Quantum.size(n) end
--- Where a word or an icon begins in its cell of the grid (apps/kos/ui/grid.lua).
function Style.inset() return require("apps/kos/ui/grid").inset() end
--- A part of a drawing (a tick, the point of an arrow): no distance, so it is as exact as pixels allow.
function Style.fine(n) return require("device").screen:scaleBySize(n) end

--- A filled circle in the colours of everything round it. KOReader's circles are painted without C, so on Android in night mode
-- they alone are inverted twice (ui/widget/container/framecontainer.lua): black on black.
function Style.circle(bb, x, y, r, color)
    local inverse = os.getenv("IS_ANDROID") and bb:getInverse() == 1
    if inverse then bb:setInverse(0) end
    bb:paintCircle(x, y, r, color)
    if inverse then bb:setInverse(1) end
end

--- An {r, g, b} colour for painting. Night mode inverts the whole screen, so it is inverted here first.
function Style.color(rgb)
    return require("apps/kos/material").toColor(rgb, Style.dark())
end

--- Runs draw(), which sets single pixels of `bb`. On Android the finished picture is turned round at night and copying ignores the
--- mark for that (ffi/blitbuffer.lua), but setPixel and getPixel turn each pixel round too: without this it would happen twice.
function Style.pixels(bb, draw)
    local inverse = os.getenv("IS_ANDROID") and bb:getInverse() or 0
    if inverse == 1 then bb:setInverse(0) end
    draw()
    if inverse == 1 then bb:setInverse(1) end
end

--- The same as {r, g, b}.
function Style.trueRGB(rgb)
    if not Style.dark() then return rgb end
    return { 255 - rgb[1], 255 - rgb[2], 255 - rgb[3] }
end

-- Icons are rendered once per size and kept. In night mode a second, pre-inverted copy keeps app colours true.
local icon_cache, icon_px = {}, 0
local ICON_CACHE_PX = 6000000

local function iconFile(name)
    return "resources/icons/mdlight/" .. name .. ".svg"
end

--- File of an app's icon, and whether it has a colour of its own (apps/kos/appicons.lua).
function Style.appIcon(app)
    local AppIcons = require("apps/kos/appicons")
    local file = AppIcons.app(app)
    return file, AppIcons.isColoured(file)
end

--- After an icon was changed: read the files again.
function Style.forgetIcons()
    for _, v in pairs(icon_cache) do v.bb:free() end
    icon_cache, icon_px = {}, 0
end

local function keep(key, icon, mass)
    if icon_px > ICON_CACHE_PX then -- a new screen size makes the old ones useless
        for _, v in pairs(icon_cache) do v.bb:free() end
        icon_cache, icon_px = {}, 0
    end
    icon.mass = mass
    icon.dx, icon.dy = require("apps/kos/ui/mass").move(icon.cx, icon.cy, icon.bb:getWidth(), icon.bb:getHeight())
    icon_cache[key] = icon
    icon_px = icon_px + icon.bb:getWidth() * icon.bb:getHeight()
    return icon
end

--- `keep_colour` may also be a colour of the palette: then the whole icon has it.
local function loadIcon(file, size, keep_colour)
    local tint = type(keep_colour) == "table" and Style.color(keep_colour)
    local invert = keep_colour and not tint and Style.dark()
    local stamp = file:sub(1, 1) == "/" and require("libs/libkoreader-lfs").attributes(file, "modification") or ""
    local colour = invert and ":n" or tint and ":" .. table.concat(keep_colour, ",") .. tostring(Style.dark()) or ""
    local key = file .. ":" .. stamp .. ":" .. size .. colour
    local hit = icon_cache[key]
    if hit then return hit end
    local Mass = require("apps/kos/ui/mass") -- the icon as one point (ui/mass.lua)
    local IconStore = require("apps/kos/iconstore")
    local about = require("libs/libkoreader-lfs").attributes(file) or {}
    local stored = table.concat({ file, about.modification or 0, about.size or 0, size, colour }, "|")
    hit = IconStore.get(stored)
    if hit then Mass.know(file .. ":" .. stamp, hit.cx, hit.cy, hit.signs) return keep(key, hit, file .. ":" .. stamp) end
    local RenderImage = require("ui/renderimage")
    local bb, straight
    if file:match("%.svg$") then
        bb, straight = RenderImage:renderSVGImageFile(file, size, size)
    else
        bb = RenderImage:renderImageFile(file, false, size, size)
    end
    if not bb then return nil end
    local cx, cy, signs = Mass.all(file .. ":" .. stamp, bb)
    if invert or tint then
        local Blitbuffer = require("ffi/blitbuffer")
        local out = Blitbuffer.new(bb:getWidth(), bb:getHeight(), Blitbuffer.TYPE_BBRGB32)
        for y = 0, bb:getHeight() - 1 do
            for x = 0, bb:getWidth() - 1 do
                local c = bb:getPixel(x, y):getColorRGB32()
                local full = straight and 255 or c.alpha -- premultiplied colours are inverted within their alpha
                if tint then
                    out:setPixel(x, y, Blitbuffer.ColorRGB32(tint:getR() * full / 255, tint:getG() * full / 255, tint:getB() * full / 255, c.alpha))
                else out:setPixel(x, y, Blitbuffer.ColorRGB32(math.max(0, full - c.r), math.max(0, full - c.g), math.max(0, full - c.b), c.alpha)) end
            end
        end
        bb:free()
        bb = out
    end
    hit = { bb = bb, straight = straight, cx = cx, cy = cy, signs = signs }
    IconStore.put(stored, hit)
    return keep(key, hit, file .. ":" .. stamp)
end

function Style.paintIcon(bb, file, x, y, size, keep_colour)
    local ok, icon = pcall(loadIcon, file, size, keep_colour)
    if not ok or not icon then return end
    local w, h = icon.bb:getWidth(), icon.bb:getHeight()
    x, y = x + icon.dx, y + icon.dy
    if icon.straight then bb:alphablitFrom(icon.bb, x, y, 0, 0, w, h)
    else bb:pmulalphablitFrom(icon.bb, x, y, 0, 0, w, h) end
    require("apps/kos/ui/mass").stands(bb, icon.mass, icon.bb, false, x, y, w, h)
end

local walls = {} -- the newest first: the screen's, and those of corridors (apps/kos/corridor.lua), which have other sizes
--- Read or draw the wallpaper again (the fine drawing is ready).
function Style.forgetWallpaper()
    for _i, wall in ipairs(walls) do wall.bb:free() end
    walls = {}
end

--- The desktop background as a w×h buffer, made once per size: the chosen picture, or the drawn one.
function Style.wallpaper(w, h)
    local Blitbuffer = require("ffi/blitbuffer")
    local RenderImage = require("ui/renderimage")
    local dark = Style.dark()
    local path = G_reader_settings:readSetting("overview_wallpaper")
    local key = table.concat({ w, h, tostring(dark), tostring(path) }, ":")
    for i, wall in ipairs(walls) do
        if wall.key == key then
            table.insert(walls, 1, table.remove(walls, i))
            return wall.bb
        end
    end
    if walls[3] then table.remove(walls).bb:free() end
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
    local done = false
    if path and require("libs/libkoreader-lfs").attributes(path, "mode") == "file" then
        done = pcall(function() -- fill the screen, cut what sticks out
            local img = assert(RenderImage:renderImageFile(path))
            local iw, ih = img:getWidth(), img:getHeight()
            local f = math.max(w / iw, h / ih)
            img = RenderImage:scaleBlitBuffer(img, math.ceil(iw * f), math.ceil(ih * f), true)
            bb:blitFrom(img, 0, 0, math.floor((img:getWidth() - w) / 2), math.floor((img:getHeight() - h) / 2), w, h)
            img:free()
            if dark then bb:invertRect(0, 0, w, h) end
        end)
    end
    if not done and require("apps/kos/ui/sky").active() then
        bb:setInverse(require("device").screen.bb:getInverse()) -- of the same kind as the screen: copying is much faster
        bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE) -- the gradient lies under it already
    elseif not done then
        require("apps/kos/winwall").draw(bb, w, h, dark)
    end
    table.insert(walls, 1, { key = key, bb = bb })
    return bb
end

--- The painter handed to Panel:draw. Coordinates are relative to the panel.
local Painter = {}
Painter.__index = Painter

function Painter:rect(x, y, w, h, rgb)
    if w > 0 and h > 0 then self.bb:paintRectRGB32(self.x + x, self.y + y, w, h, Style.color(rgb)) end
end

function Painter:round(x, y, w, h, r, rgb)
    require("apps/kos/material").paintRoundedRect(self.bb, self.x + x, self.y + y, w, h, r, Style.color(rgb))
end

--- A round shape in exactly this colour: the gradient does not shine through (colours to choose from).
function Painter:pure(x, y, w, h, r, rgb)
    self:round(x, y, w, h, r, rgb)
    local Sky, inset = require("apps/kos/ui/sky"), require("apps/kos/material").cornerInset
    r = math.floor(math.min(r, w / 2, h / 2))
    for row = 0, r - 1 do
        local i = inset(row, h, r)
        Sky.pure(self.bb, self.x + x + i, self.y + y + row, w - 2 * i, 1)
        Sky.pure(self.bb, self.x + x + i, self.y + y + h - 1 - row, w - 2 * i, 1)
    end
    Sky.pure(self.bb, self.x + x, self.y + y + r, w, h - 2 * r)
end

--- The ground of a part. It is flat: a hairline only round what lies over other things (`over`), or when the line says something (a colour other than c.stroke).
function Painter:card(x, y, w, h, r, fill, stroke, over)
    if not over and (stroke == self.c.stroke or not stroke) then return self:round(x, y, w, h, r, fill) end
    local b = math.max(1, Style.dp(1))
    self:round(x, y, w, h, r, stroke)
    self:round(x + b, y + b, w - 2 * b, h - 2 * b, math.max(0, r - b), fill)
end

--- A glyph. Night mode turns black ones white by itself; keep_colour is for the ones that have a colour.
function Painter:icon(name, x, y, size, keep_colour)
    Style.paintIcon(self.bb, iconFile("kos.win." .. name), self.x + x, self.y + y, size, keep_colour)
end

function Painter:app(app, x, y, size)
    local file, colour = Style.appIcon(app)
    Style.paintIcon(self.bb, file, self.x + x, self.y + y, size, colour)
end

---------------------------------------------------------------- icon and text (masih, 2026-12-29)

-- No letter is larger than the icon beside it, not even in a title: an icon is as high as its line of text. Between them stands
-- about the widest character of the font, wholly transparent: the word begins in the next cell of the grid (ui/grid.lua) at the
-- same place as every word (masih, 2026-12-31).
local LETTERS = {}
for c = 33, 126 do LETTERS[#LETTERS + 1] = string.char(c) end
for c in ("ابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی"):gmatch("[%z\1-\127\194-\244][\128-\191]*") do LETTERS[#LETTERS + 1] = c end

local beside = {}
--- What an icon beside a text of this face takes: its size, and the space between them.
function Style.beside(face, bold)
    local Font = require("ui/font")
    if beside.faces ~= Font.faces or beside.q ~= Style.q(1) then beside = { faces = Font.faces, q = Style.q(1) } end -- the fonts were loaded again
    local by = bold and "bold" or "plain"
    beside[by] = beside[by] or {}
    local hit = beside[by][face]
    if not hit then
        local TextWidget = require("ui/widget/textwidget")
        local wide, high = 0, 0
        for _, c in ipairs(LETTERS) do
            local t = TextWidget:new{ text = c, face = face, bold = bold, padding = 0 }
            local s = t:getSize()
            wide, high = math.max(wide, s.w), math.max(high, s.h)
            t:free()
        end
        local cell = math.max(Style.q(1), require("apps/kos/ui/grid").near(high + wide))
        if high < Style.q(1) - 2 * Style.inset() then high = Style.q(1) - 2 * Style.inset() end -- its middle on the middle of the cell, as every icon's
        hit = { size = high, gap = cell - high > wide / 2 and cell - high or cell + Style.q(1) - high }
        beside[by][face] = hit
    end
    return hit.size, hit.gap
end

--- The same for a text drawn with these opts.
function Painter:beside(opts)
    return Style.beside(require("ui/font"):getFace("cfont", opts and opts.size or 14), opts and opts.bold)
end

--- An icon and its text in one line, in the middle of h. `icon` is a name of p:icon or a function(x, y, size). Returns their width.
function Painter:labelled(icon, str, x, y, w, h, rgb, opts, keep_colour)
    local size, gap = self:beside(opts)
    local iy = y + math.floor((h - size) / 2)
    local all = {}
    for k, v in pairs(opts or {}) do all[k] = v end
    all.middle = h
    local room = w - size - gap
    local tw = math.min(room, self:measure(str, opts))
    local right = all.align == "right"
    if type(icon) == "function" then icon(right and x + w - size or x, iy, size)
    else self:icon(icon, right and x + w - size or x, iy, size, keep_colour) end
    self:text(str, right and x or x + size + gap, y, room, rgb, all)
    return size + gap + math.max(0, tw)
end

--- The search button: no wider than its word needs, the magnifier at the outer side ("right" or "left"), under the thumb.
-- x, y = its place on the page, w and h in whole quanta. The letters are larger where it is two rows high.
function Painter:find(x, y, w, h, side, tap)
    local edge = Style.pad()
    local pad = Style.inset() - edge
    x, y, w, h = x + edge, y + edge, w - 2 * edge, h - 2 * edge
    local opts, icon, gap, need = { size = h > Style.q(1) and 21 or 15 }
    repeat
        opts.size = opts.size - 1
        icon, gap = self:beside(opts)
        need = icon + gap + self:measure(require("gettext")("Search"), opts) + 2 * pad
    until need <= w or opts.size <= 10
    need = math.min(Style.whole(w), Style.whole(need, true))
    if side == "right" then x = x + w - need end
    w = need
    self:labelled("search", require("gettext")("Search"), x + pad, y, w - 2 * pad, h, self.c.text2, { size = opts.size, align = side })
    self:hit(x, y, w, h, tap or function() require("apps/kos/usearch").show() end).search = side
end

--- A TextWidget that is not cut: what is longer than max_width gets smaller letters, down to 0.8 of their size.
function Style.fit(args)
    local TextWidget, Font = require("ui/widget/textwidget"), require("ui/font")
    local face = args.face
    local t = TextWidget:new(args)
    for step = 9, 8, -1 do
        if not args.max_width or not t:isTruncated() then break end
        t:free()
        local again = {}
        for k, v in pairs(args) do again[k] = v end
        again.face = Font:getFace(face.orig_font, face.orig_size * step / 10)
        t = TextWidget:new(again)
    end
    return t
end

--- How wide a text is when only its own line breaks count: a dialog need not be wider.
function Style.textWidth(text, face, bold)
    local TextWidget, most = require("ui/widget/textwidget"), 0
    for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
        local t = TextWidget:new{ text = line, face = face, bold = bold, padding = 0 }
        most = math.max(most, t:getSize().w)
        t:free()
    end
    return most + 2 -- the break of lines counts a little more than the letters
end

--- The name below an icon: on two lines when one is too short for it.
function Painter:name(str, x, y, w, rgb, opts)
    local best, first, second = self:measure(str, opts), str, nil
    if best > w then
        for i in str:gmatch("() ") do
            local a, b = str:sub(1, i - 1), str:sub(i + 1)
            local longest = math.max(self:measure(a, opts), self:measure(b, opts))
            if longest < best then best, first, second = longest, a, b end
        end
    end
    local h = self:text(first, x, y, w, rgb, opts)
    return second and h + self:text(second, x, y + h, w, rgb, opts) or h
end

-- Texts already laid out: the same names stand on a page each time it is painted. Kept until the fonts are loaded again.
local words = { n = 0, by = {} }
local WORDS = 600
local function word(str, face, bold, w)
    local faces = require("ui/font").faces
    if words.faces ~= faces or words.n >= WORDS then
        for _, t in pairs(words.by) do t:free() end
        words = { faces = faces, n = 0, by = {} }
    end
    local key = table.concat({ face.hash, bold and "b" or "", w or "", str }, "\0")
    local t = words.by[key]
    if not t then
        t = Style.fit{ text = str, face = face, bold = bold, max_width = w, padding = 0 }
        words.by[key], words.n = t, words.n + 1
    end
    return t
end

--- One line of text. opts: size, bold, align ("left" | "center" | "right" within w), waiting: what it says is going to change, so it burns
-- (apps/kos/ui/loading.lua). Returns its height.
function Painter:text(str, x, y, w, rgb, opts)
    opts = opts or {}
    if w and w < 1 then return 0 end -- a very narrow window: no room for it (TextWidget would raise an error)
    local face = require("ui/font"):getFace("cfont", opts.size or 14)
    local t = word(tostring(str or ""), face, opts.bold, w)
    t.fgcolor = Style.color(rgb)
    local s = t:getSize()
    local dx = opts.align == "center" and math.floor((w - s.w) / 2) or opts.align == "right" and (w - s.w) or 0
    if opts.middle then y = y + math.floor((opts.middle - s.h) / 2) end
    t:paintTo(self.bb, self.x + x + dx, self.y + y)
    if opts.waiting then self:burn(x + dx, y, s.w, s.h) end
    return s.h
end

--- What stands there now waits for something new. The panel keeps its fires from painting to painting, in their order.
function Painter:burn(x, y, w, h)
    local panel = self.panel
    if not panel then return end
    self.burning = (self.burning or 0) + 1
    panel._burning = panel._burning or {}
    local fire = panel._burning[self.burning]
    if not fire then
        fire = require("apps/kos/ui/loading").fire(function() return panel.burns_in and panel:burns_in() or panel.show_parent end)
        panel._burning[self.burning] = fire
    end
    local reach = Style.dp(2) -- the line goes round the letters; above and below them there is room in the line of text
    fire:read(self.bb, self.x + x - reach, self.y + y, w + 2 * reach, h)
end

--- Width of a text drawn with these opts.
function Painter:measure(str, opts)
    return word(tostring(str or ""), require("ui/font"):getFace("cfont", opts and opts.size or 14), opts and opts.bold):getSize().w
end

--- How high one line of such text is.
function Painter:lineHeight(opts)
    local face = require("ui/font"):getFace("cfont", opts and opts.size or 14)
    local t = require("ui/widget/textwidget"):new{ text = "Ag", face = face, bold = opts and opts.bold, padding = 0 }
    local h = t:getSize().h
    t:free()
    return h
end

function Painter:hit(x, y, w, h, tap, hold)
    local hits = self.panel.hits
    local area = { x = self.x + x, y = self.y + y, w = w, h = h, tap = tap, hold = hold }
    hits[#hits + 1] = area
    return area
end

local CaptionButton
--- A window button (minimize, maximize, close) as in Windows 11: a thin glyph on nothing, and while it is pressed
-- the whole cell turns grey, or red with a white cross for close. Takes the options of IconButton.
function Style.captionButton(opts)
    if not CaptionButton then
        local IconButton = require("ui/widget/iconbutton")
        local UIManager = require("ui/uimanager")
        CaptionButton = IconButton:extend{ allow_flash = false, cell_h = nil, active = false }
        function CaptionButton:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            -- drawn with its transparency: the bar is grey in a window without focus
            local left = require("ui/bidi").mirroredUILayout() and self.padding_right or self.padding_left
            Style.paintIcon(bb, self.image.file, x + left, y + self.padding_top, self.width)
            if self.active then -- this mode is on: a short line below, as under a running app on the taskbar
                local w, h = Style.dp(16), Style.dp(3)
                bb:paintRectRGB32(x + math.floor((self.dimen.w - w) / 2), y + self.dimen.h - 2 * h, w, h,
                    Style.color(Style.palette(Style.dark()).accent))
            end
        end
        function CaptionButton:onTapIconButton()
            if not self.callback then return end
            local d = self.dimen
            if d.x and G_reader_settings:nilOrTrue("flash_ui") then
                local Screen = require("device").screen
                UIManager:forceRePaint() -- what still waits would paint over the pressed button
                local cell = d:copy()
                cell.h = math.min(d.h, self.cell_h or d.h)
                local mirrored = require("ui/bidi").mirroredUILayout() -- right-to-left: the wide side is on the right
                if self.cell_w then cell.x, cell.w = mirrored and d.x or d.x + d.w - self.cell_w, self.cell_w end
                local danger = self.danger
                local ground = danger and { 196, 43, 28 } or Style.palette(Style.dark()).pressed
                Screen.bb:paintRectRGB32(cell.x, cell.y, cell.w, cell.h, Style.color(ground))
                local size = self.width
                local ix, iy = d.x + (mirrored and self.padding_right or self.padding_left), d.y + self.padding_top
                if danger then -- the cross in white: its shape is the glyph's
                    local r, white = math.floor(size * 0.3), Style.color({ 255, 255, 255 })
                    local cx, cy, t = ix + math.floor(size / 2), iy + math.floor(size / 2), math.max(1, Style.dp(1))
                    for i = -r, r do
                        Screen.bb:paintRectRGB32(cx + i, cy + i, t, t, white)
                        Screen.bb:paintRectRGB32(cx + i, cy - i, t, t, white)
                    end
                else
                    Style.paintIcon(Screen.bb, self.image.file, ix, iy, size)
                end
                UIManager:setDirty(nil, "fast", cell)
                UIManager:forceRePaint()
                UIManager:yieldToEPDC()
                UIManager:setDirty(danger and "all" or self.show_parent, "ui", cell) -- the red reaches past a round corner
            end
            self.callback()
            return true
        end
    end
    return CaptionButton:new(opts)
end

--- The part of a screen `w` x `h` that bars at the sides and docked windows leave free, above the taskbar:
-- Windows.workArea() (apps/kos/windows.lua), held inside the screen; without it everything above the taskbar.
function Style.workArea(w, h)
    local Windows = require("apps/kos/windows")
    local NavBar = require("apps/kos/navbar")
    local free_h = h - (NavBar.enabled() and NavBar.height() or 0)
    local ok, a = pcall(Windows.workArea or error)
    if not ok or type(a) ~= "table" then return { x = 0, y = 0, w = w, h = free_h } end
    local x, y = math.max(0, a.x), math.max(0, a.y)
    return { x = x, y = y, w = math.max(1, math.min(a.w, w - x)), h = math.max(1, math.min(a.h, free_h - y)) }
end

--- A painter for a widget that isn't a Panel.
function Style.painter(bb, x, y, panel)
    return setmetatable({ bb = bb, x = x, y = y, panel = panel, c = Style.palette(Style.dark()) }, Painter)
end

local Panel
--- The Panel class, made on first use so that the pure part loads without KOReader.
function Style.panel()
    if Panel then return Panel end
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    Panel = InputContainer:extend{ width = 0, height = 0 }
    function Panel:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
        self.hits = {}
        local range = function() return self.dimen end
        self.ges_events = {
            PanelTap = { GestureRange:new{ ges = "tap", range = range } },
            PanelHold = { GestureRange:new{ ges = "hold", range = range } },
        }
        if self.onPanelSwipe then self.ges_events.PanelSwipe = { GestureRange:new{ ges = "swipe", range = range } } end
    end
    function Panel:getSize() return self.dimen end
    function Panel:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        self.hits = {}
        local p = Style.painter(bb, x, y, self)
        self:draw(p)
        for i = #(self._burning or {}), (p.burning or 0) + 1, -1 do table.remove(self._burning):leave() end
    end
    -- `takes_all` = a touch on no area is swallowed too. (Not called `modal`: UIManager keeps modal widgets on top.)
    function Panel:_touch(ges, kind)
        local h = ges and ges.pos and Style.hitAt(self.hits, ges.pos.x, ges.pos.y, Style.dp(10))
        local Motion = package.loaded["apps/kos/ui/motion"]
        if h then require("apps/kos/informative").area(h) end
        if h and Motion then Motion.hit(h, ges) end -- what opens now grows out of it
        if h and h[kind] then h[kind]()
        elseif h and kind == "hold" and h.tap then require("apps/kos/docs").openFor(h.tap) end
        return h ~= nil or self.takes_all == true
    end
    function Panel:onPanelTap(_, ges) return self:_touch(ges, "tap") end
    function Panel:onPanelHold(_, ges) return self:_touch(ges, "hold") end
    return Panel
end

--- Makes a button's frame paint itself flat: only its words. Its margin stays clear, unlike FrameContainer's.
function Style.buttonFrame(frame)
    local Geom = require("ui/geometry")
    local Material = require("apps/kos/material")
    function frame:paintTo(bb, x, y)
        local size = self:getSize()
        if self.dimen then self.dimen.x, self.dimen.y = x, y
        else self.dimen = Geom:new{ x = x, y = y, w = size.w, h = size.h } end
        local c = Style.palette(Style.dark())
        local m, b, r = self.margin, self.bordersize, Style.size(4)
        local w, h = size.w - 2 * m, size.h - 2 * m
        Material.paintRoundedRect(bb, x + m, y + m, w, h, r, Style.color(c.button))
        self[1]:paintTo(bb, x + m + b + self._padding_left, y + m + b + self._padding_top)
        if self.invert then bb:invertRect(x + m, y + m, w, h) end
    end
end

--- The accent colour, ready to paint with, or nil while the Windows look is off.
function Style.accent()
    return Style.enabled() and Style.color(Style.palette(Style.dark()).accent) or nil
end

--- One plain colour for what was not computed: a blur that is switched off (setting kos_blur), a part that is out of date.
function Style.unmade() return Style.color(Style.palette(Style.dark()).unmade) end

--- Makes the frame of a text field paint itself flat: no frame, only the lower
-- edge, which is a thick line in the accent colour while the field is the one being typed in.
function Style.textField(frame, input)
    local paint = frame.paintTo
    function frame:paintTo(bb, x, y)
        local border = self.bordersize
        self.bordersize = 0 -- KOReader's own black border; the space for it stays
        self.padding = self.padding + border -- so what is inside stays where it is
        local size = self:getSize()
        local c, one = Style.palette(Style.dark()), math.max(1, Style.dp(1))
        local m = self.margin
        local fx, fy, fw, fh, r = x + m, y + m, size.w - 2 * m, size.h - 2 * m, Style.size(4)
        local round = require("apps/kos/material").paintRoundedRect
        local white = require("ffi/blitbuffer").COLOR_WHITE -- what the text itself is painted on
        round(bb, fx, fy, fw, fh, r, white)
        paint(self, bb, x, y)
        self.bordersize = border
        self.padding = self.padding - border
        local line = input.focused and 2 * one or one
        bb:paintRectRGB32(fx + r, fy + fh - line, fw - 2 * r, line, Style.color(input.focused and c.accent or c.pill))
    end
end

--- A check box as in Windows 11, `size` pixels wide: an empty box, or a white tick on the accent colour.
function Style.checkBox(bb, x, y, size, checked, enabled)
    local c, one = Style.palette(Style.dark()), math.max(1, Style.dp(1))
    local round = require("apps/kos/material").paintRoundedRect
    local r = math.max(1, math.floor(size / 5))
    if checked then
        round(bb, x, y, size, size, r, Style.color(enabled and c.accent or c.pill))
        local tick = math.floor(size * 0.8)
        Style.paintIcon(bb, iconFile("kos.win.tick"), x + math.floor((size - tick) / 2), y + math.floor((size - tick) / 2), tick)
    else
        round(bb, x, y, size, size, r, Style.color(enabled and c.pill or c.stroke))
        round(bb, x + one, y + one, size - 2 * one, size - 2 * one, math.max(0, r - one), Style.color(c.field))
    end
end

---------------------------------------------------------------- opening apps

local shared, holds = nil, false
function Style.apps()
    if shared then return shared end
    local list = Style.unique(require("apps/kos/appregistry"):getApps())
    if holds then shared = list end
    return list
end

--- For one painting of the screen (uimanager.lua, _repaint): the first who asks for the programs collects them, all others get the same list.
-- The taskbar asks several times and is painted up to three times in a round. true at the beginning, false at the end.
function Style.hold(on) shared, holds = nil, on end
function Style.held() return holds end

--- Runs draw(); until it is done, all that asks for the programs gets the same list.
function Style.withApps(draw)
    if holds then return draw() end
    Style.hold(true)
    local ok, err = pcall(draw)
    Style.hold(false)
    if not ok then error(err, 0) end
end

--- Opens an app through the launcher plugin, which closes the desktop first.
-- Apps without a window of their own (Files, History…) show underneath app windows, so those are minimized.
function Style.appOf(id) for _i, a in ipairs(Style.apps()) do if a.id == id then return a end end end

function Style.open(app)
    if not app then -- its plugin is switched off or failed to load
        local _ = require("gettext")
        return require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = _("This program isn't loaded. Switch it on in Settings > Plugin management, or restart UniOS.") })
    end
    local wall = package.loaded["apps/kos/wall"]
    if wall and wall.bring(app.id) then return end -- it is open on the endless table
    local UIManager = require("ui/uimanager")
    if app.tap_only then return require("apps/kos/appregistry"):launch(app) end -- its own Android window; UniOS stays as it is
    if app.action or app.event then
        for _, w in ipairs(require("apps/kos/windows").list) do
            if not w.workspace and not w._minimized then
                w._minimized, w._keep_in_list = true, true
                UIManager:close(w)
            end
        end
    end
    -- Files from inside a book: ReaderUI:onHome would land on the desktop, which is what the arrow is for.
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local reader = app.id == "files" and ReaderUI and ReaderUI.instance
    if reader and reader.document and not require("apps/kos/fileswindow").wanted(app) then
        local file = reader.document.file
        reader:onClose()
        reader:showFileManager(file)
        return
    end
    UIManager:broadcastEvent(require("ui/event"):new("KosOpenApp", app.id))
end

--- Menu of an app (hold on it anywhere): open, pin. `after` redraws the caller.
function Style.appMenu(app, after)
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local dialog
    local function button(text, fn)
        return {{ text = text, align = "left", callback = function() UIManager:close(dialog); fn() end }}
    end
    local function pin(key, on, off)
        return button(Style.isPinned(key, app.id) and off or on, function()
            Style.togglePin(key, app.id)
            if after then after() end
            UIManager:setDirty("all", "ui")
        end)
    end
    dialog = require("ui/widget/buttondialog"):new{
        title = app.title .. "\n" .. require("apps/kos/appicons").opens(app),
        buttons = {
            button(_("Open"), function() if after then after("open") end Style.open(app) end),
            pin("kos_win_taskbar", _("Pin to taskbar"), _("Unpin from taskbar")),
            pin("kos_win_desktop", _("Pin on Home"), _("Unpin from Home")),
            button(_("Change icon"), function()
                if after then after("open") end
                require("apps/kos/appicons").editApp(app)
            end),
            button(_("Docs"), function()
                if after then after("open") end
                require("apps/kos/docs").openApp(app)
            end),
            button(_("About this app"), function()
                UIManager:show(require("ui/widget/infomessage"):new{
                    text = app.title .. "\n\n" .. (app.description or "") .. "\n\n" .. require("apps/kos/appicons").opens(app)
                        .. "\n\nUniOS\n" .. require("apps/kos/brand").credit() })
            end),
        },
    }
    UIManager:show(dialog)
end

return Style
