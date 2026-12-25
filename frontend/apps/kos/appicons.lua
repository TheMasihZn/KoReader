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
    AppIcons.suitSVG(suit, look)    -> SVG text          look = { tile = "black"|"white"|"none", color = "#rrggbb" }
    AppIcons.save(name, svg), AppIcons.reset(name)
    AppIcons.opens(app)             -> what the app really starts, as text

The top part is plain Lua and is tested without KOReader (tools/corridor/appicons_test.lua).
]]

local AppIcons = {}

---------------------------------------------------------------- pure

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

--- A suit as an icon: on a tile, or alone.
function AppIcons.suitSVG(suit, look)
    look = look or {}
    local color, tile = look.color or "#000000", look.tile or "none"
    local paths = {}
    local function path(fill, d) paths[#paths + 1] = ('<path fill="%s" d="%s"/>'):format(fill, d) end
    if tile == "none" then
        path(color, AppIcons.suitPath(suit, 0.44, 2))
    else
        path(color, TILE)
        if tile == "white" then path("#ffffff", INNER) end
        path(tile == "white" and color or "#ffffff", AppIcons.suitPath(suit, 0.3, 9))
    end
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48">' .. table.concat(paths) .. "</svg>\n"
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

-- A word in a line and the icon it stands for (kos.menu.<icon>). The first that fits is taken, so order matters.
AppIcons.WORDS = {
    { "side by side", "sidebyside" }, { "beside", "sidebyside" }, { "unpin", "unpin" }, { "remove from desktop", "delete" },
    { "add to desktop", "adddesktop" }, { "taskbar", "pin" }, { "wallpaper", "wallpaper" }, { "change icon", "icon" }, { "icon", "icon" },
    { "about", "about" }, { "help", "help" }, { "home", "main" }, { "open windows", "windows" }, { "window", "windows" }, { "turn off", "off" }, { "disable", "off" },
    { "turn on", "on" }, { "enable", "on" }, { "sleep", "autosuspend" }, { "restart", "restart_koreader" }, { "power", "poweroff" },
    { "delete", "delete" }, { "remove", "delete" }, { "clear", "delete" }, { "rename", "rename" }, { "copy", "copy" }, { "cut", "cut" },
    { "paste", "paste" }, { "download", "download" }, { "upload", "upload" }, { "export", "exporter" }, { "import", "download" },
    { "update", "ota_update" }, { "sync", "progress_sync" }, { "reload", "reload" }, { "refresh", "reload" }, { "undo", "reset" },
    { "reset", "reset" }, { "default", "reset" }, { "send", "send" }, { "share", "share" }, { "search", "search" }, { "find", "search" },
    { "dictionar", "dictionary_lookup" }, { "wikipedia", "wikipedia_lookup" }, { "translat", "language_support" }, { "language", "language" },
    { "keyboard", "keyboard_layout" }, { "gesture", "taps_and_gestures" }, { "tap", "gesture_overview" }, { "hold", "long_press" },
    { "wi-fi", "network_wifi" }, { "wifi", "network_wifi" }, { "network", "network" }, { "battery", "battery" }, { "brightness", "light" },
    { "light", "light" }, { "warmth", "autowarmth" }, { "night", "night_mode" }, { "dark", "night_mode" }, { "color", "color" }, { "colour", "color" },
    { "font", "font" }, { "text size", "size" }, { "size", "size" }, { "margin", "margin" }, { "width", "autoturn" }, { "height", "scrolling" },
    { "rotat", "screen_rotation" }, { "full screen", "fullscreen" }, { "fullscreen", "fullscreen" }, { "screenshot", "screenshot" },
    { "sound", "sound" }, { "read aloud", "sound" }, { "audio", "sound" }, { "volume", "sound" }, { "voice", "voice" }, { "micro", "voice" },
    { "timer", "read_timer" }, { "alarm", "screen_timeout" }, { "remind", "screen_notification" }, { "notif", "screen_notification" },
    { "clock", "history" }, { "time", "time" }, { "date", "time" }, { "history", "dictionary_lookup_history" }, { "recent", "dictionary_lookup_history" },
    { "statistic", "statistics" }, { "bookmark", "bookmarks" }, { "highlight", "highlight_options" }, { "favorite", "favorites" },
    { "collection", "collections" }, { "cover", "coverimage" }, { "image", "coverimage" }, { "picture", "coverimage" }, { "calibre", "calibre" },
    { "folder", "folder" }, { "file", "file" }, { "document", "document" }, { "book", "book" }, { "page", "page" }, { "status bar", "status_bar" },
    { "filter", "show_filter" }, { "sort", "sort_by" }, { "order", "sort_by" }, { "list", "list" }, { "grid", "filemanager_display_mode" },
    { "move", "move" }, { "account", "account" }, { "user", "account" }, { "password", "lock" }, { "lock", "lock" }, { "key", "lock" },
    { "bug", "debug" }, { "debug", "debug" }, { "log", "list" }, { "plugin", "plugin_management" }, { "app", "app" }, { "ai", "ai" }, { "alm", "alm" },
    { "math", "math" }, { "latex", "math" }, { "formula", "math" }, { "zoom", "panel_zoom_options" }, { "link", "follow_links" },
    { "new", "new" }, { "add", "new" }, { "create", "new" }, { "edit", "edit" }, { "change", "edit" }, { "save", "document_auto_save" },
    { "minimize", "minimize" }, { "maximize", "fullscreenapp" }, { "close", "close" }, { "cancel", "close" }, { "exit", "exit" }, { "quit", "exit" },
    { "open", "open" }, { "show", "view" }, { "view", "view" }, { "hide", "handmade_hidden_flows" }, { "settings", "setting" }, { "option", "quick_toggles" },
}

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
local seen, seen_at = {}, 0
local function exists(path)
    local now = os.time()
    if now - seen_at > 3 or now < seen_at then seen, seen_at = {}, now end
    if seen[path] == nil then
        seen[path] = require("libs/libkoreader-lfs").attributes(path, "mode") == "file"
    end
    return seen[path]
end

function AppIcons.userFile(name)
    local file = AppIcons.userDir() .. "/" .. name .. ".svg"
    return exists(file) and file or nil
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

--- File of suit number n in a look. Written on first use.
function AppIcons.suitFile(n, look)
    look = look or {}
    local file = ("%s/%03d-%s-%s.svg"):format(cacheDir(), n, look.tile or "none", (look.color or "#000000"):sub(2))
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
        return builtIn(name) or AppIcons.suitFile(AppIcons.hash(app) % AppIcons.SUITS + 1, { tile = "black" }) or builtIn("kos.app.app")
    end
    local id = name:match("^kos%.line%.(.+)$")
    local file = id and (builtIn("kos.menu." .. id) or builtIn("kos.app." .. id))
    for _, word in ipairs(not file and text and AppIcons.words(text) or {}) do
        local f = builtIn("kos.menu." .. word)
        if f and not (used and used[f]) then file = f; break end
    end
    if file and used then used[file] = true end
    return file or AppIcons.suitFile(AppIcons.hash(name) % AppIcons.SUITS + 1) or builtIn("kos.menu.app")
end

function AppIcons.file(name, text, used) return AppIcons.userFile(name) or AppIcons.standard(name, text, used) end

function AppIcons.app(app)
    return app and app.icon_args and app.icon_args.file or AppIcons.file("kos.app." .. tostring(app and app.id or "app"))
end

function AppIcons.line(id, text, used)
    local name = AppIcons.lineName(id, text)
    return AppIcons.file(name, text, used), name
end

--- A black tile with a white sign would be turned into a white tile in the night look. There it is a blue one instead.
-- The file of the blue one, or nil for any other icon.
function AppIcons.nightTile(file)
    local name = file:match("(kos%.app%.[%w_%-]+)%.svg$") or file:match("(%d+%-black%-%w+)%.svg$")
    if not name then return nil end
    local night = ("%s/night-%s.svg"):format(cacheDir(), name)
    if file:sub(1, #BUILT_IN) == BUILT_IN and exists(night) then return night end
    local f = io.open(file, "rb")
    local svg = f and f:read("*a")
    if f then f:close() end
    if not svg or AppIcons.hasColour(svg) or not svg:find('fill="#f', 1, true) then return nil end
    svg = svg:gsub('"#000"', '"' .. AppIcons.NIGHT .. '"'):gsub('"#000000"', '"' .. AppIcons.NIGHT .. '"')
    makeDir(cacheDir())
    if not write(night, svg) then return nil end
    seen[night] = true
    return night
end
AppIcons.NIGHT = "#34507f"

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
    seen, coloured = {}, {}
    require("apps/kos/winstyle").forgetIcons()
    require("ui/uimanager"):setDirty("all", "ui")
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
    if app.id == "files" then return _("Opens: KOReader's own file browser, inside UniOS") end
    if app.tap_only then return _("Opens: your own program, in its own window") end
    if app.plugin then
        local path = app.plugin.path or app.id
        return T(_("Opens: the plugin “%1” inside KOReader (%2)"), app.id, path:match("[^/]+$") or path)
    end
    if app.action then return T(_("Opens: KOReader itself, action “%1”"), app.action) end
    return T(_("Opens: a part of UniOS inside KOReader (“%1”)"), app.id)
end

--- Opens the icon window for an app or for a menu line.
function AppIcons.editApp(app, menu)
    require("apps/kos/iconeditor").open{ name = "kos.app." .. app.id, title = app.title, about = AppIcons.opens(app), menu = menu }
end

function AppIcons.editLine(id, text, file)
    local _ = require("gettext")
    require("apps/kos/iconeditor").open{ name = AppIcons.lineName(id, text), title = text, now = file, text = text, about = _("A line in a menu"), tile = "none" }
end

return AppIcons
