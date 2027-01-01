-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What was computed once is kept and only shown afterwards (functions/keptResults.function).

masih, 2027-01-01 20:15: as long as there is space, nothing that was computed once is computed again; one button "Clear space" deletes all of it, and
it is made again when it is needed. Storage stands for computation.

    Made.get(kind, key, make)    the bytes (a string) for this key: read, or made by make() and kept. The key says everything the result depends on.
                                 kept only when reading it costs less than making it did. When space is short, what is worth least for its
                                 size goes first (functions/keepOrCompute.function); if that is not enough, nothing goes and nothing is kept
    Made.peek(kind, key)         the same, never made: nil when there is none
    Made.drop(kind, key)         done with it for good: its file goes. Without a key: all of this kind
    Made.join{ id, title, files, forget }   a part that keeps its results in files of its own: files() gives their paths, forget() lets go of
                                 what it still has of them in memory
    Made.sizes()                 { { id, title, files, bytes }, … }, bytes of all: what "Clear space" would free
    Made.clear()                 deletes them: files, bytes

Only what can be made again at any time may be here. Files, recordings, settings, sources and what somebody typed never are.
]]
local Made = { LOW = 500e6, PART = 0.05 } -- Android itself calls the storage low at 500 MB or 5 % left, whichever is less; we stop at twice that

local joined, read_ms, room_at, spare = {}, nil, nil, math.huge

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

--- pure: how many bytes may still be kept (below 0: too little is free). available and total in bytes
function Made.spare(available, total)
    if not available or not total then return math.huge end
    return available - 2 * math.min(Made.LOW, Made.PART * total)
end
function Made.fits(available, total) return Made.spare(available, total) > 0 end

function Made.disk() local d = require("util").diskUsage(data()) return d.available, d.total end -- statvfs: Android is not asked

local function room()
    local now = os.time()
    if not room_at or now - room_at > 60 then room_at, spare = now, Made.spare(Made.disk()) end
    return spare
end
function Made.hasRoom() return room() > 0 end

local function path(kind, key) return ("%s/cache/made/%s/%s"):format(data(), kind, Made.name(key)) end

---------------------------------------------------------------- what goes first when space is short

local order, level, index_of, waiting, scanned = {}, 0, nil, false, false -- "kind/name" -> { n =, h =, b = }

--- pure: what a file is worth for its size. level: the worth of the last one that went, so that what is no longer used ages by itself.
function Made.worth(l, n, make, read, bytes) return l + n * math.max(0, make - read) / math.max(1, bytes) end

local function indexFile() return data() .. "/cache/made/order.tsv" end
local function index()
    if index_of == data() then return order end
    order, level, index_of, scanned = {}, 0, data(), false
    local f = io.open(indexFile(), "r")
    if f then
        level = tonumber(f:read("*l")) or 0
        for line in f:lines() do
            local id, n, h, b = line:match("^([^\t]+)\t(%d+)\t(%S+)\t(%d+)$")
            if id then order[id] = { n = tonumber(n), h = tonumber(h) or 0, b = tonumber(b) } end
        end
        f:close()
    end
    return order
end

--- Writes the index. A few seconds after the last change, not at each use; what is lost with it only counts as not used yet.
function Made.flush()
    waiting = false
    if not index_of or index_of ~= data() or not next(order) then return end
    asSystem(function()
        local f = io.open(indexFile() .. ".new", "w")
        if not f then return end
        f:write(("%.9g\n"):format(level))
        for id, o in pairs(order) do f:write(("%s\t%d\t%.9g\t%d\n"):format(id, o.n, o.h, o.b)) end
        if f:close() then os.rename(indexFile() .. ".new", indexFile()) end
    end)
end
local function later()
    local UIManager = package.loaded["ui/uimanager"] -- not there where only is calculated
    if waiting or not UIManager then return end
    waiting = true
    UIManager:scheduleIn(5, Made.flush)
end

local function used(kind, key, make, read, bytes)
    local all, id = index(), kind .. "/" .. Made.name(key)
    local o = all[id] or { n = 0 }
    o.n, o.b = o.n + 1, bytes
    o.h = Made.worth(level, o.n, make, read, bytes)
    all[id] = o
    later()
end

