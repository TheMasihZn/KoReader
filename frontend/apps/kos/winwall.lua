-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The drawn wallpaper of the Windows look without visible steps. A screen has 256 levels of each colour, and over a
large area a gradient shows them as stripes. So every pixel is computed by itself and rounded with a little noise,
less than one level: the stripes dissolve, and the noise itself can't be seen.

That is a few million pixels, so it is done once for each screen size and for day and night, in small pieces while
nothing else runs, and kept as a file (<data>/cache/wallpaper-<w>x<h>-<day|night>.raw, the pixels as they are).
Until it is ready a quarter-size drawing, made larger, stands in.

    Wall.draw(bb, w, h, dark)    fills bb; calls UIManager to paint the desktop again when the fine one is ready
    Wall.level(value, noise)     pure: value 0..255 with noise 0..1 to a whole level
]]

local Wall = {
    VERSION = 1,  -- of the drawing; raise it when Style.wallpaperColour changes
    KEEP = 4,     -- files: two screens of a folding phone, by day and by night
    SLICE = 0.008, -- seconds of work at a time
}

--- Rounds up as often as the part after the point says, so that the average over some pixels is the value itself.
function Wall.level(value, noise)
    local n = math.floor(value + noise)
    if n < 0 then return 0 elseif n > 255 then return 255 end
    return n
end

local function pathOf(w, h, dark)
    return ("%s/cache/wallpaper-%dx%d-%s.raw"):format(require("datastorage"):getDataDir(), w, h, dark and "night" or "day")
end

local function rawSize(bb) return tonumber(bb.stride) * bb:getHeight() end

--- Reads a finished drawing into bb. The first bytes say for which version and stride it was made.
local function load(bb, path)
    local f = io.open(path, "rb")
    if not f then return false end
    local head = ("UNIW %d %d\n"):format(Wall.VERSION, tonumber(bb.stride))
    local ok = f:read(#head) == head
    if ok then
        local ffi = require("ffi")
        local data, at, size = ffi.cast("uint8_t *", bb.data), 0, rawSize(bb)
        while at < size do
            local piece = f:read(math.min(size - at, 1048576))
            if not piece then break end
            ffi.copy(data + at, piece, #piece)
            at = at + #piece
        end
        ok = at == size
    end
    f:close()
    return ok
end

local function save(bb, path)
    local util, lfs = require("util"), require("libs/libkoreader-lfs")
    local dir = path:match("^(.*)/")
    util.makePath(dir)
    local old = {}
    for name in lfs.dir(dir) do
        if name:match("^wallpaper%-.*%.raw") then
            local file = dir .. "/" .. name
            old[#old + 1] = { file = file, time = lfs.attributes(file, "modification") or 0 }
        end
    end
    table.sort(old, function(a, b) return a.time > b.time end)
    for i = Wall.KEEP, #old do os.remove(old[i].file) end
    local ffi = require("ffi")
    local f = io.open(path .. ".new", "wb")
    if not f then return end
    local data, size = ffi.cast("const char *", bb.data), rawSize(bb)
    local ok = f:write(("UNIW %d %d\n"):format(Wall.VERSION, tonumber(bb.stride)))
    for at = 0, size - 1, 1048576 do
        ok = ok and f:write(ffi.string(data + at, math.min(size - at, 1048576)))
    end
    ok = f:close() and ok
    if ok then os.rename(path .. ".new", path) else os.remove(path .. ".new") end
end

--- A stand-in at a quarter of the size, made larger.
local function rough(bb, w, h, dark)
    local Blitbuffer = require("ffi/blitbuffer")
    local wallpaperAt = require("apps/kos/winstyle").wallpaperAt
    local sw, sh = math.max(2, math.ceil(w / 4)), math.max(2, math.ceil(h / 4))
    local small = Blitbuffer.new(sw, sh, Blitbuffer.TYPE_BBRGB32)
    for y = 0, sh - 1 do
        for x = 0, sw - 1 do
            local r, g, b = wallpaperAt(x / (sw - 1), y / (sh - 1), dark)
            if dark then r, g, b = 255 - r, 255 - g, 255 - b end
            small:setPixel(x, y, Blitbuffer.ColorRGB32(r, g, b, 0xFF))
        end
    end
    small = require("ui/renderimage"):scaleBlitBuffer(small, w, h, true)
    bb:blitFrom(small, 0, 0, 0, 0, w, h)
    small:free()
end

local job -- the drawing that is being made

--- Computes the drawing row by row; `pause()` is asked after each row and may yield.
function Wall.compute(bb, w, h, dark, pause)
    local ffi = require("ffi")
    local Style = require("apps/kos/winstyle")
    local colour, level = Style.wallpaperColour, Wall.level
    local folds = ffi.new("double[?]", 5 * w)
    for x = 0, w - 1 do
        local edges = Style.wallpaperFolds(x / math.max(1, w - 1))
        for i = 1, 5 do folds[5 * x + i - 1] = edges[i] end
    end
    local data, stride = ffi.cast("uint8_t *", bb.data), tonumber(bb.stride)
    local seed = 1
    for y = 0, h - 1 do
        local row, v = data + y * stride, y / math.max(1, h - 1)
        for x = 0, w - 1 do
            local f = 5 * x
            local r, g, b = colour(v, dark, folds[f], folds[f + 1], folds[f + 2], folds[f + 3], folds[f + 4])
            seed = (seed * 16807) % 2147483647
            local noise = seed / 2147483647 -- one for all three, so that the noise has no colour of its own
            r, g, b = level(r, noise), level(g, noise), level(b, noise)
            if dark then r, g, b = 255 - r, 255 - g, 255 - b end -- night mode inverts the whole screen
            row[4 * x], row[4 * x + 1], row[4 * x + 2], row[4 * x + 3] = r, g, b, 0xFF
        end
        if pause then pause() end
    end
end

local function step()
    local mine = job
    if not mine then return end
    local UIManager = require("ui/uimanager")
    local ok, err = coroutine.resume(mine.thread)
    if job ~= mine then return end
    if not ok then
        require("logger").warn("Wallpaper:", err)
        mine.bb:free()
        job = nil
    elseif coroutine.status(mine.thread) == "dead" then
        job = nil
        if pcall(save, mine.bb, mine.path) then require("apps/kos/winstyle").forgetWallpaper() end
        mine.bb:free()
        UIManager:broadcastEvent(require("ui/event"):new("WallpaperReady"))
    else
        UIManager:scheduleIn(0.03, step)
    end
end

--- Fills bb with the drawing for w x h.
function Wall.draw(bb, w, h, dark)
    local path = pathOf(w, h, dark)
    if load(bb, path) then return end
    rough(bb, w, h, dark)
    if job then return end -- one after the other: when it is ready, everything is drawn again and asks for the next
    local Blitbuffer = require("ffi/blitbuffer")
    local fine = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
    local clock = os.clock
    job = { path = path, bb = fine, thread = coroutine.create(function()
        local began = clock()
        Wall.compute(fine, w, h, dark, function()
            if clock() - began > Wall.SLICE then
                coroutine.yield()
                began = clock()
            end
        end)
    end) }
    require("ui/uimanager"):scheduleIn(1, step)
end

return Wall
