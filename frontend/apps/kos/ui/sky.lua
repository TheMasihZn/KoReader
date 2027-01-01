-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The look of UniOS: one flat colour lies under everything, night blue or pale blue, and nothing on the screen is white
(functions/uniosTheme.function). It is the look of the program Simulations.

Programs know nothing about it. They paint black on white as KOReader always did; on the way to the screen the
kernel (kernel/qcore/src/sky.rs) puts it where the page is white and keeps contrast for all other colours.
So also a program that is written later cannot have a white background.

    Sky.install()        once, right after the device is known
    Sky.active()         is the look on? Not on e-ink, where paper is the best background there is
    Sky.shade(bb, x, y, w, h, dim)   darkens a part, 0 … 0.43, in the light and in the dark look alike
    Sky.pure(bb, x, y, w, h)         what is painted there is shown as it is, without the background: colours to choose from
    Sky.present(page)    a new buffer with what the screen shows of `page`; Sky.into(out, page, x, y, w, h): a part of it
]]

local Sky = {}

--- The two ends the kernel mixes between, 0xRRGGBB; both are the background of the theme (apps/kos/theme.lua).
function Sky.ends(dark)
    local c = require("apps/kos/theme").shown(dark == true)
    local function number(rgb) return rgb[1] * 65536 + rgb[2] * 256 + rgb[3] end
    return number(c.top), number(c.background)
end

--- Pure: the gradient at u, v (0 … 1), for a picture that is `aspect` times as wide as high. {r, g, b}
function Sky.at(u, v, dark, aspect)
    local top, bottom = Sky.ends(dark)
    local g = (u - 0.72) * (aspect or 0.9)
    local t = math.max(0, math.min(1, v * 0.82 + 0.18 * math.min(1, math.sqrt(g * g + (v - 0.1) ^ 2) * 1.3)))
    local k, out = t * t * (3 - 2 * t), {}
    for i, unit in ipairs{ 65536, 256, 1 } do
        local a, b = math.floor(top / unit) % 256, math.floor(bottom / unit) % 256
        out[i] = a + (b - a) * k
    end
    return out
end

local kernel, installed
local sky, shown = {}, nil -- the gradient, and the buffer that goes to the screen

local function setting() return G_reader_settings and G_reader_settings:readSetting("kos_sky") end

-- kos_sky: "on" or "off"; nothing is stored before the first start
function Sky.active() return installed == true and setting() ~= "off" end

local function screen() return require("device").screen end

local function rgb32(bb) return bb:getType() == require("ffi/blitbuffer").TYPE_BBRGB32 end

local function gradient(w, h, dark)
    local top, bottom = Sky.ends(dark)
    if sky.w ~= w or sky.h ~= h or sky.top ~= top or sky.bottom ~= bottom then
        if sky.bb then sky.bb:free() end
        local BB = require("ffi/blitbuffer")
        sky = { w = w, h = h, top = top, bottom = bottom, bb = BB.new(w, h, BB.TYPE_BBRGB32) }
        kernel.sky(sky.bb, top, bottom)
    end
    return sky.bb
end

-- 0 day, 1 night, 2 night with a buffer that KOReader has turned round while painting (everywhere but on Android)
local function mode(page)
    if not screen().night_mode then return 0 end
    if os.getenv("IS_ANDROID") then return 1 end
    return page:getInverse() == 1 and 2 or 1
end

--- Is the empty page black in memory, not white?
function Sky.turned(page) return mode(page) == 2 end

local alone -- true while Sky.only runs

-- x, y, w, h as they lie in memory. True: lines of the grid came or went, also beside this part
local function put(out, page, x, y, w, h)
    local ground = gradient(page.w, page.h, screen().night_mode == true)
    kernel.present(out, page, ground, x, y, w, h, mode(page))
    local s = screen()
    if page ~= s.bb and page ~= s.full_bb then return end
    local Grid = require("apps/kos/ui/grid")
    if w < page.w or h < page.h then -- the light of the lines beside the new part: as if there were none, then all of them
        local hit = not alone
        for _i, l in ipairs(Grid.now.lines) do
            local lx, ly, lw, lh = out:getPhysicalRect(l.x, l.y, l.w, l.h)
            hit = hit or lx < x + w and x < lx + lw and ly < y + h and y < ly + lh
        end
        if not hit then return end -- a simulation beside them
        Grid.clean(function(...)
            local lx, ly, lw, lh = out:getPhysicalRect(out:getBoundedRect(...))
            if lw > 0 and lh > 0 then kernel.present(out, page, ground, lx, ly, lw, lh, mode(page)) end
        end)
    end
    return Grid.draw(out, ground, page, { x = x, y = y, w = w, h = h }) -- behind everything
end

