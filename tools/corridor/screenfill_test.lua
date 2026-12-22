-- lua tools/corridor/screenfill_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
-- stand-ins for KOReader's blitbuffer and settings
local function rgb32(r, g, b, a)
    return { r = r, g = g, b = b, a = a, invert = function(c) return rgb32(255 - c.r, 255 - c.g, 255 - c.b, c.a) end }
end
package.loaded["ffi/blitbuffer"] = { COLOR_WHITE = { white = true }, ColorRGB32 = rgb32 }
G_reader_settings = { readSetting = function() return nil end, saveSetting = function() end }
local SF = dofile("frontend/apps/kos/screenfill.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local function fakeBB(w, h)
    local bb = { w = w, h = h, painted = {} }
    function bb:getWidth() return self.w end
    function bb:getHeight() return self.h end
    function bb:paintRect(x, y, pw, ph, c) self.painted[#self.painted + 1] = { x, y, pw, ph, c, "rect" } end
    function bb:paintRectRGB32(x, y, pw, ph, c) self.painted[#self.painted + 1] = { x, y, pw, ph, c, "rgb" } end
    return bb
end

-- a framebuffer whose setViewport fills white (as KOReader's does) and resize makes a new buffer
local fb = { full_bb = nil, bb = fakeBB(1812, 2176), night_mode = false, calls = 0 }
function fb:setViewport(vp)
    self.calls = self.calls + 1
    self.full_bb = self.full_bb or self.bb
    self.viewport = vp
    self.full_bb:paintRect(0, 0, self.full_bb.w, self.full_bb.h, { white = true })
    return "vp-result"
end
function fb:resize() self.bb = fakeBB(900, 2176); self.full_bb = nil end

SF.install(fb)
SF.install(fb) -- twice: wraps once
check("setViewport still returns", fb:setViewport({ x = 0, y = 0, w = 1812, h = 1300 }) == "vp-result")
check("original called once per call", fb.calls == 1)
local last = fb.full_bb.painted[#fb.full_bb.painted]
check("whole buffer painted after the white fill", last[1] == 0 and last[2] == 0 and last[3] == 1812 and last[4] == 2176)
check("painted with the theme (material rgb), not white", last[6] == "rgb" and not (last[5] and last[5].white))

fb:resize()
local p = fb.bb.painted[#fb.bb.painted]
check("resized buffer painted too", p and p[3] == 900 and p[4] == 2176)

-- night mode picks a different (dark) colour than day
local day = SF.color(false)
local night = SF.color(true)
check("day and night colours differ", day.r ~= night.r)
check("night colour is pre-inverted dark (bright in the buffer)", night.r > 200)

-- classic style keeps white
G_reader_settings = { readSetting = function(_, k) if k == "kos_themes" then return { default = { style = "classic" }, apps = {}, saved = {} } end end, saveSetting = function() end }
package.loaded["apps/kos/theme"] = nil
check("classic style -> white", SF.color(false).white == true)

print(string.format("screenfill_test: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
