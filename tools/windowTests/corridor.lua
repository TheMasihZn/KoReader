-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A UniOS inside a window of UniOS (apps/kos/corridor.lua), with real touches.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, Registry, Corridor = require("apps/kos/windows"), require("apps/kos/appregistry"), require("apps/kos/corridor")
local Closed, KbdPlace = require("apps/kos/closedwindows"), require("apps/kos/kbdplace")
require("apps/kos/scaling").install(Device) -- as on Android
require("apps/kos/corridorown").open = function(o) return Corridor.open(o) end -- here the light kind; the other: test corridorown
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- the computer has real keys, a phone hasn't
Device.hasKeys = function() return true end
if os.getenv("DOCK") then -- the mother's bar has a strip of its own, as on Android (ui/dock.lua)
    local Dock, Taskbar, is = require("ui/dock"), require("apps/kos/wintaskbar"), Device.isAndroid
    Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
    Dock.install()
    Taskbar.hosted = true
    Dock.setReserve(Taskbar.height())
end
require("document/credocument").getEPubCFIFromXPointer = function() end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function app(id) return Registry.app(id) end
local function launch(id, o) return Registry:launch(app(id), o) end
local function send(ges, x, y, more)
    local g = { ges = ges, pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = require("ui/time").now() }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local function top() return UIManager:getTopmostVisibleWidget() end
local function home(s) return s:run(function() for _, e in ipairs(UIManager._window_stack) do if e.widget.name == "kos_desktop" then return e.widget end end end) end
local function windows(s) return s:run(function() return { unpack(Windows.list) } end) end
local function real(w) return w.moved_to or w end
-- where a place of a corridor is on the real screen
local function up(s, x, y)
    while s do x, y, s = x + s.view.at.x, y + s.view.at.y, s.parent end
    return x, y
