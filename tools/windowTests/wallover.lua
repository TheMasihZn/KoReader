-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
local wall, first, done, beside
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
        local win_ = wall.window.moved_to or wall.window
        check(win_.kos_app and win_.kos_app.id == "wall", "the table has its icon in the list of windows")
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
        function beside() -- every open program touches another one with a whole side
            for _i, p in ipairs(wall.sheets) do
                local a, near = wall.by[p.id], false
                for _j, o in ipairs(wall.sheets) do if o ~= p then
                    local b = wall.by[o.id]
                    local wrap = require("apps/kos/ui/wallmap").wrap
                    local x, y = math.abs(wrap(a.s - b.s, wall.wall.S)) - (a.w + b.w) / 2, math.abs(wrap(a.t - b.t, wall.wall.T)) - (a.h + b.h) / 2
                    if math.max(x, y) < wall.cell and math.min(x, y) < 0 then near = true end
                end end
                if not near then return false end
            end
            return true
        end
        check(beside(), "the open programs lie side by side")
        W, H = wall.W, wall.H
        check(wall.measured, "the resources are measured")
        wall:_still()
        shot("two")
        do -- nothing is cut by the strip above or by the edges, and no icon lies on another
            local all, whole, apart = {}, true, true
            local real = wall._icon
            wall._icon = function(w, p, it, x, y, size) all[#all + 1] = { x = x, y = y, s = size, n = it.name } return real(w, p, it, x, y, size) end
            wall:_dirty() UIManager:forceRePaint()
            wall._icon = nil
            for i_, a in ipairs(all) do
                if a.x < 0 or a.y < 0 or a.x + a.s > wall.W or a.y + a.s > wall.H then whole = false log("cut:", a.n, a.x, a.y, a.s) end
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
        local hole = wall.by.hole
        check(hole, "an opening in the table")
        local function hole_at() local W_ = require("apps/kos/ui/wallmap").wrap return wall.view.to(W_(hole.s - wall.s, wall.wall.S), W_(hole.t - wall.t, wall.wall.T)) end
        local hx, hy = hole_at()
        send("tap", wall.dimen.x + hx, wall.dimen.y + hy)
        Use.open = real
        check(opened, "a tap into it: the task manager")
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
        -- thrown open or shut with two fingers (masih, 2026-12-31 19:23)
        local function throw(p, k, ms, X, Y)
            local o = p and (wall.full and { x = 0, y = 0, w = wall.W, h = wall.H } or wall:_rect(p.id))
            local x, y, t0 = wall.dimen.x + (X or o.x + o.w / 2), wall.dimen.y + (Y or o.y + o.h / 2), 1e12
            local q = 3 * Style.q(1)
            send("touch", x, y, { time = t0 })
            for i = 1, 5 do
                send(i == 5 and (k > 1 and "spread" or "pinch") or k > 1 and "outward_pan" or "inward_pan", x, y, { time = t0 + i * ms * 200, span = q * k ^ (i / 5), start_span = q, distance = q })
            end
            wall:_still()
        end
        UIManager:forceRePaint()
        shot("four")
        do -- the opening: round, seen, and it goes to infinity with the table while its curves turn
            local Use, W_ = require("apps/kos/deviceuse"), require("apps/kos/ui/wallmap").wrap
            local hole, s0, t0 = wall.by.hole, wall.s, wall.t
            local function chord() -- the direction and length of 50 % in it, and its area
                local ds, dt, r = W_(hole.s - wall.s, wall.wall.S), W_(hole.t - wall.t, wall.wall.T), hole.w / 2
                local a, b = { wall.view.to(ds - 0.6 * r, dt - 0.6 * r) }, { wall.view.to(ds + 0.6 * r, dt + 0.6 * r) }
                return math.deg(math.atan2(b[2] - a[2], b[1] - a[1])), math.abs(b[1] - a[1]) * math.abs(b[2] - a[2])
            end
            local angle, size = chord()
            local t = os.clock()
            wall.moving = true
            for i = 1, 20 do wall:_go(wall.s + 5, wall.t + 3) wall:_paint() end
            wall.moving = nil
            log("a step of a drag:", math.floor((os.clock() - t) * 50 + 0.5), "ms")
            wall:_go(s0, t0)
            wall:_go(hole.s + 0.42 * wall.wall.S, hole.t)
            local angle2, size2 = chord()
            shot("far")
            check(math.abs(angle2 - angle) > 10 and size2 < size / 2, ("far away it is small and its lines have turned: %d -> %d degrees, %d -> %d"):format(angle, angle2, size, size2))
            -- all cells together always have the area of the page, wherever one stands
            local function whole()
                local wl, sum, n = wall.wall, 0, 4
                local function to(i, j) return wall.view.cx + wall.view.X.x((i / wl.cols / n - 0.5) * wl.S), wall.view.cy + wall.view.Y.x((j / wl.rows / n - 0.5) * wl.T) end
                for i = 0, wl.cols * n - 1 do for j = 0, wl.rows * n - 1 do
                    local x0, y0 = to(i, j) local x1, y1 = to(i + 1, j + 1)
                    sum = sum + (x1 - x0) * (y1 - y0)
                end end
                return sum
            end
            local far = whole()
            wall:_go(s0, t0)
            check(math.abs(far / wall.W / wall.H - 1) < 0.002 and math.abs(whole() / far - 1) < 0.002, "the whole table has the area of the page")
            local x, y = Use.disc(1, 1)
            check(math.abs(x * x + y * y - 1) < 1e-9, "the axes lie on the rim")
        end
        local seen = true
        for _i, p in ipairs(wall.sheets) do local o = wall:_rect(p.id) if not p.kind and o.k < 0.4 then seen = false log("small:", p.app, o.k) end end
        check(seen and beside(), "all that are open are seen side by side: " .. #wall.sheets)
        do -- programs that sleep: the icon of each stands in its place, above its line, also beside the ball where the table bends
            local live, still, s0, t0, asleep, inside = wall.live, wall.still, wall.s, wall.t, {}, 0
            for _i, p in ipairs(wall.sheets) do if p.app then asleep[p.app] = p end end
            wall.live, wall.still = {}, {}
            local real, bar, whole, below = wall._icon, wall._bar, true, nil
            wall._bar = function(...) below = true bar(...) below = nil end -- its small icon is in the line
            wall._icon = function(w, to, it, x, y, size)
                local p = not below and it.app and asleep[it.app.id]
                local o = p and wall:_rect(p.id)
                if o and size > 8 then -- smaller ones are the least that is drawn
                    inside = inside + 1
                    if x < o.x - 1 or y < o.y - 1 or x + size > o.x + o.w + 1 or y + size > o.y + o.h - Style.q(1) * o.k + 1 then whole = false log("beside its place:", it.app.id, x, y, size, o.x, o.y, o.w, o.h) end
                end
                return real(w, to, it, x, y, size)
            end
            for i = 0, 3 do wall:_go(s0 + i * wall.W / 12, t0 - i * wall.H / 12) wall:_paint() if i == 2 then UIManager:forceRePaint() shot("asleep") end end
            wall._icon, wall._bar, wall.live, wall.still = nil, nil, live, still
            wall:_go(s0, t0)
            check(whole and inside > 3, "the icon of a sleeping program stands in its place: " .. inside)
        end
        for _i, p in ipairs(wall.sheets) do if not p.pin then
            local o = wall:_rect(p.id)
            local g = wall:_into(p, { pos = { x = wall.dimen.x + o.x + 0.25 * o.w, y = wall.dimen.y + o.y + 0.25 * o.h } })
            local hit = wall:_at(o.x + 0.25 * o.w, o.y + 0.25 * o.h)
            check(hit.p == p and math.abs(g.pos.x - hit.x) <= 1 and math.abs(g.pos.y - hit.y) <= 1, ("a touch in the overview is for what is seen there: %d %d, %d %d"):format(g.pos.x, g.pos.y, hit.x or -1, hit.y or -1))
        end end
        local one = wall.sheets[1]
        throw(one, 3, 200)
        check(wall.full == one.id, "thrown open, a program reaches the four corners")
        local s = wall.live[one.id]
        throw(one, 1 / 3, 200)
        check(not wall.full and wall.over and not wall:sheet(one.id) and not wall.live[one.id] and s.ended and wall.wall:place(wall.of[one.app]), "thrown shut, it is its icon again and nothing of it runs")
        local two = wall.sheets[1]
        throw(two, 1 / 3, 200)
        check(not wall:sheet(two.id), "in the overview too")
        local at
        for _i, o in ipairs(wall:_icons()) do if o.it.app and o.it.app.id == "dice" then at = o end end
        throw(nil, 3, 200, at.x, at.y)
        check(wall.full and wall:sheet(wall.full).app == "dice", "an icon thrown open: its program on the whole screen")
        Wall.button() wall:_still()
        local p1 = wall.sheets[1]
        throw(p1, 1 / 2, 1500)
        check(wall:sheet(p1.id) and wall.live[p1.id], "slowly made smaller it stays open")
        check(wall.far and wall.far > 1.2 and not wall.outside, "one is farther away then, and the black hole larger")
        throw(p1, 1 / 2, 1500)
        if not wall.outside then throw(p1, 1 / 2, 1500) end -- a wide page: the whole table is farther away
        check(wall.outside, "one looks outward after that")
        wall:back()
        throw(p1, 1 / 3, 1500) wall:back()
        throw(p1, 1.1 * wall.far, 1500)
        check(wall.over and not wall.far, "opened as far: near again")
        throw(p1, 2, 1500)
        check(wall:sheet(p1.id) and not wall.full and not wall.over, "slowly opened it is only a lens")
        wall.lens, wall.over = nil, true
        wall:show("bodies", true)
        wall:_changed()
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
