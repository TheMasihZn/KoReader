-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Pages of a program as live sheets of the endless table, with a stand-in for Android. PAGES=<folder with <w>x<h>-<n>.png and scenes.json>: real pictures.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Style, util = require("apps/kos/winstyle"), require("util")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_wall_own", false)
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function send(ges, x, y) UIManager:sendEvent(Event:new("Gesture", { ges = ges, pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })) end

local PAGES = os.getenv("PAGES")
local root = require("apps/kos/qfractal").here() .. "/Apps/Claude/simulations"
util.makePath(root)
local list = {}
for i = 1, 6 do list[i] = ('{"name":"Page %d","at":"page.html?one=p%d","icon":"%s"}'):format(i, i, i == 6 and "wrong.html" or "<circle cx='10' cy='10' r='" .. i .. "'/>") end
util.writeToFile(PAGES and util.readFromFile(PAGES .. "/scenes.json", "rb") or "[" .. table.concat(list, ",") .. ',{"name":"Bad","at":"../../x.html"}]', root .. "/scenes.json")

local Native, WallWidget = require("apps/kos/nativewindow"), require("apps/kos/wallwidget")
local pages, calls, order = {}, {}, {} -- what Android would hold: id -> { w, h, page, rest, n }
Native.has = function(word) return word == "pages" or word == "widgets" end
local function draw(id)
    local o = pages[id]
    if not o or o.rest then return end
    o.n = o.n + 1
    local ffi = require("ffi")
    local bytes = ffi.new("uint8_t[?]", o.w * o.h * 4)
    local png = PAGES and ("%s/%dx%d-%d.png"):format(PAGES, o.w, o.h, order[o.page] or -1)
    local bb = png and util.fileExists(png) and require("ui/renderimage"):renderImageFile(png, false, o.w, o.h)
    for i = 0, o.w * o.h - 1 do
        local c = bb and bb:getPixel(i % o.w, math.floor(i / o.w)):getColorRGB32()
        bytes[4 * i], bytes[4 * i + 1], bytes[4 * i + 2], bytes[4 * i + 3] = c and c.r or 40 * o.n % 256, c and c.g or 120, c and c.b or 200, 255
    end
    local path = OUT .. "/" .. TAG .. "page" .. id .. ".rgba"
    local f = io.open(path, "wb") f:write(ffi.string(bytes, o.w * o.h * 4)) f:close()
    WallWidget.event("picture", ("%d,%d,%d,%s"):format(id, o.w, o.h, path))