end
local function tapIn(s, x, y) send("tap", up(s, x, y)) end
local function pixels(bb, x, y, w, h)
    local out = {}
    for i = 1, 40 do for j = 1, 40 do out[#out + 1] = tostring(bb:getPixel(x + math.floor(w * i / 41), y + math.floor(h * j / 41)):getColorRGB32()) end end
    return table.concat(out)
end
check(Corridor.isOwn("kos_place_dice") and Corridor.isOwn("kos_dock_sizes") and not Corridor.isOwn("kos_ui_scale") and not Corridor.isOwn("kos_hand"), "which settings are its own")
local width, list = Screen:getWidth(), #Windows.list
local a, b, c, card
local steps = {
    function() launch("corridor", { split = { place = "tile", max = false } }) end,
    function()
        a = Corridor.inFront()
        check(a and #Windows.list == list + 1, "a corridor opens in a window")
        check(home(a), "it has a Home of its own")
        check(Screen:getWidth() == width and not Corridor.current(), "the screen is the mother's again")
        check(#windows(a) == 0, "it begins without windows, the mother's are not in it")
        shot("home")
        check(a.w <= width and home(a).width == a.w, "Home is as wide as the window")
        local at = a.view.at
        check(pixels(Screen.bb, at.x, at.y, at.w, at.h) == pixels(a.bb, 0, 0, a.w, a.h), "what is painted in it is on the screen")
        -- a program, by a touch on its icon
        local hit
        for _, h in ipairs(home(a).hits) do if h.app == "dice" or h.app and h.app.id == "dice" then hit = h end end
        if hit then tapIn(a, hit.x + hit.w / 2, hit.y + hit.h / 2) else a:run(function() require("apps/kos/winstyle").open(app("dice")) end) end
    end,
    function() end,
    function()
        check(#windows(a) == 1 and #Windows.list == list + 1, "a program opened in it is a window of the corridor, not of the mother")
        a:run(function() launch("bodies") end)
    end,
    function()
        check(#windows(a) == 2, "a second one lies beside it")
        shot("programs")
        a:run(function() Windows.place(Windows.list[1], "float") end)
        local all = G_reader_settings:readSetting("kos_corridors") or {}
        check(all["corridor.1"] and all["corridor.1"].kos_place_dice, "where a window lies there is remembered for the corridor")
        check(G_reader_settings:readSetting("kos_place_dice") == nil or G_reader_settings:readSetting("kos_place_dice").place ~= "float", "and nothing changed in the mother")
        launch("corridor", { split = { place = "tile" }, new = true })
    end,
    function()
        b = Corridor.inFront()
        check(b and b ~= a, "a second corridor")
        check(#windows(a) == 2 and #windows(b) == 0, "each has its own windows")
        shot("two")
        b:run(function() launch("corridor") end)
    end,
    function()
        c = Corridor.inFront()
        check(c and c.parent == b, "a corridor in a corridor")
        c:run(function() launch("dice") end)
    end,
    function()
        check(#windows(c) == 1 and #windows(b) == 1, "a program in the innermost one")
        check(Corridor.path(c):find("›", 1, true), "its name says where it is: " .. tostring(Corridor.path(c)))
        shot("three")
        local clock, now = require("ui/time"), nil
        now = clock.now() for _ = 1, 10 do c:run(function() UIManager:setDirty("all", "ui") end) UIManager:_repaint() end
        log("one painting, three deep:", clock.to_ms(clock.now() - now) / 10, "ms")
        now = clock.now() for _ = 1, 10 do UIManager:setDirty("all", "ui") UIManager:_repaint() end
        log("the mother alone:", clock.to_ms(clock.now() - now) / 10, "ms")
        local x, y = up(c, c.w / 2, c.h / 2)
        check(Corridor.at(Geom:new{ x = x, y = y, w = 0, h = 0 }) == c, "a place on the screen belongs to the innermost one")
        send("hold", up(a, 3, 3)) -- a corner of the first
    end,
    function()
        card = a:run(function() return require("apps/kos/statusline").lastAnswer() end)
        check(card, "ALM answers in the corridor whose corner was held")
        check(not require("apps/kos/statusline").lastAnswer() and not b:run(require("apps/kos/statusline").lastAnswer), "and nowhere else")
        a:run(function() require("apps/kos/almglance").open(card.answer, card.opts) end)
    end,
    function()
        shot("alm")
        local lying = a:run(function() return require("apps/kos/almglance").current end)
        check(lying and not require("apps/kos/almglance").current, "the card lies in the corridor")
        a:run(function() UIManager:close(lying) end)
        -- typing
        b:run(function() launch("texteditor") end)
        b:run(function()
            local d
            d = require("ui/widget/inputdialog"):new{ title = "Name", input = "", buttons = {{{ text = "OK", id = "close", callback = function() UIManager:close(d) end }}} }
            UIManager:show(d) d:onShowKeyboard() card = d
        end)
    end,
    function()
        local kb = KbdPlace.keyboard
        check(kb and kb.visible and not b:run(function() for _, e in ipairs(UIManager._window_stack) do if e.widget.is_keyboard then return true end end end), "the keyboard is the mother's")
        if kb then kb:addChar("u") kb:addChar("n") kb:addChar("i") kb:delChar() end
        check(card:getInputText() == "un", "what is typed goes into the corridor's field: " .. card:getInputText())
    end,
    function()
        shot("typing")
        b:run(function() UIManager:close(card) end)
        for _, e in ipairs({ unpack(UIManager._window_stack) }) do if e.widget.is_keyboard and not e.widget.resting then UIManager:close(e.widget) end end
        b:run(function() while not top().allPanes and top().name ~= "kos_desktop" and top() ~= c.window do UIManager:close(top()) end end)
    end,
    function()
        local ok = pcall(function() a:run(function() error("on purpose") end) end)
        check(not ok and not Corridor.current() and Screen:getWidth() == width, "a fault inside leaves the mother right")
        a:run(function() UIManager:scheduleIn(0.1, function() card = Corridor.current() end) end)
        Windows.place(real(a.window), "float")
    end,
    function()
        check(card == a, "what it starts later runs in it")
        UIManager:forceRePaint()
        check(a.view.at.w == a.w and home(a).width == a.w, "it follows the size of its window")
        shot("float")
        a:run(function() Windows.putAway(Windows.list[1]) end)
        check(#a.parts[3].value == 1 and #Closed.list == 0, "a program closed in it waits in it")
        a:run(function() require("apps/kos/startpage").go() end)
        check(a:run(function() return require("apps/kos/startpage").inFront() end) and not require("apps/kos/startpage").inFront(), "its Home button leads to its own Home")
        Windows.putAway(real(a.window))
    end,
    function()
        check(#Closed.list == 1 and not a.ended and #windows(a) == 1, "a closed corridor waits with all it holds")
        launch("corridor")
    end,
    function()
        check(Corridor.inFront() == a, "and comes back as it was")
        local f = io.open(OUT .. "/corridor-" .. TAG .. ".txt", "w") f:write(("A book.\n"):rep(400)) f:close()
        a:run(function() require("apps/reader/readerui"):showReader(OUT .. "/corridor-" .. TAG .. ".txt") end)
    end,
    function() end,
    function()
        local reader = require("apps/reader/readerui").instance
        check(reader and reader.document and not a:run(function() for _, e in ipairs(UIManager._window_stack) do if e.widget == reader then return true end end end), "a book opened from a corridor opens in the mother")
        a:run(function() require("apps/kos/startpage").go() end)
        check(require("apps/reader/readerui").instance == reader, "Home in a corridor leaves the book open")
        reader:onHome()
    end,
    function() end,
    function()
        Corridor.open{ app = app("dice") }
    end,
    function()
        local s = Corridor.inFront()
        check(s and s.slot == "app.dice" and #windows(s) == 1, "a program opens in a corridor made for it")
        shot("each")
        -- low ones with large letters: nothing on Home lies on something else, and the lines of the grid are drawn in them
        local before, dots = G_reader_settings:readSetting("kos_ui_scale"), 0
        G_reader_settings:saveSetting("kos_ui_scale", 180)
        for _i, high in ipairs{ 460, 360, 260 } do
            local low = Corridor.sheet{ w = 540, h = high, slot = "low", window = real(s.window),
                view = { holds = function() end, front = function() return false end, region = function() end } }
            low:run(function()
                launch("dice")
                Windows.minimize(Windows.list[1])
                require("apps/kos/startpage").go()
            end)
            low:paint()
            local h, free, parts = home(low), true, {}
            for _j, t in ipairs(h.hits) do if (t.app or t.search or t.closes or t.control) and t.w < low.w then parts[#parts + 1] = t end end
            for j, p in ipairs(parts) do for k = j + 1, #parts do
                local q = parts[k]
                if p.x < q.x + q.w and q.x < p.x + p.w and p.y < q.y + q.h and q.y < p.y + p.h then free = false end
            end end
            check(free and #parts > 0 and (high > 260 or not h.plan.windows), "Home in a window " .. high .. " high: " .. #parts .. " parts")
            for _j, part in ipairs(low.parts) do -- its own part of ui/grid.lua, while something else runs
                if type(part.value) == "table" and part.value.seen then for _at in pairs(part.value.seen) do dots = dots + 1 end end
            end
            low:finish()
        end
        G_reader_settings:saveSetting("kos_ui_scale", before)
        check(dots > 0 or not require("apps/kos/ui/sky").active(), "the dots of the grid are drawn inside: " .. dots)
        real(s.window):close()
        real(b.window):close()
    end,
    function()
        real(a.window):close()
    end,
    function()
        check(a.ended and b.ended and c.ended, "closing one ends what is in it: " .. table.concat({ tostring(a.ended), tostring(b.ended), tostring(c.ended) }, " "))
        check(#Windows.list == list and Corridor.inFront() == nil, "nothing stays behind")
        UIManager:forceRePaint()
    end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(0.6, nextStep)
end
nextStep()
