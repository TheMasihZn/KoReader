-- The overview of the endless table and what belongs to it: the button of the taskbar, programs that go from the screen onto the table and
-- back, two in one square, empty places, the resources above, the second row over the taskbar, the time until a long press, sizes above a keyboard.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Registry, Style = require("apps/kos/appregistry"), require("apps/kos/winstyle")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_wall_own", false)
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function send(ges, x, y, more)
    local g = { ges = ges, pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local Wall, Hold = require("apps/kos/wall"), require("apps/kos/holdrow")
local wall, first, done
local function bar() return require("apps/kos/wintaskbar").current end
local steps = {
    function() Registry:launch(Registry.app("dice")) end,
    function()
        local win = require("apps/kos/windows").list[1]
        check(win and win.app_id ~= "wall", "a program on the whole screen")
        Wall.button()
        UIManager:forceRePaint()
        wall = Wall.current
        first = wall and wall.sheets[1]
        check(wall and wall.over and not wall.full and first and first.app == "dice" and wall.live[first.id] and not wall.live[first.id].ended, "the button takes the open program off, it goes on in the overview")
        check(first.w == wall.whole.w, "with the layout it had")
        local real, flushed = G_reader_settings.flush, nil
        G_reader_settings.flush = function() flushed = #G_reader_settings:readSetting(wall.key).sheets end
        check(wall.resting, "it is written without a touch")
        if wall.resting then wall.resting() end
        G_reader_settings.flush = real
        check(flushed == 1, "with the program that was just put there")
        shot("one")
        wall:_tapItem(wall:_item{ app = "bodies" })
        wall:_grown()
    end,
    function()
        check(wall.full and wall:sheet(wall.full).app == "bodies", "a second one opens and reaches the four corners")
        Wall.button()
        UIManager:forceRePaint()
        check(#wall.sheets == 2 and wall.live[first.id] and wall.live[wall.sheets[2].id], "both are live")
        for _i, p in ipairs(wall.sheets) do
            local o = wall:_rect(p.id)
            check(math.abs(o.w / o.h - wall.by[p.id].w / wall.by[p.id].h) < 0.03, ("not squashed: %d x %d"):format(o.w, o.h))
        end
        local W, H = wall.whole.w, wall.whole.h
        if W < 0.75 * H or W > 1.33 * H then check(first.mate == wall.sheets[2].id or wall.sheets[2].mate == first.id, "two halves make one square") end
        if first.mate then -- others came between the two halves: the way back leads to the one that was open
            local old, at = wall.place, wall.by[first.mate]
            local s_, one, S = at.s, wall.by[first.id], wall.wall.S
            at.s = (one.s + S / 2) % S
            wall:ahead(first)
            wall:_grown()
            check(math.abs((wall.s - one.s + S / 2) % S - S / 2) <= one.w, "halves that lie apart: it stands before the one that was open")
            at.s, wall.place = s_, old
            wall:_lay()
        end
        check(wall.measured, "the resources stand above")
        shot("two")
        do -- nothing is cut by the strip above or by the edges, and no icon lies on another
            local all, whole, apart = {}, true, true
            local real = wall._icon
            wall._icon = function(w, p, it, x, y, size) all[#all + 1] = { x = x, y = y, s = size, n = it.name } return real(w, p, it, x, y, size) end
            wall:_dirty() UIManager:forceRePaint()
            wall._icon = nil
            for i_, a in ipairs(all) do
                if a.x < 0 or a.y < Style.q(2) or a.x + a.s > wall.W or a.y + a.s > wall.H then whole = false log("cut:", a.n, a.x, a.y, a.s) end
                for j = i_ + 1, #all do local b = all[j]
                    if a.x < b.x + b.s - 1 and b.x < a.x + a.s - 1 and a.y < b.y + b.s - 1 and b.y < a.y + a.s - 1 then apart = false log("on each other:", a.n, b.n, a.x, a.y, a.s, b.x, b.y, b.s) end
                end
            end
            check(whole and #all > 40, "no icon is cut: " .. #all)
            check(apart, "and none lies on another")
        end
        local opened
        local Use = require("apps/kos/deviceuse")
        local real = Use.open
        Use.open = function() opened = true end
        send("tap", wall.dimen.x + wall.W / 2, wall.dimen.y + Style.q(1))
        Use.open = real
        check(opened, "a tap on them: the task manager")
    end,
    function() -- the second row
        local wait = require("device/gesturedetector").ges_hold_interval
        done = {}
        Hold.open("Name", { { { text = "one", callback = function() done[1] = true end }, { text = "two", callback = function() done[2] = true end } }, { { text = "three", callback = function() done[3] = true end } } }, function() UIManager:setDirty(bar(), "ui") end)
        shot("hold")
        check(Hold.now and Hold.now.level == 1, "it stands above the bar while the finger rests")
        check(require("ui/time").to_s(wait) < 1.2, "a second menu comes after as long again")
    end,
    function()
        check(Hold.now and Hold.now.level == 2, "resting longer: the next menu in the same row")
        local W, H = Screen:getWidth(), Screen:getHeight()
        local right = require("apps/kos/ui/focus").hand() ~= "left"
        local x
        for a = 1, W - 1, 4 do if Hold.cell(a, W, 1, right) == 1 then x = a break end end
        local from = { start_pos = Geom:new{ x = W - x, y = H - 10, w = 0, h = 0 } }
        send("hold_pan", W - x, H - 10, from) send("hold_pan", x + 2, H - 10, from)
        check(Hold.now and Hold.now.selected == 1, "sideways to it")
        shot("chosen")
        send("hold_release", x + 2, H - 10)
        check(not Hold.now and done[3] and not done[1], "lifted there, it is done")
        Hold.open("Name", { { { text = "one", callback = function() done[1] = true end } } }, function() UIManager:setDirty(bar(), "ui") end)
        send("hold_release", 5, H - 10)
        check(not Hold.now and not done[1], "lifted without having moved, nothing is done")
        local held
        for _i, h in ipairs(bar().hits) do if h.hold then held = (held or 0) + 1 end end
        check((held or 0) >= 4, "what lies in the bar has such a row: " .. tostring(held))
    end,
    function() -- empty places
        wall:snap(wall:show("music"))
    end,
    function()
        wall:_findVoids()
        check(wall.voids and #wall.voids > 0, "where a program is empty the table is seen: " .. tostring(wall.voids and #wall.voids))
        shot("empty")
        wall:snap(wall:show("canvas"))
    end,
    function()
        wall:_findVoids()
        check(not wall.voids or #wall.voids == 0, "nowhere on a page to draw on")
        -- the ways out zoom out: the picture of what was seen shrinks to its place (masih, 2026-12-31 19:07)
        local function zoom(what, go, name)
            go()
            local z = wall.zooming
            check(z and z.to and z.to.w < z.w and z.to.h <= z.h + 1, what .. " zooms out")
            if not z then return end
            UIManager:forceRePaint()
            check(z.start ~= nil, what .. ": the time starts with the first picture")
            z.start = z.start - require("ui/time").s(0.09)
            shot(name)
            z.start = z.start - require("ui/time").s(0.2)
            wall:_still()
            check(not wall.zooming, what .. ": then it rests")
        end
        local full = wall:sheet(wall.full)
        if full then zoom("a program that leaves the whole screen", function() wall:detach() end, "zoomdetach") check(wall.over and not wall.full, "to the overview") else check(false, "nothing is full") end
        if full then wall:snap(full) wall:detach(true) wall.over = false wall:_changed() UIManager:forceRePaint() end
        zoom("the way to the overview", function()
            wall:out()
            local z = wall.zooming
            check(z and math.abs(z.to.x + z.to.w / 2 - wall.W / 2) < 0.1 * wall.W, "around where one stands")
        end, "zoomout")
        if full then
            wall:_step() wall.over = false wall:_changed()
            wall:_go(wall.s + wall.wall.cw * 6, wall.t + wall.wall.ch * 3) UIManager:forceRePaint()
            zoom("a step back", function() wall:back() end, "zoomback")
            wall.over = true wall:_changed()
        end
        do
            local extra = wall:show("dice", true)
            wall:snap(extra) UIManager:forceRePaint()
            zoom("a program that closes", function() wall:close(extra, true) end, "zoomclose")
            check(not wall:sheet(extra.id), "it is closed")
            local eink = Device.hasEinkScreen
            Device.hasEinkScreen = function() return true end
            if full then wall:snap(full) wall:detach() check(not wall.zooming and not wall.full, "on e-ink at once") end
            Device.hasEinkScreen = eink
        end
        if full then wall:snap(full) end
        Wall.button()
        wall:_still()
        -- a keyboard above the table when a program opens
        local p = wall:sheet(wall.last)
        wall:close(p)
        local dimen = wall.dimen:copy()
        wall.dimen.h = math.floor(wall.dimen.h * 0.45)
        wall:_changed()
        local q = wall:show("dice", true)
        check(q and q.w == first.w and q.h == first.h, ("opened above a keyboard it is as large as without: %d x %d"):format(q and q.w or 0, q and q.h or 0))
        wall.dimen = dimen
        wall:_changed()
        check(q.w == first.w and q.h == first.h and wall:_rect(q.id).h > 0, "and stays so")
        wall:_rest()
    end,
    function() end, function() end, function() end, function() end,
    function()
        local f = io.open(G_reader_settings.file, "rb")
        local kept = f:read("*a") f:close()
        check(kept:find("kos_wall", 1, true) and select(2, kept:gsub('%["app"%] = "dice"', "")) >= 2, "after a rest the arrangement is on the disk")
        -- the time until a long press
        local Detector = require("device/gesturedetector")
        local tile
        for _i, it in ipairs(wall.items) do if it.control == "tile.hold_time" then tile = it end end
        check(tile, "the time until a long press is a switch on the table")
        tile.write(tile.specs[1].key, 700)
        check(math.floor(require("ui/time").to_ms(Detector.ges_hold_interval) + 0.5) == 700 and require("apps/kos/hostscreen").HOLD == 0.7 and G_reader_settings:isTrue("kos_hold_chosen"), "set there, it holds everywhere in UniOS")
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
