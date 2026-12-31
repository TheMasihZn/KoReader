-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q pixels: any bytes as a colour image and back, losslessly. Used for `.integral.png` when an
integral grows large (masih: information encoded in colour space; every pixel is one letter of
an alphabet of 2^24 colours, the image is the file). Pure Lua (5.1-5.5, LuaJIT).

Image: PNG, 8-bit RGB, WIDTH pixels wide. Each pixel holds 3 bytes (R, G, B). The first two
pixels hold a header: "QI" + 4 bytes big-endian length of the data. The rest is the data,
padded with zeros. Every row uses PNG filter 0 and the image data is stored, not deflated, so
any PNG viewer shows it and decode() reads it back without a zlib library.
]]

local QPixels = {}

QPixels.WIDTH = 512
QPixels.MAGIC = "QI"

-- bit operations on 32-bit unsigned numbers (bit library when there is one)
local bxor, band, rshift
local ok, bitlib = pcall(require, "bit")
if ok and bitlib then
    bxor = function(a, b) return bitlib.bxor(a, b) % 4294967296 end
    band = function(a, b) return bitlib.band(a, b) % 4294967296 end
    rshift = function(a, n) return bitlib.rshift(a, n) % 4294967296 end
else
    -- Lua 5.3+: native operators (compiled from text so older parsers do not choke on them)
    local okl, f = pcall(load, "return function(a, b) return (a ~ b) & 0xffffffff end, "
        .. "function(a, b) return (a & b) & 0xffffffff end, function(a, n) return (a >> n) & 0xffffffff end")
    if okl and type(f) == "function" then
        local okf, x, y, z = pcall(f)
        if okf then bxor, band, rshift = x, y, z end
    end
    if not bxor then
        bxor = function(a, b)
            local r, p = 0, 1
            for _ = 1, 32 do
                local x, y = a % 2, b % 2
                if x ~= y then r = r + p end
                a, b, p = (a - x) / 2, (b - y) / 2, p * 2
            end
            return r
        end
        band = function(a, b)
            local r, p = 0, 1
            for _ = 1, 32 do
                local x, y = a % 2, b % 2
                if x == 1 and y == 1 then r = r + p end
                a, b, p = (a - x) / 2, (b - y) / 2, p * 2
            end
            return r
        end
        rshift = function(a, n) return math.floor(a / 2 ^ n) end
    end
end

local CRC
local function crcTable()
    if CRC then return CRC end
    CRC = {}
    for i = 0, 255 do
        local c = i
        for _ = 1, 8 do
            if c % 2 == 1 then c = bxor(rshift(c, 1), 0xEDB88320) else c = rshift(c, 1) end
        end
        CRC[i] = c
    end
    return CRC
end

local function crc32(s)
    local t, c = crcTable(), 0xFFFFFFFF
    for i = 1, #s do c = bxor(t[band(bxor(c, s:byte(i)), 255)], rshift(c, 8)) end
    return bxor(c, 0xFFFFFFFF)
end

local function adler32(s)
    local a, b = 1, 0
    for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
    return b * 65536 + a
end

local function u32(n)
    return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function readU32(s, i)
    local a, b, c, d = s:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

local function chunk(kind, data) return u32(#data) .. kind .. data .. u32(crc32(kind .. data)) end

--- Bytes -> PNG (string).
function QPixels.encode(data, width)
    width = width or QPixels.WIDTH
    local payload = QPixels.MAGIC .. u32(#data) .. data
    local rowBytes = width * 3
    local height = math.max(1, math.ceil(#payload / rowBytes))
    payload = payload .. string.rep("\0", height * rowBytes - #payload)
    local rows = {}
    for r = 0, height - 1 do rows[#rows + 1] = "\0" .. payload:sub(r * rowBytes + 1, (r + 1) * rowBytes) end
    local raw = table.concat(rows)
    -- zlib, stored blocks of at most 65535 bytes
    local z, pos, n = { "\120\1" }, 1, #raw
    repeat
        local len = math.min(65535, n - pos + 1)
        local final = (pos + len > n) and 1 or 0
        z[#z + 1] = string.char(final, len % 256, math.floor(len / 256), (65535 - len) % 256, math.floor((65535 - len) / 256))
        z[#z + 1] = raw:sub(pos, pos + len - 1)
        pos = pos + len
    until pos > n
    z[#z + 1] = u32(adler32(raw))
    local ihdr = u32(width) .. u32(height) .. string.char(8, 2, 0, 0, 0)
    return "\137PNG\r\n\26\n" .. chunk("IHDR", ihdr) .. chunk("IDAT", table.concat(z)) .. chunk("IEND", "")
end

--- PNG written by encode -> bytes. Returns nil, reason for anything else.
function QPixels.decode(png)
    if png:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil, "not a PNG" end
    local i, width, height, idat = 9, nil, nil, {}
    while i <= #png do
        local len = readU32(png, i)
        local kind = png:sub(i + 4, i + 7)
        local data = png:sub(i + 8, i + 7 + len)
        if readU32(png, i + 8 + len) ~= crc32(kind .. data) then return nil, "bad checksum in " .. kind end
        if kind == "IHDR" then
            width, height = readU32(data, 1), readU32(data, 5)
            if data:byte(9) ~= 8 or data:byte(10) ~= 2 then return nil, "not 8-bit RGB" end
        elseif kind == "IDAT" then idat[#idat + 1] = data
        elseif kind == "IEND" then break end
        i = i + 12 + len
    end
    local z = table.concat(idat)
    local p, out = 3, {}
    while true do
        local head = z:byte(p)
        if head == nil then return nil, "truncated" end
        if head % 8 >= 2 then return nil, "compressed PNG: only stored blocks are read" end
        local len = z:byte(p + 1) + z:byte(p + 2) * 256
        out[#out + 1] = z:sub(p + 5, p + 4 + len)
        p = p + 5 + len
        if head % 2 == 1 then break end
    end
    local raw = table.concat(out)
    local rowBytes = width * 3
    if #raw ~= height * (rowBytes + 1) then return nil, "size does not match" end
    local rows = {}
    for r = 0, height - 1 do
        if raw:byte(r * (rowBytes + 1) + 1) ~= 0 then return nil, "row filter is not 0" end
        rows[#rows + 1] = raw:sub(r * (rowBytes + 1) + 2, (r + 1) * (rowBytes + 1))
    end
    local payload = table.concat(rows)
    if payload:sub(1, 2) ~= QPixels.MAGIC then return nil, "not a Q pixels image" end
    local n = readU32(payload, 3)
    return payload:sub(7, 6 + n)
end

QPixels.crc32 = crc32

return QPixels
