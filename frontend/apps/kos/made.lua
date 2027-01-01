-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What was computed once is kept and only shown afterwards (functions/keptResults.function).

masih, 2027-01-01 20:15: as long as there is space, nothing that was computed once is computed again; one button "Clear space" deletes all of it, and
it is made again when it is needed. Storage stands for computation.

    Made.get(kind, key, make)    the bytes (a string) for this key: read, or made by make() and kept. The key says everything the result depends on.
                                 kept only when reading it costs less than making it did, and while the device has space
    Made.peek(kind, key)         the same, never made: nil when there is none
    Made.drop(kind, key)         done with it for good: its file goes. Without a key: all of this kind
    Made.join{ id, title, files, forget }   a part that keeps its results in files of its own: files() gives their paths, forget() lets go of
                                 what it still has of them in memory
    Made.sizes()                 { { id, title, files, bytes }, … }, bytes of all: what "Clear space" would free
    Made.clear()                 deletes them: files, bytes

Only what can be made again at any time may be here. Files, recordings, settings, sources and what somebody typed never are.
]]
local Made = { LOW = 500e6, PART = 0.05 } -- Android itself calls the storage low at 500 MB or 5 % left, whichever is less; we stop at twice that

local joined, read_ms, room_at, has_room = {}, nil, nil, true

local function lfs() return require("libs/libkoreader-lfs") end
local function data() return Made.root or require("datastorage"):getDataDir() end
local function clock() return require("ui/time").to_ms(require("ui/time").now()) end
local function asSystem(fn, ...)
    local ok, Gate = pcall(require, "apps/kos/filegate")
    if not ok or Made.root then return fn(...) end
    return Gate.as(Gate.SYSTEM, fn, ...)
end

--- pure: the name of a file for a key. Two keys with one name are told apart by the first line of the file.
function Made.name(key)
    local a, b = 5381, 52711
    for i = 1, #key do
        local c = key:byte(i)
        a, b = (a * 33 + c) % 4294967296, (b * 31 + c) % 4294967296
    end
    return ("%08x%08x"):format(a, b)
end

--- pure: is there room to keep more? available and total in bytes
function Made.fits(available, total)
    if not available or not total then return true end
    return available > 2 * math.min(Made.LOW, Made.PART * total)
end

function Made.hasRoom()
    local now = os.time()
    if not room_at or now - room_at > 60 then
        local d = require("util").diskUsage(data())
        room_at, has_room = now, Made.fits(d.available, d.total)
    end
    return has_room
end

local function path(kind, key) return ("%s/cache/made/%s/%s"):format(data(), kind, Made.name(key)) end

-- Measured on a computer: a picture of the whole screen read as it is 0.9 ms and 4.2 MB, packed by zstd 1.3 ms and 88 kB, as PNG 9 ms.
local function taken(p, n) -- the memory came from C; a buffer that owns it gives it back
    local BB = require("ffi/blitbuffer")
    local owner = BB.new(tonumber(n), 1, BB.TYPE_BB8, p)
    owner:setAllocated(1)
    local out = require("ffi").string(p, n)
    owner:free()
    return out
