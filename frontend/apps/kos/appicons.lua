-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One black-and-white vector icon for every app and every menu line of UniOS.

Where an icon comes from, the first that exists wins:
  1. the user's own:  <data folder>/icons/<name>.svg   (made in the icon window, apps/kos/iconeditor.lua)
  2. the built-in:    resources/icons/mdlight/<name>.svg   (made by tools/bwIcons.py)
  3. a Holy Cart symbol picked from the name, so that nothing is ever without an icon.

Names: "kos.app.<app id>" for apps, "kos.line.<menu id or number>" for the lines of menus. The Android start
screen (kolauncher) reads the same files in /sdcard/koreader/icons, so an icon changed in one place changes in both.

    AppIcons.app(app)               -> file
    AppIcons.line(id, text, used)   -> file, name        icon of a menu line
    AppIcons.suitSVG(suit, look)    -> SVG text          look = { color = "#rrggbb" }
    AppIcons.save(name, svg), AppIcons.reset(name)
    AppIcons.opens(app)             -> what the app really starts, as text

The top part is plain Lua and is tested without KOReader (tools/corridor/appicons_test.lua).
]]

local AppIcons = {}

---------------------------------------------------------------- pure

-- the tiles of older icons
local TILE = "M12 3L36 3C40.97 3 45 7.03 45 12L45 36C45 40.97 40.97 45 36 45L12 45C7.03 45 3 40.97 3 36L3 12C3 7.03 7.03 3 12 3Z"
local INNER = "M12 5L36 5C39.87 5 43 8.13 43 12L43 36C43 39.87 39.87 43 36 43L12 43C8.13 43 5 39.87 5 36L5 12C5 8.13 8.13 5 12 5Z"

AppIcons.SUITS = 302

local function num(v)
    return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
end

