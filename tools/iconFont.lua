-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Makes the font of all icons: resources/icons/uniosIcons.ttf (functions/iconFont.function).

    cd <unpacked koreader-linux release> && ./luajit <repository>/tools/iconFont.lua <repository> [--check]

Every SVG file in resources/icons/mdlight and every symbol of Holy Cart gets an address in the column "font" of frontend/apps/kos/icons.data.csv, if it
has none yet, and becomes a character of the font. --check changes nothing and fails when an icon is missing or the font is old.
Nothing else is to be done for a new icon: put the file there and run this.
]]
local root, check = arg[1], arg[2] == "--check"
assert(root, "the folder of the repository?")
dofile("setupkoenv.lua")
package.path = root .. "/frontend/?.lua;" .. package.path
local IconFont, Meanings = require("apps/kos/iconfont"), require("apps/kos/iconmeanings")
local lfs = require("libs/libkoreader-lfs")
local FILE, TTF, DIR = root .. "/" .. Meanings.FILE, root .. "/" .. IconFont.FILE, root .. "/" .. IconFont.BUILT_IN

local function read(path) local f = io.open(path, "rb") if not f then return "" end local s = f:read("*a") f:close() return s end
local function write(path, s) local f = assert(io.open(path, "wb")) f:write(s) f:close() end

local files, names = {}, {}
for f in lfs.dir(DIR) do
    if f:match("%.svg$") then
        local name = IconFont.nameOf(f)
        assert(not files[name], name .. " is the name of two icons")
        files[name], names[#names + 1] = DIR .. "/" .. f, name
    end
end
local symbols = {}
for _, suit in ipairs(dofile(root .. "/plugins/icons.koplugin/holycart.lua")) do
    local name = "symbol." .. suit.id
    assert(not symbols[name], name .. " is the name of two symbols")
    symbols[name], names[#names + 1] = suit.rings, name
end
local old = read(FILE)
local csv, new = IconFont.assign(old, names, IconFont.FIRST)
local addresses, glyphs, empty = IconFont.addresses(csv), {}, {}
for name, code in pairs(addresses) do
    if files[name] or symbols[name] then
        local rings = symbols[name] and IconFont.symbol(symbols[name]) or IconFont.trace(files[name], 512)
        if rings then glyphs[#glyphs + 1] = { code = code, name = name, rings = rings } else empty[#empty + 1] = name end
    end
end
table.sort(empty)
local ttf = IconFont.ttf(glyphs, "UniOS Icons", 1 + #glyphs / 10000)
print(#glyphs .. " icons, " .. new .. " new, " .. #ttf .. " bytes" .. (#empty > 0 and "; nothing to draw in " .. table.concat(empty, ", ") or ""))
if check then
    local same = csv == old and ttf == read(TTF)
    print(same and "the font is up to date" or "run tools/iconFont.lua: an icon is new or changed")
    os.exit(same and 0 or 1)
end
if csv ~= old then write(FILE, csv) end
write(TTF, ttf)
