-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A few lines of the grid that everything stands on have weight (apps/kos/ui/grid.lua): light beside them is moved, nothing else changes.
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
local lines = Grid.now.lines -- none on a page whose things lie across every line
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
log(("%d pixels moved by lines, in %d,%d to %d,%d; a picture %.1f ms, without them %.1f ms"):format(c, x0, y0, x1, y1, ms, bare))
check(c == 0 or #lines > 0, "what changed are lines") check(#lines <= 8 * #UIManager._window_stack, "few lines: " .. #lines)
check(ms - bare < 12, "drawing it takes " .. ms - bare .. " ms")
-- only the bare ground was touched
local touched = 0
local pw, gw, stride = ffi.cast("int32_t *", with.data), ffi.cast("int32_t *", without.data), tonumber(with.stride) / 4
local ground = gw[(h - 1) * stride + w - 1]
local function other(a, b) for shift = 0, 16, 8 do if math.abs(bit.band(bit.rshift(a, shift), 255) - bit.band(bit.rshift(b, shift), 255)) > 1 then return true end end end
for y = 0, h - 1 do for x = 0, w - 1 do local i = y * stride + x if pw[i] ~= gw[i] and other(gw[i], ground) then touched = touched + 1 end end end
check(touched == 0, touched .. " pixels of letters or icons were changed")
-- light is moved, not made: what the profile adds at the line is missing beside it
for _, light in ipairs{ 0.02, 0.3, 0.7, 0.95, 1 } do
    local m, sum, most = Grid.weight(light), 0, 0
    for y = -#m, #m do sum = sum + m[math.abs(y)] most = math.max(most, m[math.abs(y)]) end
    check(math.abs(sum - 2 * #m - 1) < 0.15 and light * most < 1.01, ("at %.2f the light stays: %.3f of %d, at most %.3f"):format(light, sum, 2 * #m + 1, light * most))
end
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

-- an empty page: its lines run from edge to edge, and a window over them interrupts none
local BB, Geom = require("ffi/blitbuffer"), require("ui/geometry")
local thing
local page = require("ui/widget/container/inputcontainer"):new{ covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
function page:paintTo(bb, x, y) bb:paintRect(x, y, w, h, BB.COLOR_WHITE) if thing then bb:paintRect(thing.x, thing.y, thing.w, thing.h, BB.COLOR_BLACK) end end
Grid.ways("test", { math.floor(w / 3), math.floor(w * 2 / 3) }, { math.floor(h * 0.2), math.floor(h * 0.6) })
UIManager:show(page)
with = picture()
Screen:shot(OUT .. "/" .. TAG .. "-lines.png")
check(#Grid.now.lines == 4, "four lines on an empty page: " .. #Grid.now.lines)
local upright, size = Grid.now.lines[1], Grid.size()
thing = { x = math.floor(w / 3) + 8, y = math.floor(h * 0.7), w = size, h = size } -- one thing beside a line takes the whole line away
page:paintTo(Screen.full_bb or Screen.bb, 0, 0)
Sky.into(with, Screen.full_bb or Screen.bb, thing.x, thing.y, thing.w, thing.h)
check(#Grid.now.lines == 3 and upright.up, "a line that something interrupts is gone: " .. #Grid.now.lines)
without = picture()
check(differ(with, without) == 0, "the rest of it beside the painted part is gone too")
with:free() without:free()
thing = nil

-- a part of the page alone is painted anew: the same picture
with = picture()
local part = picture()
Sky.into(part, Screen.full_bb or Screen.bb, 0, math.floor(h * 0.3), math.floor(w * 0.7), math.floor(h * 0.4))
check(differ(with, part) == 0, "a part painted anew has the same lines") part:free() with:free()

Grid.ways("test") UIManager:close(page)
with = picture() check(#Grid.now.lines == #lines, "and the page is as before") with:free()

-- the point of an icon stands where the middle of its box was asked for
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
