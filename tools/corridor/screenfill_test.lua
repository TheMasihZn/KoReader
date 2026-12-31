-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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

-- flat: by day and by night the same paper, which night mode turns dark on its way to the screen
local day = SF.color(false)
local night = SF.color(true)
check("day and night are the same paper", day.r == night.r)
check("night colour is pre-inverted dark (bright in the buffer)", night.r > 200)

-- classic style keeps white
G_reader_settings = { readSetting = function(_, k) if k == "kos_themes" then return { default = { style = "classic" }, apps = {}, saved = {} } end end, saveSetting = function() end }
package.loaded["apps/kos/theme"] = nil
check("classic style -> white", SF.color(false).white == true)

-- with the gradient of ui/sky.lua the page is white paper, also at night: any other colour is ink there
package.loaded["apps/kos/ui/sky"] = { active = function() return true end }
check("gradient: white at night too", SF.color(true).white == true)
package.loaded["apps/kos/ui/sky"] = nil

-- quiet setViewport: a buffer that can make viewports gets no white fill and no refresh
G_reader_settings = { readSetting = function() return nil end, saveSetting = function() end, isTrue = function() return false end }
package.loaded["apps/kos/theme"] = nil
local fb2 = { bb = fakeBB(1000, 2000), screen_size = { w = 1000, h = 2000 }, refreshed = 0, orig = 0 }
fb2.bb.viewport = function(self, x, y, w, h) return { vp = { x, y, w, h } } end
function fb2:setViewport() self.orig = self.orig + 1 end
function fb2:refreshFull() self.refreshed = self.refreshed + 1 end
SF.install(fb2)
fb2:setViewport({ x = 0, y = 0, w = 1000, h = 1400 })
check("quiet: KOReader's white-filling setViewport not called", fb2.orig == 0)
check("quiet: no immediate refresh", fb2.refreshed == 0)

-- folding: resize only replaces `bb` (as framebuffer_android does), the old viewport must go
local function vp(_, x, y, w, h) return { vp = { x, y, w, h } } end
local fb3 = { bb = fakeBB(1812, 2176), screen_size = { w = 1812, h = 2176 } }
fb3.bb.viewport = vp
function fb3:setViewport() end
function fb3:getRawSize() return { w = self.bb:getWidth(), h = self.bb:getHeight() } end
function fb3:resize()
    self.resized_from = self.bb
    self.bb = fakeBB(904, 2316)
    self.bb.viewport = vp
end
SF.install(fb3)
local unfolded = fb3.bb
fb3:setViewport({ x = 0, y = 0, w = 1812, h = 2006 })
fb3:resize()
check("folded: the old buffer is what gets replaced", fb3.resized_from == unfolded)
check("folded: no old buffer or viewport left", fb3.full_bb == nil and fb3.viewport == nil)
check("folded: new screen size", fb3.screen_size.w == 904 and fb3.screen_size.h == 2316)
check("folded: a taller viewport fits", pcall(fb3.setViewport, fb3, { x = 0, y = 0, w = 904, h = 2146 })
    and fb3.full_bb:getHeight() == 2316)
-- resize shows no white picture: KOReader's own update waits, then the old picture on the background
do
    local shown, copied = 0, nil
    local fb4 = { bb = fakeBB(720, 1504), screen_size = { w = 720, h = 1504 } }
    local copy = { getWidth = function() return 720 end, getHeight = function() return 1504 end, free = function(self) self.freed = true end }
    fb4.bb.getRotation = function() return 0 end
    fb4.bb.copy = function() return copy end
    local mt = { __index = { _updateWindow = function(self) shown = shown + 1; copied = self.bb.from end } }
    setmetatable(fb4, mt)
    local white
    local function resizeTo(w, h) return function(self)
        self.bb = fakeBB(w, h)
        self.bb.blitFrom = function(bb, src, _, _, _, _, bw, bh) bb.from = { src, bw, bh } end
        self:_updateWindow(); white = shown
    end end
    fb4.resize = resizeTo(720, 850)
    SF.install(fb4)
    fb4:resize()
    check("resize: KOReader's white picture not shown", white == 0 and shown == 1)
    check("resize: the old picture stays, cut to the new height", copied and copied[1] == copy and copied[3] == 850 and copy.freed)
    check("resize: updating works again", rawget(fb4, "_updateWindow") == nil)
end
check("quiet: viewport set", fb2.viewport.h == 1400 and fb2.bb.vp[4] == 1400 and fb2.full_bb.w == 1000)
local only = fb2.full_bb.painted
check("quiet: only the strip below painted", #only == 1 and only[1][2] == 1400 and only[1][4] == 600)
check("quiet: bad viewport still an error", not pcall(fb2.setViewport, fb2, { x = 0, y = 0, w = 1000, h = 2001 }))
-- outside(): all four sides
local r = SF.outside(100, 100, { x = 10, y = 20, w = 70, h = 50 })
check("outside: four strips", #r == 4)
local area = 0
for _, q in ipairs(r) do area = area + q[3] * q[4] end
check("outside: strips cover exactly the rest", area == 100 * 100 - 70 * 50)
check("outside: full viewport -> nothing", #SF.outside(100, 100, { x = 0, y = 0, w = 100, h = 100 }) == 0)

print(string.format("screenfill_test: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
