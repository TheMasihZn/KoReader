-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The grid that everything stands on is drawn (apps/kos/ui/grid.lua): one dot where four cells meet, between the centres of mass of the icons, behind everything.
dofile(DIR .. "/pre.lua")
local Screen = require("device").screen
local Grid, Mass = require("apps/kos/ui/grid"), require("apps/kos/ui/mass")
local Sky, Style = require("apps/kos/ui/sky"), require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local time, ffi = require("ui/time"), require("ffi")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local w, h = Screen:getWidth(), Screen:getHeight()
local function picture() UIManager:setDirty("all", "ui") UIManager:forceRePaint() return Sky.present(Screen.full_bb or Screen.bb) end
local function differ(a, b) -- how many pixels, and the box round them
    local p, q, stride = ffi.cast("int32_t *", a.data), ffi.cast("int32_t *", b.data), tonumber(a.stride) / 4
    local c, x0, y0, x1, y1 = 0, w, h, 0, 0
    for y = 0, a.h - 1 do for x = 0, a.w - 1 do
        if p[y * stride + x] ~= q[y * stride + x] then c = c + 1 x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y) end
    end end
    return c, x0, y0, x1, y1
end
local function off(v) G_reader_settings:saveSetting("kos_grid", v) end

-- Home
local with = picture()
Screen:shot(OUT .. "/" .. TAG .. "-home.png")
local t = time.now()
for _ = 1, 10 do Sky.present(Screen.full_bb or Screen.bb):free() end
local ms = time.to_ms(time.now() - t) / 10
off(false)
local without = picture()
t = time.now()
for _ = 1, 10 do Sky.present(Screen.full_bb or Screen.bb):free() end
local bare = time.to_ms(time.now() - t) / 10
off(nil)
local c, x0, y0, x1, y1 = differ(with, without)
log(("%d pixels of dots in %d,%d to %d,%d; a picture %.1f ms, without them %.1f ms"):format(c, x0, y0, x1, y1, ms, bare))
local size = Grid.size()
check(c >= size * size, "a dot is over the page, few are enough: " .. c / size / size)
check(c < w * h / 2000, "as few pixels as can be seen")
check(ms - bare < 12, "drawing it takes " .. ms - bare .. " ms")
-- only the bare ground was touched
local touched = 0
local pw, gw, stride = ffi.cast("int32_t *", with.data), ffi.cast("int32_t *", without.data), tonumber(with.stride) / 4
local ground = gw[(h - 1) * stride + w - 1]
for y = 0, h - 1 do for x = 0, w - 1 do local i = y * stride + x if pw[i] ~= gw[i] and gw[i] ~= ground then touched = touched + 1 end end end
check(touched == 0, touched .. " pixels of letters or icons were changed")
local clear, close = Grid.inset() - size, 0 -- the padding of the grid: nothing else so near to a dot
for y = 0, h - 1 do for x = 0, w - 1 do if pw[y * stride + x] ~= gw[y * stride + x] then
    for dy = -clear, clear do for dx = -clear, clear do
        local u, v = x + dx, y + dy
        if dx * dx + dy * dy <= clear * clear and u >= 0 and v >= 0 and u < w and v < h and gw[v * stride + u] ~= ground then close = close + 1 end
    end end
end end end
check(close == 0, close .. " pixels of letters or icons nearer than " .. clear .. " to a dot")
with:free() without:free()

-- a dialog over it: the dots of the page do not go on in it
local dialog = require("ui/widget/buttondialog"):new{ title = "Window", buttons = { { { text = "One" } }, { { text = "Two" } } } }
UIManager:show(dialog)
with = picture()
Screen:shot(OUT .. "/" .. TAG .. "-dialog.png")
off(false)
without = picture()
off(nil)
local d = dialog.movable.dimen
local inside = 0 -- without the column of its own icons
pw, gw = ffi.cast("int32_t *", with.data), ffi.cast("int32_t *", without.data)
for y = d.y + 3, d.y + d.h - 4 do for x = d.x + require("apps/kos/ui/quantum").rows(1), d.x + d.w - 4 do if pw[y * stride + x] ~= gw[y * stride + x] then inside = inside + 1 end end end
check(inside == 0, inside .. " pixels of the page's lines in a dialog")
with:free() without:free()
UIManager:close(dialog)

-- a bent page: the dots go through the same map as the things
local map = require("apps/kos/ui/manifold").soft({ { x = math.floor(w * 0.3), y = math.floor(h * 0.4), w = math.floor(w * 0.4), h = math.floor(h * 0.2) } }, { x = 0, y = 0, w = w, h = h })
check(map, "a map")
local own = Grid.map
Grid.map = function() return map end
t = time.now()
local bent = picture()
log(("bent: %.1f ms"):format(time.to_ms(time.now() - t)))
Grid.map = own
bent:free()

-- a part of the page alone is painted anew: the same picture
with = picture()
local part = picture()
Sky.into(part, Screen.full_bb or Screen.bb, 0, math.floor(h * 0.3), math.floor(w * 0.7), math.floor(h * 0.4))
check(differ(with, part) == 0, "a part painted anew has the same dots") part:free() with:free()

-- dots that are always there: on an arc round a corner, none too near to another one
local r, arc = math.floor(w * 0.6), {}
for i = 1, 200 do local a = i / 200 * math.pi / 2 arc[i] = { w - 1 - r * math.cos(a), h - 1 - r * math.sin(a) } end
Grid.always("test", arc)
with = picture()
Screen:shot(OUT .. "/" .. TAG .. "-arc.png")
Grid.always("test")
without = picture()
local many = differ(with, without) / size / size
check(many >= 3 and many < r * math.pi / 2 / (require("apps/kos/ui/quantum").rows(1) / 2) + 8, "crowded dots are not seen: " .. many)
with:free() without:free()

-- the point of an icon stands where the middle of its box was asked for
local BB = require("ffi/blitbuffer")
for _i, name in ipairs{ "close", "phone", "right", "search", "file.folder" } do
    local bb = BB.new(200, 200, BB.TYPE_BBRGB32)
    bb:fill(BB.COLOR_WHITE)
    Style.paintIcon(bb, "resources/icons/mdlight/kos.win." .. name .. ".svg", 50, 50, 96)
    local cx, cy = Mass.of("test" .. name, bb, true)
    check(math.abs(cx * 200 - 98) < 3 and math.abs(cy * 200 - 98) < 3, name .. (" stands at %.1f, %.1f"):format(cx * 200, cy * 200))
    bb:free()
end
log(("%d checks, %d failed"):format(n, failed))
UIManager:quit(0)
