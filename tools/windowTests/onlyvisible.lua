-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What is not on the visible screen is not updated, and goes on where it was (functions/onlyVisible.function).
dofile(DIR .. "/pre.lua")
require("apps/kos/scaling").install(require("device"))
local UIManager, Device = require("ui/uimanager"), require("device")
local Screen, Geom = Device.screen, require("ui/geometry")
local Registry, Windows, Seen = require("apps/kos/appregistry"), require("apps/kos/windows"), require("apps/kos/ui/seen")
local Corridor = require("apps/kos/corridor")
require("apps/kos/corridorown").open = function(o) return Corridor.open(o) end -- here the light kind
G_reader_settings:saveSetting("kos_win_controls", "bottom")
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local time = require("ui/time")
local function run(seconds) -- the loop of UniOS, without a finger
    local till = time.now() + time.s(seconds)
    while time.now() < till do
        local wait = UIManager:_checkTasks()
        UIManager:_repaint()
        local gap = wait and wait - time.now() or time.ms(5)
        if gap > 0 then require("ffi/util").usleep(math.min(gap, 5000)) end
    end
end
rawset(Screen, "_render", function() end)
local SimWindow = require("apps/kos/simwindow")
local sims, open_ = {}, SimWindow.open
SimWindow.open = function(o)
    local s = { frames = 0, paints = 0 }
    local advance = o.advance
    o.advance = function(...) s.frames = s.frames + 1 return advance(...) end
    s.window = open_(o)
    sims[#sims + 1] = s
    return s.window
end
local function real(w) return w.moved_to or w end
local function look(w, text, depth)
    if type(w) ~= "table" or depth > 14 then return end
    if w.text == text and w.callback then return w end
    for i = 1, #w do local hit = look(w[i], text, depth + 1) if hit then return hit end end
end
local function play(s) -- it may play already: it opens as it was left
    local w = real(s.window)
    local b = look(w, "Play", 0)
    if b then b.callback() elseif not look(w, "Pause", 0) then error("no button: " .. tostring(w.title) .. " " .. tostring(w.rect) .. " " .. tostring(w.closed)) end
end
--- How many frames in so many seconds, and how often tasks ran for it
local function frames(s, seconds)
    local before = s.frames
    run(seconds or 0.6)
    return s.frames - before
end
local function launch(id, place) Registry:launch(Registry.app(id), { split = { place = place } }) run(0.4) return sims[#sims] end
local function clear() for _i, w in ipairs({ unpack(Windows.list) }) do w:close(true) end sims = {} os.remove(require("datastorage"):getSettingsDir() .. "/simulations/pendulums") run(0.2) end
local function rests(s, what)
    run(0.3) -- the picture that is being made
    local k = frames(s)
    check(k == 0, what .. ": it stands still, " .. k)
    check(not Seen.now(s.window), what .. ": nobody sees it")
end
local function goes(s, what)
    local k = frames(s)
    check(k >= 8, what .. ": it goes on, " .. k)
    check(Seen.now(s.window), what .. ": it is seen")
end
local function screen_like(what) -- what is on the screen is what painting everything gives
    look(real(sims[1].window), "Pause", 0).callback()
    run(0.1)
    local ffi = require("ffi")
    local function pixels() return ffi.string(Screen.bb.data, tonumber(Screen.bb.stride) * (Screen.bb.h - 260)) end -- without the clock
    local own = pixels()
    UIManager:setDirty("all", "ui") UIManager:forceRePaint()
    check(own == pixels(), what .. ": no old picture is left")
    play(sims[1]) run(0.2)
end

local Wall = require("apps/kos/wall")
local list = {
    function()
        local s = launch("pendulums", "float")
        play(s)
        goes(s, "alone")
        -- wholly under another window
        local pane, W, H = real(s.window), Screen:getWidth(), Screen:getHeight()
        local function put(p, x, y, w, h) local ws = p.workspace p.rect = Geom:new{ x = x, y = y, w = w, h = h } p.float = p.rect ws:relayout() UIManager:setDirty("all", "ui") end
        launch("icons", "float")
        local top
        for _i, w in ipairs(Windows.list) do if real(w) ~= pane then top = real(w) end end
        local ws = pane.workspace
        log("windows", tostring(pane.rect), tostring(top.rect), W, H)
        ws.maximized = top ws:relayout() UIManager:setDirty("all", "ui") run(0.2)
        log("maximized", tostring(top.rect))
        local paints, paint = 0, pane.paintTo
        pane.paintTo = function(...) paints = paints + 1 return paint(...) end
        rests(s, "under a large window")
        paints = 0
        pane:refresh() run(0.2)
        check(paints == 0, "a change under a large window paints nothing: " .. paints)
        ws.maximized = nil ws:relayout()
        local p, t = pane.rect, top.rect
        if p.x >= t.x and p.x + p.w <= t.x + t.w and p.y >= t.y and p.y + p.h <= t.y + t.h then p.x = math.max(0, t.x - 40) end -- on a low screen it came to lie wholly under it
        UIManager:setDirty("all", "ui") run(0.1)
        log("beside", tostring(pane.rect), tostring(top.rect))
        goes(s, "partly covered")
        screen_like("partly covered")
        -- put away
        Windows.minimize(s.window)
        rests(s, "put away")
        Windows.raise(s.window)
        goes(s, "brought back")
        -- a page over the whole screen
        local page = require("ui/widget/widget"):new{ name = "page", covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = W, h = H }, paintTo = function() end }
        UIManager:show(page)
        rests(s, "under a page")
        UIManager:close(page)
        goes(s, "the page is gone")
        -- something opaque that isn't a pane, as large as the screen but not said to be so: only its shape tells
        local sheet = require("ui/widget/widget"):new{ name = "sheet", dimen = Geom:new{ x = 0, y = 0, w = W, h = H }, paintTo = function(_self, bb) bb:paintRect(0, 0, W, H, require("ffi/blitbuffer").COLOR_BLACK) end }
        UIManager:show(sheet)
        rests(s, "under something opaque")
        UIManager:close(sheet)
        goes(s, "that is gone too")
        -- another program of Android, or a dark screen
        Seen.leave(true)
        rests(s, "Android shows something else")
        Seen.leave(false)
        goes(s, "UniOS is back")
    end,
    function() -- in a UniOS inside a window
        clear()
        Registry:launch(Registry.app("corridor"), { split = { place = "tile", max = false } })
        run(0.5)
        local c = Corridor.inFront()
        c:run(function() launch("pendulums", "tile") end)
        run(0.5)
        local s = sims[1]
        c:run(function() play(s) end)
        local function seen(what, yes)
            if not yes then run(0.3) end
            local k = frames(s)
            check(yes and k >= 8 or not yes and k == 0, what .. ": " .. k)
        end
        seen("in a corridor", true)
        Windows.minimize(c.window)
        seen("its corridor was put away", false)
        Windows.raise(c.window)
        seen("its corridor is back", true)
    end,
    function() -- on the endless table
        clear()
        G_reader_settings:saveSetting("kos_wall_own", false)
        local wall = Wall.open()
        run(0.6)
        local p = wall:show("pendulums", true)
        run(1)
        local c, s = wall.live[p.id], sims[#sims]
        c:run(function() play(s) end)
        local function seen(what, yes)
            if not yes then run(0.3) end
            local k = frames(s)
            check(yes and k >= 8 or not yes and k == 0, what .. ": " .. k)
        end
        log("sheet", p.w, p.h, p.zoom, "over", tostring(wall.over), "table", wall.wall.S, wall.wall.T)
        seen("on the table", true)
        local other = wall:show("dice", true)
        run(0.5)
        wall:snap(other) run(0.3)
        seen("another program fills the screen", false)
        wall:detach(nil, true) run(0.3)
        seen("the table is seen again", true)
        -- moved away: as far as the table goes
        wall.over, wall.lens = false, nil
        local at = wall.by[p.id]
        wall.s, wall.t = (at.s + wall.wall.S / 2) % wall.wall.S, (at.t + wall.wall.T / 2) % wall.wall.T
        wall:_changed() run(0.4)
        log("far away it is seen:", tostring(wall:_shows(p)))
        if wall:_shows(p) then seen("at the edge", true) else seen("beyond the edge", false) end
        wall.s, wall.t = at.s, at.t
        wall:_changed()
        seen("in the middle", true)
        -- the render distance: smaller than an icon it is a still picture, and it comes to life when it is larger
        local extent = wall._extent
        wall._extent = function() return 10, 200 end wall:_dirty()
        seen("smaller than an icon", false)
        wall._extent = extent wall:_dirty()
        seen("near again", true)
        wall.moving = true wall:_go(wall.s + 5, wall.t)
        seen("while the table moves", false)
        wall.moving = nil wall:_dirty()
        seen("at rest again", true)
        -- a page of Android: told once each way
        local calls, WallWidget = {}, require("apps/kos/wallwidget")
        local follow = WallWidget.follow
        WallWidget.follow = function(_p, yes) calls[#calls + 1] = yes end
        p.page = "x"
        wall:_follow()
        local page = require("ui/widget/widget"):new{ covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = 10, h = 10 }, paintTo = function() end }
        UIManager:show(page) run(0.2)
        check(calls[#calls] == false, "a page of Android stands still when something covers the table")
        UIManager:close(page) run(0.2)
        check(calls[#calls] == true, "and goes on afterwards")
        p.page, WallWidget.follow = nil, follow
        wall:close(p, true)
    end,
    function() -- programs that look again and again while they are open, and the cover of a part that loads
        clear()
        G_reader_settings:saveSetting("kos_motion", true)
        local Tasks, looks = require("apps/kos/tasks"), 0
        local tasks = Tasks.list
        Tasks.list = function(...) looks = looks + 1 return tasks(...) end
        Registry:launch(Registry.app("tasks"), { split = { place = "float" } })
        run(3.2)
        check(looks >= 2, "the task manager looks: " .. looks)
        local page = require("ui/widget/widget"):new{ covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = 10, h = 10 }, paintTo = function() end }
        local w = real(Windows.list[#Windows.list])
        local Loading, Own = require("apps/kos/ui/loading"), require("apps/kos/ui/own")
        local part = require("ui/widget/widget"):new{ dimen = Geom:new{ x = w.rect.x + 20, y = w.rect.y + 200, w = 200, h = 200 },
            paintTo = function(self, bb) bb:paintRect(self.dimen.x + 50, self.dimen.y + 50, 9, 90, require("ffi/blitbuffer").COLOR_BLACK) end }
        local below = w.paintTo -- the part is no child of the window, so it is painted after it
        function w.paintTo(...) below(...) part:paintTo(select(2, ...), part.dimen.x, part.dimen.y) end
        local stop = Loading.start(part, { parent = w })
        local ticks, own = 0, Own.paint
        Own.paint = function(window, region, ...) if region and region.w == 200 and region.h == 200 then ticks = ticks + 1 end return own(window, region, ...) end
        run(0.6)
        check(ticks >= 3, "what loads moves: " .. ticks)
        UIManager:show(page) run(0.3)
        ticks, looks = 0, 0
        run(4.5)
        check(looks == 0, "covered, the task manager asks nothing: " .. looks)
        check(ticks == 0, "covered, what loads stands: " .. ticks)
        UIManager:close(page) run(2.6)
        check(looks >= 1 and ticks >= 3, "seen again both go on: " .. looks .. ", " .. ticks)
        stop()
        Own.paint, w.paintTo, Tasks.list = own, nil, tasks
        Registry:launch(Registry.app("livestate"), { split = { place = "float" } }) -- it opens, and closes while it waits
        run(0.5) UIManager:show(page) run(2.5) clear() UIManager:close(page) run(0.5)
    end,
    function() -- a program on the table that is a sandbox, a second UniOS
        for _i, w in ipairs({ unpack(Windows.list) }) do w:close(true) end
        G_reader_settings:saveSetting("kos_wall_own", true)
        local Sandbox = require("apps/kos/corridorown")
        local new = Sandbox.new
        Sandbox.new = function(o) -- at once, not in slices: this loop is not that of UniOS
            local later = o.later
            o.later = nil
            local s, why = new(o)
            if later then later(s, why) end
            return s, why
        end
        local wall = Wall.open()
        run(0.6)
        local p = wall:show("pendulums", true)
        for _i = 1, 40 do run(0.5) if wall.live[p.id] and not wall.live[p.id].starting then break end end
        run(1)
        local c = wall.live[p.id]
        if not c.own and not c.ask then return log("no sandbox here") end
        local function inner(code) return c:ask("run", code) end
        c:sleep(nil)
        inner([[
            local Own, paint = require("apps/kos/ui/own"), require("apps/kos/ui/own").paint
            SEEN_PAINTS = 0
            Own.paint = function(...) SEEN_PAINTS = SEEN_PAINTS + 1 return paint(...) end
            local function look(w, text, depth)
                if type(w) ~= "table" or depth > 14 then return end
                if w.text == text and w.callback then return w end
                for i = 1, #w do local hit = look(w[i], text, depth + 1) if hit then return hit end end
            end
            local w = require("apps/kos/windows").list[1]
            local b = look(w.moved_to or w, "Play", 0)
            if b then b.callback() end
            return b ~= nil]])
        c:turn()
        local function pictures() run(0.3) local k = inner("return SEEN_PAINTS") run(0.8) return inner("return SEEN_PAINTS") - k end
        local k = pictures()
        check(k >= 8, "a sandbox on the table: " .. k)
        local other = wall:show("dice", true)
        run(4)
        wall:snap(other) run(0.5)
        local turns, turn = 0, c.turn
        c.turn = function(...) turns = turns + 1 return turn(...) end
        k = pictures()
        check(k == 0, "a sandbox under another program makes no picture: " .. k)
        log("turns of its loop while nobody sees it:", turns)
        check(turns <= 6, "and hardly runs: " .. turns)
        wall:detach(nil, true) run(0.3)
        k = pictures()
        check(k >= 8, "seen again it goes on: " .. k)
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
