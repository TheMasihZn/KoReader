-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Finished icons on the storage: drawn once, afterwards only read (functions/iconStore.function).

Drawing an icon from its lines and finding its centre takes long, and each start of UniOS did it again for every icon of the screen.

    IconStore.get(key)           { bb, straight, cx, cy, signs } or nil
    IconStore.put(key, icon)     the same; written a few seconds later, when nothing is going on

The key says everything the picture depends on: file, its date and size, pixels, colour (apps/kos/winstyle.lua). One file only grows,
cache/kos-icons/drawn.bin: for each icon a line (key, type, width, height, straight, centre, signs, length), then its pixels as they lie in
memory. What is broken off at its end is left out; over LIMIT it starts anew.
]]
local ffi = require("ffi")

local IconStore = { LIMIT = 12e6, LARGEST = 200 * 200, WAIT = 4 }

local index, text, size, new, path = nil, nil, 0, {}, nil

local function file() return path or require("datastorage"):getDataDir() .. "/cache/kos-icons/drawn.bin" end

--- Pure: key -> { at = where the pixels begin, … }; second: how much of the text is whole.
function IconStore.read(whole)
    local out, at = {}, 1
    while true do
        local line, from = whole:match("^(i1\t[^\n]*)\n()", at)
        if not line then break end
        local f = {}
        for v in line:gmatch("[^\t]+") do f[#f + 1] = v end
        local bytes = tonumber(f[#f])
        if not bytes or #f < 9 or from + bytes - 1 > #whole then break end
        local icon = { at = from, bytes = bytes, type = tonumber(f[3]), w = tonumber(f[4]), h = tonumber(f[5]), straight = f[6] == "1", cx = tonumber(f[7]), cy = tonumber(f[8]) }
        if f[9] ~= "-" then
            icon.signs = {}
            for a, b, c in f[9]:gmatch("([^ ,]+),([^ ,]+),([^ ,]+)") do icon.signs[#icon.signs + 1] = { tonumber(a), tonumber(b), tonumber(c) } end
        end
        out[f[2]] = icon
        at = from + bytes
    end
    return out, at - 1
end

function IconStore.line(key, icon, bytes)
    local signs = {}
    for i, s in ipairs(icon.signs or {}) do signs[i] = ("%.9g,%.9g,%.9g"):format(s[1], s[2], s[3]) end
    return table.concat({ "i1", key, tonumber(icon.bb:getType()), icon.bb:getWidth(), icon.bb:getHeight(), icon.straight and 1 or 0,
        ("%.12g"):format(icon.cx), ("%.12g"):format(icon.cy), signs[1] and table.concat(signs, " ") or "-", bytes }, "\t") .. "\n"
end

local function load()
    if index then return end
    index, size = {}, 0
    local f = io.open(file(), "rb")
    if not f then return end
    local whole = f:read("*a") or ""
    f:close()
    local good
    index, good = IconStore.read(whole)
    text, size = whole, good
    if good < #whole then -- broken off: only the whole part stays
        f = io.open(file() .. ".tmp", "wb")
        if f and f:write(whole:sub(1, good)) and f:close() then os.rename(file() .. ".tmp", file()) end
    end
end

local function plain(bb, bytes) return bb:getRotation() == 0 and bb:getInverse() == 0 and tonumber(bb.stride) * bb:getHeight() == bytes end

function IconStore.get(key)
    load()
    local e = index[key]
    if not e then return end
    local pixels, from = text, e.at - 1
    if not pixels then
        local f = io.open(file(), "rb")
        if not f then index[key] = nil return end
        f:seek("set", from)
        pixels, from = f:read(e.bytes), 0
        f:close()
    end
    local bb = require("ffi/blitbuffer").new(e.w, e.h, e.type)
    if not pixels or #pixels < from + e.bytes or not plain(bb, e.bytes) then bb:free() index[key] = nil return end
    ffi.copy(bb.data, ffi.cast("const uint8_t *", pixels) + from, e.bytes)
    return { bb = bb, straight = e.straight, cx = e.cx, cy = e.cy, signs = e.signs }
end

--- Writes what is new. By itself WAIT seconds after the last one; the text that was read goes then too.
function IconStore.write()
    text = nil
    if #new == 0 then return end
    local list = new
    new = {}
    local sum = 0
    for _i, e in ipairs(list) do sum = sum + #e.line + #e.pixels end
    local lfs = require("libs/libkoreader-lfs")
    local dir = file():match("^(.*)/")
    lfs.mkdir(dir:match("^(.*)/")) lfs.mkdir(dir)
    local afresh = size + sum > IconStore.LIMIT
    local f = io.open(file(), afresh and "wb" or "ab")
    if not f then return end
    if afresh then index, size = {}, 0 end
    for _i, e in ipairs(list) do
        f:write(e.line, e.pixels)
        index[e.key] = { at = size + #e.line + 1, bytes = #e.pixels, type = e.type, w = e.w, h = e.h, straight = e.straight, cx = e.cx, cy = e.cy, signs = e.signs }
        size = size + #e.line + #e.pixels
    end
    f:close()
end

function IconStore.put(key, icon)
    load()
    local bb = icon.bb
    local w, h = bb:getWidth(), bb:getHeight()
    local bytes = tonumber(bb.stride) * h
    if index[key] or w * h > IconStore.LARGEST or key:find("[\t\n]") or not plain(bb, bytes) then return end
    new[#new + 1] = { key = key, line = IconStore.line(key, icon, bytes), pixels = ffi.string(bb.data, bytes), type = tonumber(bb:getType()), w = w, h = h,
        straight = icon.straight and true or false, cx = icon.cx, cy = icon.cy, signs = icon.signs }
    IconStore.later()
end

function IconStore.later()
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(IconStore.write)
    UIManager:scheduleIn(IconStore.WAIT, IconStore.write)
end

--- For the test.
function IconStore.reset(where) index, text, size, new, path = nil, nil, 0, {}, where end

return IconStore
