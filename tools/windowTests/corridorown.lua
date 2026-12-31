-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A corridor of its own: a second UniOS in the same program (apps/kos/corridorown.lua), with real touches.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, Registry = require("apps/kos/windows"), require("apps/kos/appregistry")
local Own, Data = require("apps/kos/corridorown"), require("datastorage"):getFullDataDir()
local lfs, now = require("libs/libkoreader-lfs"), require("ffi/util").gettime
local seconds = function() local s, u = now() return s + u / 1e6 end
require("apps/kos/scaling").install(Device) -- as on Android
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
Device.hasKeys = function() return true end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end return ok end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function run(s, code) return s:ask("run", code) end
local function read(p) local f = io.open(p, "rb") local t = f and f:read("*a") if f then f:close() end return t end
local function write(p, t) local f = assert(io.open(p, "wb")) f:write(t) f:close() end
local function touch(s, ges, x, y)
    local at = s.view.at
    UIManager:sendEvent(Event:new("Gesture", { ges = ges, pos = Geom:new{ x = at.x + x, y = at.y + y, w = 0, h = 0 }, time = 0 }))
end
local steps, at = {}, 0
local function step(wait, fn) steps[#steps + 1] = { wait, fn } end
local a, b, turns
-- Own.open starts it in slices. Most steps here want it at once; the slices have a step of their own.
local new, slices = Own.new, false
Own.new = function(o)
    local later = o.later
    if slices or not later then return new(o) end
    o.later = nil
    local s, why = new(o)
    later(s, why)
    return s, why
end

step(0.5, function()
    G_reader_settings:saveSetting("test_mine", "mother")
    write(Data .. "/settings/testprogram.lua", "return { a = 1 }")
    local t = seconds()
    local _w
    _w, a = Own.open{ name = "One" }
    log(("opened in %.2f s"):format(seconds() - t))
    check(a and a.bb, "a corridor of its own opens")
    if not a then error("nothing to test") end
end)
step(1.5, function()
    shot("home")
    check(run(a, [[return #require("ui/uimanager")._window_stack]]) >= 2, "it has windows of its own")
    check(run(a, [[return require("device").model]]) == "Corridor" and Device.model ~= "Corridor", "its device is a picture in memory")
    check(run(a, [[return G_reader_settings:readSetting("test_mine")]]) == "mother", "it starts with the mother's settings")
    run(a, [[G_reader_settings:saveSetting("test_mine", "inner") G_reader_settings:delSetting("kos_make_room") G_reader_settings:flush()]])
    check(G_reader_settings:readSetting("test_mine") == "mother", "a setting changed inside stays inside")
    local own = dofile(a.data .. "/settings.reader.lua")
    check(own.test_mine == "inner" and own.kos_win_controls == nil, "its file holds only what was changed there")
    check(read(a.data .. "/settings/testprogram.lua") == "return { a = 1 }", "programs' settings files come along")
    run(a, "foo = 1")
    check(foo == nil, "no variable gets out") -- luacheck: ignore
    -- files
    check(run(a, [[local f = io.open("]] .. Data .. [[/broken.txt", "wb") if f then f:write("x") f:close() end return true]]) and not lfs.attributes(Data .. "/broken.txt"), "it can't write into the mother's folder")
    check(run(a, [[local f = io.open("]] .. a.data .. [[/mine.txt", "wb") f:write("x") f:close() return true]]) and read(a.data .. "/mine.txt") == "x", "it can write into its own")
    check(run(a, [[return os.remove("]] .. Data .. [[/settings/testprogram.lua") == nil]]) and lfs.attributes(Data .. "/settings/testprogram.lua"), "nor delete there")
    check(run(a, [[return os.execute("touch ]] .. Data .. [[/broken.txt") ~= 0]]) and not lfs.attributes(Data .. "/broken.txt"), "nor by a command")
    check(run(a, [[return require("apps/kos/qfractal").here()]]) == a.data .. "/Q", "it has a Q of its own")
    -- errors
    run(a, [[error("wrong")]])
    check(a.error and a.error:find("wrong") and run(a, "return 7") == 7, "an error stays inside and it goes on")
    run(a, [[require("ui/uimanager"):nextTick(function() error("later") end)]])
    a:turn()
    check(a.error:find("later") and run(a, "return 7") == 7, "also one in a timer")
    -- a painting that is stopped is done again
    run(a, [[local U, W = require("ui/uimanager"), require("ui/widget/widget") PAINTED = 0
        STOP = W:new{ dimen = require("ui/geometry"):new{ x = 0, y = 0, w = 9, h = 9 }, paintTo = function() PAINTED = PAINTED + 1 if PAINTED == 1 then error("stopped") end end }
        U:show(STOP)]])
    a:turn()
    check(run(a, "return PAINTED") == 1 and a.again, "a painting is stopped")
    run(a, [[local t = {} while true do t[#t + 1] = ("x"):rep(1000) if #t > 100 then error("full") end end]])
    check(run(a, "return 7") == 7, "it answers after that")
end)
step(1.5, function()
    check(run(a, "return PAINTED") >= 2 and not a.again, "and done again by itself")
    run(a, [[require("ui/uimanager"):close(STOP)]])
    check(a:launch("dice"), "a program starts inside")
end)
step(1, function()
    shot("program")
    local w = a:ask("windows")
    check(w and #w == 1, "its window is in the corridor: " .. tostring(w and #w))
    check(#Windows.list == 1, "and not in the mother")
    check(run(a, [[return require("apps/kos/appregistry").app("telegram") ~= nil]]), "programs of the mother are on its Home too")
end)
step(0.3, function() -- typing
    run(a, [[local I = require("ui/widget/inputdialog") D = I:new{ title = "T", input = "", buttons = { { { text = "OK", id = "ok" } } } } require("ui/uimanager"):show(D) D:onShowKeyboard()]])
    a:turn()
end)
step(0.5, function()
    local kb = a.keyboard
    check(kb and kb.visible, "a field inside opens the mother's keyboard")
    if kb then
        kb:addChar("h") kb:addChar("i")
        check(run(a, "return D:getInputText()") == "hi", "it types there: " .. tostring(run(a, "return D:getInputText()")))
        kb:delChar()
        check(run(a, "return D:getInputText()") == "h", "and deletes")
    end
    shot("typing")
    run(a, [[D:onCloseKeyboard() require("ui/uimanager"):close(D)]])
end)
step(0.5, function()
    check(not a.keyboard, "the keyboard goes with the field")
    touch(a, "hold", 5, 5)
end)
step(0.6, function()
    shot("alm")
    check(run(a, [[return require("apps/kos/statusline").now.alm ~= nil]]) and not require("apps/kos/statusline").now.alm, "ALM answers inside, not in the mother")
    local asked
    local link = Device.openLink
    Device.openLink, Device.canOpenLink = function(_d, l) asked = l return true end, function() return true end
    run(a, [[require("device"):openLink("https://example.org/")]])
    Device.openLink = link
    check(asked == "https://example.org/", "an address goes through the mother")
end)
step(0.2, function() -- a sheet, as the endless table has them
    local seen
    local s = require("apps/kos/corridor").sheet{ own = "Sheet", w = 500, h = 700, app = Registry.app("dice"), window = a.window,
        view = { region = function(_v, d) seen = d or seen end, holds = function() end, front = function() return false end } }
    check(s and s.w == 500 and s.bb:getWidth() == 500 and #s:ask("windows") == 1, "a sheet of its own, with a program")
    s:paint()
    s:resize(400, 600)
    check(s.bb:getWidth() == 400 and s:pending() and s:paint() and not s:pending(), "it takes another size")
    s:sleep(true)
    run(s, [[require("ui/uimanager"):setDirty("all", "ui")]]) s:turn()
    check(not s:pending(), "asleep it keeps its picture")
    s:sleep(false)
    check(s:pending(), "and paints when it wakes")
    s:paint() s:turn() s:paint()
    s:sleep(true) s:sleep(false)
    check(not s:pending(), "at rest it is only its picture: nothing is painted anew when it comes back")
    s:pointer("down", 200, 300) s:pointer("up", 200, 300)
    check(s:unsaved() == false, "nothing to save")
    s:finish()
    check(s.ended and not s.bb and s:ask("windows") == nil and s:finish() == nil, "it ends")
end)
step(0.3, function()
    local s = a:ask("memory")
    log(("Lua inside: %.0f MB"):format(s / 1024))
    local t = seconds()
    for _i = 1, 5 do run(a, [[require("ui/uimanager"):setDirty("all", "ui")]]) a:turn() end
    log(("one painting: %.0f ms"):format((seconds() - t) * 200))
    -- a corridor in a corridor
    check(run(a, [[local w, s = require("apps/kos/corridorown").open{ name = "Deep" } DEEP = s return s ~= nil]]), "one inside one: " .. tostring(a.error))
    a:turn()
end)
step(1.5, function()
    shot("deep")
    check(run(a, [[return DEEP:ask("run", "return require('datastorage'):getDataDir()")]]) == a.data .. "/corridors/Deep", "its folder lies in the outer one's")
    check(run(a, [[DEEP:ask("run", "error('deep')") return 7]]) == 7, "its errors stay there")
end)
step(7, function()
    turns = 0
    local turn = a.turn
    a.turn = function(...) turns = turns + 1 return turn(...) end
end)
step(4, function() -- the stored source
    log(turns .. " rounds in 4 s without a touch") -- more than 0 only when the minute changed
    local wakes = run(a, [[local U, t, n = require("ui/uimanager"), require("ui/time"), {}
        for _i, k in ipairs(U._task_queue) do local d = debug.getinfo(k.action, "S")
            if not d.short_src:match("wintaskbar.lua$") and not d.short_src:match("corridorown.lua$") and t.to_s(k.time - t.now()) < 600 then n[#n + 1] = d.short_src .. ":" .. d.linedefined end end
        return table.concat(n, ", ")]])
    check(run(a, [[return require("apps/kos/docs").folder()]]) == require("apps/kos/docs").folder(), "the pages of Docs are the mother's")
    check(turns <= 6 and wakes == "", "at rest nothing but the clock, its own or that of one inside, wakes it: " .. tostring(wakes))
    check(turns <= 12, "it rests when nothing happens")
    a.turn = nil
    a:sleep(true)
    check(read(Own.source() .. "/ready") and lfs.attributes(Own.source() .. "/frontend/ui/uimanager.lua", "mode") == "file", "the source lies in Q")
    local _w
    _w, b = Own.open{ name = "Two" }
    check(b and run(b, [[return debug.getinfo(require("ui/uimanager").scheduleIn, "S").source]]):find("/source/frontend/ui/uimanager.lua", 1, true), "and the next one runs from it")
    check(run(b, [[return debug.getinfo(require("pluginloader").loaded_plugins.dice.launchApp, "S").source]]):find("/source/plugins/", 1, true), "its programs too")
    check(run(b, [[return G_reader_settings:readSetting("test_mine")]]) == "mother", "nothing of the first one is in it")
    check(select(2, Own.new{ name = "Two", w = 300, h = 300 }) ~= nil, "no folder is used twice")
end)
step(1, function()
    shot("two")
    a.window:close(true)
    b.window:close(true)
    G_reader_settings:saveSetting("kos_corridor_windows", true)
    Registry:launch(Registry.app("dice"))
end)
step(1, function()
    local s = Own.inFront()
    check(s and #s:ask("windows") == 1, "with the choice on, a program opens in a corridor of its own")
    G_reader_settings:delSetting("kos_corridor_windows")
    if s then s.window:close(true) end
end)
step(0.5, function()
    check(not next(Own.open_ones) and #Windows.list == 0, "both end, nothing is left")
    -- a source the user broke
    local p = Own.source() .. "/frontend/ui/uimanager.lua"
    write(p, "return nonsense(")
    local _w, c = Own.open{ name = "One" }
    check(c and c.source_error and run(c, "return 7") == 7, "a broken source: it starts with the mother's own")
    check(run(c, [[return G_reader_settings:readSetting("test_mine")]]) == "inner", "what was changed in it is still there")
    c.window:close(true)
    os.remove(Own.source() .. "/ready")
    Own.store(function() check(read(p) == "return nonsense(", "a changed file is not written over") end)
end)
local e, longest, began, last
step(1, function() -- in slices: UniOS goes on meanwhile
    slices, longest, began, last = true, 0, seconds(), seconds()
    local _w
    _w, e = Own.open{ name = "Slices", app = Registry.app("dice") }
    check(e and e.starting and not e.bb and e:ask("windows") == nil and not e:unsaved(), "it is there at once and still starting")
    shot("starting")
    e:resize(400, 500)
    local view = e.view
    e.window:refresh()
    if e.window.rebuild then e.window:rebuild() end
    check(e.view and (e.view == view or e.view.screen == e), "a window built anew still knows it")
    log(("the first slice and the window: %.0f ms"):format((seconds() - began) * 1000))
    last = seconds()
    local function beat()
        longest, last = math.max(longest, seconds() - last), seconds()
        if e.starting then return UIManager:scheduleIn(0.001, beat) end
        log(("in slices: %.2f s, the longest time without an answer %.0f ms"):format(seconds() - began, longest * 1000))
    end
    beat()
end)
step(3, function()
    check(not e.starting and e.bb and #e:ask("windows") == 1, "then it runs, with its program")
    check(longest < 0.4, "no long stop: " .. longest)
    run(e, [[local U = require("ui/uimanager") local all = U.broadcastEvent
        U.broadcastEvent = function() U.broadcastEvent = all error("stopped") end]])
    e:resize(410, 510)
    check(e.error and e.w == 410 and e.h == 510 and e.bb:getWidth() == 410, "a change of size that is stopped leaves no old picture")
    -- a low window is drawn smaller; higher again its taskbar, below a window inside, grows too
    e:resize(720, 600)
    local bar = [[local T = require("apps/kos/workspace"):getInstance().bar_widget return T and T:getSize().h, require("apps/kos/navbar").height()]]
    run(e, [[require("apps/kos/workspace"):getInstance():addPane({ title = "Tile", build = function(_w, w, h)
        return require("ui/widget/widget"):new{ dimen = require("ui/geometry"):new{ x = 0, y = 0, w = w, h = h } } end }, "tile")]])
    local low, wants = run(e, bar)
    e:resize(720, 1200)
    local high, wants_high = run(e, bar)
    check(low and low == wants and high == wants_high and high > low, ("the taskbar inside follows the scale: %s %s, %s %s"):format(low, wants, high, wants_high))
    e.window:close(true)
    check(e.ended, "it ends")
    local _w, f = Own.open{ name = "Slices" }
    f.window:close(true)
    check(f.ended and not Own.open_ones.Slices, "one that is still starting can be closed")
    _w, f = Own.open{ name = "Slices" }
    UIManager:scheduleIn(0.1, function() f.window:close(true) end)
end)
step(1, function()
    check(not Own.open_ones.Slices, "also in the middle")
    slices = false
end)
step(3, function() -- as on Android: libraries without a version in their name, interpreted, colours turned by the screen
    local dir = os.tmpname()
    os.remove(dir)
    os.execute("mkdir " .. dir .. " && for f in $PWD/libs/*.so*; do ln -sf $f " .. dir .. "/$(basename $f | sed 's/\\.so.*/.so/'); done")
    Own.android, Own.hung = { libs = dir, dir = lfs.currentdir(), storage = "/nowhere" }, 1
    local t = seconds()
    local _w, d = Own.open{ name = "Phone" }
    log(("interpreted: opened in %.2f s"):format(seconds() - t))
    if check(d and run(d, "return jit.status()") == false and run(d, [[return os.getenv("IS_ANDROID")]]), "it runs as on Android") then
        t = seconds()
        for _i = 1, 5 do run(d, [[require("ui/uimanager"):setDirty("all", "ui")]]) d:turn() end
        log(("interpreted: one painting: %.0f ms"):format((seconds() - t) * 200))
        shot("phone")
        check(run(d, [[local s, why = require("apps/kos/corridorown").new{ name = "Deeper", w = 300, h = 400 }
            if not s then error(why) end local on = s:ask("run", "return jit.status()") s:finish() return on]]) == false, "one inside it runs too")
        t = seconds()
        run(d, "while true do end")
        check(d.error:find("did not answer") and seconds() - t < 4 and run(d, "return 7") == 7, "an endless loop is ended")
        d.window:close(true)
    end
    Own.android = nil
    os.execute("rm -r " .. dir)
end)
step(1, function()
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed)
end)
local function go()
    at = at + 1
    if not steps[at] then return end
    UIManager:scheduleIn(steps[at][1], function()
        local ok, err = xpcall(steps[at][2], debug.traceback)
        if not ok then check(false, tostring(err)) end
        go()
    end)
end
go()
