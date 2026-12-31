-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- ./luajit <source>/tools/corridor/nightcorners_test.lua <source>   (run from an unpacked koreader-linux release)
-- Night mode on Android: a coloured frame has one colour, its round corners too (ui/widget/container/framecontainer.lua).
local source = arg[1] or "."
require("setupkoenv")
local getenv = os.getenv
os.getenv = function(name) return name == "IS_ANDROID" and "true" or getenv(name) end -- the painter as on Android
package.path = source .. "/frontend/?.lua;" .. package.path
_G.G_defaults = require("luadefaults"):open()
_G.G_reader_settings = require("luasettings"):open(os.tmpname())
package.loaded["device"] = { screen = { scaleBySize = function(_, n) return n end, getWidth = function() return 100 end,
    getHeight = function() return 100 end, getSize = function() return { w = 100, h = 100 } end, getDPI = function() return 160 end } }
local Blitbuffer = require("ffi/blitbuffer")
local FrameContainer = require("ui/widget/container/framecontainer")
local checks, failed = 0, 0
for _, night in ipairs{ 0, 1 } do
    local bb = Blitbuffer.new(80, 60, Blitbuffer.TYPE_BBRGB32)
    bb:fill(Blitbuffer.COLOR_WHITE)
    bb:setInverse(night)
    FrameContainer:new{ background = Blitbuffer.ColorRGB32(10, 83, 181, 0xFF), radius = 16, bordersize = 0, padding = 0, margin = 0,
        width = 80, height = 60, require("ui/widget/widget"):new{ getSize = function() return { w = 1, h = 1 } end, paintTo = function() end } }:paintTo(bb, 0, 0)
    checks = checks + 1
    if bb:getInverse() ~= night then failed = failed + 1 print("FAIL the picture's inversion changed") end
    bb:setInverse(0)
    local middle = bb:getPixel(40, 30)
    for _, at in ipairs{ { 10, 10 }, { 69, 10 }, { 10, 49 }, { 69, 49 } } do
        local c = bb:getPixel(at[1], at[2])
        checks = checks + 1
        if c.r ~= middle.r or c.g ~= middle.g or c.b ~= middle.b then
            failed = failed + 1
            print(("FAIL night %d, corner %d,%d: %d,%d,%d, middle %d,%d,%d"):format(night, at[1], at[2], c.r, c.g, c.b, middle.r, middle.g, middle.b))
        end
    end
end
-- A circle has the colour of a rectangle beside it (play and microphone in voice notes).
for _, night in ipairs{ 0, 1 } do
    local bb = Blitbuffer.new(80, 40, Blitbuffer.TYPE_BBRGB32)
    bb:fill(Blitbuffer.COLOR_WHITE)
    bb:setInverse(night)
    require("apps/kos/winstyle").circle(bb, 20, 20, 12, Blitbuffer.COLOR_BLACK)
    bb:paintRect(50, 10, 20, 20, Blitbuffer.COLOR_BLACK)
    checks = checks + 1
    if bb:getInverse() ~= night then failed = failed + 1 print("FAIL the picture's inversion changed") end
    bb:setInverse(0)
    checks = checks + 1
    if bb:getPixel(20, 20).r ~= bb:getPixel(60, 20).r then failed = failed + 1 print("FAIL night " .. night .. ": the circle has another colour") end
end
print("nightcorners: " .. checks .. " checks, " .. failed .. " failures")
os.exit(failed == 0 and 0 or 1)