end
local function pack(bytes)
    if #bytes < 4096 then return bytes end
    local out = taken(require("ffi/zstd").zstd_compress(require("ffi").cast("const uint8_t *", bytes), #bytes, 1))
    if #out < 0.9 * #bytes then return out, true end
    return bytes
end
local function unpack_(bytes) return taken(require("ffi/zstd").zstd_uncompress(bytes, #bytes)) end

local function plain(key) return (key:gsub("[\r\n]", " ")) end

function Made.peek(kind, key)
    return asSystem(function()
        local f = io.open(path(kind, key), "rb")
        if not f then return nil end
        local at = clock()
        local head, how, bytes = f:read("*l"), f:read(1), f:read("*a")
        f:close()
        if head ~= plain(key) then return nil end -- another key with the same name
        if how == "z" then
            local ok, out = pcall(unpack_, bytes)
            bytes = ok and out or nil
        elseif how ~= "r" then bytes = nil end
        local ms = clock() - at
        read_ms = read_ms and 0.8 * read_ms + 0.2 * ms or ms
        return bytes
    end)
end

function Made.get(kind, key, make)
    local bytes = Made.peek(kind, key)
    if bytes then return bytes, "read" end
    local at = clock()
    bytes = make()
    if type(bytes) ~= "string" then return bytes, "made" end
    if clock() - at <= (read_ms or 0) or not Made.hasRoom() then return bytes, "made" end -- cheaper to make than to read
    asSystem(function()
        local file = path(kind, key)
        require("util").makePath(file:match("^(.*)/"))
        local f = io.open(file .. ".new", "wb")
        if not f then return end
        local small, packed = pack(bytes)
        local ok = f:write(plain(key), "\n", packed and "z" or "r", small)
        ok = f:close() and ok
        if ok then os.rename(file .. ".new", file) else os.remove(file .. ".new") end
    end)
    return bytes, "made"
end

local function under(dir, fits, out)
    out = out or {}
    if lfs().attributes(dir, "mode") ~= "directory" then return out end
    for name in lfs().dir(dir) do
        if name ~= "." and name ~= ".." then
            local p = dir .. "/" .. name
            local mode = lfs().symlinkattributes(p, "mode")
            if mode == "directory" then if not fits then under(p, nil, out) end
            elseif mode == "file" and (not fits or name:match(fits)) then out[#out + 1] = p end
        end
    end
    return out
end
Made.under = under

function Made.drop(kind, key)
    asSystem(function()
        if key then os.remove(path(kind, key)) return end
        for _i, p in ipairs(under(data() .. "/cache/made/" .. kind)) do os.remove(p) end
    end)
end

function Made.join(part)
    for i, p in ipairs(joined) do if p.id == part.id then joined[i] = part return end end
    joined[#joined + 1] = part
end

local function cache(dir, fits) return function() return under(data() .. "/cache" .. dir, fits) end end
local function loaded(name, fn) return function() local m = package.loaded[name] if m then fn(m) end end end

Made.join{ id = "icons", title = "Icons", files = cache("/kos-icons"), forget = function()
    loaded("apps/kos/iconstore", function(m) m.reset() end)()
    loaded("apps/kos/appicons", function(m) m.lookAgain() end)()
end }
Made.join{ id = "pages", title = "Icons of pages", files = cache("/pages", "%.svg$") }
Made.join{ id = "windows", title = "Last pictures of windows", files = cache("/lastframe") }
Made.join{ id = "table", title = "Still pictures of the endless table", files = function() return under(data() .. "/settings/wall", "%.still$") end }
Made.join{ id = "thumbs", title = "Previews of files", files = cache("/kosThumbs", "%.png$") }
Made.join{ id = "ground", title = "Backgrounds", files = cache("", "^wallpaper%-.*%.raw$") }
Made.join{ id = "books", title = "Layout of books", files = cache("/cr3cache") }
Made.join{ id = "made", title = "Other results", files = cache("/made") }

function Made.sizes()
    return asSystem(function()
        local out, all = {}, 0
        for _i, part in ipairs(joined) do
            local ok, files = pcall(part.files)
            local o = { id = part.id, title = part.title, files = 0, bytes = 0 }
            for _j, p in ipairs(ok and files or {}) do
                o.files, o.bytes = o.files + 1, o.bytes + (lfs().attributes(p, "size") or 0)
            end
            all = all + o.bytes
            out[#out + 1] = o
        end
        table.sort(out, function(a, b) return a.bytes > b.bytes end)
        return out, all
    end)
end

function Made.clear()
    return asSystem(function()
        local n, bytes = 0, 0
        for _i, part in ipairs(joined) do
            if part.forget then pcall(part.forget) end
            local ok, files = pcall(part.files)
            for _j, p in ipairs(ok and files or {}) do
                local size = lfs().attributes(p, "size") or 0
                if os.remove(p) then n, bytes = n + 1, bytes + size end
            end
        end
        room_at = nil
        return n, bytes
    end)
end

--- The button: says what would go and how much it is, then does it.
function Made.ask(done)
    local _ = require("gettext")
    local T, UIManager = require("ffi/util").template, require("ui/uimanager")
    local friendly = require("util").getFriendlySize
    local parts, all = Made.sizes()
    local lines = {}
    for _i, p in ipairs(parts) do if p.bytes > 0 then lines[#lines + 1] = _(p.title) .. ": " .. friendly(p.bytes) end end
    if #lines == 0 then return UIManager:show(require("ui/widget/infomessage"):new{ text = _("Nothing is kept that could be made again.") }) end
    UIManager:show(require("ui/widget/confirmbox"):new{
        text = T(_("Free %1?\n\n%2\n\nAll of it is made again when it is needed. Your own files stay."), friendly(all), table.concat(lines, "\n")),
        ok_text = _("Clear space"),
        ok_callback = function()
            local _n, bytes = Made.clear()
            UIManager:show(require("ui/widget/infomessage"):new{ text = T(_("%1 are free again."), friendly(bytes)), timeout = 4 })
            if done then done() end
        end,
    })
end

return Made
