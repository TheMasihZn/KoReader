-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The endless table while nobody touches it: nothing of it is painted, nothing asks for it (masih, 2027-01-01 13:44).
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom = require("ui/event"), require("ui/geometry")
local Registry = require("apps/kos/appregistry")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_wall_own", OWN ~= "0")
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local Wall = require("apps/kos/wall")
local count, who, cpu
local function add(k) count[k] = (count[k] or 0) + 1 end
local function from() local t = debug.traceback("", 3):gsub("\n%s*", " < "):gsub("frontend/", ""):gsub("stack traceback:", "") return t:sub(1, 420) end
for _i, name in ipairs{ "paintTo", "_paint", "_lay", "_measure" } do
    local real = Wall[name]
    Wall[name] = function(...) if count then add(name) end return real(...) end
end
local setDirty = UIManager.setDirty
function UIManager:setDirty(w, ...)
    if count and w then add("setDirty") local f = from() who[f] = (who[f] or 0) + 1 end
    return setDirty(self, w, ...)
end
local wall
local function watch() count, who, cpu = {}, {}, os.clock() end
local function rest(what, most)
    local c, by, used = count, who, os.clock() - cpu
    count = nil
    log(what .. ":", "paintTo", c.paintTo or 0, "_paint", c._paint or 0, "_lay", c._lay or 0, "_measure", c._measure or 0, "setDirty", c.setDirty or 0, ("processor %.2f s"):format(used))
    for f, k in pairs(by) do if k > 1 then log("  ", k, f) end end
    check((c.paintTo or 0) <= (most or 0) and (c._paint or 0) <= (most or 0), what .. ": the table is not painted: " .. (c.paintTo or 0))
end
local function wait() end
local BB = require("ffi/blitbuffer")
local live
local function alive() -- a program that changes a piece of itself 20 times a second
    for _i, p in ipairs(wall.sheets) do if p.app == "modules" then live = wall.live[p.id] end end
    live.round = 0
    live.pending = function(s) return s.wants end
    live.paint = function(s)
        if not s.wants then return end
        s.wants, s.round = nil, s.round + 1
        local x, y, w, h = 20 + s.round * 3 % 60, math.floor(s.h * 0.55), math.floor(s.w * 0.6), math.floor(s.h * 0.35)
        s.bb:paintRect(x, y, w, h, BB.ColorRGB32(40 + s.round * 37 % 200, 90, 200, 255))
        s.painted = { x = x, y = y, x2 = x + w, y2 = y + h }
        return s.painted
    end
end
-- The curves in the opening say how long ago something was, so they look other in every second: here it is one second for all paintings.
local now, DeviceUse = os.time(), require("apps/kos/deviceuse")
for _i, name in ipairs{ "look", "paint" } do
    local real = DeviceUse[name]
    DeviceUse[name] = function(...)
        local clock = os.time
        os.time = function() return now end -- luacheck: ignore
        local ok, res = pcall(real, ...)
        os.time = clock -- luacheck: ignore
        if not ok then error(res) end
        return res
    end
end
local beat
beat = function() if live and not live.ended and live.beats then live.wants = true UIManager:scheduleIn(0.05, beat) end end
local function plays(what)
    return function()
        local c, used = count, os.clock() - cpu
        count, live.beats = nil, nil
        log(what .. ":", "pictures", live.round, "paintTo", c.paintTo or 0, "_paint", c._paint or 0, ("processor %.2f s"):format(used))
        check(live.round > 10 and (c.paintTo or 0) <= live.round + 1, what .. ": painted only for its pictures")
        check((c._paint or 0) == 0, what .. ": only its own place: " .. (c._paint or 0))
        UIManager:forceRePaint()
        local was = wall.canvas:copy()
        wall.stale = true
        UIManager:setDirty(wall.window.moved_to or wall.window, "ui")
        UIManager:forceRePaint()
        local box
        local other = 0 -- the small picture on the ball, and a line of one pixel where a program ends
        for y = 0, was:getHeight() - 1 do for x = 0, was:getWidth() - 1 do
            local a, b = was:getPixel(x, y):getColor8().a, wall.canvas:getPixel(x, y):getColor8().a
            if math.abs(a - b) > 2 then other = other + 1 if not box then box = { x, y, x, y } end box[1], box[2], box[3], box[4] = math.min(box[1], x), math.min(box[2], y), math.max(box[3], x), math.max(box[4], y) end
        end end
        log(what .. ": pixels other than in a whole painting", other, box and table.concat(box, " ") or "")
        check(other <= 0.00015 * was:getWidth() * was:getHeight(), what .. ": the same picture as a whole painting: " .. other)
        was:writePNG(OUT .. "/wallrest-" .. what:gsub("%W", "") .. ".png")
        was:free()
    end
