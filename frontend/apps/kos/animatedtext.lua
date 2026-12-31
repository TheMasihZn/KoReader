-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A text in a fire, to be painted anywhere: the program Animator and the pages of the documentation (```animation in a .md file) use the same.
The fire is computed by apps/kos/animator.lua, the letters are outlines made from the system's font (apps/kos/iconfont.lua, apps/kos/letters.lua).

    local a = AnimatedText.new{ text = "UniOS", heat = 5, n = 32, outline = 3, formula = nil or one of apps/kos/animations.lua or a file's }
    a:height(width)            how high it is when it is that wide
    a:paint(bb, x, y, w, h)    the picture as it is now
    a:step()                   the next frame, 24 a second
    a:between(part)            0 … 1: what is seen on the way to the next one
    a:free()                   its masks; they are made again when they are needed
]]
local Animator = require("apps/kos/animator")
local Blitbuffer = require("ffi/blitbuffer")
local Letters = require("apps/kos/letters")

local AnimatedText = {}
AnimatedText.__index = AnimatedText

local glyphs = {}
--- A letter, or an Arabic word, as shapes with 100 to the em. The ones of a text are often the same.
function AnimatedText.glyph(word)
    if glyphs[word] then return glyphs[word] end
    local IconFont = require("apps/kos/iconfont")
    local Font, EDGE = require("ui/font"), 24
    local face = Font:getFace("tfont", math.floor(96 * 20 / Font:getFace("tfont", 20).size)) -- 96 pixels on every screen
    local t = require("ui/widget/textwidget"):new{ text = word, face = face, fgcolor = Blitbuffer.COLOR_WHITE, padding = 0 }
    local size, base = t:getSize(), t:getBaseline()
    local em = face.size
    local w, h, ink = size.w + 2 * EDGE, size.h + 2 * EDGE, {}
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    t:paintTo(bb, EDGE, EDGE)
    t:free()
    for y = 0, h - 1 do for x = 0, w - 1 do ink[y * w + x] = bb:getPixel(x, y):getColor8().a / 255 end end
    bb:free()
    local out = { wide = size.w * 100 / em }
    for _i, ring in ipairs(IconFont.outline(ink, w, h)) do
        local r = IconFont.simplify(ring, 0.15)
        for i = 1, #r, 2 do r[i], r[i + 1] = (r[i] - EDGE) * 100 / em, (r[i + 1] - EDGE - base) * 100 / em end
        if #r >= 6 then out[#out + 1] = r end
    end
    glyphs[word] = out
    return out
end

--- Lines as a mask: white where they are.
function AnimatedText.mask(doc, w, h, view, more, set)
    local svg = Letters.svg(doc, w, h, view, more, set)
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    local image = require("ui/renderimage"):renderSVGImageDataWithCRengine(svg, #svg, w, h)
    if image then
        bb:blitFrom(image, 0, 0, 0, 0, w, h) -- black on white
        image:free()
        bb:invertRect(0, 0, w, h)
    end
    return bb
end

--- All letters in the middle of w by h pixels.
function AnimatedText.fit(doc, w, h)
    local x0, y0, x1, y1 = Letters.box(doc)
    local scale = math.min(w * 0.86 / math.max(1, x1 - x0), h * 0.86 / math.max(1, y1 - y0))
    return { w = w, h = h, scale = scale, x = w / 2 - (x0 + x1) / 2 * scale, y = h / 2 - (y0 + y1) / 2 * scale }
end

--- The line around the letters: always seen, and hotter where the fire is. From the paper to the secondary colour of the theme.
local FLOOR = 0.3
function AnimatedText.shades()
    local dark = require("device").screen.night_mode
    local hot, out = require("apps/kos/winstyle").palette(dark).opposite, {}
    for i = 0, Animator.SHADES do
        local c, a = {}, FLOOR + (1 - FLOOR) * i / Animator.SHADES
        for j = 1, 3 do
            local v = dark and 255 - hot[j] or hot[j] -- the finished picture is turned round at night
            c[j] = math.floor(255 + (v - 255) * a + 0.5)
        end
        out[i] = Blitbuffer.ColorRGB32(c[1], c[2], c[3], 0xFF)
    end
    return out
end

--- p = { ink, edge }: the two masks, both w by h.
function AnimatedText.draw(player, p, bb, x, y, w, h)
    local color = AnimatedText.shades()
    Animator.show(player, w, h, math.max(2, math.floor(math.min(w, h) / player.fire.n / 3)), function(px, py, pw, ph, heat)
        bb:colorblitFromRGB32(p.edge, x + px, y + py, px, py, pw, ph, color[heat])
    end)
    bb:colorblitFrom(p.ink, x, y, 0, 0, w, h, Blitbuffer.COLOR_BLACK) -- whole and on top: the letters can always be read
end

function AnimatedText.new(o)
    local doc = Letters.set(o.text, AnimatedText.glyph, require("apps/kos/latexart").unicode)
    if not doc then return nil end
    local self = setmetatable({ doc = doc, lines = select(2, o.text:gsub("\n", "")) + 1, outline = o.outline or 3 }, AnimatedText)
    self.player = Animator.play(Animator.fire(o.n or 32, o.heat or 5, o.formula))
    self.player:step()
    return self
end

function AnimatedText:height(width)
    local x0, y0, x1, y1 = Letters.box(self.doc)
    local line = require("apps/kos/winstyle").dp(110)
    return math.floor(math.min(self.lines * line, width * (y1 - y0) / math.max(1, x1 - x0)) + 0.5) + 2 * self.outline
end

function AnimatedText:paint(bb, x, y, w, h)
    local p = self.picture
    if not p or p.w ~= w or p.h ~= h then
        self:free()
        local view = AnimatedText.fit(self.doc, w, h)
        p = { w = w, h = h, ink = AnimatedText.mask(self.doc, w, h, view, 0), edge = AnimatedText.mask(self.doc, w, h, view, self.outline) }
        self.picture = p
    end
    AnimatedText.draw(self.player, p, bb, x, y, w, h)
end

function AnimatedText:step() self.player:step() end

function AnimatedText:between(part) self.player:between(part) end

function AnimatedText:free()
    if self.picture then self.picture.ink:free() self.picture.edge:free() end
    self.picture = nil
end

return AnimatedText