--- Makes room for `bytes` that are worth h: what is worth less goes, the least first. Nothing goes when all of that would not be enough.
local function makeRoom(bytes, h)
    local need = bytes - room()
    if need <= 0 then return true end
    local all, base = index(), data() .. "/cache/made/"
    if not scanned then -- files the index doesn't know, and entries without a file
        scanned = true
        local there = {}
        for _i, p in ipairs(Made.under(base:sub(1, -2))) do
            local id = p:sub(#base + 1)
            if id:match("^.+/%x+$") then
                there[id] = true
                all[id] = all[id] or { n = 0, h = 0, b = lfs().attributes(p, "size") or 0 }
            end
        end
        for id in pairs(all) do if not there[id] then all[id] = nil end end
    end
    local list, sum = {}, 0
    for id, o in pairs(all) do if o.h < h then list[#list + 1] = id sum = sum + o.b end end
    if sum < need then return false end
    table.sort(list, function(a, b) if all[a].h ~= all[b].h then return all[a].h < all[b].h end return a < b end)
    for _i, id in ipairs(list) do
        if need <= 0 then break end
        local o = all[id]
        if os.remove(base .. id) then need, spare = need - o.b, spare + o.b end
        level, all[id] = math.max(level, o.h), nil
    end
    later()
    return need <= 0
end

-- Measured on a computer: a picture of the whole screen read as it is 0.9 ms and 4.2 MB, packed by zstd 1.3 ms and 88 kB, as PNG 9 ms.
local function take(p, n) -- memory that zstd asked C for: a buffer that owns it gives it back (no direct call of C here)
    local BB = require("ffi/blitbuffer")
    local owner = BB.new(n, 1, BB.TYPE_BB8, p)
    owner:setAllocated(1)
    local out = require("ffi").string(p, n)
    owner:free()
    return out
end
local function pack(bytes)
    if #bytes < 4096 then return bytes end
    local ffi, zstd = require("ffi"), require("ffi/zstd")
    local p, n = zstd.zstd_compress(ffi.cast("const uint8_t *", bytes), #bytes, 1)
    local out = take(p, tonumber(n))
    if #out < 0.9 * #bytes then return out, true end
    return bytes
end
local function unpack_(bytes)
    local p, n = require("ffi/zstd").zstd_uncompress(bytes, #bytes)
    return take(p, tonumber(n))
end

local function plain(key) return (key:gsub("[\r\n]", " ")) end

function Made.peek(kind, key)
    return asSystem(function()
        local f = io.open(path(kind, key), "rb")
        if not f then return nil end
        local at = clock()
        local head, made, how, bytes = f:read("*l"), tonumber(f:read(9) or ""), f:read(1), f:read("*a") -- made: ms
        f:close()
        local size = #bytes
        if head ~= plain(key) then return nil end -- another key with the same name
        if how == "z" then
            local ok, out = pcall(unpack_, bytes)
            bytes = ok and out or nil
        elseif how ~= "r" then bytes = nil end
        if not made or not bytes then return nil end
        local ms = clock() - at
        read_ms = read_ms and 0.8 * read_ms + 0.2 * ms or ms
        used(kind, key, made, ms, size)
        return bytes
    end)
end

function Made.get(kind, key, make)
    local bytes = Made.peek(kind, key)
    if bytes then return bytes, "read" end
    local at = clock()
    bytes = make()
    if type(bytes) ~= "string" then return bytes, "made" end
    local ms = clock() - at
    if ms <= (read_ms or 0) then return bytes, "made" end -- cheaper to make than to read
    asSystem(function()
        local small, packed = pack(bytes)
        if not makeRoom(#small, Made.worth(level, 1, ms, read_ms or 0, #small)) then return end
        local file = path(kind, key)
        require("util").makePath(file:match("^(.*)/"))
        local f = io.open(file .. ".new", "wb")
        if not f then return end
        local ok = f:write(plain(key), "\n", ("%9.1f"):format(math.min(ms, 9999999)), packed and "z" or "r", small)
        ok = f:close() and ok
        if not ok then os.remove(file .. ".new") return end
        os.rename(file .. ".new", file)
        spare = spare - #small
        used(kind, key, ms, read_ms or 0, #small)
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
        local all, id = index(), key and kind .. "/" .. Made.name(key)
        room_at = nil
        later()
        if key then os.remove(path(kind, key)) all[id] = nil return end
        for _i, p in ipairs(under(data() .. "/cache/made/" .. kind)) do os.remove(p) end
        for k in pairs(all) do if k:sub(1, #kind + 1) == kind .. "/" then all[k] = nil end end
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
        room_at, order, level, index_of = nil, {}, 0, nil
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