local function buffer(old, page)
    if old and (old.w ~= page.w or old.h ~= page.h) then old:free() old = nil end
    local BB = require("ffi/blitbuffer")
    local out = old or BB.new(page.w, page.h, BB.TYPE_BBRGB32)
    out:setRotation(page:getRotation())
    out:setInverse(0)
    return out
end

function Sky.present(page)
    local out = buffer(nil, page)
    put(out, page, 0, 0, page.w, page.h)
    return out
end

--- The same for a part of `page`, into `out`: 32 bits, as large as the page, not turned.
function Sky.into(out, page, x, y, w, h) put(out, page, x, y, w, h) end

function Sky.shade(bb, x, y, w, h, dim)
    x, y, w, h = bb:getBoundedRect(math.floor(x), math.floor(y), math.ceil(w), math.ceil(h))
    if w <= 0 or h <= 0 then return end
    if not Sky.active() or not rgb32(bb) then return bb:darkenRect(x, y, w, h, dim) end
    x, y, w, h = bb:getPhysicalRect(x, y, w, h)
    kernel.shade(bb, x, y, w, h, math.max(144, math.min(255, math.floor(255 * (1 - dim) + 0.5))))
end

function Sky.pure(bb, x, y, w, h)
    if not Sky.active() or not rgb32(bb) then return end
    x, y, w, h = bb:getBoundedRect(math.floor(x), math.floor(y), math.ceil(w), math.ceil(h))
    if w <= 0 or h <= 0 then return end
    x, y, w, h = bb:getPhysicalRect(x, y, w, h)
    kernel.shade(bb, x, y, w, h, 1)
end


--- Shows a part of the page at once, for whoever knows that nothing else has changed: a simulation sixty times a second. On a large phone the
-- whole page costs three times as much as its picture. Everything else goes the usual way, where Android gets the whole page.
function Sky.only(fb, x, y, w, h)
    alone = true
    local ok, err = pcall(fb.refreshUI, fb, x, y, w, h)
    alone = nil
    if not ok then error(err, 0) end
end

local function wrap(fb)
    -- a laptop: the part that changed
    if fb._render then
        local render = fb._render
        function fb:_render(page, x, y, w, h)
            if not Sky.active() or not rgb32(page) then return render(self, page, x, y, w, h) end
            local fresh = not shown or shown.w ~= page.w or shown.h ~= page.h
            shown = buffer(shown, page)
            if fresh then put(shown, page, 0, 0, page.w, page.h)
            elseif put(shown, page, page:getPhysicalRect(x, y, w, h)) then x, y, w, h = 0, 0, page:getWidth(), page:getHeight() end
            return render(self, shown, x, y, w, h)
        end
    end
    -- Android: always the whole window, except for Sky.only
    if fb._updateWindow then
        local update, refresh, part = fb._updateWindow, fb.refreshUIImp, nil
        function fb:refreshUIImp(x, y, w, h, d)
            part = alone and { x, y, w, h }
            local ok, err = pcall(refresh, self, x, y, w, h, d)
            part = nil
            if not ok then error(err, 0) end
        end
        function fb:_updateWindow()
            local page = self.full_bb or self.bb
            if not Sky.active() or not rgb32(page) then return update(self) end
            local fresh = not shown or shown.w ~= page.w or shown.h ~= page.h
            shown = buffer(shown, page)
            if part and not fresh then put(shown, page, page:getPhysicalRect(page:getBoundedRect(unpack(part))))
            else put(shown, page, 0, 0, page.w, page.h) end
            local own = self.full_bb
            self.full_bb = shown
            local ok, err = pcall(update, self)
            self.full_bb = own
            if not ok then error(err, 0) end
        end
    end
    local shot = fb.shot
    function fb:shot(filename)
        if not Sky.active() or not rgb32(self.bb) then return shot(self, filename) end
        local page = self.full_bb or self.bb
        local out = Sky.present(page)
        out:writePNG(filename, self.device:hasBGRFrameBuffer())
        out:free()
    end
end

Sky.wrap = wrap

local function night(Device)
    if not Device.screen.night_mode then Device.screen:toggleNightMode() end
    G_reader_settings:saveSetting("night_mode", true)
end

function Sky.install()
    if installed ~= nil then return installed end
    installed = false
    local Device = require("device")
    if Device:hasEinkScreen() then return false end
    if G_reader_settings:hasNot("night_mode") then night(Device) end -- the first start, also when there is no kernel
    local why
    kernel, why = require("apps/kos/qcore").screen()
    if not kernel then
        require("logger").warn("Sky: no gradient, the kernel does not have it:", why)
        return false
    end
    installed = true
    wrap(Device.screen)
    if not setting() then -- masih, 2026-12-25: not white. The night look first; the tile "Dark mode" changes it
        G_reader_settings:saveSetting("kos_sky", "on")
        night(Device)
    end
    require("apps/kos/material").paper = true
    return true
end

return Sky
