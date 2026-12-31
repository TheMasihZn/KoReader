-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Pages of the user's programs as things of the endless table (masih, 2026-12-31 17:21: all physics simulations on the table, each in a window
of its own, all of them running side by side). A program that brings Q/Apps/Claude/<program>/scenes.json, a list of
{ "name", "at": "page.html?one=…", "icon": drawing in 20 x 20 }, has an icon for each. Android draws the pages (system/WidgetSheets.kt), as it does widgets
(apps/kos/wallwidget.lua): below 240 pixels a page shows only its picture, on the whole screen its controls too.

    Pages.available()     a base that can do it (nativeState says "pages")
    Pages.items(all)      { { page, name, file }, … } and first of all one that puts all of them on the table: tap = all
    Pages.parse(program, text)   pure
    Pages.svg(drawing)           pure: a whole SVG file
]]

local Pages = {}
local PROGRAMS = { "simulations" }

function Pages.available() return require("apps/kos/nativewindow").has("pages") end

function Pages.svg(drawing)
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" width="20" height="20"><g fill="none" stroke="#1B1B1B" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">'
        .. drawing .. "</g></svg>"
end

function Pages.parse(program, text)
    local ok, list = pcall(function() return require("json").decode(text) end)
    local out = {}
    for _i, o in ipairs(ok and type(list) == "table" and list or {}) do
        if type(o) == "table" and type(o.name) == "string" and type(o.at) == "string" and o.at:match("^[%w%-_]+%.html[%w%-_?=&]*$") then
            out[#out + 1] = { page = program .. "/" .. o.at, name = o.name, drawing = type(o.icon) == "string" and o.icon:match("^<") and o.icon or '<path d="M3 5h14v10H3zM3 8h14"/>' }
        end
    end
    return out
end

local function icon(name, drawing)
    local dir = require("datastorage"):getDataDir() .. "/cache/pages"
    local util = require("util")
    util.makePath(dir)
    local file, text = dir .. "/" .. name:gsub("[^%w]+", "-") .. ".svg", Pages.svg(drawing)
    if util.readFromFile(file, "rb") ~= text then util.writeToFile(text, file) end
    return file
end

local cache = {}
function Pages.items(all)
    if not Pages.available() then return {} end
    local root, out = require("apps/kos/qfractal").here() .. "/Apps/Claude/", {}
    for _i, program in ipairs(PROGRAMS) do
        local path = root .. program .. "/scenes.json"
        local when = require("libs/libkoreader-lfs").attributes(path, "modification")
        if when and (not cache[program] or cache[program].when ~= when) then
            local list = Pages.parse(program, require("util").readFromFile(path, "rb") or "")
            for _j, it in ipairs(list) do it.file = icon(it.page, it.drawing) end
            cache[program] = { when = when, list = list }
        end
        for _j, it in ipairs(when and cache[program].list or {}) do out[#out + 1] = it end
    end
    if #out > 0 then
        table.insert(out, 1, { name = require("gettext")("All simulations"), tap = all, file = icon("all", '<path d="M3 3h6v6H3zM11 3h6v6h-6zM3 11h6v6H3zM11 11h6v6h-6z"/>') })
    end
    return out
end

return Pages