end
Native.call = function(name, text)
    calls[#calls + 1] = name .. " " .. tostring(text):gsub("\t", " ")
    local p = util.splitToArray(tostring(text), "\t")
    local id = tonumber(p[1])
    if name == "widgetOpen" then
        pages[id] = pages[id] or { n = 0, page = p[4] }
        pages[id].w, pages[id].h = tonumber(p[2]), tonumber(p[3])
        UIManager:scheduleIn(0.01, function() draw(id) end)
    elseif name == "widgetRest" then pages[id].rest = p[2] == "1"
    elseif name == "widgetClose" or name == "widgetDelete" then pages[id] = nil end
end

local wall, all, first
local function alive() local c = 0 for _id, o in pairs(pages) do if not o.rest then c = c + 1 end end return c end
local steps = {
    function() require("apps/kos/appregistry"):launch(require("apps/kos/appregistry").app("wall")) end,
    function()
        wall = require("apps/kos/wall").current
        local found, k = 0, 0
        for _i, it in ipairs(wall.items) do
            if it.page then found = found + 1 order[it.page] = k k = k + 1 check(util.fileExists(it.file), "it has an icon: " .. it.name) end
            if it.name == "All simulations" then all = it end
        end
        check(found == (PAGES and 35 or 6) and all, "an icon for each page and one for all, none that points elsewhere: " .. found)
        first = nil
        for _i, it in ipairs(wall.items) do if it.page and not first then first = it end end
        wall:_tapItem(first)
        wall:_grown()
        UIManager:forceRePaint()
    end,
    function()
        local p = wall.full and wall:sheet(wall.full)
        local o = p and pages[-p.id]
        check(p and p.page == first.page and o and o.page == first.page and o.w == wall.dimen.w and o.h == wall.dimen.h, "a tap: the page alone on the whole screen, " .. (o and o.w .. " x " .. o.h or "none"))
        check(#pages == 0 and calls[1]:find("widgetOpen -", 1, true) == 1, "with a number that is not Android's")
        wall:_findVoids()
        check(not wall.voids or #wall.voids == 0, "no icon of the table on a page")
        shot("full")
        wall:detach()
        UIManager:forceRePaint()
    end,
    function()
        local p = wall.sheets[1]
        local o = p and pages[-p.id]
        check(o and o.w == p.w and o.h == p.h and p.w == 2 * wall.cell and p.h + Style.q(1) == 2 * wall.cell, "off the screen: a square, laid out anew: " .. (o and o.w .. " x " .. o.h or "none"))
        check(not o.rest, "and it goes on")
        wall:_tapItem(all)
    end,
}
for _i = 1, PAGES and 10 or 3 do steps[#steps + 1] = function() end end
steps[#steps + 1] = function()
    local c, over, near = 0, true, 0 -- near: those at least as large as an icon; a smaller one is a still picture
    for _i, p in ipairs(wall.sheets) do if p.page and wall:_shows(p) then near = near + 1 end end
    for _id in pairs(pages) do c = c + 1 end
    check(c == (PAGES and 35 or 6) and near > 1 and alive() == near and wall.over, "those in the render distance live side by side: " .. near .. " of " .. c .. ", " .. alive())
    for _i, a in ipairs(wall.wall.sheets) do for _j, b in ipairs(wall.wall.sheets) do
        local W = require("apps/kos/ui/wallmap").wrap
        if a ~= b and math.abs(W(a.s - b.s, wall.wall.S)) < (a.w + b.w) / 2 - 1 and math.abs(W(a.t - b.t, wall.wall.T)) < (a.h + b.h) / 2 - 1 then over = false end
    end end
    check(over, "none lies on another")
    local W0, x0, x1, y0, y1 = wall.wall, math.huge, 0, math.huge, 0
    for _i, a in ipairs(W0.sheets) do if a.id ~= "hole" then x0, x1, y0, y1 = math.min(x0, a.s - a.w / 2), math.max(x1, a.s + a.w / 2), math.min(y0, a.t - a.h / 2), math.max(y1, a.t + a.h / 2) end end
    check((x1 - x0) * (y1 - y0) * wall.cell ^ -2 < 4.6 * (#wall.sheets + 1), ("one square without holes: %d x %d cells for %d"):format((x1 - x0) / wall.cell, (y1 - y0) / wall.cell, #wall.sheets))
    shot("all")
    local clock = require("ui/time")
    local ids = {}
    for id in pairs(pages) do ids[#ids + 1] = id end
    local t = clock.now()
    for _i, id in ipairs(ids) do draw(id) end
    UIManager:forceRePaint()
    log("a sheet:", wall.sheets[2].w, "x", wall.sheets[2].h, "screen:", wall.dimen.w, "x", wall.dimen.h)
    log(#ids, "new pictures and one painting:", string.format("%.0f", clock.to_ms(clock.now() - t)), "ms")
    wall:snap(wall.sheets[2])
    UIManager:forceRePaint()
end
steps[#steps + 1] = function()
    check(alive() == 1 and not pages[-wall.full].rest, "one on the whole screen: the others stand still")
    local d = wall:detach()
    UIManager:forceRePaint()
    check(alive() == #wall.sheets and d, "back in the overview all go on")
    -- another window in front
    require("apps/kos/appregistry"):launch(require("apps/kos/appregistry").app("dice"))
    UIManager:forceRePaint()
end
steps[#steps + 1] = function()
    for id in pairs(pages) do draw(id) end
    UIManager:forceRePaint()
    log("live behind another window:", alive(), "in front:", tostring(require("apps/kos/wall").inFront() ~= nil), "windows", #require("apps/kos/windows").list)
    local front = require("apps/kos/wall").inFront()
    check(front or alive() == 0, "behind another window none runs")
    if wall.full then wall:detach() end
    wall:_tapItem(all)
    local c = 0
    for _id in pairs(pages) do c = c + 1 end
    check(c == 0, "the same icon again: all away, " .. c)
end
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(1, nextStep)
end
nextStep()
