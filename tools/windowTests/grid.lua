-- The grid that everything stands on is drawn (apps/kos/ui/grid.lua): lines through the centres of mass of the icons, one pixel, behind everything.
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
log(("%d pixels of lines in %d,%d to %d,%d; a picture %.1f ms, without them %.1f ms"):format(c, x0, y0, x1, y1, ms, bare))
check(c > 1000 and x1 - x0 > w / 2 and y1 - y0 > h / 2, "the grid is drawn over the page")
check(c < w * h / 50, "it is fine")
check(ms - bare < 12, "drawing it takes " .. ms - bare .. " ms")
-- only the bare ground was touched
local touched = 0
local pw, gw, stride = ffi.cast("int32_t *", with.data), ffi.cast("int32_t *", without.data), tonumber(with.stride) / 4
local ground = gw[(h - 1) * stride + w - 1]
for y = 0, h - 1 do for x = 0, w - 1 do local i = y * stride + x if pw[i] ~= gw[i] and gw[i] ~= ground then touched = touched + 1 end end end
check(touched == 0, touched .. " pixels of letters or icons were changed")
with:free() without:free()

-- a dialog over it: the lines of the page do not go on in it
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

-- a bent page: the lines go through the same map as the things, without a break
local map = require("apps/kos/ui/manifold").soft({ { x = math.floor(w * 0.3), y = math.floor(h * 0.4), w = math.floor(w * 0.4), h = math.floor(h * 0.2) } }, { x = 0, y = 0, w = w, h = h })
check(map, "a map")
local own = Grid.map
Grid.map = function() return map end
t = time.now()
local bent = picture()
log(("bent: %.1f ms"):format(time.to_ms(time.now() - t)))
Grid.map = own
bent:free()

-- a line that is always there: an arc round a corner, one piece from end to end
local r = math.floor(w * 0.6)
Grid.always("test", function(t) return w - 1 - r * math.cos(t / r), h - 1 - r * math.sin(t / r) end, 0, r * math.pi / 2)
with = picture()
Screen:shot(OUT .. "/" .. TAG .. "-arc.png")
Grid.always("test")
without = picture()
check(differ(with, without) > r * 0.2, "the arc is drawn")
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