--- SVG path of a Holy Cart suit (rings on a 100 x 100 sheet), scaled and moved. Holes run the other way round than outlines (non-zero rule).
function AppIcons.suitPath(suit, scale, move)
    local out = {}
    for _, ring in ipairs(suit.rings) do
        for i = 1, #ring - 1, 2 do
            out[#out + 1] = (i == 1 and "M" or "L") .. num(ring[i] * scale + move) .. " " .. num(ring[i + 1] * scale + move)
        end
        out[#out + 1] = "Z"
    end
    return table.concat(out)
end

--- A suit as an icon. Every icon is a sign on nothing: masih, 2026-12-29, all icons have a transparent background.
function AppIcons.suitSVG(suit, look)
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48"><path fill="%s" d="%s"/></svg>\n')
        :format(look and look.color or "#000000", AppIcons.suitPath(suit, 0.44, 2))
end

--- An icon from before that rule, a sign on a black, coloured or white tile, without its tile: the sign takes the
-- tile's colour and the tile's size. nil when the SVG has no tile of ours.
function AppIcons.withoutTile(svg)
    local head, color, rest = svg:match('^(<svg[^>]*>)<path fill="(#%x+)" d="' .. TILE .. '"/>(.+)$')
    if not head then return nil end
    rest = rest:gsub('^<path fill="#ffffff" d="' .. INNER .. '"/>', "")
    rest = rest:gsub('fill="#f+"', ('fill="%s"'):format(color)):gsub(' d="([^"]*)"', function(d)
        return ' d="' .. d:gsub("%-?[%d%.]+", function(v) return num((v - 24) * 0.44 / 0.3 + 24) end) .. '"'
    end)
    return head .. rest
end

--- A number that is always the same for the same text.
function AppIcons.hash(text)
    local h = 5381
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
    return h
end

--- The part of a menu line that doesn't change with its value: "Font size: 12" and "Font size: 14" are one line.
function AppIcons.stem(text)
    text = tostring(text or ""):gsub("^%s+", "")
    local head = text:match("^([^:%(]+)[:%(]")
    text = head and head:match("%S") and head or text
    return (text:gsub("%d+", ""):gsub("[%s%.…]+$", ""):gsub("%s+", " "):lower())
end

-- A word in a line and the icon it stands for (kos.menu.<icon>), from apps/kos/icons.data.csv. The first that fits is taken, so order matters.
AppIcons.WORDS = require("apps/kos/iconmeanings").words()

--- The icons a line's words stand for, best first. A word counts only from its beginning ("tap" is not in "metaphor").
function AppIcons.words(text)
    local out, had = {}, {}
    local padded = " " .. AppIcons.stem(text):gsub("[%p]", function(c) return c == "-" and c or " " end)
    for _, w in ipairs(AppIcons.WORDS) do
        if padded:find(" " .. w[1], 1, true) then
            -- short words must stand alone: "ai" is not in "aim"
            if #w[1] > 3 or (padded .. " "):find(" " .. w[1] .. "s? ") then
                if not had[w[2]] then had[w[2]] = true; out[#out + 1] = w[2] end
            end
        end
    end
    return out
end
function AppIcons.word(text) return AppIcons.words(text)[1] end

--- Name under which the user's own icon of a menu line is kept.
function AppIcons.lineName(id, text)
    if type(id) == "string" and id:match("^[%w_%-]+$") then return "kos.line." .. id end
    return ("kos.line.t%08x"):format(AppIcons.hash(AppIcons.stem(text)))
end

--- Is there a real colour (not black, white or grey) in an SVG? Those must not be inverted in night mode.
function AppIcons.hasColour(svg)
    for r, g, b in svg:gmatch('="#(%x%x)(%x%x)(%x%x)"') do
        if r:lower() ~= g:lower() or g:lower() ~= b:lower() then return true end
    end
    return false
end

---------------------------------------------------------------- files

local BUILT_IN = "resources/icons/mdlight/"

function AppIcons.userDir() return require("datastorage"):getDataDir() .. "/icons" end
local function cacheDir() return require("datastorage"):getDataDir() .. "/cache/kos-icons" end

local function makeDir(path)
    local lfs = require("libs/libkoreader-lfs")
    local acc = path:sub(1, 1) == "/" and "" or nil
    for part in path:gmatch("[^/]+") do
        acc = acc and acc .. "/" .. part or part
        if lfs.attributes(acc, "mode") ~= "directory" then lfs.mkdir(acc) end
    end
end

local function write(path, text)
    local f = io.open(path .. ".tmp", "wb")
    if not f then return false end
    local ok = f:write(text)
    f:close()
    return ok and os.rename(path .. ".tmp", path) and true or false
end

-- Which files exist is asked again after a few seconds: the Android start screen can change an icon too.
-- A folder is read once for all its files: asking for each one took 12 s of a start on a slow Android.
local seen, folders, seen_at = {}, {}, 0
local function there(path)
    local dir, name = path:match("^(.*)/([^/]*)$")
    if not dir then return require("libs/libkoreader-lfs").attributes(path, "mode") == "file" end
    if not folders[dir] then
        local names = {}
        pcall(function() for n in require("libs/libkoreader-lfs").dir(dir) do names[n] = true end end)
        folders[dir] = names
    end
    return folders[dir][name] == true
end
local function exists(path)
    local now, Style = os.time(), package.loaded["apps/kos/winstyle"]
    if (now - seen_at > 3 or now < seen_at) and not (Style and Style.held and Style.held()) then seen, folders, seen_at = {}, {}, now end
    if seen[path] == nil then seen[path] = there(path) end
    return seen[path]
end

--- The files of the cache are gone: look again at once.
function AppIcons.lookAgain() seen, folders, seen_at = {}, {}, 0 end

-- The user's own file stays as it is; one with a tile is shown without it, from the cache.
function AppIcons.userFile(name)
    local file = AppIcons.userDir() .. "/" .. name .. ".svg"
    if not exists(file) then return nil end
    if seen[file] == true then
        seen[file] = file
        local f = io.open(file, "rb")
        local clear = f and AppIcons.withoutTile(f:read("*a"))
        if f then f:close() end
        if clear then
            local shown = ("%s/clear-%s-%s.svg"):format(cacheDir(), name, require("libs/libkoreader-lfs").attributes(file, "modification"))
            makeDir(cacheDir())
            if exists(shown) or write(shown, clear) then seen[file] = shown end
        end
    end
    return seen[file]
end

local function builtIn(name)
    local file = BUILT_IN .. name .. ".svg"
    return exists(file) and file or nil
end
AppIcons.builtIn = builtIn

--- A picture file that a plugin brings itself ("icon.svg" in its folder).
function AppIcons.ownFile(icon, plugin_path)
    if type(icon) ~= "string" or not (icon:match("%.svg$") or icon:match("%.png$")) then return nil end
    if icon:sub(1, 1) ~= "/" and plugin_path then icon = plugin_path .. "/" .. icon end
    return exists(icon) and icon or nil
end

local suits
--- The Holy Cart library (plugins/icons.koplugin/holycart.lua), or an empty list.
function AppIcons.suits()
    if not suits then
        local chunk = loadfile("plugins/icons.koplugin/holycart.lua")
        local ok, list = pcall(chunk or function() end)
        suits = ok and type(list) == "table" and list or {}
    end
    return suits
end
function AppIcons.freeSuits() suits = nil end

--- File of any symbol with rings in a look: a suit, or a character (apps/kos/characters.lua). Written on first use.
function AppIcons.pictureOf(symbol, look)
    local file = ("%s/%s-none-%s.svg"):format(cacheDir(), symbol.id, (look.color or "#000000"):sub(2))
    if exists(file) then return file end
    makeDir(cacheDir())
    if not write(file, AppIcons.suitSVG(symbol, look)) then return nil end
    seen[file] = true
    return file
end

--- File of suit number n in a look. Written on first use.
function AppIcons.suitFile(n, look)
    look = look or {}
    local file = ("%s/%03d-none-%s.svg"):format(cacheDir(), n, (look.color or "#000000"):sub(2))
    if exists(file) then return file end
    local suit = AppIcons.suits()[n]
    if not suit then return nil end
    makeDir(cacheDir())
    if not write(file, AppIcons.suitSVG(suit, look)) then return nil end
    seen[file] = true
    return file
end

--- The icon used while the user has none of their own.
-- `used` (optional): set of icons already on other lines of the same menu; the line then gets a different one.
function AppIcons.standard(name, text, used)
    local app = name:match("^kos%.app%.(.+)$")
    if app then
        return builtIn(name) or AppIcons.suitFile(AppIcons.hash(app) % AppIcons.SUITS + 1) or builtIn("kos.app.app")
    end
    local id = name:match("^kos%.line%.(.+)$")
    local file = id and (builtIn("kos.menu." .. id) or builtIn("kos.app." .. id))
    for _, word in ipairs(not file and text and AppIcons.words(text) or {}) do
        local f = builtIn("kos.menu." .. word)
        if f and not (used and used[f]) then file = f; break end
    end
    if not file and text then -- no known word: the icon with the nearest meaning, in any language
        local near = require("apps/kos/iconmeanings").near(AppIcons.stem(text))
        local f = near and builtIn("kos.menu." .. near)
        if f and not (used and used[f]) then file = f end
    end
    if file and used then used[file] = true end
    return file or AppIcons.suitFile(AppIcons.hash(name) % AppIcons.SUITS + 1) or builtIn("kos.menu.app")
end

--- The icon of a meaning ("play", "latex source"), whatever language the button is written in; nil when it is not in the list.
function AppIcons.meaning(means)
    local icon = require("apps/kos/iconmeanings").exact(means)
    return icon and (AppIcons.userFile("kos.line." .. icon) or builtIn("kos.menu." .. icon)) or builtIn("kos.win." .. means) -- the window's own signs: back
end

function AppIcons.file(name, text, used) return AppIcons.userFile(name) or AppIcons.standard(name, text, used) end

function AppIcons.app(app)
    return app and app.icon_args and app.icon_args.file or AppIcons.file("kos.app." .. tostring(app and app.id or "app"))
end

--- The icon of a line only when it says something: one the user made, or one whose meaning is known. nil: it would be just any sign.
function AppIcons.telling(text)
    local file = AppIcons.userFile(AppIcons.lineName(nil, text))
    for _, word in ipairs(not file and AppIcons.words(text) or {}) do file = file or builtIn("kos.menu." .. word) end
    local near = not file and require("apps/kos/iconmeanings").near(AppIcons.stem(text))
    return file or near and builtIn("kos.menu." .. near) or nil
end

function AppIcons.line(id, text, used)
    local name = AppIcons.lineName(id, text)
    return AppIcons.file(name, text, used), name
end

local coloured = {}
--- Does this icon file have a colour of its own? (Then night mode leaves it alone.)
function AppIcons.isColoured(file)
    if file:sub(1, #BUILT_IN) == BUILT_IN then return false end
    if not file:match("%.svg$") then return true end -- a picture
    local mtime = require("libs/libkoreader-lfs").attributes(file, "modification")
    local c = coloured[file]
    if not c or c.mtime ~= mtime then
        local f = io.open(file, "rb")
        c = { mtime = mtime, yes = f ~= nil and AppIcons.hasColour(f:read("*a")) }
        if f then f:close() end
        coloured[file] = c
    end
    return c.yes
end

local function changed()
    seen, folders, coloured = {}, {}, {}
    require("apps/kos/winstyle").forgetIcons()
    require("ui/uimanager"):setDirty("all", "ui")
    require("apps/kos/iconfont").later() -- it becomes a character too
end

--- Icon files changed without this module: they are looked for again.
function AppIcons.seenAgain()
    seen, folders, coloured = {}, {}, {}
    require("apps/kos/winstyle").forgetIcons()
end

function AppIcons.save(name, svg)
    makeDir(AppIcons.userDir())
    local ok = write(AppIcons.userDir() .. "/" .. name .. ".svg", svg)
    changed()
    return ok
end

--- Back to the standard icon.
function AppIcons.reset(name)
    os.remove(AppIcons.userDir() .. "/" .. name .. ".svg")
    os.remove(require("datastorage"):getDataDir() .. "/icons-src/" .. name .. ".lua")
    changed()
end
AppIcons.changed = changed

---------------------------------------------------------------- on the screen

--- A widget that draws an icon. `source`: a file, or a function that returns one (then a changed icon shows at once).
function AppIcons.widget(source, size, dim)
    local Geom = require("ui/geometry")
    local w = require("ui/widget/widget"):new{ dimen = Geom:new{ x = 0, y = 0, w = size, h = size } }
    function w:getSize() return self.dimen end
    function w:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local file = type(source) == "function" and source() or source
        require("apps/kos/winstyle").paintIcon(bb, file, x, y, size, AppIcons.isColoured(file))
        if dim then bb:lightenRect(x, y, size, size, 0.6) end
    end
    return w
end

--- What an app really starts, in one or two lines.
function AppIcons.opens(app)
    local _ = require("gettext")
    local T = require("ffi/util").template
    if app.id == "files" then return _("Opens: Explorer, UniOS's own file manager") end
    if app.tap_only then return _("Opens: your own program, in its own window") end
    if app.plugin then
        local path = app.plugin.path or app.id
        return T(_("Opens: the plugin “%1” (%2)"), app.id, path:match("[^/]+$") or path)
    end
    if app.action then return T(_("Opens: UniOS itself, action “%1”"), app.action) end
    return T(_("Opens: a part of UniOS (“%1”)"), app.id)
end

--- Opens the icon window for an app or for a menu line.
function AppIcons.editApp(app, menu)
    require("apps/kos/iconeditor").open{ name = "kos.app." .. app.id, title = app.title, about = AppIcons.opens(app), menu = menu }
end

function AppIcons.editLine(id, text, file)
    local _ = require("gettext")
    require("apps/kos/iconeditor").open{ name = AppIcons.lineName(id, text), title = text, now = file, text = text, about = _("A line in a menu") }
end

return AppIcons