end
local function play() live.beats, live.round = true, 0 beat() watch() end
local function others() wall:show("modules", true) wall:show("files", true) wall:_gather() wall:_changed() end
local layout, watching, sims
local look
look = function()
    if not watching then return end
    local o = {} for _i, v in ipairs(wall.voids or {}) do o[#o + 1] = v.x .. "," .. v.y .. " " .. v.it.name end
    layout["[" .. table.concat(o, "; ") .. "]"] = true
    UIManager:scheduleIn(0.1, look)
end
local steps = {
    function() wall = Wall.open() end, wait, wait, wait, wait, watch, wait, wait,
    function() rest("the overview, nothing open") others() end,
    wait, wait, wait, wait, wait, watch, wait, wait, wait,
    function() rest("two programs open") alive() play() end, wait, wait, plays("one plays in the overview"),
    function() wall.over = false wall:_changed() end, wait, wait, watch, wait, wait, wait,
    function() rest("the table for working") check(wall.warp ~= nil, "it bends") play() end, wait, wait, plays("one plays on the table"),
    function() wall.full = live and wall.last and wall:sheet(wall.last) and wall.last or wall.sheets[1].id wall:_dirty() end, wait, wait, wait, watch, wait, wait,
    function() rest("one on the whole screen") wall.full = nil wall:_dirty() G_reader_settings:saveSetting("night_mode", true) Device.screen:toggleNightMode() UIManager:setDirty("all", "ui") end,
    wait, wait, wait, watch, wait, wait,
    function() rest("at night") Registry:launch(Registry.app("settings")) end, wait, wait, wait, watch, wait, wait,
    function() rest("another program before the table") end,
    -- a real simulation on the whole screen: what lies round it stands still (seen on Android, 2027-01-01)
    function() for _i = 1, 9 do local w = UIManager._window_stack[#UIManager._window_stack].widget if w.kos_app and w.kos_app.id == "settings" then w:close(true) end end
        wall = Wall.open() wall:snap(wall:show("bodies", true)) end, wait, wait, wait, wait,
    function() -- its button Play: in the last row but one, or the last
        local s, q = wall.live[wall.full], require("apps/kos/winstyle").q(1)
        local function tap(up)
            local pos = Geom:new{ x = wall.dimen.x + math.floor(0.6 * q), y = wall.dimen.y + math.floor(wall.dimen.h - up * q), w = 0, h = 0 }
            UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = pos, time = 1e12 }))
        end
        tap(1.5)
        UIManager:scheduleIn(1, function()
            watch()
            UIManager:scheduleIn(0.5, function() local n = count and count.paintTo or 0 count = nil if n < 3 then log("the last row") tap(0.5) end end)
        end)
    end, wait, wait, wait, wait,
    function() local w, h = wall.dimen.w, wall.dimen.h sims = wall.live[wall.full] UIManager:forceRePaint() require("device").screen:shot(OUT .. "/wallrest-bodies.png")
        layout = {} watch() watching = true UIManager:scheduleIn(0.1, look) end, wait, wait, wait, wait,
    function()
        watching = false
        local c = count count = nil
        local kinds = 0 for k in pairs(layout) do kinds = kinds + 1 log("  icons:", k:sub(1, 200)) end
        log("N bodies plays: paintTo", c.paintTo or 0, "_lay", c._lay or 0, "_measure", c._measure or 0, "layouts", kinds)
        check((c.paintTo or 0) > 10, "N bodies plays") check((c._lay or 0) == 0 and (c._measure or 0) == 0, "no new layout") check(kinds <= 1, "no icon moves while it plays: " .. kinds)
        require("device").screen:shot(OUT .. "/wallrest-bodies2.png")
    end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(1, nextStep)
end
nextStep()
