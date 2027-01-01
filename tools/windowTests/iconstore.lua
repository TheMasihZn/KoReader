-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Finished icons on the storage (apps/kos/iconstore.lua): read back they are the same picture at the same place, they are not drawn again,
-- a file broken off at its end keeps what is whole, and a changed icon is drawn anew.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local ffi, BB, lfs = require("ffi"), require("ffi/blitbuffer"), require("libs/libkoreader-lfs")
require("apps/kos/scaling").install(Device)
local Style, Store, RenderImage = require("apps/kos/winstyle"), require("apps/kos/iconstore"), require("ui/renderimage")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
UIManager:scheduleIn(3, function()
    local dir = os.tmpname() os.remove(dir)
    local file = dir .. "/c/kos-icons/drawn.bin"
    lfs.mkdir(dir)
    local icons = {}
    for f in lfs.dir("resources/icons/mdlight") do if f:match("^kos%.app.*%.svg$") and #icons < 12 then icons[#icons + 1] = "resources/icons/mdlight/" .. f end end
    local own = dir .. "/own.svg"
    local function svg(w) local f = io.open(own, "wb") f:write(('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48"><rect x="4" y="4" width="%d" height="20" fill="#d02040"/></svg>'):format(w)) f:close() end
    svg(20)
    icons[#icons + 1] = own
    local drawn, draw = 0, RenderImage.renderSVGImageFile
    RenderImage.renderSVGImageFile = function(...) drawn = drawn + 1 return draw(...) end
    local function page() -- all of them, plain, in a colour and as they are
        local bb = BB.new(900, 200, BB.TYPE_BBRGB32)
        bb:fill(BB.COLOR_WHITE)
        for i, f in ipairs(icons) do
            Style.paintIcon(bb, f, (i - 1) * 64, 4, 52)
            Style.paintIcon(bb, f, (i - 1) * 64, 70, 40, { 40, 120, 220 })
            Style.paintIcon(bb, f, (i - 1) * 64, 130, 33, true)
        end
        local s = ffi.string(bb.data, tonumber(bb.stride) * 200)
        bb:free()
        return s
    end
    for _i, night in ipairs{ false, true } do
        if night then Device.screen:toggleNightMode() end
        Store.reset(file) os.remove(file)
        Style.forgetIcons()
        drawn = 0
        local first = page()
        check(drawn == 3 * #icons, "the first time all are drawn: " .. drawn)
        Store.write()
        Store.reset(file) Style.forgetIcons()
        drawn = 0
        check(page() == first, "read back: the same picture")
        check(drawn == 0, "nothing is drawn again: " .. drawn)
        Store.write() Style.forgetIcons()
        check(page() == first and drawn == 0, "also when the text is gone: " .. drawn)
        local size = lfs.attributes(file, "size")
        local f = io.open(file, "rb") local whole = f:read("*a") f:close()
        f = io.open(file, "wb") f:write(whole:sub(1, -100)) f:close()
        Store.reset(file) Style.forgetIcons()
        check(page() == first and drawn == 1, "broken off: only the last one is drawn: " .. drawn)
        Store.write()
        check(lfs.attributes(file, "size") == size, "and the file is whole again")
        drawn = 0
        svg(8) Style.forgetIcons()
        check(page() ~= first and drawn == 3, "a changed icon is drawn anew: " .. drawn)
        svg(20)
    end
    Store.LIMIT = 1000
    Store.write() Store.reset(file) Style.forgetIcons()
    page() Store.write() Store.put("x|1", { bb = BB.new(8, 8, BB.TYPE_BBRGB32), cx = 0.5, cy = 0.5 }) Store.write()
    check(lfs.attributes(file, "size") < 1000, "too large: it starts anew")
    log(n .. " checks, " .. failed .. " failed")
    os.execute("rm -r '" .. dir .. "'")
    UIManager:quit(failed == 0 and 0 or 1)
end)
