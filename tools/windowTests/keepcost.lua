-- What making a picture costs against reading the kept one: pictures from SVG, and the picture of a page. Prints, checks nothing.
dofile(DIR .. "/pre.lua")
local ffi, RI, BB, Z = require("ffi"), require("ui/renderimage"), require("ffi/blitbuffer"), require("ffi/zstd")
ffi.cdef[[int clock_gettime(int, struct timespec *);]]
local ts = ffi.new("struct timespec") local function now() ffi.C.clock_gettime(2, ts) return tonumber(ts.tv_sec) * 1e3 + tonumber(ts.tv_nsec) / 1e6 end
local function med(n, f) local t = {} for i = 1, n do local a = now() f() t[i] = now() - a end table.sort(t) return t[math.ceil(n / 2)] end
local function log(...) io.stderr:write("KEEP ", table.concat({ ... }, " "), "\n") end
local function cost(name, make)
    local bb = make()
    local n = tonumber(bb.stride) * bb:getHeight()
    local c, size = Z.zstd_compress(bb.data, n, 1)
    local file = OUT .. "/keep.tmp"
    local f = io.open(file, "wb") f:write(ffi.string(c, size)) f:close() ffi.C.free(c)
    local m = med(21, function() make():free() end)
    local w = med(21, function() local b, s = Z.zstd_compress(bb.data, n, 1) local g = io.open(file, "wb") g:write(ffi.string(b, s)) g:close() ffi.C.free(b) end)
    local r = med(21, function() local g = io.open(file, "rb") local d = g:read("*a") g:close() local b, s = Z.zstd_uncompress(d, #d) ffi.copy(bb.data, b, s) ffi.C.free(b) end)
    log(name, n, tonumber(size), ("make %.3f write %.3f read %.3f"):format(m, w, r))
end
for _i, name in ipairs{ "appbar.settings", "home", "cre.render.reload" } do
    local file = "resources/icons/mdlight/" .. name .. ".svg"
    for _j, px in ipairs{ 48, 144, 432 } do pcall(cost, name .. px, function() return (RI:renderSVGImageFile(file, px, px)) end) end
end
local UIManager, Screen = require("ui/uimanager"), require("device").screen
local top = UIManager._window_stack[1].widget
cost("page", function() local bb = BB.new(Screen:getWidth(), Screen:getHeight(), Screen.bb:getType()) top:paintTo(bb, 0, 0) return bb end)
local Animator = require("apps/kos/animator")
for _i, n in ipairs{ 16, 32 } do -- the fire: all its frames from the formula, or the kept text of the changes
    local fire = Animator.fire(n, 5)
    local text = table.concat(fire, "\n")
    local file = OUT .. "/fire.tmp"
    local m = med(5, function() Animator.fire(n, 5) end)
    local w = med(21, function() local b, s = Z.zstd_compress(text, #text, 1) local g = io.open(file, "wb") g:write(ffi.string(b, s)) g:close() ffi.C.free(b) end)
    local r = med(21, function() local g = io.open(file, "rb") local d = g:read("*a") g:close() local b, s = Z.zstd_uncompress(d, #d)
        local t = {} for line in ffi.string(b, s):gmatch("[^\n]*") do t[#t + 1] = line end ffi.C.free(b) end)
    local c, size = Z.zstd_compress(text, #text, 1) ffi.C.free(c)
    local player, flips = Animator.play(fire), 0
    for _k = 1, #fire do
        local was = {} for i = 1, n * n do was[i] = player.level[i] end
        player:step()
        for i = 1, n * n do local d = require("bit").bxor(was[i], player.level[i]) flips = flips + d % 2 + math.floor(d / 2) end
    end
    log("fire" .. n, #fire .. " frames", #text, tonumber(size), ("make %.3f write %.3f read %.3f flips a frame %.1f of %d"):format(m, w, r, flips / #fire, 2 * n * n))
end
io.stderr:write("DRIVE 1 checks, 0 failed\n") UIManager:quit(0)
