-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Programs are fermions (masih, 2027-01-01 17:06): a window that opens pushes the others aside, whatever way it came; none lies on another, nor on what
-- is on the endless table, and all go back when it is closed.
local UIManager, Device = require("ui/uimanager"), require("device")
local Screen, Event, Geom = Device.screen, require("ui/event"), require("ui/geometry")
local Registry, Windows = require("apps/kos/appregistry"), require("apps/kos/windows")
local Workspace, Wall = require("apps/kos/workspace"), require("apps/kos/wall")
do local C = require("document/credocument") function C:getEPubCFIFromXPointer() end end -- newer than the release under test
Device.hasEinkScreen = function() return false end
G_reader_settings:saveSetting("kos_truth_secret", { asked = 1 })
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function app(id) return Registry.app(id) end
local function sz(r) return ("%d,%d %dx%d"):format(r.x, r.y, r.w, r.h) end
local function over(a, b) return a.x < b.x + b.w - 1 and b.x < a.x + a.w - 1 and a.y < b.y + b.h - 1 and b.y < a.y + a.h - 1 end
local wall
local function panes() local ws, o = Workspace.instance, {} for _i, p in ipairs(ws and ws.shown and ws or {}) do o[#o + 1] = p end return o end
local function pane(id) for _i, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id and w.rect then return w end end end
local function rects() local o = {} for _i, p in ipairs(panes()) do o[#o + 1] = (p.title or "?") .. " " .. sz(p.rect) end return table.concat(o, " | ") end
-- count: how many windows are seen at least
local function drawn()
    local all, real = {}, wall._icon
    wall._icon = function(w, p, it, x, y, size) all[#all + 1] = { x = x, y = y, w = size, h = size, n = it.name } return real(w, p, it, x, y, size) end
    wall:_dirty() UIManager:forceRePaint()
    wall._icon = nil
    return all
end
local function law(what, count)
    local all = drawn()
    local v = panes()
    check(#v >= (count or 1), what .. ": " .. #v .. " windows are seen")
    for i, a in ipairs(v) do for j = i + 1, #v do check(not over(a.rect, v[j].rect), what .. ": one window on another | " .. rects()) end end
    if Workspace.instance.covers_fullscreen then return end -- nothing is seen of the table
    if not wall.over or wall.full then return check(#v == 0 or Workspace.instance.maximized ~= nil, what .. ": a program fills the screen behind the windows") end
    for _i, p in ipairs(v) do
        local r = { x = p.rect.x - wall.dimen.x, y = p.rect.y - wall.dimen.y, w = p.rect.w, h = p.rect.h }
        local hidden = 0
        for _j, o in ipairs(all) do if over(r, o) then hidden = hidden + 1 end end
        check(hidden == 0, what .. ": " .. hidden .. " icons under " .. p.title)
        for _j, s in ipairs(wall.sheets) do
            local o = s.pin and { x = s.pin.x, y = s.pin.y, w = s.w * s.zoom * s.pin.k, h = s.h * s.zoom * s.pin.k } or wall:_rect(s.id)
            if o then
                local b = s.pin and o or { x = o.x, y = o.y, w = s.w * s.zoom * o.k, h = s.h * s.zoom * o.k }
                check(not over(r, b), what .. ": the program " .. tostring(s.app) .. " of the table under " .. p.title .. " " .. sz(r) .. " / " .. sz(b))
            end
        end
    end
end
local function touch(w, x0, y0, x1, y1)
    local from, to = Geom:new{ x = x0, y = y0, w = 0, h = 0 }, Geom:new{ x = x1, y = y1, w = 0, h = 0 }
    Workspace.instance:_routeGesture({ ges = "pan", start_pos = from, pos = to }, Event:new("Gesture", {}))
    Workspace.instance:_routeGesture({ ges = "pan_release", pos = to }, Event:new("Gesture", {}))
end
local first, icons, pinned, was
local steps = {
    function() wall = Wall.current wall:show("energy", true) wall:_changed() end,
    function() icons = #drawn() check(icons > 20, "icons: " .. icons) Registry:launch(app("settings")) end,
    function() law("launched") first = pane("settings").rect:copy() Registry:launch(app("dice")) end, -- an icon, the taskbar, Start, a search and an intent all come this way
    function() law("a second one", 2) shot("two") pane("dice"):close() end,
    function() law("closed") check(sz(first) == sz(pane("settings").rect), "back in its place " .. sz(first) .. " / " .. sz(pane("settings").rect)) Registry:launch(app("dice")) end,
    function() Registry:launch(app("dice"), { force = true }) end,
    function() law("the same program twice", 2)
        require("apps/kos/appwindow"):open{ title = "Given", build = function(_w, w, h) return require("ui/widget/container/centercontainer"):new{ dimen = Geom:new{ w = w, h = h }, require("ui/widget/textwidget"):new{ text = "x", face = require("ui/font"):getFace("cfont", 20) } } end } end,
    function() law("a window of no program", 2) for _i, p in ipairs({ unpack(panes()) }) do if p.title == "Given" then p:close() end end end,
    function() -- by hand: onto another one
        law("before the drag", 2)
        local v = panes()
        local a, b = v[#v], v[1]
        was = { a = a, b = b }
        local bar = a.bar_low and a.rect.y + a.rect.h - 20 or a.rect.y + 20
        local x = a.rect.x + a.title_bar:getSize().w / 2
        touch(a, x, bar, x + b.rect.x - a.rect.x + 15, math.min(bar + b.rect.y - a.rect.y + 15, Screen:getHeight() * 0.7))
    end,
    function() law("dragged onto another", 2) shot("dragged") check(was.a.place == "float", "it floats: " .. was.a.place)
        local p = was.a
        touch(p, p.rect.x + 2, p.rect.y + 2, p.rect.x - 200, p.rect.y - 300) end,
    -- carried slowly over the other one: that one and the icons give way before the finger lifts, and go back when the drag is called off
    function() local p, b = was.a, was.b
        was.start = { x = p.rect.x + p.title_bar:getSize().w / 2, y = p.bar_low and p.rect.y + p.rect.h - 20 or p.rect.y + 20 }
        was.from, was.to, was.seen = sz(b.rect), { x = was.start.x + b.rect.x - p.rect.x, y = math.min(was.start.y + b.rect.y - p.rect.y, Screen:getHeight() * 0.7) }, {}
        was.own, was.spots, was.all = sz(p.rect), {}, rects()
        for _j, o in ipairs(drawn()) do was.spots[o.n or 0] = sz(o) end
        was.pan = function(f) local at = function(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
            Workspace.instance:_routeGesture({ ges = "pan", start_pos = at(was.start.x, was.start.y), pos = at(was.start.x + (was.to.x - was.start.x) * f, was.start.y + (was.to.y - was.start.y) * f) }, Event:new("Gesture", {})) end
        was.pan(0.02) end,
    function() was.pan(0.3) end,
    function() law("carried a little", 2) was.pan(0.7) end,
    function() law("carried further", 2) was.pan(0.9) end,
    function() law("carried over the other one", 2) shot("carried") local m = Workspace.instance.move
        check(m and m.gave, "the others moved while it was carried") check(rects() ~= was.all, "other windows went aside: " .. rects())
        local moved = 0 for _j, o in ipairs(drawn()) do if was.spots[o.n or 0] ~= sz(o) then moved = moved + 1 end end
        check(moved > 5, "icons gave way: " .. moved) log("live step", tostring(m and m.took), "s")
        Workspace.instance:_cancelDrag() end,
    function() law("called off", 2) check(sz(was.b.rect) == was.from and sz(was.a.rect) == was.own, "all are back: " .. sz(was.b.rect) .. " / " .. was.from .. " " .. sz(was.a.rect) .. " / " .. was.own)
        was.pan(0.02) end,
    function() was.pan(0.9) end,
    function() was.seen = rects() Workspace.instance:_routeGesture({ ges = "pan_release", pos = Geom:new{ x = was.start.x + (was.to.x - was.start.x) * 0.9, y = was.start.y + (was.to.y - was.start.y) * 0.9, w = 0, h = 0 } }, Event:new("Gesture", {})) end,
    function() law("let go", 2) check(rects() == was.seen, "it lies where it was shown: " .. was.seen .. " / " .. rects()) end,
    function() law("made larger by hand", 2) was.b.title_bar.on_float() end,
    function() law("to the side") was.b.title_bar.on_float() end,
    function() law("and off it", 2) Windows.place(was.b, "tile") end,
    function() law("into the centre", 1) Windows.place(was.a, "float") end,
    function() law("one floats, one does not", 1) Registry:launch(app("bodies")) Registry:launch(app("tasks")) end,
    function() law("five", 2) shot("five") local v = #panes() Windows.minimize(panes()[1]) check(#panes() >= 1, "one put away of " .. v) end,
    function() for _ = 1, 4 do Registry:launch(app("dice"), { force = true }) end end, -- many: all get narrower before one leaves the screen
    function()
        law("many", 2) shot("many")
        local floats, least = 0, 1e9
        for _i, w in ipairs(Windows.list) do if w.place == "float" and not w.off then floats = floats + 1 end end
        for _i, p in ipairs(panes()) do least = math.min(least, p.rect.w, p.rect.h) end
        log("many:", floats, "windows,", #panes(), "seen, smallest side", least)
        check(#panes() == floats, "all are seen: " .. #panes() .. " of " .. floats)
        for _i, w in ipairs({ unpack(Windows.list, #Windows.list - 3) }) do w:close() end
    end,
    function() law("minimized") for _i, w in ipairs({ unpack(Windows.list) }) do if w.minimized or w.place and not Workspace.instance:isVisible(w) then Windows.raise(w) break end end end,
    function() law("raised") require("apps/reader/readerui"):showReader("/tmp/windowTests/fermions.txt") end,
    function() end,
    function() -- a book: whole, or a window among them
        local v = panes() for i, a in ipairs(v) do for j = i + 1, #v do check(not over(a.rect, v[j].rect), "a book: one window on another | " .. rects()) end end
        shot("book")
        local R = require("apps/reader/readerui") if R.instance then R.instance:onClose() end
        require("apps/filemanager/filemanager"):showFiles("/tmp/windowTests")
        Windows.raise(wall.window.moved_to or wall.window)
        for _i, w in ipairs({ unpack(Windows.list) }) do if w.place then w:close() end end end,
    function() local now = #drawn() check(#panes() == 0, "all closed: " .. rects()) check(not wall.standing, "the table is free again")
        check(math.abs(now - icons) < icons / 5, "its icons are back: " .. icons .. " / " .. now) shot("alone")
        for _i, p in ipairs(wall.sheets) do if p.app == "energy" then pinned = p end end
        wall:pin(pinned) check(pinned.pin, "pinned") pinned.pin.x, pinned.pin.y = math.floor(wall.W - pinned.w * pinned.zoom * pinned.pin.k), math.floor(wall.H - pinned.h * pinned.zoom * pinned.pin.k) wall:_apart(pinned) wall:_changed()
        was = { pinned.pin.x, pinned.pin.y, pinned.pin.k } Registry:launch(app("settings")) end,
    function() law("something pinned is there") shot("pinned") pane("settings"):close() end,
    function() check(pinned.pin.x == was[1] and pinned.pin.y == was[2] and pinned.pin.k == was[3], "the pinned one is back " .. table.concat(was, " ") .. " / " .. pinned.pin.x .. " " .. pinned.pin.y .. " " .. pinned.pin.k) wall:pin(pinned) wall:snap(pinned) end,
    function() check(wall.full == pinned.id, "it fills the screen") Registry:launch(app("settings")) end,
    function() law("beside a program that filled the screen") shot("beside") pane("settings"):close() end,
    function() check(wall.full == pinned.id, "and fills it again | " .. tostring(wall.full) .. " " .. tostring(wall.standing and wall.standing.as) .. " " .. rects()) end,
}
os.execute("mkdir -p /tmp/windowTests; seq 1 400 > /tmp/windowTests/fermions.txt")
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(1.5, nextStep)
end
nextStep()
