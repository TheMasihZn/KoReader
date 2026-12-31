-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for the icons (apps/kos/appicons, iconeditor). Run by tools/corridor/test.lua, or alone from the repository root:
    luajit tools/corridor/appicons_test.lua
]]
local function run(check)
    package.path = "frontend/?.lua;" .. package.path
    local Icons = require("apps/kos/appicons")
    local Editor = require("apps/kos/iconeditor")
    local function there(name)
        local f = io.open("resources/icons/mdlight/" .. name .. ".svg", "rb")
        local text = f and f:read("*a")
        if f then f:close() end
        return text
    end

    -- every built-in app and every wrapped plugin has an icon of its own
    local f = assert(io.open("frontend/apps/kos/appregistry.lua", "rb"))
    local registry = f:read("*a")
    f:close()
    local had, count = {}, 0
    local function app(id)
        local svg = there("kos.app." .. id)
        count = count + 1
        check(svg ~= nil, "app without an icon: " .. id)
        check(svg == nil or not had[svg], "two apps share an icon: " .. id .. ", " .. tostring(had[svg]))
        if svg then
            had[svg] = id
            check(not Icons.hasColour(svg), "black only: " .. id)
            check(select(2, svg:gsub("<%a+ ", "")) == 2 and svg:find('<path fill="#000" d="', 1, true) and not Icons.withoutTile(svg), "a sign on nothing: " .. id)
        end
    end
    for id in registry:gmatch('{ id = "([%w_]+)"') do app(id) end
    for id in registry:gmatch('\n    ([%w_]+) = { title = ') do app(id) end
    check(count > 15, "found the apps in the registry")

    -- every line of the two menus has an icon file
    local device = package.loaded["device"]
    package.loaded["device"] = setmetatable({}, { __index = function() return function() return true end end }) -- a device that has everything
    for _, file in ipairs{ "filemanager", "reader" } do
        for _, entries in pairs(dofile("frontend/ui/elements/" .. file .. "_menu_order.lua")) do
            for _, id in ipairs(type(entries) == "table" and entries or {}) do
                if not id:match("^%-") then check(there("kos.menu." .. id) or there("kos.app." .. id), "menu line without an icon: " .. id) end
            end
        end
    end
    package.loaded["device"] = device
    for _, w in ipairs(Icons.WORDS) do check(there("kos.menu." .. w[2]), "word without an icon: " .. w[2]) end

    -- words, and lines that keep their icon when their value changes
    check(Icons.word("Pin to taskbar") == "pin" and Icons.word("Unpin from taskbar") == "unpin", "pin and unpin")
    check(Icons.word("Metaphor") == nil and Icons.word("Aim") == nil, "a word in the middle of another doesn't count")
    check(#Icons.words("Home layout: folder") == 1 and #Icons.words("Home folder") == 2, "all words of a line count")
    check(Icons.lineName(nil, "Font size: 12") == Icons.lineName(nil, "Font size: 14"), "a line keeps its icon when its value changes")
    check(Icons.lineName(nil, "Font size") ~= Icons.lineName(nil, "Line height"), "different lines, different names")
    check(Icons.lineName("night_mode", "x") == "kos.line.night_mode", "a line with an id is named by it")
    check(Icons.lineName("../evil", "x"):match("^kos%.line%.t%x+$") ~= nil, "an id can't leave the folder")

    -- Holy Cart symbols as icons
    local suits = dofile("plugins/icons.koplugin/holycart.lua")
    check(#suits == Icons.SUITS, "number of suits")
    local svg = Icons.suitSVG(suits[59])
    check(svg:match("^<svg .*</svg>\n$") and not Icons.hasColour(svg), "a suit is black")
    check(Icons.withoutTile(svg) == nil, "a suit has no tile")
    check(Icons.hasColour(Icons.suitSVG(suits[1], { color = "#c8102e" })), "a red suit has a colour")
    local inside = true
    for v in Icons.suitPath(suits[7], 0.3, 9):gmatch("[%d%.]+") do inside = inside and tonumber(v) >= 9 and tonumber(v) <= 39 end
    check(inside, "a suit stays on its tile")
    check(#Editor.filter(suits) == #suits and #Editor.filter(suits, "rose") > 3 and #Editor.filter(suits, nil, "butterfly") >= 1
        and #Editor.filter(suits, "rose", "butterfly") == 0, "family and search")
    check(#Editor.families(suits) > 20, "families")
end

if arg and arg[0] and arg[0]:find("appicons_test", 1, true) then
    local n, bad = 0, 0
    run(function(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. what) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
