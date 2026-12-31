-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The control for time on the page of a simulation (apps/kos/ui/timebar.lua): before is above, after is below; put somewhere else it stays there.
dofile(DIR .. "/pre.lua")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local TimeBar = require("apps/kos/ui/timebar")
local Quantum = require("apps/kos/ui/quantum")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:setDirty("all", "ui") UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function look(w, want, depth)
    if type(w) ~= "table" or depth > 14 then return end
    if want(w) then return w end
    for i = 1, #w do local hit = look(w[i], want, depth + 1) if hit then return hit end end
end
local window
local function open(id)
    for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do
        if a.id == id then require("apps/kos/appregistry"):launch(a, { force = true }) end
    end
    window = require("apps/kos/windows").list[1]
    UIManager:forceRePaint()
end
local function press(text)
    local b = look(window, function(w) return w.text == text and w.callback end, 0)
    check(b, "button " .. text)
    if b then b.callback() end
    UIManager:forceRePaint()
end
local function bar() return look(window, function(w) return w.rectNow and w.go end, 0) end
local function where() -- on the screen
    local b = bar()
    local r = b and b:rectNow()
    return r and Geom:new{ x = r.x + b.dimen.x, y = r.y + b.dimen.y, w = r.w, h = r.h }
end
local function send(kind, x, y, from)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
        start_pos = from and Geom:new{ x = from[1], y = from[2], w = 0, h = 0 }, relative = { x = 0, y = 0 }, distance = 0 }))
    UIManager:forceRePaint()
end
local list = {
    function()
        G_reader_settings:delSetting("kos_time_place")
        open("animator")
        local r = where()
        check(r, "the Animator has a time")
        local b = bar()
        check(r.w == Quantum.rows(1) and r.h % Quantum.rows(1) == 0, "whole quanta")
        check(r.x % Quantum.rows(1) == 0 and r.x + 2 * r.w > Screen:getWidth() and r.y + r.h / 2 > Screen:getHeight() / 3, "the last column of the grid, low")
        local x, top, low = r.x + r.w / 2, r.y + r.h * 0.25, r.y + r.h * 0.75
        send("tap", x, low)
        local late = b.now()
        check(late > b.length() / 2, "a tap low down is late: " .. late)
        send("pan", x, r.y + r.h / 2, { x, low })
        check(b.now() < late and b.at, "up is before")
        shot("held")
        send("pan", x, top, { x, low })
        send("pan_release", x, top)
        check(b.now() < b.length() / 2 and not b.at, "let go")
        shot("animator")
    end,
    function() -- put somewhere else
        local r, b = where(), bar()
        local x, y = r.x + r.w / 2, r.y + r.h / 2
        send("hold", x, y)
        check(b.moving, "held still it can be moved")
        send("hold_pan", 60, y - 200)
        shot("moving")
        send("hold_release", 60, y - 200)
        local new = where()
        check(new.x < r.x and new.y < r.y, "it is where it was put")
        local f = io.open(require("datastorage"):getSettingsDir() .. "/theme.json")
        local json = f and require("json").decode(f:read("*a"))
        if f then f:close() end
        check(json and json.time and math.abs(json.time[1] - TimeBar.place()[1]) < 0.001, "films and web pages are told")
        window:close()
        open("animator")
        check(where().x == new.x and where().y == new.y, "and stays there")
        window:close()
        G_reader_settings:delSetting("kos_time_place")
    end,
    function() -- a simulation without a time of its own: what was seen
        open("pendulums")
        press("Reset")
        local b = bar()
        check(b and b.length() == 0 and b:rectNow(), "time without an end is there before the first step")
        for _i = 1, 40 do press("Step") end
        check(b.length() == 40 and b.now() == 40, "forty frames")
        local seen = look(window, function(w) return w.scene end, 0)
        check(seen, "a picture")
        shot("pendulums-now")
        local r = where()
        check(seen.dimen.x + seen.dimen.w <= r.x and seen.dimen.w > Screen:getWidth() * 0.8, "the picture ends where its strip begins")
        send("pan", r.x + r.w / 2, r.y + r.h / 2 - 30, { r.x + r.w / 2, r.y + r.h / 2 })
        send("pan_release", r.x + r.w / 2, r.y + r.h / 2 - 30)
        check(b.now() > 0 and b.now() < 39 and b.length() == 40, "back to frame " .. b.now())
        shot("pendulums-before")
        local k = b.now()
        press("Step")
        check(b.now() == k + 1 and b.length() == k + 1, "and on from there")
        -- on, past every frame that was seen
        local x, y0, y1, had = r.x + r.w / 2, r.y + r.h * 0.2, r.y + r.h * 0.8, r
        for i = 1, 4 do
            local was, t = b.now(), time.now()
            send("pan", x, (y0 + y1) / 2, { x, y0 })
            send("pan", x, y1)
            if i == 4 then shot("pendulums-on") end
            send("pan_release", x, y1)
            check(time.to_ms(time.now() - t) < 2000, "the page answers")
            check(b.length() > was + 20, "a stroke goes on: " .. was .. ", " .. b.now() .. " of " .. b.length())
        end
        r = where()
        check(r.x == had.x and r.y == had.y and r.h == had.h, "the bar stays where it is")
        log("frames", b.now(), "of", b.length())
        shot("pendulums-far")
        press("Step") -- ends the way to a far frame
        check(b.now() == b.length(), "stopped")
        press("Parameters")
        r = where()
        if r then
            local p = look(window, function(w) return w.items and w.specs end, 0)
            check(p and r.y + r.h <= p.dimen.y + 1, "it is not on the parameters")
        end
        shot("parameters")
        window:close()
    end,
    function()
        open("music")
        local b, r = bar(), where()
        check(b.length() > 5, "seconds")
        send("tap", r.x + r.w / 2, r.y + r.h / 2)
        check(math.abs(b.now() / b.length() - 0.5) < 0.05, "the middle of the piece")
        shot("music")
        local wide = Screen:getWidth()
        r = where()
        send("hold", r.x + r.w / 2, r.y + r.h / 2)
        send("hold_pan", 10, r.y + r.h / 2)
        send("hold_release", 10, r.y + r.h / 2)
        r = where()
        check(r.x == 0, "it stands at the left side")
        local seen = look(window, function(w) return w.scene end, 0)
        check(seen and seen.dimen.x >= r.x + r.w, "the picture begins beside it")
        check(look(window, function(w) return w[1] and w[1].width == r.w - require("apps/kos/ui/grid").inset() and w[2] and w[2].text and w[2].text:find("Ode to Joy") end, 0), "the words begin beside it")
        shot("music-left")
        window:close()
        G_reader_settings:delSetting("kos_time_place")
    end,
}
local i = 0
local function go()
    i = i + 1
    if not list[i] then
        log(("%d checks, %d failed"):format(n, failed))
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(list[i], debug.traceback)
    check(ok, tostring(err))
    UIManager:scheduleIn(0.3, go)
end
UIManager:scheduleIn(1, go)
UIManager:run()
