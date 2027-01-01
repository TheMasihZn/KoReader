-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The endless table (masih, 2026-12-31): you stand still, the table moves, like a cloth that two people pull. It has no end in
either direction and comes back to where it began. On it stand all programs as icons, and open programs as sheets, each in a
corridor of its own (apps/kos/corridor.lua). Where things stand and how the table bends: apps/kos/ui/wallmap.lua.

    drag the table                 it follows the finger; nothing goes on moving after that
    tap an icon                    its place comes to the middle and the program opens there, cell by cell; the icons around it make room
    tap a control                  a switch changes; one with values opens (apps/kos/wallcontrol.lua)
    hold an icon                   pin it, open one more, open it in a window
    hold an empty place            a widget (apps/kos/wallwidget.lua), an icon for a search, a link or an app of Android (an intent)
    touch a sheet in front         goes into the program; a small one comes in front first
    the line below a sheet         drag: carry the sheet; tap the name: replace, zoom, attach keys; pin; close
    two fingers on a sheet         zoom
    the ball in the corner         (masih, 2026-12-31 17:22, apps/kos/ui/ball.lua) of the hand in use, or in both: the controls lie on it, a finger turns it
                                   until the one that is wanted lies under the hand. On it the whole table small and two marks: one level out, one in
    between the keyboard's halves  the whole table small, a frame shows where you are. Touch or drag: go there; two fingers: a lens there

Three levels, the marks go from one to the next and the first button of the taskbar (wintaskbar.lua, Wall.button) from the first to the last:
    a program on the whole screen  it reaches the four corners, nothing of the table is seen but what is empty in it
    the table                      flat, with a narrow band; for working, two fingers on a program are the program's
    the overview (self.over)       everything smaller the further away; a program is itself there as long as it is open, live, in half a square or a whole
                                   one (WallMap.wide). A tap on it: the whole screen. In a round opening of the table what the device uses (apps/kos/deviceuse.lua)

What is pinned stays where it is on the screen and the table bends around it. Icons are never deformed, only smaller. Two fingers lay
a lens on what is between them; it stays there and goes with the table.

    Wall.open()                    the window
    Wall.current                   the one of the screen something runs in, or nil
    wall:show(app_id)              opens a program in a sheet, or brings its sheet in front
    wall:target()                  the sheet that was touched last: what the keys and the touchpad work on (apps/kos/wallkeys.lua)

A sheet that nobody touches is only its picture (masih, 2026-12-31: dynamic while one works with it, afterwards dead pixels that stay for
ever, unless it updates itself or is touched again). When the table opens, the pictures are read from the disk and no program is started; a
touch wakes the one it meets. A live one is painted only when something in it changed.

Kept in the setting kos_wall (a table inside a corridor has its own). Function: endlessWall. Test: tools/windowTests/run.sh wall
]]

local BB = require("ffi/blitbuffer")
local Ball = require("apps/kos/ui/ball")
local Focus = require("apps/kos/ui/focus")
local Corridor = require("apps/kos/corridor")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HostScreen = require("apps/kos/hostscreen")
local Style = require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local WallMap = require("apps/kos/ui/wallmap")
local Ring = require("apps/kos/wallring") -- the central timeline around it
local Widget = require("ui/widget/widget")
local ffi = require("ffi")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen
local wrap, floor, max, min, abs = WallMap.wrap, math.floor, math.max, math.min, math.abs

local Wall = Widget:extend{ covers = true }
local STEPS = 40 -- so many steps back

local function key()
    local s = Corridor.current()
    return "kos_wall" .. (s and s.slot and "." .. s.slot or "")
end

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end

---------------------------------------------------------------- what stands on it

--- Programs that can't be in a sheet: what Android draws, what has no window. They open as always.
local function fits(app)
    if app.id == "wall" or app.card or app.tap_only or not HostScreen.can(app) or require("apps/kos/completeness").isSwitch(app.id) then return false end
    -- a command to Explorer or to a menu: a sandbox has an Explorer of its own, a light corridor shares the one below the table
    return not (app.action or app.event) or Wall.sandboxes() and not require("apps/kos/corridorown").isMothers(app.id)
end

function Wall:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local kept = copy(G_reader_settings:readSetting(key()) or {})
    self.key = key()
    self.place = kept.place or { t = 0 }     -- where you stand: { sheet = id, dx, t } or { col, dx, t }
    self.sheets = kept.sheets or {}          -- { id, app | kind, col, t, w, h, zoom, pin = { x, y, k } }
    self.pins = kept.pins or {}              -- { app | extra, x, y, size }
    self.order = kept.order                  -- the icons in the order somebody gave them, nil: the one of the list of programs
    self.extras = kept.extras or {}          -- icons of the user: { kind = "search"|"link"|"android", what, name }
    self.rows, self.last, self.steps = kept.rows, kept.last, {}
    self.over = kept.over ~= false           -- the overview, or the table for working
    self.lens = kept.lens                    -- the lens of two fingers: { s, t, r, goal }
    self.far = kept.far                      -- the overview from so many times as far away
    self.rects, self.bends = {}, {}
    self.live = {}                           -- id -> corridor
    self.still = {}                          -- id -> the picture of one that is not awake
    self.dead = {}                           -- id -> it did not open
    self.fresh = {}                          -- id -> its picture on the disk is older than what is seen
    self:_items()
    self:_lay()
    if self.over then self:_gather() self:_lay() end
    Wall.current = self
    for _i, p in ipairs(self.sheets) do
        if p.kind ~= "widget" then self.still[p.id] = self:_read(p) end -- a widget updates itself
    end
end

local function keyOf(it) return it.app and it.app.id or it.control and "=" .. it.control or it.page and "@" .. it.page or it.extra and "+" .. tostring(it.extra.what) or "?" end

function Wall:_items()
    local Registry, items = require("apps/kos/appregistry"), {}
    for _i, group in ipairs(require("apps/kos/programgrid").groups(Registry:getApps(), {})) do
        for _j, app in ipairs(group.apps) do if app.id ~= "wall" then items[#items + 1] = { app = app, name = app.title } end end
    end
    for _i, it in ipairs(require("apps/kos/wallcontrol").items()) do
        it.on = it.state and it.state()
        items[#items + 1] = it
    end
    for _i, e in ipairs(self.extras) do items[#items + 1] = { extra = e, name = e.name } end
    for _i, it in ipairs(require("apps/kos/wallpages").items(function() self:allPages() end)) do items[#items + 1] = it end
    if self.order then -- as somebody put them; what is new comes last
        local at = {}
        for i, k in ipairs(self.order) do at[k] = i end
        for i, it in ipairs(items) do it.nth = at[keyOf(it)] or #self.order + i end
        table.sort(items, function(a, b) return a.nth < b.nth end)
    end
    self:_index(items)
end

function Wall:_index(items)
    self.items, self.of = items, {}
    for i, it in ipairs(items) do if it.app then self.of[it.app.id] = i elseif it.page then self.of["@" .. it.page] = i elseif it.control then self.of["=" .. it.control] = i end end
end

function Wall:_save()
    G_reader_settings:saveSetting(self.key, copy{ place = self.place, over = self.over, sheets = self.sheets, pins = self.pins, extras = self.extras, order = self.order, rows = self.rows, last = self.last, lens = self.lens, far = self.far })
end

--- Before something changes: what "back" leads to.
function Wall:_step()
    self.steps[#self.steps + 1] = copy{ place = self.place, sheets = self.sheets, pins = self.pins, lens = self.lens, order = self.order }
    if #self.steps > STEPS then table.remove(self.steps, 1) end
end

function Wall:back(now)
    if self.outside then self:_outside() return true end
    if #self.steps == 0 then return false end
    if not now and not self.over then return self:_away(function() return self:back(true) end) end
    local was = table.remove(self.steps)
    self.place, self.pins, self.lens = was.place, was.pins, was.lens
    if self.order ~= was.order then self.order = was.order self:_items() end
    local by = {}
    for _i, p in ipairs(was.sheets) do by[p.id] = p end
    for _i, p in ipairs(self.sheets) do -- a sheet that was closed stays closed, a new one stays
        local o = by[p.id]
        if o then p.c, p.r, p.zoom, p.pin = o.c, o.r, o.zoom, o.pin end
    end
    self:_changed()
    return true
end

--- The balls in the lower corners, by the hand in use; none while the small picture lies in the keyboard. The table bends around them as around everything that is pinned: nothing lies over anything else.
function Wall:_corners()
    local out, q = {}, Style.q(1)
    if self.inKeyboard then return out end
    local hand = Focus.hand()
    local ball = self:_ball(hand == "both" and 2 or 1)
    for _i, side in ipairs{ "left", "right" } do
        local covered = false -- a window stands there: the taskbar below it has the way back
        for _j, g in ipairs(self.standing or {}) do covered = covered or g.y + g.h > self.H - ball.R and (side == "left" and g.x < ball.R or side == "right" and g.x + g.w > self.W - ball.R) end
        if not covered and (hand == side or hand == "both") then out[#out + 1] = { side = side, flip = side == "left" and -1 or 1, x = side == "left" and 0 or self.W, y = self.H, r = ball.R } end
    end
    return out
end

--- What lies on the balls, the most used where the thumb is, and how large they are: as few steps as possible (Ball.best). It stays as long as the
-- window has this size, so nothing changes under the finger.
function Wall:_ball(count)
    local as = ("%d %d %d %d"):format(self.W, self.H, count, Style.q(1))
    if self.ball and self.ball.as == as then return self.ball end
    local turned = self.ball and self.ball.turned
    local by, ids = {}, {}
    local function add(o) by[o.id] = o ids[#ids + 1] = o.id end
    add{ id = "map", text = _("The whole table"), tap = function() if self.outside or self.over and not Ring.there() then self:deeper() else self:out() end end }
    add{ id = "in", text = _("One level in"), icon = "sort_down", tap = function() self:deeper() end }
    add{ id = "out", text = _("One level out"), icon = "sort_up", tap = function() self:out() end }
    for _i, o in ipairs(require("apps/kos/focusring").items("over")) do if not o.id:match("^tile%.") then add(o) end end -- the switches stand on the table
    by.back.tap = function() self:back() end
    local counts = G_reader_settings:readSetting("kos_press_counts") or {}
    local list, share, sum, own = {}, {}, 0, 0
    for i, id in ipairs(Focus.order("ball", ids)) do
        list[i], share[i] = by[id], (counts[id] or 0) + 1 / i
        sum = sum + share[i]
        own = own + (counts[id] or 0)
    end
    for i in ipairs(share) do share[i] = share[i] / sum end
    -- of a hundred taps so many are for the table: 80 until there are enough to count
    local on = ((counts.table or 0) + 80) / ((counts.table or 0) + own + 100)
    local R, places = Ball.best(share, floor(1.5 * Style.q(1)), self.W, self.H, on, count)
    local P = Ball.points(places)
    local order = Ball.order(P, -0.5, -0.5)
    for i, o in ipairs(list) do o.at = P[order[i]] end
    local rest = {}
    for i = #list + 1, places do rest[#rest + 1] = P[order[i]] end
    self.ball = { as = as, R = floor(R), items = list, rest = rest, turned = turned or { left = Ball.UNIT, right = Ball.UNIT } }
    return self.ball
end

--- Where the things of a ball are seen now: { it, x, y, k } nearest first; k = how large, 1 = straight ahead.
function Wall:_onBall(o, all)
    local out, ball = {}, self.ball
    for i, it in ipairs(all or ball.items) do
        local v = Ball.apply(ball.turned[o.side], it.at or it)
        if v[3] > 0.2 then out[#out + 1] = { it = it, x = o.x + o.flip * v[1] * o.r, y = o.y + v[2] * o.r, k = v[3], i = i } end
    end
    return out
end

--- How wide a cell is, whole quanta: as many as the things on the table need reach round it once, so no place is empty for nothing.
function Wall:_cellSize()
    local q = Style.q(1)
    return max(2, math.ceil(1.02 * max(self.whole.w, self.whole.h) / floor(math.sqrt(#self.items) + 0.5) / q)) * q
end

--- The icon that a sheet or a pin belongs to.
function Wall:_item(o)
    local i = self.of[type(o.app) == "table" and o.app.id or o.app or o.control and "=" .. o.control or o.page and "@" .. o.page or ""]
    if i then return self.items[i], i end
    return o.extra and { extra = o.extra } or nil
end

local function size(p) return floor(p.w * p.zoom), floor(p.h * p.zoom) + Style.q(1) end -- with the line below it

--- The places of everything, and where you stand among them.
function Wall:_lay()
    self.unlaid = nil
    local q = Style.q(1)
    self.W, self.H = max(4 * q, self.dimen.w), max(4 * q, self.dimen.h - (self.covered or 0))
    -- a keyboard that comes takes room only for as long as it is there: sizes are those without it
    if not self.whole or self.whole.w ~= self.dimen.w then self.whole = { w = self.dimen.w, h = 0 } end
    self.whole.h = max(self.whole.h, self.dimen.h, self.dimen.w == Screen:getWidth() and Screen:getHeight() - require("apps/kos/wintaskbar").heightInWindow() or 0)
    local cell = self:_cellSize()
    local shape = cell .. " " .. self.whole.w .. " " .. self.whole.h
    if self.shape ~= shape then
        self.cell, self.shape, self.rows, self.cols = cell, shape, nil, nil
        for _i, p in ipairs(self.sheets) do if p.app or p.page then self:_fit(p) end end
    end
    local list, need, together = {}, 0, {}
    for _i, p in ipairs(self.sheets) do
        if not p.pin then
            local w, h = size(p)
            if not p.c then p.c, p.r = p.col or 0, floor(((p.t or 0) - h / 2) / cell + 0.5) end -- as it was kept before
            local up = p == self.carried -- where it would come to lie now: the others give way
            list[#list + 1] = { id = up and "landing" or p.id, c = p.c, r = p.r, w = w, h = h, first = up }
            local of = p.attach or p.id -- a program with its keys is one tall thing
            together[of] = (together[of] or 0) + math.ceil(h / cell)
            need = max(need, together[of])
        end
    end
    local l, on = self.lens, nil
    if l and self.wall then -- it stays on what it lies on when others come or go
        local at, g = self.wall:at(l.s, l.t).sheet, self.wall:segment(l.s)
        on = at and { id = at.id, ds = wrap(l.s - at.s, self.wall.S), dt = wrap(l.t - at.t, self.wall.T) } or { col = g.col, ds = l.s - g.s }
    end
    local hide = {} -- what is open on the table stands there itself
    for _i, p in ipairs(self.sheets) do
        local _it, i = self:_item(p)
        if i and not p.pin then hide[i] = true end
    end
    local g = self.growing
    if g then
        hide[g.i] = true
        list[#list + 1] = { id = "grow", c = g.c, r = g.r, w = g.n * cell, h = g.m * cell }
    end
    -- masih, 2026-12-31 19:21: an empty place of the surface, where one sees inside; all others go before it
    local n = max(2, min(3, floor(min(self.W, self.H) / cell) - 1))
    self.hole = self.hole or { c = 0, r = 0 }
    self.hole.n = self:_opening(n)
    list[#list + 1] = { id = "hole", c = self.hole.c, r = self.hole.r, w = n * cell, h = n * cell }
    self.wall = WallMap.wall{ count = #self.items, hide = hide, cols = self.cols, cw = cell, ch = cell, square = true, W = self.W, H = self.H, sheets = list, rows = self:_shape(list, n) or self.rows, need = need }
    if not self:_shape(list, n) then self.rows = self.wall.rows end
    if self.carried or self.cols then self.cols = self.wall.cols end -- it gets no narrower under the hand, nor when it lets go: all would jump
    self.laid = self:_distant()
    self.by = {}
    for _i, p in ipairs(self.wall.sheets) do self.by[p.id] = p end
    if on then
        local at = on.id and self.by[on.id]
        if at then l = { s = (at.s + on.ds) % self.wall.S, t = (at.t + on.dt) % self.wall.T, r = l.r, goal = l.goal }
        elseif on.id then l = nil -- its sheet is gone
        else for _i, g in ipairs(self.wall.seg) do if g.col == on.col then l = { s = g.s + on.ds, t = l.t, r = l.r, goal = l.goal } end end end
        self.lens = l
    end
    local at, s = self.place, 0
    if at.sheet and self.by[at.sheet] then s = self.by[at.sheet].s + (at.dx or 0)
    else for _i, g in ipairs(self.wall.seg) do if g.col == min(at.col or 0, self.wall.cols - 1) then s = g.s + (at.dx or 0) end end end
    self.s, self.t = floor(s) % self.wall.S, floor(at.t or 0) % self.wall.T
    local shapes = {}
    for _i, p in ipairs(self.sheets) do
        if p.pin then
            local w, h = size(p)
            shapes[#shapes + 1] = { x = p.pin.x, y = p.pin.y, w = w * p.pin.k, h = h * p.pin.k }
        end
    end
    for _i, p in ipairs(self.pins) do shapes[#shapes + 1] = { cx = p.x, cy = p.y, r = p.size * 0.8 } end
    for _i, g in ipairs(self.standing or {}) do shapes[#shapes + 1] = { x = g.x, y = g.y, w = g.w, h = g.h } end
    self.corners = self:_corners()
    for _i, o in ipairs(self.corners) do shapes[#shapes + 1] = { cx = o.x, cy = o.y, r = o.r + floor(q * 0.6) } end
    local quick = self.quick or self.standing and true -- around windows, and while something moves, a coarser sheet does: a fifth of the work
    local told = #shapes > 0 and require("json").encode{ shapes, self.W, self.H, quick } or nil
    local known
    for i, b in ipairs(self.bends) do if b.told == told then known = table.remove(self.bends, i) break end end
    if told ~= self.told and known then self.told, self.bend = told, known.bend
    elseif told ~= self.told then
        local file = ("%s/wall/%dx%d.bend"):format(require("datastorage"):getSettingsDir(), self.W, self.H)
        self.told, self.bend = told, told and WallMap.bend(shapes, self.W, self.H, quick, file) or nil
        local bend = self.bend
        if bend and not bend.kept and not quick then -- it is there at the next start; not while the table is still being arranged
            UIManager:scheduleIn(5, function() if self.bend == bend and not self.gone then require("util").makePath(file:match("^(.*)/")) bend.keep(file) end end)
        end
    end
    if self.bend then -- the last ones are kept: a window that closes gives back the table as it was
        table.insert(self.bends, 1, { told = told, bend = self.bend })
        self.bends[9] = nil
    end
    self:_look()
end

--- In the overview a program is as little deformed as an icon: as much smaller as its place is squeezed, the same in both directions, in the
-- middle of its place. { x, y, k } from its upper left corner on the screen.
function Wall:_rect(id)
    if not self.over then return end
    if self.rects.view ~= self.view then self.rects = { view = self.view } end
    local at = self.by[id]
    if not at then return end
    local o = self.rects[id]
    if not o then
        local v = self.view
        local ds, dt = wrap(at.s - self.s, self.wall.S), wrap(at.t - self.t, self.wall.T)
        local x0, x1, y0, y1 = -1 / 0, 1 / 0, -1 / 0, 1 / 0
        for i = -1, 1, 0.5 do -- the largest upright one inside its place, also where the table bends
            x0, x1 = max(x0, (v.to(ds - at.w / 2, dt + i * at.h / 2))), min(x1, (v.to(ds + at.w / 2, dt + i * at.h / 2)))
            y0, y1 = max(y0, select(2, v.to(ds + i * at.w / 2, dt - at.h / 2))), min(y1, select(2, v.to(ds + i * at.w / 2, dt + at.h / 2)))
        end
        x0, x1, y0, y1 = max(x0, 0), min(x1, self.W), max(y0, 0), min(y1, self.H) -- whole, also where the table meets itself
        for _i, g in ipairs(self.standing or {}) do if x0 < g.x + g.w and g.x < x1 and y0 < g.y + g.h and g.y < y1 then -- what a window leaves of its place
            local best, k = nil, 0
            for _j, c in ipairs{ { x0, g.x, y0, y1 }, { g.x + g.w, x1, y0, y1 }, { x0, x1, y0, g.y }, { x0, x1, g.y + g.h, y1 } } do
                local one = min((c[2] - c[1]) / at.w, (c[4] - c[3]) / at.h)
                if one > k then best, k = c, one end
            end
            best = best or { x0, x0, y0, y0 }
            x0, x1, y0, y1 = best[1], best[2], best[3], best[4]
        end end
        local k = max(0.01, min(1, (x1 - x0) / at.w, (y1 - y0) / at.h))
        if self.standing and k < 0.02 then x0, x1, y0, y1, k = self.W, self.W, self.H, self.H, 1e-4 end -- no room is left for it: not seen
        o = { x = (x0 + x1 - at.w * k) / 2, y = (y0 + y1 - at.h * k) / 2, k = k, w = at.w * k, h = at.h * k }
        self.rects[id] = o
    end
    return o
end

--- masih, 2027-01-01 13:49: zooming out is the radius of the black hole growing. From z times as far away everything is z times smaller and nearer
-- to the next, so more of it is seen; the opening grows all the same, in whole cells. Farthest: the whole table lies flat on the page.
function Wall:_distant() return self.over and (self.far or 1) > 1 end

function Wall:_opening(n)
    self.nearest = n
    if not self:_distant() then return n end
    return max(n, min(math.ceil(n * self.far ^ 1.25), floor(0.85 * self.far * min(self.W, self.H) / self.cell)))
end

--- From far away the table has the shape of the page, so that nothing of either is left over: how many rows; near it is square (nil).
function Wall:_shape(list, n)
    if not self:_distant() then return end
    local cells = #self.items
    for _i, o in ipairs(list) do if o.id ~= "hole" then cells = cells + math.ceil(o.w / self.cell) * math.ceil(o.h / self.cell) - 1 end end
    local most = math.sqrt(max(1, cells * self.cell ^ 2 / self.W / self.H))
    return floor(math.sqrt((cells + (n * most ^ 1.25) ^ 2) * self.H / self.W) + 0.5)
end

function Wall:_farthest()
    if self.laid then return max(1, min(self.wall.S / self.W, self.wall.T / self.H)) end
    local far, over = self.far, self.over
    self.far = 1.001 -- as it will be laid out then
    local rows = self:_shape(self.wall.sheets, self.nearest)
    self.far, self.over = far, over
    local cells = #self.items + self.nearest ^ 2
    return max(1, min(rows * self.cell / self.H, math.ceil(cells / rows) * self.cell / self.W))
end

--- z times as far away; what lay at x0, y0 comes to lie at x, y.
function Wall:_from(z, g, x, y)
    self.far = z > 1 and z or nil
    g.x, g.y = x, y
    if self:_opening(self.nearest) ~= self.hole.n or self:_distant() ~= self.laid then
        self.hole.n = self:_opening(self.nearest)
        self:_gather()
        self:_lay()
        local s, t
        if g.i then s, t = self.wall:place(g.i)
        elseif g.id and self.by[g.id] then s, t = self.by[g.id].s, self.by[g.id].t end
        if s then g.s, g.t = s + g.dx, t + g.dy end
    end
    if self.far then self.far = min(self.far, self:_farthest()) end
    self:_look()
    for _i = 1, 5 do
        local a, b = self.view.from(x, y)
        local ds, dt = wrap(g.s - a - self.s, self.wall.S), wrap(g.t - b - self.t, self.wall.T)
        if abs(ds) < 1 and abs(dt) < 1 then break end
        self:_go(self.s + ds, self.t + dt)
    end
    self:_dirty()
end

--- You stand at s, t.
function Wall:_look()
    -- masih, 2026-12-31: the band where things are smaller is narrow, half a quantum; zooming makes it narrower still before anything grows
    local band, goal = WallMap.zoom(self.lens and self.lens.goal or 1, self.W, self.H, Style.q(1) / 2)
    if self.over then band, goal = "wide", 1 end
    self.ring = self.over and self.outside and Ring.place(self.W, self.H, self.corners, Ring.wide()) or nil
    if self.ring then -- the whole table on the round surface, the central timeline around it
        local L = floor(math.sqrt(self.W * self.H)) -- as much of it as the page shows, only smaller
        self.ring.f = 2 * self.ring.r / L
        self.warp = Ring.surface(self.ring, L)
        self.view = WallMap.view(self.wall, self.s, self.t, L, L, self.warp, band)
        return
    end
    local z = self.over and self.far or 1
    if z > 1 then
        local bend = self.bend
        self.warp = {
            forward = function(u, v) u, v = u / z, v / z if bend then return bend.forward(u, v) end return u, v end,
            toSource = function(x, y) if bend then x, y = bend.toSource(x, y) end return x * z, y * z end,
        }
        self.view = WallMap.view(self.wall, self.s, self.t, self.W * z, self.H * z, self.warp, band, nil, self.near)
        return
    end
    self.view = WallMap.view(self.wall, self.s, self.t, self.W, self.H, self.bend, band, nil, self.near)
    self.warp = self.bend
    local l = not self.over and self.lens -- { s, t, r, goal }: lies on the table and goes with it, smaller where the table is squeezed
    if l then
        local ds, dt = wrap(l.s - self.s, self.wall.S), wrap(l.t - self.t, self.wall.T)
        local v = self.view
        self.warp = WallMap.magnify(v.cx + v.X.x(ds), v.cy + v.Y.x(dt), max(1, l.r * min(1, v.X.slope(ds), v.Y.slope(dt))), goal, self.W, self.H, self.bend)
        self.warp.reached = self.warp.reached * l.goal / goal
        self.view = WallMap.view(self.wall, self.s, self.t, self.W, self.H, self.warp, band)
    end
end

function Wall:_go(s, t)
    self.s, self.t = floor(s + 0.5) % self.wall.S, floor(t + 0.5) % self.wall.T
    self.near = nil
    local g = self.wall:segment(self.s)
    self.place = { t = self.t }
    local on = self.wall:at(self.s, self.t).sheet
    if on then self.place.sheet, self.place.dx = on.id, wrap(self.s - on.s, self.wall.S)
    else self.place.col, self.place.dx = g.col, self.s - g.s end
    self:_look()
    self:_dirty()
end

function Wall:_dirty()
    self.stale = true
    if self.window then UIManager:setDirty(self.window.moved_to or self.window, "ui") end
end

--- Windows are fermions (masih, 2027-01-01 17:06): one that opens does not lie over what is on the table, the table goes around it as around what is
-- pinned, and back when it closes. Called by apps/kos/workspace.lua whenever its windows have moved.
function Wall:around()
    if self.gone or not self.window then return end
    local ws, window, guests = require("apps/kos/workspace").instance, self.window.moved_to or self.window, {}
    local below = false
    if ws and ws.shown and not ws.covers_fullscreen then
        for _i, e in ipairs(UIManager._window_stack) do if e.widget == window then below = true elseif e.widget == ws then break end end
    end
    for _i, p in ipairs(below and ws or {}) do
        local r = p.rect
        local x0, y0, x1, y1 = max(0, r.x - self.dimen.x), max(0, r.y - self.dimen.y), min(self.dimen.w, r.x + r.w - self.dimen.x), min(self.dimen.h, r.y + r.h - self.dimen.y)
        if x1 > x0 and y1 > y0 and (x1 - x0 < self.dimen.w or y1 - y0 < self.dimen.h) then guests[#guests + 1] = { x = x0, y = y0, w = x1 - x0, h = y1 - y0 } end
    end
    local as = {}
    for i, g in ipairs(guests) do as[i] = table.concat({ g.x, g.y, g.w, g.h }, " ") end
    guests.live = ws and ws.move and ws.move.gave or nil -- a window is still carried: a coarser sheet is enough for so long
    as = table.concat(as, ",") .. (guests.live and " live" or "")
    guests.as = as
    if as == (self.due or self.standing or { as = "" }).as then return end
    if guests.live then self.due = nil return self:_bendAround(guests) end
    self.due = guests
    self:_bendSoon()
end

--- The window is there at once, over the table as it still is; the table bends once, afterwards: that is the longer work. What changes until then,
-- other windows, a keyboard that comes, another size, is in that one bend.
function Wall:_bendSoon()
    if self.bending then return end
    self.bending = true
    UIManager:tickAfterNext(function()
        self.bending = nil
        local due = self.due
        self.due = nil
        if self.gone then return end
        if self.unlaid or due and due.as ~= (self.standing and self.standing.as or "") then self:_bendAround(due or self.standing or {}) end
    end)
end

function Wall:_bendAround(guests)
    self.standing = #guests > 0 and guests or nil
    for _i, p in ipairs(self.sheets) do if p.pin and p.pin.home then p.pin = p.pin.home end end
    if self.standing then for _i, p in ipairs(self.sheets) do if p.pin then -- what is pinned gives way too
        local o, w, h = { x = p.pin.x, y = p.pin.y, k = p.pin.k }, size(p)
        for _j, g in ipairs(self.standing) do if o.x < g.x + g.w and g.x < o.x + w * o.k and o.y < g.y + g.h and g.y < o.y + h * o.k then
            self:_apart(p)
            p.pin.home = o
            break
        end end
    end end end
    if self.standing and self.full then -- a program that had the whole screen moves aside too
        self.yielded = self.full
        self:detach(nil, true)
    end
    local back = not self.standing and self.yielded and self:sheet(self.yielded)
    if not self.standing then self.yielded = nil end
    self:_lay()
    self:_dirty()
    if back and not self.full then self:snap(back) end
end

function Wall:_changed()
    self:_lay()
    if self.over and self.measured and not self.moving then UIManager:nextTick(function() self:_measure() end) end
    self:_save()
    self:_rest() -- what was put here is on the disk after some seconds, also when Android ends UniOS
    self:_dirty()
end

function Wall:sheet(id) for i, p in ipairs(self.sheets) do if p.id == id then return p, i end end end

--- In front of you: its middle in the middle.
--- How far from the middle something w x h has to stand so that it does not lie under the ball of controls, as far as there is room.
function Wall:_clear(w, h)
    local q, x, y = Style.q(1), 0, 0
    if self.over then return 0, 0 end
    for _i, o in ipairs(self.corners) do
        local mx, my = #self.corners > 1 and 0 or max(0, (self.W - w) / 2 - q / 2), max(0, (self.H - h) / 2 - q / 2)
        for k = 0, 1, 0.1 do
            x, y = k * mx * o.flip, k * my
            local dx, dy = max(0, abs(o.x - self.W / 2 + x) - w / 2), max(0, self.H / 2 + y - h / 2)
            if dx * dx + dy * dy > (o.r + 0.6 * q) ^ 2 then break end
        end
    end
    local x0, y0, x1, y1
    for _i, p in ipairs(self.sheets) do if p.pin and p ~= self.carried then
        local a, b = size(p)
        x0, y0 = min(x0 or self.W, p.pin.x), min(y0 or self.H, p.pin.y)
        x1, y1 = max(x1 or 0, p.pin.x + a * p.pin.k), max(y1 or 0, p.pin.y + b * p.pin.k)
    end end
    for _i, g in ipairs(self.standing or {}) do x0, y0, x1, y1 = min(x0 or self.W, g.x), min(y0 or self.H, g.y), max(x1 or 0, g.x + g.w), max(y1 or 0, g.y + g.h) end
    if x0 and x1 > self.W / 2 - x - w / 2 and x0 < self.W / 2 - x + w / 2 and y1 > self.H / 2 - y - h / 2 and y0 < self.H / 2 - y + h / 2 then
        -- what is pinned stays in front: beside it, where most of this is seen
        local best, seen
        for _i, r in ipairs{ { 0, 0, x0, self.H }, { x1, 0, self.W, self.H }, { 0, 0, self.W, y0 }, { 0, y1, self.W, self.H } } do
            local a, b = r[3] - r[1], r[4] - r[2]
            local much = max(0, min(a, w)) * max(0, min(b, h))
            if not seen or much > seen then best, seen = r, much end
        end
        x, y = self.W / 2 - (best[1] + best[3]) / 2, self.H / 2 - (best[2] + best[4]) / 2
    end
    return floor(x), floor(y)
end

function Wall:ahead(p)
    self.last = p.id
    local at = self.by[p.id]
    if at and self.over then -- all that lie side by side, when the page can hold them
        local x0, y0, x1, y1 = -at.w / 2, -at.h / 2, at.w / 2, at.h / 2
        local all = { unpack(self.sheets) }
        all[#all + 1] = self.hole
        for _i, o in ipairs(all) do
            local b = o ~= p and (o.app or o.page or o == self.hole) and self.by[o.id or "hole"]
            if b then
                local s, t = wrap(b.s - at.s, self.wall.S), wrap(b.t - at.t, self.wall.T)
                local a0, b0, a1, b1 = min(x0, s - b.w / 2), min(y0, t - b.h / 2), max(x1, s + b.w / 2), max(y1, t + b.h / 2)
                if a1 - a0 <= self.W and b1 - b0 <= self.H then x0, y0, x1, y1 = a0, b0, a1, b1 end
            end
        end
        at = { s = at.s + (x0 + x1) / 2, t = at.t + (y0 + y1) / 2, w = x1 - x0, h = y1 - y0 }
    end
    if at then
        local dx, dy = self:_clear(at.w, at.h)
        self:_go(at.s + dx, at.t + dy + (at.h < self.H and 0 or floor((at.h - self.H) / 2)))
    end
    self:_save()
end

function Wall:target()
    local p = self.last and self:sheet(self.last)
    if p then self:_wake(p) end
    local s = p and self.live[p.id]
    return s and not s.ended and s or nil, p
end

---------------------------------------------------------------- its corridors

local Shown = {} -- how a corridor asks where it is shown (Corridor.sheet)
Shown.__index = Shown
function Shown:front() return self.wall.last == self.p.id end
function Shown:bring() if self.wall.last ~= self.p.id then self.wall:ahead(self.p) end end
function Shown:holds(pos)
    local o = self.wall.dimen
    if self.wall.full then return self.wall.full == self.p.id and o:contains(pos) and Geom:new{ x = pos.x - o.x, y = pos.y - o.y, w = 0, h = 0 } or nil end
    if self.wall.over then return nil end
    local hit = self.wall:_at(pos.x - o.x, pos.y - o.y)
    return hit and hit.p == self.p and hit.x and Geom:new{ x = hit.x, y = hit.y, w = 0, h = 0 } or nil
end
function Shown:seen() return self.wall:_shows(self.p) end
function Shown:keys() -- a keyboard on the table is enough
    for _i, p in ipairs(self.wall.sheets) do if p.kind == "keys" then return true end end
    return false
end
function Shown:region(d)
    local o = self.wall.dimen
    if self.wall.full then return self.wall.full == self.p.id and (d and Geom:new{ x = o.x + d.x, y = o.y + d.y, w = d.x2 - d.x, h = d.y2 - d.y } or o) or Geom:new{ x = o.x, y = o.y, w = 0, h = 0 } end
    self.wall:_where(self.p, d)
end

--- Each program is a sandbox: a second UniOS from the source in Q, with files and errors of its own (apps/kos/corridorown.lua). Off by the
-- person's choice, or where it does not start, the program runs in a light corridor of this UniOS.
function Wall.sandboxes() return G_reader_settings:nilOrTrue("kos_wall_own") end

local function sandbox(self, p, app)
    if p.kind or not app or p.light or not Wall.sandboxes() then return end
    local Own = require("apps/kos/corridorown")
    if Own.isMothers(app.id) then return end
    local ok, s, why = pcall(Corridor.sheet, { own = ("Table %s %d %s"):format(self.key, p.id, app.id), app = app, w = p.w, h = p.h, title = app.title,
        window = self.window, view = setmetatable({ wall = self, p = p }, Shown), barless = true, later = function(there, reason) -- it starts in slices, the table goes on
            if self.gone or not self:sheet(p.id) then return end
            if there then self.fresh[p.id] = true self:_forget(p) -- until now what was kept, or its icon, was seen
            else
                logger.warn("Wall: no sandbox for", app.id, reason)
                p.light, self.live[p.id] = true, nil
                self:_wake(p)
                p.light = nil
            end
            self:_dirty()
        end })
    if ok and s then return s end
    logger.warn("Wall: no sandbox for", app.id, ok and why or s)
end

function Wall:_wake(p)
    if self.gone or self.live[p.id] or not self:sheet(p.id) then return end
    local app = p.app and require("apps/kos/appregistry").app(p.app)
    local ok, s = true, sandbox(self, p, app)
    if not s then ok, s = pcall(Corridor.sheet, { app = app, w = p.w, h = p.h, slot = "wall." .. p.id, title = app and app.title or p.name or "",
        window = self.window, view = setmetatable({ wall = self, p = p }, Shown), barless = true, bare = p.kind ~= nil }) end
    if not ok then logger.err("Wall: a sheet did not open:", s) return end
    self.live[p.id] = s
    if not s.starting then self:_forget(p) end -- from now on its own picture is there
    if p.kind == "widget" or p.page then require("apps/kos/wallwidget").open(p, s)
    elseif p.kind == "control" then
        local it = self:_item(p)
        if it then require("apps/kos/wallcontrol").open(it, s) end
    elseif p.kind then require("apps/kos/wallkeys").open(self, p, s) end
    self:_dirty()
end

---------------------------------------------------------------- what is left of one that sleeps: its pixels

function Wall:_file(p) return require("datastorage"):getSettingsDir() .. "/wall/" .. self.key .. "-" .. p.id .. ".still" end

--- Writes the picture of a live sheet: colours as they lie in memory, packed.
function Wall:_write(p)
    local s = self.live[p.id]
    if not s or s.ended or not s.bb or not self.fresh[p.id] or p.kind == "widget" then return end
    local bb = s.bb
    local n = tonumber(bb.stride) * bb:getHeight()
    local ok, err = pcall(function()
        local bytes, size = require("ffi/zstd").zstd_compress(bb.data, n, 1)
        local owner = BB.new(tonumber(size), 1, BB.TYPE_BB8, bytes) -- the memory came from C; a buffer that owns it gives it back
        owner:setAllocated(1)
        local lfs = require("libs/libkoreader-lfs")
        lfs.mkdir(require("datastorage"):getSettingsDir() .. "/wall")
        local name = self:_file(p)
        local f = assert(io.open(name .. ".new", "wb"))
        f:write(("%s %d %d %d %d %s\n"):format(p.app or p.kind or "", bb:getWidth(), bb:getHeight(), tonumber(bb:getType()), tonumber(bb.stride), tostring(Style.dark())))
        f:write(ffi.string(bytes, size))
        f:close()
        owner:free()
        os.rename(name .. ".new", name)
    end)
    if ok then self.fresh[p.id] = nil else logger.warn("Wall: a picture was not kept:", err) end
end

--- The picture of a sheet that sleeps, or nil: none there, or of another size, program or for the other half of the day.
function Wall:_read(p)
    local f = io.open(self:_file(p), "rb")
    if not f then return nil end
    local head, data = f:read("*l"), f:read("*a")
    f:close()
    local app, w, h, kind, stride, dark = (head or ""):match("^(%S*) (%d+) (%d+) (%d+) (%d+) (%a+)$")
    w, h, kind, stride = tonumber(w), tonumber(h), tonumber(kind), tonumber(stride)
    if not w or app ~= (p.app or p.kind or "") or w ~= p.w or h ~= p.h or kind ~= tonumber(Screen.bb:getType()) or dark ~= tostring(Style.dark()) then return nil end
    local ok, bb = pcall(function()
        local bytes, size = require("ffi/zstd").zstd_uncompress(data, #data)
        local owner = BB.new(tonumber(size), 1, BB.TYPE_BB8, bytes)
        owner:setAllocated(1)
        local out = BB.new(w, h, Screen.bb:getType())
        if tonumber(size) ~= stride * h or tonumber(out.stride) ~= stride then owner:free() out:free() return nil end
        ffi.copy(out.data, bytes, stride * h)
        owner:free()
        out:setInverse(Screen.bb:getInverse())
        return out
    end)
    return ok and bb or nil
end

function Wall:_forget(p, forever)
    if self.still[p.id] then self.still[p.id]:free() self.still[p.id] = nil end
    if forever then os.remove(self:_file(p)) end
end

--- Some seconds after the last touch the pictures of what was touched are written down, and the arrangement: Android may end all of it unasked.
function Wall:_rest()
    if not self.resting then self.resting = function() if not self.gone then for _i, p in ipairs(self.sheets) do if p.id ~= self.full then self:_write(p) end end self:_save() G_reader_settings:flush() end end end
    UIManager:unschedule(self.resting)
    UIManager:scheduleIn(3, self.resting)
end

--- What is seen of a sheet: the picture of the live one, or what was kept.
function Wall:_seen(id)
    local s = self.live[id]
    return s and s.bb or self.still[id]
end

--- How large a new sheet is: width, height, zoom. A program keeps the layout it has on the whole screen, only its picture is smaller, and with
-- the line below it, it fills a square of whole cells, or exactly half of one: then two make the square (masih, 2026-12-31 17:15).
function Wall:_room(o)
    local q, c = Style.q(1), self.cell
    if o.app then
        local W, H = self.whole.w, self.whole.h
        local n = max(2, 2 * floor(min(W, H) / c / 2))
        -- a whole square leaves the corner to the ball of controls (5 to 6 quanta), so that it hardly bends around it
        if abs(W - H) < 0.25 * H then while n > 2 and (W - n * c) ^ 2 + (H - n * c) ^ 2 < (5.2 * q) ^ 2 do n = n - 1 end end
        local a, b = W < 0.75 * H and n / 2 or n, W > 1.33 * H and n / 2 or n
        local zoom = a * c / W
        return W, floor((b * c - q) / zoom), zoom
    end
    if o.page then return 2 * c, 2 * c - q, 1 end -- a square; its layout is its own at every size
    local w = o.w or max(2, floor((self.W > self.H and 0.45 or 0.78) * self.W / c)) * c
    local h = o.h or max(1, floor(0.72 * self.H / c)) * c - q
    if o.control then
        w = min(w, max(1, floor(10 * q / c)) * c)
        h = min(h, math.ceil((require("apps/kos/wallcontrol").size(self:_item(o), w) + q) / c) * c - q)
    end
    return max(w, 4 * q), max(h, 2 * q), 1
end

--- The screen, or the size of a cell, is another one: so is the place of a program.
function Wall:_fit(p)
    local w, h, zoom = self:_room(p.page and { page = p.page } or { app = p.app })
    if p.w ~= w or p.h ~= h then self:_forget(p) end
    p.w, p.h, p.zoom, p.own = w, h, zoom, zoom
    local s = self.live[p.id]
    if s and not s.ended and self.full ~= p.id then s:resize(w, h) end
end

--- A new sheet with its middle at s, t; or with c, r as its upper left cell.
function Wall:_new(o, s, t, c, r)
    local id = 0
    for _i, p in ipairs(self.sheets) do id = max(id, p.id) end
    local w, h, zoom = self:_room(o)
    local p = { id = id + 1, app = o.app, kind = o.kind, name = o.name, control = o.control, w = w, h = h, zoom = zoom, own = zoom, attach = o.attach, widget = o.widget, page = o.page }
    if c then p.c, p.r = c, r else self:_cell(p, s, t) end
    self.sheets[#self.sheets + 1] = p
    self:_lay()
    self:_wake(p)
    self:_rest() -- on the disk after some seconds: Android may end UniOS before anything else is touched
    return p
end

--- Its middle comes as near to s, t as whole cells allow.
function Wall:_cell(p, s, t)
    local w, h = size(p)
    local cw, ch = self.wall.cw, self.wall.ch
    p.c = floor(s / cw - math.ceil(w / cw) / 2 + 0.5) % self.wall.cols
    p.r = floor(t / ch - math.ceil(h / ch) / 2 + 0.5) % self.wall.rows
end

--- A control with values as a sheet.
function Wall:_showControl(it)
    local _it, i = self:_item(it)
    local s, t = self:_home(i)
    if not s then
        for _i, p in ipairs(self.sheets) do if p.control == it.control then return self:ahead(p) end end
        return
    end
    local p = self:_new({ kind = "control", control = it.control, name = it.name }, s, t)
    self:ahead(p)
    return p
end

local function atHome(s)
    if s.own then return s:ask("home") end
    return s:run(function() return require("apps/kos/startpage").inFront() end)
end

local GLIDE, GROW = 0.18, 0.18 -- seconds

--- The place of an icon comes to the middle; there it grows, cell by cell, to the room that its program needs, and at each step the others
-- stand in cells of their own: nothing ever meets (masih, 2026-12-31). Then `done`. A touch ends it at once; e-ink does without.
function Wall:_grow(it, done)
    local _it, i = self:_item(it)
    local s1, t1 = self:_home(i)
    if not s1 or Device:hasEinkScreen() then return done() end
    local time, Motion = require("ui/time"), require("apps/kos/ui/motion")
    local w, h, zoom = self:_room(it.app and { app = it.app.id } or it)
    w, h = w * zoom, h * zoom
    local cw, ch, cols, rows, s0, t0 = self.wall.cw, self.wall.ch, self.wall.cols, self.wall.rows, self.s, self.t
    local n, m = math.ceil(w / cw - 0.01), math.ceil((h + Style.q(1)) / ch - 0.01)
    local ds, dt = wrap(s1 - s0, self.wall.S), wrap(t1 - t0, self.wall.T)
    local glide, steps, start = (abs(ds) > 1 or abs(dt) > 1) and GLIDE or 0, max(n, m), time.now()
    local grow
    function grow()
        if self.gone or self.growth ~= grow then return end
        local at = time.to_s(time.now() - start)
        if at >= glide + GROW then return self:_grown() end
        self.moving = true
        if at < glide then
            local k = Motion.cross(at, glide)
            self:_go(s0 + k * ds, t0 + k * dt)
        else
            local k = min(steps, 1 + floor((at - glide) / GROW * steps))
            local a, b = math.ceil(n * k / steps), math.ceil(m * k / steps)
            if not self.growing or self.growing.n ~= a or self.growing.m ~= b then
                self.growing = { i = i, it = it, n = a, m = b, c = floor(s1 / cw - a / 2 + 0.5) % cols, r = floor(t1 / ch - b / 2 + 0.5) % rows }
                self.place = { sheet = "grow", dx = 0, t = self.t }
                self:_lay()
                local g = self.by.grow
                local dx, dy = self:_clear(g.w, g.h)
                self:_go(g.s + dx, g.t + dy)
            end
        end
        UIManager:nextTick(grow)
    end
    self.growth, self.grownDone = grow, function()
        self.place = { col = floor(s1 / cw), dx = s1 % cw, t = t1 }
        self:_lay()
        done()
    end
    grow()
end

--- It has its size (or was touched before).
function Wall:_grown()
    local done = self.grownDone
    if not done then return end
    self.growth, self.grownDone, self.growing, self.moving = nil, nil, nil, nil
    done()
end

--- masih, 2026-12-31 19:07: back, closing and the way to the overview do not glide and do not jump, they zoom out. What is seen now is kept as
-- a picture, `change` does what it does at once, and the picture shrinks to where the same piece of the table lies after it, as long as an icon
-- takes to grow. `from`: the piece of the screen, nil: all of it; `to()`: where it goes, x, y, w, h.
function Wall:_shrink(from, to, change)
    self:_still()
    local own = self.full and self.live[self.full]
    local seen, dx, dy = self.canvas, 0, 0
    if own then
        if own.bb and not own.ended and not atHome(own) then seen = own.bb else seen, dx, dy = Screen.bb, self.dimen.x, self.dimen.y end
    end
    from = from or { x = 0, y = 0, w = self.dimen.w, h = self.dimen.h }
    local x, y = max(0, floor(from.x)), max(0, floor(from.y))
    local w = seen and min(floor(from.x + from.w), self.dimen.w, seen:getWidth() - dx) - x or 0
    local h = seen and min(floor(from.y + from.h), self.dimen.h, seen:getHeight() - dy) - y or 0
    if self.gone or w < 8 or h < 8 or Device:hasEinkScreen() or Wall.inFront() ~= self then return change() end
    local bb = BB.new(w, h, seen:getType())
    bb:setInverse(seen:getInverse())
    bb:blitFrom(seen, 0, 0, dx + x, dy + y, w, h)
    if seen == self.canvas then -- the controls stay where they are
        local c = Style.painter(bb, 0, 0)
        self:_ballRows(function(bx, by, n) c:rect(bx - x, by - y, n, 1, c.c.card) end)
    end
    local z = { bb = bb, x = x, y = y, w = w, h = h }
    self.zooming = z
    local out = change()
    local a, b, c, d = to()
    if self.zooming ~= z then return out end
    if not a or c >= w then self:_still() return out end -- it would not get smaller
    z.to = { x = a, y = b, w = max(1, c), h = max(1, d) }
    local function frame()
        if self.gone or self.zooming ~= z then return end
        if z.start and require("ui/time").to_s(require("ui/time").now() - z.start) >= GROW then return self:_still() end
        UIManager:setDirty(self.window.moved_to or self.window, "ui")
        UIManager:nextTick(frame)
    end
    frame()
    return out
end

--- One picture of it. The time starts with the first one: before it the table itself had to be painted.
function Wall:_paintShrink(bb, x, y)
    local z, time = self.zooming, require("ui/time")
    if not z.to then return end
    z.start = z.start or time.now()
    local k = require("apps/kos/ui/motion").cross(time.to_s(time.now() - z.start), GROW)
    local w = max(1, floor(z.w + k * (z.to.w - z.w) + 0.5)) -- one scale for both ways: nothing in it is deformed
    local h = max(1, floor(z.h * w / z.w + 0.5))
    local small = w == z.w and z.bb or require("ffi/mupdf").scaleBlitBuffer(z.bb, w, h)
    small:setInverse(z.bb:getInverse())
    local left, top = floor(z.x + k * (z.to.x - z.x) + 0.5), floor(z.y + k * (z.to.y - z.y) + 0.5)
    h = min(h, max(1, floor(z.h + k * (z.to.h - z.h) + 0.5)))
    local cx, cy = max(0, -left), max(0, -top)
    w, h = min(w, self.dimen.w - left) - cx, min(h, self.dimen.h - top) - cy
    if w > 0 and h > 0 then bb:blitFrom(small, x + left + cx, y + top + cy, cx, cy, w, h) end
    if small ~= z.bb then small:free() end
    self:_ballRows(function(bx, by, n) bb:blitFrom(self.canvas, x + bx, y + by, bx, by, n, 1) end)
end

--- The rows of pixels under the balls of controls.
function Wall:_ballRows(fn)
    for _i, o in ipairs(self.corners or {}) do
        for i = 0, min(floor(o.r), o.y) - 1 do
            local n = floor(math.sqrt(o.r ^ 2 - i ^ 2))
            fn(o.side == "left" and 0 or max(0, o.x - n), o.y - i - 1, n)
        end
    end
end

--- It is there, or somebody touched the table: at rest.
function Wall:_still()
    local z = self.zooming
    if not z then return end
    self.zooming = nil
    z.bb:free()
    if not self.gone then UIManager:setDirty(self.window.moved_to or self.window, "ui") end
end

--- Where a piece of the table around s, t is seen now; `flat`: a whole page, which the bend around the ball must not push aside.
function Wall:_seenAt(s, t, w, h, flat)
    local ds, dt, v = wrap(s - self.s, self.wall.S), wrap(t - self.t, self.wall.T), self.view
    local to = flat and function(a, b) return v.cx + v.X.x(a), v.cy + v.Y.x(b) end or v.to
    local x0, y0 = to(ds - w / 2, dt - h / 2)
    local x1, y1 = to(ds + w / 2, dt + h / 2)
    return x0, y0, x1 - x0, y1 - y0
end

--- `change` leads away from where one stands: the page that was seen shrinks to its place on the table. `same`: one stands where one stood,
-- only the table is another one.
function Wall:_away(change, same)
    local s, t, W, H = self.s, self.t, self.W, self.H
    return self:_shrink(nil, function() return self:_seenAt(same and self.s or s, same and self.t or t, W, H, true) end, change)
end

--- The sheet of a page (apps/kos/wallpages.lua), in the place of its icon.
function Wall:_page(it, c, r)
    for _i, p in ipairs(self.sheets) do if p.page == it.page then return p end end
    local _it, i = self:_item(it)
    local s, t = self:_home(i)
    return self:_new({ kind = "page", page = it.page, name = it.name }, s or self.s, t or self.t, c, r)
end

--- All of them side by side in the overview, as one square around where one stands, one after the other; when all are there already, all away.
function Wall:allPages()
    local list, open = {}, 0
    for _i, it in ipairs(self.items) do if it.page then
        local o = { it = it }
        for _j, p in ipairs(self.sheets) do if p.page == it.page then o.p = p end end
        if o.p and self.live[o.p.id] then open = open + 1 end
        list[#list + 1] = o
    end end
    self:_step()
    if open == #list then for _i, o in ipairs(list) do self:close(o.p, true, true) end return end
    self.over, self.lens = true, nil
    local k, i, turn = math.ceil(math.sqrt(#list)), 0, {}
    local c, r = max(0, floor(self.s / self.wall.cw + 0.5) - k), max(0, floor(self.t / self.wall.ch + 0.5) - math.ceil(#list / k))
    self.pouring = turn
    local function one()
        local o = list[i + 1]
        if not o or self.gone or self.pouring ~= turn then return end
        local x, y = c + 2 * (i % k), r + 2 * floor(i / k)
        if o.p then o.p.c, o.p.r, o.p.pin = x, y, nil else o.p = self:_page(o.it, x, y) end
        self:_wake(o.p)
        i = i + 1
        self:_lay()
        local at = i == floor(#list / 2) and self.by[o.p.id] -- the middle one
        if at and not self.full then self:_go(at.s, at.t) end
        self:_changed()
        UIManager:scheduleIn(0.2, one)
    end
    one()
end

--- How large a sheet is seen, as the table lies now: width and height of its part on the screen.
function Wall:_extent(p)
    if p.pin then local w, h = size(p) return w * p.pin.k, h * p.pin.k end
    if self.over then
        local o = self:_rect(p.id)
        if o then return o.w, o.h end
        return 0, 0
    end
    local at, v = self.by[p.id], self.view
    if not at then return 0, 0 end
    local function long(axis, d, n, all, middle) -- before the bend around what is pinned; not across the place behind you
        local a, b = axis.x(max(-all / 2, d - n / 2)), axis.x(min(all / 2, d + n / 2))
        return max(0, min(middle, b) - max(-middle, a))
    end
    return long(v.X, wrap(at.s - self.s, self.wall.S), at.w, self.wall.S, v.cx), long(v.Y, wrap(at.t - self.t, self.wall.T), at.h, self.wall.T, v.cy)
end

--- masih, 2027-01-01 18:51: what comes into the render distance is loaded in that moment; all else is a still picture that is only transformed.
-- Our reading: that is the distance at which one can recognise something, so what is seen at least as large as an icon is in the middle of the
-- table, in both directions. While the table moves nothing is loaded or painted anew: it is asked about the place where it comes to rest.
function Wall:_shows(p)
    if self.gone or self:sheet(p.id) ~= p then return false end
    if self.full then return self.full == p.id end
    if self.moving then return false end
    if p == self.carried then return true end
    local w, h = self:_extent(p)
    return min(w, h) >= 0.55 * self.cell / (self.over and self.far or 1)
end

--- At rest: what is in the render distance and only a picture yet comes to life, the nearest to the middle first, one after the other, as long as
-- there is memory. Called after each picture of the table.
function Wall:_load()
    if self.loading or self.full or self.moving or self.gone then return end
    self.loading = true
    UIManager:scheduleIn(0.1, function()
        self.loading = nil
        if self.gone or self.full or self.moving or self.growing or self.unlaid then return end
        local best, far
        for _i, p in ipairs(self.sheets) do
            local s = self.live[p.id]
            if s and s.starting then return end -- the next one after it: its first picture calls this again
            if not s and not self.dead[p.id] and self:_shows(p) then
                local at = self.by[p.id]
                local d = at and not p.pin and wrap(at.s - self.s, self.wall.S) ^ 2 + wrap(at.t - self.t, self.wall.T) ^ 2 or 0
                if not best or d < far then best, far = p, d end
            end
        end
        if not best or Wall.low() then return end
        self:_wake(best)
        if not self.live[best.id] then self.dead[best.id] = true end -- it would be tried for ever
    end)
end

function Wall:show(id, more, stepped)
    local i = self.of[id]
    local app = i and self.items[i].app
    if not app then return end
    if not fits(app) then return require("apps/kos/appregistry"):launch(app) end
    if not stepped then self:_step() end
    if not more then for _i, p in ipairs(self.sheets) do if p.app == id then
        if p.pin then self.last = p.id return self:_dirty() end
        return self:ahead(p)
    end end end
    local s, t = self:_home(i) -- in the very place of its icon
    if not s then
        s, t = self.s, self.t
        for _i, p in ipairs(self.sheets) do if p.app == id and self.by[p.id] then s, t = self.by[p.id].s, self.by[p.id].t end end
    end
    local p = self:_new({ app = id }, s, t)
    self:ahead(p)
    return p
end

---------------------------------------------------------------- the three levels

--- A program reaches the four corners of the screen; nothing of it starts anew, only its room is larger.
function Wall:snap(p)
    if type(p) ~= "table" then return end -- it opened outside the table
    if p.kind and not p.page then return self:ahead(p) end
    if self.full and self.full ~= p.id then self:detach(true) end
    if self.growth then self:_grown() end
    self:_still()
    self.last, self.full, self.hand, self.moving, self.voids, self.outside = p.id, p.id, nil, nil, nil, nil
    self.plays, self.touched_at = nil, require("ui/time").now()
    self:_wake(p)
    self:_save()
    self:_dirty()
end

--- It comes off the screen and lies on the table again, where it goes on: there it is itself as long as it is open, never an icon.
function Wall:detach(quiet, now)
    local p = self.full and self:sheet(self.full)
    if p and not quiet and not now then
        return self:_shrink(nil, function()
            local o = self:_rect(p.id)
            if o then return o.x, o.y, p.w * p.zoom * o.k, p.h * p.zoom * o.k end
        end, function() return self:detach(nil, true) end)
    end
    self.full, self.voids = nil, nil
    if self.voidTimer then UIManager:unschedule(self.voidTimer) self.voidTimer = nil end
    if not p then return end
    local s = self.live[p.id]
    if s and not s.ended then s:resize(p.w, p.h) self.fresh[p.id] = true end
    if quiet then return end
    self:_gather()
    self.over = true
    self:_changed()
    self:ahead(p)
    self:_dirty()
    return p
end

--- masih, 2026-12-31 19:23: the programs that are open lie loaded side by side. (17:15: two of half a square fill it together.) They stand as close
-- as whole cells allow, in rows as wide as the screen; what a hand has put somewhere stays there.
-- list = { { n, m, c, r, fixed } }: gets its c, r; back come the cells all of them cover together.
local function pack(list, W, H)
    local stand = {}
    for _i, p in ipairs(list) do if p.fixed then stand[#stand + 1] = p end end
    if #stand == 0 and list[1] then stand[1] = list[1] end
    local function box(c, r, n, m)
        local c0, r0, c1, r1 = c, r, c + n, r + m
        for _j, o in ipairs(stand) do c0, r0, c1, r1 = min(c0, o.c), min(r0, o.r), max(c1, o.c + o.n), max(r1, o.r + o.m) end
        return c1 - c0, r1 - r0
    end
    for _i, p in ipairs(list) do if not p.fixed and p ~= stand[1] then
        local best, cost
        local function try(c, r)
            for _j, o in ipairs(stand) do if c < o.c + o.n and o.c < c + p.n and r < o.r + o.m and o.r < r + p.m then return end end
            local a, b = box(c, r, p.n, p.m)
            a, b = a / W, b / H
            local much = 10 * max(a, b, 1) + b + a / 100 -- beside each other as far as the page is wide, then in the next row
            if not cost or much < cost - 1e-6 then best, cost = { c, r }, much end
        end
        for _j, o in ipairs(stand) do
            for _k, r in ipairs{ o.r, o.r + o.m - p.m } do try(o.c + o.n, r) try(o.c - p.n, r) end
            for _k, c in ipairs{ o.c, o.c + o.n - p.n } do try(c, o.r - p.m) try(c, o.r + o.m) end
        end
        if best then p.c, p.r = best[1], best[2] end
        stand[#stand + 1] = p
    end end
    return box(list[1].c, list[1].r, list[1].n, list[1].m)
end

--- As many of them as are open, so large they are: the page still shows all, and a third of it stays for the icons.
function Wall:_gather()
    self.cols, self.near = nil, nil
    local cell, q, open = self.cell, Style.q(1), {}
    for _i, p in ipairs(self.sheets) do if not p.pin and p.c and (p.app or p.page) then open[#open + 1] = p end end
    local hole = self.hole -- one sees into it from where one stands: above, or beside the programs
    if #open == 0 then hole.c, hole.r = floor(self.s / cell - hole.n / 2 + 0.5), floor((self.t - self.H / 2) / cell) + 1 return end
    local W, H = max(1, floor(self.W / cell)), max(1, floor(self.H / cell))
    local list
    for less = 0, 40 do
        list = {}
        local area, smallest = 0, true
        for i, p in ipairs(open) do
            local zoom = p.zoom
            if p.app and p.zoom == p.own then
                local _w, _h, whole = self:_room(p)
                local a, b = floor(p.w * whole / cell + 0.5), math.ceil((p.h * whole + q) / cell - 0.01)
                local n = max(1, a - less)
                if n > 1 then smallest = false end
                zoom = n == a and whole or min(n * cell / p.w, (math.ceil(b * n / a) * cell - q) / p.h)
            end
            local w, h = floor(p.w * zoom), floor(p.h * zoom) + q
            list[i] = { p = p, zoom = zoom, n = math.ceil(w / cell), m = math.ceil(h / cell), c = 0, r = 0 }
            area = area + list[i].n * list[i].m
        end
        local a, b = pack(list, W, H)
        if smallest or a <= W and b <= H and area <= 2 / 3 * W * H then break end
    end
    for _i, o in ipairs(list) do o.c, o.r, o.fixed = o.p.c, o.p.r, o.p.placed end
    list[#list + 1] = { n = hole.n, m = hole.n, c = 0, r = 0 }
    local z = self.far or 1
    pack(list, max(hole.n, floor(W * z)), max(hole.n, floor(H * z)))
    local at = table.remove(list)
    hole.c, hole.r = at.c, at.r
    for _i, o in ipairs(list) do
        local p = o.p
        if o.c ~= p.c or o.r ~= p.r then
            for _j, k in ipairs(self.sheets) do if k.attach == p.id and not k.pin and k.c then k.c, k.r = k.c + o.c - p.c, k.r + o.r - p.r end end -- its keys come along
        end
        if p.zoom == p.own then p.own = o.zoom end
        p.c, p.r, p.zoom = o.c, o.r, o.zoom
    end
end

--- One level out, or one level in: what the two marks below the small picture do, as Android's for the keyboard.
function Wall:out()
    if self.full then return self:detach() end
    if self.outside then return end
    if self.over then
        if not Ring.there() then return end
        return self:_shrink(nil, function()
            local o = self.ring
            local k = 2 * o.r / max(self.W, self.H)
            return o.x - self.W * k / 2, o.y - self.H * k / 2, self.W * k, self.H * k
        end, function() self:_outside(true) end)
    end
    self:_away(function()
        self.over, self.lens = true, nil
        self:_gather()
        self:_changed()
    end, true)
end

--- One looks from the surface outward (apps/kos/wallring.lua), or is on it again.
function Wall:_outside(yes)
    self.outside, self.hand, self.moving = yes or nil, nil, nil
    if yes then Ring.forget() end -- newer chats may lie there
    self:_changed()
end

function Wall:deeper()
    if self.outside then return self:_outside() end
    local p = self.last and self:sheet(self.last)
    if self.over and not (p and (p.app or p.page)) then
        self.over = false
        return self:_changed()
    end
    if p and (p.app or p.page) then return self:snap(p) end
end

--- A program in a window of the mother goes on as a sheet: the same functions build its content, in a screen of its own that is as large as its
-- place here. (As when a window becomes a pane, apps/kos/windows.lua.) Nil for one that only the mother can show.
function Wall:adopt(win)
    win = win.moved_to or win
    local app = win.kos_app
    if not (app and win.build and win.close) or win == (self.window.moved_to or self.window) or win.in_switcher == false or app.id == "corridor"
        or app.id == "book" or app.id == "files" or not HostScreen.can(app) or win.corridor ~= Corridor.current() then return end
    local i = self.of[app.id]
    local s, t = self.s, self.t
    if i and self.wall:place(i) then s, t = self.wall:place(i) end
    local params = { title = win.title, subtitle = win.subtitle, build = win.build, on_close = win.on_close, confirm_close = win.confirm_close, max_content_dp = win.max_content_dp }
    local id = 0
    for _i, p in ipairs(self.sheets) do id = max(id, p.id) end
    local w, h, zoom = self:_room({ app = app.id })
    local p = { id = id + 1, app = app.id, w = w, h = h, zoom = zoom, own = zoom }
    local Windows = require("apps/kos/windows")
    win.on_close = nil
    Windows.closeKeyboardOf(win)
    if win.workspace then win.workspace:closePane(win, true)
    else
        if not win._minimized then
            win._keep_in_list = true
            UIManager:close(win)
        end
        Windows.remove(win)
    end
    local screen, new = Corridor.sheet{ w = w, h = h, slot = "wall." .. p.id, title = app.title, window = self.window, view = setmetatable({ wall = self, p = p }, Shown), barless = true }, nil
    screen:run(function()
        local W = require("apps/kos/windows")
        local before = W.launching_app
        W.launching_app = app
        params.no_bar = nil
        new = require("apps/kos/appwindow"):open(params)
        W.launching_app = before
    end)
    for _i, method in ipairs{ "refresh", "setTitle", "close", "goHome" } do -- the program still holds the old one
        win[method] = function(_w, ...)
            local with = { n = select("#", ...), ... }
            if screen.ended then return end
            return screen:run(function() local to = new.moved_to or new return to[method](to, unpack(with, 1, with.n)) end)
        end
    end
    win.moved_to = new
    if win.origin then win.origin.moved_to = new end
    local old
    for _i, o in ipairs(self.sheets) do if o.app == app.id and not self.live[o.id] then old = o break end end
    if old then -- one of it sleeps here: this is it, in its place
        p.c, p.r, p.pin, p.placed = old.c, old.r, old.pin, old.placed
        self:close(old, true, true)
    else self:_cell(p, s, t) end
    self.sheets[#self.sheets + 1] = p
    self.live[p.id], self.fresh[p.id] = screen, true
    self:_lay()
    return p
end

--- What the first button of the taskbar does (masih, 2026-12-31 17:13: instead of the Windows button).
function Wall.button()
    local wall = Wall.inFront()
    if wall then
        if wall.full then return wall:detach() end
        local p = wall.last and wall:sheet(wall.last)
        if p and (p.app or p.page) then return wall:snap(p) end
        return require("apps/kos/startpage").toggle()
    end
    local Windows, front, others = require("apps/kos/windows"), nil, {}
    for _i, w in ipairs(Windows.list) do if Windows.isActive(w) then front = w else others[#others + 1] = w end end
    wall = Wall.open()
    if not wall then return end
    if wall.full then wall:detach(true) end
    wall.over = true
    local p = front and wall:adopt(front)
    wall:_gather()
    wall:_changed()
    if p then wall:ahead(p) end
    wall:_adoptAll(others)
end

--- masih, 2027-01-01 15:29: the simple page is for the start of UniOS only; from then on the table is the page of the operating system and shows
-- how every page stands. Is it so here? Not in a corridor: a program's own Home is its own. kos_table_home = false: the simple page as before.
function Wall.isHome()
    return G_reader_settings:nilOrTrue("kos_table_home") and Style.enabled() and not Corridor.current() and not HostScreen.current and not require("apps/kos/corridorown").stored
end

--- To the table, all that is open on it. Returns it, or nil when it did not open.
function Wall.home()
    local Windows = require("apps/kos/windows")
    local others = {}
    for _i, w in ipairs(Windows.list) do others[#others + 1] = w end
    local wall = Wall.open()
    if not wall then return end
    if wall.full then wall:detach(true) end
    local StartPage = require("apps/kos/startpage")
    local window, shown = wall.window.moved_to or wall.window, false
    for _i, e in ipairs(UIManager._window_stack) do shown = shown or e.widget == window end
    if not shown then -- taken off the screen by somebody who did not ask
        if window._layout then window:_layout() end
        UIManager:show(window, "full")
    end
    wall.over, wall.outside, wall.lens = true, nil, nil
    local p
    for i, w in ipairs(others) do if w == StartPage.last then
        table.remove(others, i)
        local ok, one = pcall(wall.adopt, wall, w)
        p = ok and one
        break
    end end
    wall:_gather()
    wall:_changed()
    p = p or wall.last and wall:sheet(wall.last)
    if p and not p.kind and not p.pin then wall.last = p.id wall:ahead(p) end -- what is open lies in the middle, and Home once more leads back into it
    wall:_adoptAll(others)
    return wall
end

function Wall:_adoptAll(others)
    local wall, Windows = self, require("apps/kos/windows")
    local function next_() -- the others that are open come too, one at a time
        local w = table.remove(others)
        if not w or wall.gone then return end
        for _i, o in ipairs(Windows.list) do if o == w then
            local ok, one = pcall(wall.adopt, wall, w)
            if not ok then logger.err("Wall: a window did not come along:", one)
            elseif one then wall:_gather() wall:_changed() end
        end end
        UIManager:nextTick(next_)
    end
    UIManager:nextTick(next_)
end

--- The sheet of a program that is open here, brought to the whole screen; false when there is none.
function Wall.bring(id)
    local wall = Wall.current
    if not wall or wall.gone then return false end
    for _i, p in ipairs(wall.sheets) do if p.app == id and wall.live[p.id] then
        Wall.open()
        wall:snap(p)
        return true
    end end
    return false
end

--- What the taskbar shows of them, as windows.
function Wall.windows(list)
    local wall, out = Wall.current, {}
    for _i, w in ipairs(list) do if not w.no_bar then out[#out + 1] = w end end
    if wall and not wall.gone then
        for _i, p in ipairs(wall.sheets) do
            local app = p.app and wall.live[p.id] and wall.of[p.app] and wall.items[wall.of[p.app]].app
            if app then out[#out + 1] = { kos_app = app, title = app.title, sheet = p, wall = wall } end
        end
    end
    return out
end

--- True when something in it is not saved: it has been asked what to do then, and `go` follows a yes.
local function unsaved(s, go)
    if not s:unsaved() then return false end
    if s.own then
        UIManager:show(require("ui/widget/confirmbox"):new{ text = _("Something in it is not saved."), ok_text = _("Close it"), ok_callback = go })
    end -- in a light one its own window asks; closed again after that, it goes
    return true
end

function Wall:close(p, sure, quick)
    local s = self.live[p.id]
    local function gone()
        self.live[p.id] = nil
        if self.full == p.id then self.full, self.over = nil, true end
        local _p, i = self:sheet(p.id)
        if not i then return end
        table.remove(self.sheets, i)
        self:_forget(p, true)
        if p.kind == "widget" or p.page then require("apps/kos/wallwidget").close(p, true) end
        if self.last == p.id then self.last = nil end
        if self.pointer and self.pointer.id == p.id then self.pointer = nil end
        for j = #self.sheets, 1, -1 do if self.sheets[j].attach == p.id then self:close(self.sheets[j], nil, true) end end
        if self.place.sheet == p.id then self.place = { col = floor(self.s / self.wall.cw), dx = self.s % self.wall.cw, t = self.place.t } end
        if self.over then self:_gather() end
        self:_changed()
    end
    if s and not sure and unsaved(s, function() self:close(p, true) end) then return end
    local function go()
        if s then s:finish() end
        gone()
    end
    if quick or self.full and self.full ~= p.id then return go() end
    local from
    if self.full ~= p.id then
        from = self:_rect(p.id)
        if not from then
            from = self:_where(p)
            from.x, from.y = from.x - self.dimen.x, from.y - self.dimen.y
        end
    end
    local at = self.by[p.id]
    self:_shrink(from, function() -- into its icon, which stands in its place again; without one, into the place where it was
        local _it, i = self:_item(p)
        local s1, t1 = nil, nil
        if i then s1, t1 = self.wall:place(i) end
        if not s1 then s1, t1 = at and at.s or self.s, at and at.t or self.t end
        return self:_seenAt(s1, t1, self.wall.cw, self.wall.ch)
    end, go)
end

--- Another program in the same place.
function Wall:replace(p, id, sure)
    local s = self.live[p.id]
    if s and not sure and unsaved(s, function() self:replace(p, id, true) end) then return end
    if s then s:finish() end
    if p.kind == "widget" or p.page then require("apps/kos/wallwidget").close(p, true) end
    self.live[p.id] = nil
    self:_forget(p, true)
    p.widget, p.page = nil, nil
    p.app, p.kind, p.name = id, nil, nil
    self:_wake(p)
    self:_changed()
end

function Wall:zoom(p, by)
    self:_step()
    local own = p.own or 1
    p.zoom = max(own / 4, min(3, by and p.zoom * by or own))
    if abs(p.zoom / own - 1) < 0.06 then p.zoom = own end -- whole cells again
    self:_changed()
end

--- What is pinned lies on nothing else that is: `one` (a sheet or an icon) goes to the nearest free place, a sheet smaller when there is none.
function Wall:_apart(one)
    local others, mine = {}, nil
    local function add(o, r) if o == one then mine = r else others[#others + 1] = r end end
    for _i, p in ipairs(self.sheets) do if p.pin then
        local w, h = size(p)
        add(p, { x = p.pin.x, y = p.pin.y, w = math.ceil(w * p.pin.k), h = math.ceil(h * p.pin.k) })
    end end
    for _i, g in ipairs(self.standing or {}) do add(g, { x = floor(g.x), y = floor(g.y), w = math.ceil(g.w), h = math.ceil(g.h) }) end
    for _i, o in ipairs(self.pins) do add(o, { x = floor(o.x - o.size / 2), y = floor(o.y - o.size / 2), w = o.size, h = o.size }) end
    for _i = 1, 40 do
        local x, y = WallMap.free(mine, others, self.W, self.H)
        if x then
            if one.pin then one.pin.x, one.pin.y = x, y else one.x, one.y = x + floor(one.size / 2), y + floor(one.size / 2) end
            return
        end
        if not one.pin then return end
        one.pin.k = one.pin.k * 0.9
        local w, h = size(one)
        mine.w, mine.h = math.ceil(w * one.pin.k), math.ceil(h * one.pin.k)
    end
end

function Wall:pin(p)
    self:_step()
    if p.pin then
        p.pin = nil
        self:_changed()
        return self:ahead(p)
    end
    local r = self:_where(p)
    local w, h = size(p)
    local k = min(1, r.w / w, r.h / h, 0.6 * self.W / w, 0.6 * self.H / h) -- there has to be a table beside it
    p.pin = { k = k, x = floor(max(0, min(self.W - w * k, r.x + (r.w - w * k) / 2))), y = floor(max(0, min(self.H - h * k, r.y + (r.h - h * k) / 2))) }
    self:_apart(p)
    self:_changed()
end

function Wall:_intent(e)
    local ok = Corridor.intent(e.kind == "link" and { url = e.what } or e.kind == "android" and { package = e.what } or { search = e.what })
    if not ok then UIManager:show(require("ui/widget/infomessage"):new{ text = T(_("Nothing here opens %1."), e.name) }) end
end

function Wall:_tapItem(it)
    if it.tap then
        return it.tap(function()
            if it.again then self:_items() -- its name may be another one now
            else for _i, o in ipairs(self.items) do if o.state then o.on = o.state() end end end
            self:_dirty()
        end)
    elseif it.extra then return self:_intent(it.extra)
    elseif it.sheet then return self:snap(it.sheet)
    elseif it.app and not fits(it.app) then return self:show(it.app.id) end
    self:_step()
    self:_grow(it, function() if it.app then self:snap(self:show(it.app.id, nil, true)) elseif it.page then self:snap(self:_page(it)) else self:_showControl(it) end end)
end

---------------------------------------------------------------- where is what

--- On a large screen the thumb does not reach the middle: a finger to the left or right bends the space until what is wanted stands there, and a tap
-- where the finger is opens it (masih, 2026-12-31 17:41). What is nearest to the middle comes exactly into it; a quick short stroke goes at
-- least one thing further. s, t = where one stood before; x, y = where the finger was lifted.
function Wall:_aim(s0, t0, x, y)
    local S, T, best, far = self.wall.S, self.wall.T, nil, nil
    local way = wrap(self.s - s0, S)
    if abs(way) < 1 then return end
    local function look(it, s, t, i)
        if not s then return end
        local d = wrap(s - self.s, S) ^ 2 + wrap(t - self.t, T) ^ 2
        -- not the one that stood in the middle before
        if (not far or d < far) and not (abs(wrap(s - s0, S)) < self.cell / 4 and abs(wrap(t - t0, T)) < self.cell / 4) then best, far = { it = it, s = s, t = t, i = i }, d end
    end
    local sideways = way > 0 and 1 or -1
    for i, it in ipairs(self.items) do
        local s, t = self.wall:place(i)
        if s and wrap(s - s0, S) * sideways > 0 then look(it, s, t, i) end
    end
    for _i, at in ipairs(self.wall.sheets) do if self:sheet(at.id) and wrap(at.s - s0, S) * sideways > 0 then look({ sheet = self:sheet(at.id) }, at.s, at.t) end end
    if not best then return end
    if best.it.sheet then self:ahead(best.it.sheet) else
        self.stays, self.drawn = best.i, nil -- in the middle it is at its own place, not between the lines
        self:_go(best.s, best.t)
    end
    self.aimed = { it = best.it, x = x, y = y }
    return true
end

--- Is the tap at x, y for what stands in the middle? It is, near the place where the finger was lifted; or nil.
function Wall:_meant(x, y)
    local o = self.aimed
    self.aimed = nil
    return o and (x - o.x) ^ 2 + (y - o.y) ^ 2 < (1.5 * Style.q(1)) ^ 2 and o.it or nil
end

function Wall:_broad() return Focus.wide() end

--- A place on the screen: { p = sheet, x, y in its corridor | bar = true }, { pinned = i }, { item, i }, { strip = "map"|"back" } or {}.
function Wall:_at(x, y)
    for _i, o in ipairs(self.corners) do
        if (x - o.x) ^ 2 + (y - o.y) ^ 2 < o.r ^ 2 then return { strip = "ball", ball = o } end
    end
    if self.ring and (x - self.ring.x) ^ 2 + (y - self.ring.y) ^ 2 > self.ring.r ^ 2 then return { strip = "ring" } end
    if x >= self.W or y >= self.H then return {} end -- the room beside the table is the table's too
    for i, p in ipairs(self.pins) do if (x - p.x) ^ 2 + (y - p.y) ^ 2 < (p.size * 0.8) ^ 2 then return { pinned = i } end end
    local q = Style.q(1)
    local function inside(p, dx, dy, slope) -- from its upper left corner, in lengths of the wall
        local w, h = size(p)
        if dy >= h - q then return { p = p, bar = true, slope = slope } end
        return { p = p, x = max(0, min(p.w - 1, floor(dx / p.zoom))), y = max(0, min(p.h - 1, floor(dy / p.zoom))), slope = slope }
    end
    for _i, p in ipairs(self.sheets) do
        if p.pin then
            local w, h = size(p)
            local dx, dy = (x - p.pin.x) / p.pin.k, (y - p.pin.y) / p.pin.k
            if dx >= 0 and dy >= 0 and dx < w and dy < h then return inside(p, dx, dy, 1) end
        end
    end
    for _i, p in ipairs(self.sheets) do -- the line is painted straight, the sheet above it may be bent
        local at = not p.pin and self.by[p.id]
        local ds, dt = at and wrap(at.s - self.s, self.wall.S), at and wrap(at.t + (at.h - q) / 2 - self.t, self.wall.T)
        if at and abs(ds) + at.w / 2 < self.wall.S / 2 and abs(dt) + q / 2 < self.wall.T / 2 and self:_onLine(p, x, y) then
            local o = self:_rect(p.id)
            return { p = p, bar = true, slope = o and o.k or min(self.view.X.slope(ds), self.view.Y.slope(dt)) }
        end
    end
    if self.over then
        for _i, at in ipairs(self.wall.sheets) do
            local o, p = self:_rect(at.id), self:sheet(at.id)
            if p and x >= o.x and y >= o.y and x < o.x + o.w and y < o.y + o.h then return inside(p, (x - o.x) / o.k, (y - o.y) / o.k, o.k) end
        end
    end
    local ds, dt = self.view.from(x, y)
    local hit = self.wall:at(self.s + ds, self.t + dt)
    if hit.sheet and hit.sheet.id == "hole" then return hit.dx ^ 2 + hit.dy ^ 2 < (hit.sheet.w / 2) ^ 2 and { strip = "resources" } or {} end
    if self.over and hit.sheet then return {} end
    if hit.sheet then
        if not self:sheet(hit.sheet.id) then return {} end
        return inside(self:sheet(hit.sheet.id), hit.dx + hit.sheet.w / 2, hit.dy + hit.sheet.h / 2, min(self.view.X.slope(ds), self.view.Y.slope(dt)))
    end
    local on -- an icon that came in between the lines is touched there, not at its own place
    for _i, o in ipairs(self:_icons()) do
        if o.half and abs(x - o.x) <= o.half and abs(y - o.y) <= o.half then return { item = o.it, i = o.i } end
        if o.i == hit.i then on = o end
    end
    if hit.i and on and self.guests[hit.i] then return {} end
    if hit.i then return { item = self.items[hit.i], i = hit.i } end
    return {}
end

--- A place in a sheet (from its upper left corner, on the wall) on the screen, as far as it is from there.
function Wall:_spot(p, x, y)
    if p.pin then return p.pin.x + x * p.pin.k, p.pin.y + y * p.pin.k end
    local at, o = self.by[p.id], self:_rect(p.id)
    if o then return o.x + x * o.k, o.y + y * o.k end
    if not at then return 0, 0 end
    return self.view.to(wrap(at.s - self.s, self.wall.S) - at.w / 2 + x, wrap(at.t - self.t, self.wall.T) - at.h / 2 + y)
end

--- The part of the screen where (a part of) its picture is.
function Wall:_where(p, d)
    local q, w, h = Style.q(1), size(p)
    local z = p.zoom
    local a, b, c, e = d and d.x * z or 0, d and d.y * z or 0, d and d.x2 * z or w, d and d.y2 * z or h - q
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    local n = self.warp and not p.pin and 8 or 1
    for i = 0, n do for j = 0, n do
        local x, y = self:_spot(p, a + (c - a) * i / n, b + (e - b) * j / n)
        x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
    end end
    if x1 - x0 > self.W or x0 < 0 or x1 > self.W then x0, x1 = 0, self.W end -- it reaches over the place behind you
    if y1 - y0 > self.H or y0 < 0 or y1 > self.H then y0, y1 = 0, self.H end
    x0, y0 = max(0, floor(x0) - 1), max(0, floor(y0) - 1)
    local o = self.dimen
    return Geom:new{ x = o.x + x0, y = o.y + y0, w = min(self.W, math.ceil(x1) + 2) - x0, h = min(self.H, math.ceil(y1) + 2) - y0 }
end

---------------------------------------------------------------- the picture

local function pixels(bb)
    if bb:getType() == BB.TYPE_BB8 then return ffi.cast("uint8_t*", bb.data), tonumber(bb.stride) end
    return ffi.cast("uint32_t*", bb.data), tonumber(bb.stride) / 4
end

local band, rshift, bor, tobit = bit.band, bit.rshift, bit.bor, bit.tobit
local function mean4(a, b, c, d) -- of four colours, two channels at a time; bit works on 32 bits, so the halves are apart
    local low = band(a, 0xFF00FF) + band(b, 0xFF00FF) + band(c, 0xFF00FF) + band(d, 0xFF00FF)
    local high = band(rshift(a, 8), 0xFF00FF) + band(rshift(b, 8), 0xFF00FF) + band(rshift(c, 8), 0xFF00FF) + band(rshift(d, 8), 0xFF00FF)
    return bor(band(rshift(low + 0x20002, 2), 0xFF00FF), bit.lshift(band(rshift(high + 0x20002, 2), 0xFF00FF), 8))
end

--- to[x, y] = from[col[x], row[y]], the mean of four places a quarter of a step away (one while it moves). col, row = { [0] = …, from =, to = }
-- f: `from` is so much smaller than the sheet it is a picture of.
local function gather(to, from, col, row, r, quick, f)
    if f and f ~= 1 then
        local function less(t)
            local out = { from = t.from, to = t.to, step = t.step and t.step * f }
            for i = t.from, t.to do out[i] = t[i] * f end
            return out
        end
        col, row = less(col), less(row)
    end
    local d, ds = pixels(to)
    local s, ss = pixels(from)
    local x0, x1, y0, y1 = max(col.from, r.x), min(col.to, r.x + r.w - 1), max(row.from, r.y), min(row.to, r.y + r.h - 1)
    local n = x1 - x0 + 1
    if n < 1 then return end
    local a, b = ffi.new("int32_t[?]", n), ffi.new("int32_t[?]", n)
    local grey = from:getType() == BB.TYPE_BB8
    local w, h = from:getWidth() - 1, from:getHeight() - 1
    for i = 0, n - 1 do
        local c, k = col[x0 + i], col.step and col.step or abs((col[min(x0 + i + 1, col.to)] or 0) - (col[max(x0 + i - 1, col.from)] or 0)) / 2
        local o = k > 1.02 and k / 4 or 0 -- 1 to 1: exactly the pixel
        a[i], b[i] = max(0, min(w, floor(c - o))), max(0, min(w, floor(c + o)))
    end
    -- where the table is squeezed many pixels of the picture fall on one: their mean, else it would be noise
    local most, wide = 1, ffi.new("int32_t[?]", n)
    for i = col.from, col.to do -- all columns, also for a part of them: a part looks as in the whole
        local k = col.step or abs((col[min(i + 1, col.to)] or 0) - (col[max(i - 1, col.from)] or 0)) / 2
        local m = max(1, min(8, floor(k + 0.3)))
        if i >= x0 and i <= x1 then wide[i - x0] = m end
        most = max(most, m)
    end
    for y = y0, y1 do
        local c = row[y]
        local k = row.step or abs((row[min(y + 1, row.to)] or 0) - (row[max(y - 1, row.from)] or 0)) / 2
        local o = k > 1.02 and k / 4 or 0
        local p, u, v = d + y * ds + x0, s + max(0, min(h, floor(c - o))) * ss, s + max(0, min(h, floor(c + o))) * ss
        local high = max(1, min(8, floor(k + 0.3)))
        if quick then
            for i = 0, n - 1 do p[i] = u[a[i]] end
        elseif most > 2 or high > 2 then
            for i = 0, n - 1 do
                local m, cx = wide[i], col[x0 + i]
                local e, f, g = 0, 0, 0
                for l = 0, high - 1 do
                    local line = s + max(0, min(h, floor(c + l - (high - 1) / 2))) * ss
                    for j = 0, m - 1 do
                        local v2 = line[max(0, min(w, floor(cx + j - (m - 1) / 2)))]
                        if grey then e = e + v2
                        else
                            v2 = tobit(v2)
                            e, f, g = e + band(v2, 255), f + band(rshift(v2, 8), 255), g + band(rshift(v2, 16), 255)
                        end
                    end
                end
                local all = m * high
                if grey then p[i] = floor(e / all + 0.5)
                else p[i] = bor(floor(e / all + 0.5), bit.lshift(floor(f / all + 0.5), 8), bit.lshift(floor(g / all + 0.5), 16)) end
            end
        elseif grey then
            for i = 0, n - 1 do p[i] = rshift(u[a[i]] + u[b[i]] + v[a[i]] + v[b[i]] + 2, 2) end
        else
            for i = 0, n - 1 do
                local e, f, g, j = u[a[i]], u[b[i]], v[a[i]], v[b[i]]
                if e == f and g == j and e == g then p[i] = e else p[i] = mean4(tobit(e), tobit(f), tobit(g), tobit(j)) end
            end
        end
    end
end

--- to[x, y] = from[bend(x, y)]: known at every 8th pixel, straight between
local function tableOf(bend, W, H, N, quick)
    if bend.table then return bend.table end
    local nx, ny = math.ceil(W / N), math.ceil(H / N)
    local t = ffi.new("float[?]", (nx + 1) * (ny + 1) * 2)
    local before = bend.lens and bend.under and tableOf(bend.under, W, H, N)
    local step = max(8, floor(math.sqrt(W * H / (quick and 1000 or 4000)))) -- as many places on every screen
    local mesh, mx, my
    if bend.lens then mesh, mx, my = bend.mesh(step) end
    for j = 0, ny do for i = 0, nx do
        local k = (j * (nx + 1) + i) * 2
        local u, v = min(W - 1, i * N), min(H - 1, j * N)
        if not mesh then u, v = bend.toSource(u, v)
        else
            if before then u, v = max(0, min(W, before[k])), max(0, min(H, before[k + 1])) end
            local a, b = min(mx - 1, floor(u / step)), min(my - 1, floor(v / step))
            local x, y, l = u / step - a, v / step - b, 2 * (b * (mx + 1) + a)
            local m = l + 2 * (mx + 1)
            u = (mesh[l] * (1 - x) + mesh[l + 2] * x) * (1 - y) + (mesh[m] * (1 - x) + mesh[m + 2] * x) * y
            v = (mesh[l + 1] * (1 - x) + mesh[l + 3] * x) * (1 - y) + (mesh[m + 1] * (1 - x) + mesh[m + 3] * x) * y
        end
        t[k], t[k + 1] = u, v
    end end
    bend.table = t
    return t
end

local function between(c1, c2, c3, c4, x, y) -- of four pixels, by how near each is
    local a, b, c, d = (1 - x) * (1 - y), x * (1 - y), (1 - x) * y, x * y
    c1, c2, c3, c4 = tobit(c1), tobit(c2), tobit(c3), tobit(c4)
    local out = 0
    for i = 0, 16, 8 do
        out = bor(out, bit.lshift(floor(band(rshift(c1, i), 255) * a + band(rshift(c2, i), 255) * b + band(rshift(c3, i), 255) * c + band(rshift(c4, i), 255) * d + 0.5), i))
    end
    return out
end

-- only: { x0, x1, y0, y1 } of `from` and { x, y, w, h } of `to`: nothing else is touched
local function bent(to, from, bend, W, H, quick, only)
    local d, ds = pixels(to)
    local s, ss = pixels(from)
    local N = 8
    local nx = math.ceil(W / N)
    local t, grey, lens = tableOf(bend, W, H, N, quick), from:getType() == BB.TYPE_BB8, bend.lens
    -- most of a table is empty: what comes only from places of the one plain colour is not worked out pixel by pixel
    local size, cw, ground = grey and 1 or 4, math.ceil(W / N), s[0]
    local words, wide = ffi.cast("uint32_t*", from.data), tonumber(from.stride) / 4
    local word = grey and tonumber(ffi.new("uint32_t", ground * 0x1010101)) or ground
    local full = {} -- cells of N x N in the picture that have something in them
    if not only then for v = 0, H - 1 do
        local row, line = words + v * wide, floor(v / N) * cw
        for c = 0, cw - 1 do if not full[line + c] then
            for x = c * N * size / 4, min(wide, (c + 1) * N * size / 4) - 1 do if row[x] ~= word then full[line + c] = true break end end
        end end
    end
    for x = 0, W - 1 do d[x] = ground end
    for y = 1, H - 1 do ffi.copy(d + y * ds, d, W * size) end
    end
    local from_x, to_x, from_y, to_y, left, right, top, bottom = 0, W - 1, 0, H - 1, 0, W - 1, 0, H - 1
    if only then from_x, to_x, from_y, to_y, left, right, top, bottom = only.x0, only.x1, only.y0, only.y1, only.x, only.x + only.w - 1, only.y, only.y + only.h - 1 end
    local function empty(k, l)
        if only then
            return max(t[k], t[k + 2], t[l], t[l + 2]) < from_x - 1 or min(t[k], t[k + 2], t[l], t[l + 2]) > to_x + 1
                or max(t[k + 1], t[k + 3], t[l + 1], t[l + 3]) < from_y - 1 or min(t[k + 1], t[k + 3], t[l + 1], t[l + 3]) > to_y + 1
        end
        local a, b = floor((min(t[k], t[k + 2], t[l], t[l + 2]) - 1) / N), floor((max(t[k], t[k + 2], t[l], t[l + 2]) + 2) / N)
        local c, e = floor((min(t[k + 1], t[k + 3], t[l + 1], t[l + 3]) - 1) / N), floor((max(t[k + 1], t[k + 3], t[l + 1], t[l + 3]) + 2) / N)
        for y = max(0, c), min(math.ceil(H / N) - 1, e) do for x = max(0, a), min(cw - 1, b) do if full[y * cw + x] then return false end end end
        return true
    end
    for j = floor(top / N), floor(bottom / N) do
      local last = min(H, (j + 1) * N) - 1
      local still = {}
      for i = floor(left / N), floor(right / N) do
        local k = (j * (nx + 1) + i) * 2
        still[i] = empty(k, k + (nx + 1) * 2)
      end
      for y = j * N, last do
        local b = (y - j * N) / N
        local p = d + y * ds
        for i = floor(left / N), floor(right / N) do if not still[i] then
            local k = (j * (nx + 1) + i) * 2
            local l = k + (nx + 1) * 2
            local u0, v0 = t[k] * (1 - b) + t[l] * b, t[k + 1] * (1 - b) + t[l + 1] * b
            local du, dv = (t[k + 2] * (1 - b) + t[l + 2] * b - u0) / N, (t[k + 3] * (1 - b) + t[l + 3] * b - v0) / N
            for x = i * N, min(W, (i + 1) * N) - 1 do
                local f = x - i * N
                local u, v = u0 + du * f, v0 + dv * f
                if quick or not lens then u, v = u + 0.5, v + 0.5 end
                local a = max(0, min(W - 1, floor(u)))
                local e = max(0, min(H - 1, floor(v)))
                if a < from_x or a > to_x or e < from_y or e > to_y then -- of something else
                elseif quick then p[x] = s[e * ss + a]
                else
                    local g, h = min(W - 1, a + 1), min(H - 1, e + 1)
                    local c1, c2, c3, c4 = s[e * ss + a], s[e * ss + g], s[h * ss + a], s[h * ss + g]
                    if c1 == c2 and c3 == c4 and c1 == c3 then p[x] = c1
                    elseif lens then p[x] = between(c1, c2, c3, c4, max(0, min(1, u - a)), max(0, min(1, v - e)))
                    elseif grey then p[x] = rshift(c1 + c2 + c3 + c4 + 2, 2)
                    else p[x] = mean4(tobit(c1), tobit(c2), tobit(c3), tobit(c4)) end
                end
            end
        end end
      end
    end
end

-- The place on the wall of each column (row) of the screen: exact at every 4th pixel, straight between, whole in the middle.
local function ways(L, n, middle)
    local out = {}
    for i = 0, n + 3, 4 do out[i] = L.s(min(n, i) - middle) end
    for i = 0, n - 1 do
        local k = i - i % 4
        if i ~= k then out[i] = out[k] + (out[k + 4] - out[k]) * (i - k) / (min(n, k + 4) - k) end
    end
    return out
end

--- For one sheet: which column of its picture each column of the screen shows.
local function cut(way, n, from, length, zoom, round, whole)
    local parts, part = {}, nil
    for i = 0, n - 1 do
        local d = way[i] - from
        d = d - round * floor(d / round)
        if d < length then
            local c = (whole and floor(d + 0.5) or d) / zoom + (whole and 0 or 0.5)
            if part and part.to == i - 1 and c >= part[i - 1] then part.to = i else part = { from = i, to = i } parts[#parts + 1] = part end
            part[i] = c
        end
    end
    return parts
end

--- The pictures of the sheets, on `bb`, only inside r.
function Wall:_pictures(bb, r, only)
    if self.over then
        for _i, at in ipairs(self.wall.sheets) do
            local p, o = self:sheet(at.id), self:_rect(at.id)
            if p and o.w >= 1 and (not only or only == p) then self:_flat(bb, p, o.x, o.y, o.k, r) end
        end
        return
    end
    local v = self.view
    if not self.ways or self.ways.view ~= v then
        self.ways = { view = v, x = ways(v.X, self.W, v.cx), y = ways(v.Y, self.H, v.cy), parts = {} }
    end
    local W, H, q = self.W, self.H, Style.q(1)
    for _i, at in ipairs(self.wall.sheets) do
        local p, picture = self:sheet(at.id), self:_seen(at.id)
        if picture and (not only or only == p) then
            local c = self.ways.parts[at.id]
            if not c then
                c = { cut(self.ways.x, W, at.s - at.w / 2 - self.s, at.w, p.zoom, self.wall.S), cut(self.ways.y, H, at.t - at.h / 2 - self.t, at.h - q, p.zoom, self.wall.T) }
                self.ways.parts[at.id] = c
            end
            for _j, col in ipairs(c[1]) do for _k, row in ipairs(c[2]) do gather(bb, picture, col, row, r, self.moving, picture:getWidth() / p.w) end end
        end
    end
end

--- One that lies on the screen itself: pinned, or carried by the finger.
function Wall:_flat(bb, p, x, y, k, r)
    local picture = self:_seen(p.id)
    local w, h = size(p)
    local step = 1 / (p.zoom * k)
    local col = { from = max(0, floor(x)), to = min(self.W, floor(x + w * k)) - 1, step = step }
    local row = { from = max(0, floor(y)), to = min(self.H, floor(y + (h - Style.q(1)) * k)) - 1, step = step }
    for i = col.from, col.to do col[i] = (i + 0.5 - x) * step end
    for i = row.from, row.to do row[i] = (i + 0.5 - y) * step end
    if picture then gather(bb, picture, col, row, r or { x = 0, y = 0, w = self.W, h = self.H }, self.moving, picture:getWidth() / p.w) end
end

--- Is the memory of the device nearly used up?
function Wall.low()
    local f = io.open("/proc/meminfo", "r")
    if not f then return false end
    local text = f:read("*a")
    f:close()
    local all, free = tonumber(text:match("MemTotal:%s*(%d+)")), tonumber(text:match("MemAvailable:%s*(%d+)"))
    return all ~= nil and free ~= nil and free < 0.15 * all
end

--- When memory gets short, a sleeping sheet that is squeezed below half its size in both directions keeps only every second pixel each way, a
-- quarter of the memory and all that can be seen of it; the whole picture stays on the disk and is read again when it comes nearer.
function Wall:_thin()
    local low
    for _i, at in ipairs(self.wall.sheets) do
        local bb, p = self.still[at.id], self:sheet(at.id)
        if bb then
            local ds, dt = max(0, abs(wrap(at.s - self.s, self.wall.S)) - at.w / 2), max(0, abs(wrap(at.t - self.t, self.wall.T)) - at.h / 2)
            local far = min(self.view.X.slope(ds), self.view.Y.slope(dt)) * p.zoom / (p.own or 1) < 0.5 -- in the band of one direction: a few pixels wide
            local whole = bb:getWidth() == p.w
            if whole and far then
                if low == nil then low = Wall.low() end
                if low then
                    local w, h = floor(p.w / 2), floor(p.h / 2)
                    local small = BB.new(w, h, bb:getType())
                    small:setInverse(bb:getInverse())
                    local col, row = { from = 0, to = w - 1, step = 2 }, { from = 0, to = h - 1, step = 2 }
                    for i = 0, w - 1 do col[i] = 2 * i + 1 end
                    for i = 0, h - 1 do row[i] = 2 * i + 1 end
                    gather(small, bb, col, row, { x = 0, y = 0, w = w, h = h })
                    bb:free()
                    self.still[at.id] = small
                end
            elseif not whole and not far then
                local new = self:_read(p)
                if new then bb:free() self.still[at.id] = new end
            end
        end
    end
end

--- Sizes in few steps, so that each picture of an icon is made once and serves for many places.
local function rung(px)
    local n = floor(math.log(max(8, px) / 8) / math.log(1.1) + 1e-6)
    return floor(8 * 1.1 ^ n)
end

function Wall:_icon(p, it, x, y, size_)
    if it.app then p:app(it.app, x, y, size_)
    elseif it.icon then p:icon(it.icon, x, y, size_, it.on and p.c.accent or nil)
    elseif it.page or it.tap and not it.control then Style.paintIcon(p.bb, it.file, p.x + x, p.y + y, size_)
    elseif it.control then Style.paintIcon(p.bb, it.file, p.x + x, p.y + y, size_, it.on and p.c.accent)
    else p:icon(it.extra.kind == "search" and "search" or it.extra.kind == "link" and "share" or "new", x, y, size_) end
end

--- The grid: one dot where four cells meet, only on the bare ground (masih, 2026-12-31: dots as between the keys, no dashed lines; dots that
-- crowd together or come near an icon are not seen).
function Wall:_dots(bb, p, ground)
    p:rect(0, 0, 1, 1, p.c.stroke)
    local d, ds = pixels(bb)
    local ink = d[0]
    d[0] = ground
    local W, H, v, wall = self.W, self.H, self.view, self.wall
    local q = require("apps/kos/ui/quantum").px()
    local near, free = q / 2, max(2, floor(q / 6)) -- to the next dot, to anything else
    local size = max(1, floor(Screen:getDPI() / 160 + 0.5))
    local xs, ys = {}, {}
    for c = 0, wall.cols - 1 do xs[c + 1] = { v.cx + v.X.x(wrap(c * wall.cw - self.s, wall.S)), c * wall.cw } end
    for r = 0, wall.rows - 1 do ys[r + 1] = { v.cy + v.Y.x(wrap(r * wall.ch - self.t, wall.T)), r * wall.ch } end
    table.sort(xs, function(a, b) return a[1] < b[1] end)
    table.sort(ys, function(a, b) return a[1] < b[1] end)
    local function covered(s, t) -- a sheet draws its own
        for _i, o in ipairs(wall.sheets) do if abs(wrap(s - o.s, wall.S)) < o.w / 2 and abs(wrap(t - o.t, wall.T)) < o.h / 2 then return true end end
        return false
    end
    local at = {}
    for i, x in ipairs(xs) do
        at[i] = {}
        for j, y in ipairs(ys) do
            local a, b = x[1], y[1]
            if self.warp then a, b = self.warp.forward(a, b) end
            at[i][j] = { a, b, covered(x[2], y[2]) }
        end
    end
    local function crowds(o, n) return n and (n[1] - o[1]) ^ 2 + (n[2] - o[2]) ^ 2 < near * near end
    local function bare(a, b)
        if a < free or b < free or a + size + free > W or b + size + free > H then return false end
        for y = b - free, b + size - 1 + free do
            local row = d + y * ds
            for x = a - free, a + size - 1 + free do if row[x] ~= ground then return false end end
        end
        return true
    end
    local n = 0
    for i, column in ipairs(at) do
        for j, o in ipairs(column) do
            if not (o[3] or crowds(o, column[j - 1]) or crowds(o, column[j + 1]) or crowds(o, at[i - 1] and at[i - 1][j]) or crowds(o, at[i + 1] and at[i + 1][j])) then
                local a, b = floor(o[1] - size / 2 + 0.5), floor(o[2] - size / 2 + 0.5)
                if bare(a, b) then
                    n = n + 1
                    for y = b, b + size - 1 do for x = a, a + size - 1 do d[y * ds + x] = ink end end
                end
            end
        end
    end
    self.dots = n
end

--- Where the line below a sheet lies on the screen: left, right, middle, top, bottom, the width of a button; nil = too small to be seen.
local function line(sheet, spot)
    local q = Style.q(1)
    local w, h = size(sheet)
    local x0, y = spot(0, h - q / 2)
    local x1 = spot(w, h - q / 2)
    local _x, top = spot(w / 2, h - q)
    local _x2, low = spot(w / 2, h)
    if x1 - x0 < 0.6 * q or low - top < 6 then return end
    return x0, x1, y, top, low, min(q, (x1 - x0) / 3, low - top)
end

--- The button of a sheet's line that is seen at x, y: "close", "star", true = the line itself; nil = the line is elsewhere.
function Wall:_onLine(p, x, y)
    local x0, x1, mid, top, low, cell = line(p, function(a, b) return self:_spot(p, a, b) end)
    if not x0 or x < x0 or x >= x1 or y < min(top, mid - cell / 2) or y >= max(low, mid + cell / 2) then return end
    return x >= x1 - cell and "close" or x1 - x0 > 3.5 * cell and x >= x1 - 2 * cell and "star" or true
end

--- The line below a sheet, painted on the screen itself: nothing in it is deformed.
function Wall:_bar(p, sheet, spot)
    local q = Style.q(1)
    local x0, x1, y, top, low, cell = line(sheet, spot)
    if not x0 then return end
    local high = low - top
    local icon = rung(min(high, q) * 0.55)
    local it = self:_item(sheet)
    local function put(at, draw) draw(floor(at - icon / 2), floor(y - icon / 2)) end
    p:rect(floor(x0), floor(top), floor(x1) - floor(x0), floor(low) - floor(top), p.c.bar)
    put(x0 + cell / 2, function(a, b) if it then self:_icon(p, it, a, b, icon) else p:icon(sheet.kind == "pad" and "ui.edit" or sheet.kind == "widget" and "view" or "kbd.docked", a, b, icon) end end)
    put(x1 - cell / 2, function(a, b) p:icon("close", a, b, icon) end)
    if x1 - x0 > 3.5 * cell then put(x1 - 1.5 * cell, function(a, b) p:icon("star", a, b, icon, sheet.pin and p.c.accent or nil) end) end
    if high > 0.7 * q and x1 - x0 > 4 * q then
        p:text(it and it.name or sheet.name or "", floor(x0 + cell), floor(y - q / 2), floor(x1 - x0 - 3 * cell), p.c.text2, { size = 13, middle = q })
    end
    if self.last == sheet.id then -- the one in use, as a field that is typed in
        local one = max(1, Style.dp(1))
        p:rect(floor(x0), floor(low) - 2 * one, floor(x1) - floor(x0), 2 * one, p.c.accent)
    end
end

---------------------------------------------------------------- the small picture of the whole table

--- As large as fits into w x h, at the lower end of that place, on whole pixels: { x, y, w, h, k }.
function Wall:_mapIn(x, y, w, h)
    local k = min(w / self.wall.S, h / self.wall.T)
    local a, b = max(1, floor(self.wall.S * k)), max(1, floor(self.wall.T * k))
    return { x = floor(x + (w - a) / 2), y = floor(y + h - b), w = a, h = b, k = k }
end

--- Painted once; again only when something on the table changed.
function Wall:_mapPicture(m, kind)
    local wall, had = self.wall, self.small
    if had and had.of == wall and had:is(m, kind) and not (self.mapOld and os.time() ~= self.mapAt) then return had.bb end -- what a program painted is seen in it at the next touch, at most once a second
    if had then had.bb:free() end
    local bb = BB.new(m.w, m.h, kind)
    bb:setInverse(Screen.bb:getInverse())
    local p, one = Style.painter(bb, 0, 0), max(1, Style.dp(1))
    p:rect(0, 0, m.w, m.h, p.c.bar)
    for i = 1, min(wall.cw, wall.ch) * m.k < 6 and 0 or #self.items do -- on the ball icons would be mere dust: the programs and the frame
        local s, t = wall:place(i)
        if s then
            local n = max(1, floor(min(wall.cw, wall.ch) * m.k * 0.45))
            p:rect(floor(s * m.k - n / 2), floor(t * m.k - n / 2), n, n, p.c.pill)
        end
    end
    for _i, at in ipairs(wall.sheets) do
        local sheet, picture = self:sheet(at.id) or { h = at.h, zoom = 1 }, self:_seen(at.id)
        local w, h = max(2, floor(at.w * m.k)), max(2, floor(sheet.h * sheet.zoom * m.k))
        for a = -1, 1 do for b = -1, 1 do -- over the seam it goes on at the other side
            local x, y = floor((at.s - at.w / 2 + a * wall.S) * m.k), floor((at.t - at.h / 2 + b * wall.T) * m.k)
            if x < m.w and y < m.h and x + w > 0 and y + h > 0 then
                p:rect(x, y, w, h, p.c.card)
                if picture then
                    local col, row = { from = x, to = x + w - 1 }, { from = y, to = y + h - 1 }
                    for i = x, x + w - 1 do col[i] = (i - x + 0.5) * picture:getWidth() / w end
                    for i = y, y + h - 1 do row[i] = (i - y + 0.5) * picture:getHeight() / h end
                    gather(bb, picture, col, row, { x = 0, y = 0, w = m.w, h = m.h })
                end
                if self.last == at.id then p:rect(x, min(m.h, y + h) - one, w, one, p.c.accent) end
            end
        end end
    end
    self.mapOld, self.mapAt = nil, os.time()
    self.small = { bb = bb, of = wall, is = function(_s, o, k) return o.w == m.w and o.h == m.h and k == kind end }
    return bb
end

--- The small picture on bb at m, with the frame of what is in front of you.
function Wall:_map(bb, m)
    local wall, v = self.wall, self.view
    local bb_ = self:_mapPicture(m, bb:getType())
    local p, one = Style.painter(bb, m.x, m.y), max(1, Style.dp(1))
    local s, t = self.s, self.t
    if m.ball then -- there one stands always in its middle, and the table moves
        s, t = wall.S / 2, wall.T / 2
        local x, y = floor((s - self.s) * m.k) % m.w, floor((t - self.t) * m.k) % m.h
        for _i, c in ipairs{ x - m.w, x } do for _j, d in ipairs{ y - m.h, y } do
            local a, b = max(0, c), max(0, d)
            local w, h = min(m.w, c + m.w) - a, min(m.h, d + m.h) - b
            if w > 0 and h > 0 then bb:blitFrom(bb_, m.x + a, m.y + b, a - c, b - d, w, h) end
        end end
        p:rect(0, 0, m.w, one, p.c.text2) p:rect(0, m.h - one, m.w, one, p.c.text2) p:rect(0, 0, one, m.h, p.c.text2) p:rect(m.w - one, 0, one, m.h, p.c.text2)
    else bb:blitFrom(bb_, m.x, m.y, 0, 0, m.w, m.h) end
    -- the part that is seen at half its size or more; under a lens, what fills the screen
    local gain = self.lens and not self.over and self.warp.gain and max(1, self.warp.gain(v.cx, v.cy)) or 1
    local function reach(X, long, W)
        local lo, hi = 0, long / 2
        for _ = 1, 20 do local d = (lo + hi) / 2 if X.slope(d) >= 0.5 then lo = d else hi = d end end
        return min(lo, W / 2 / gain)
    end
    local ds, dt = reach(v.X, wall.S, self.W), reach(v.Y, wall.T, self.H)
    local s0, s1, t0, t1 = -ds, ds, -dt, dt
    local x, y = floor((s + s0) * m.k), floor((t + t0) * m.k)
    local w, h = max(3 * one, min(m.w, floor((s1 - s0) * m.k))), max(3 * one, min(m.h, floor((t1 - t0) * m.k)))
    local function line(a, b, c, d) -- in one piece, or in two at the seam
        for i = -1, 1 do for j = -1, 1 do
            local X, Y = a + i * m.w, b + j * m.h
            local x2, y2 = min(m.w, X + c), min(m.h, Y + d)
            X, Y = max(0, X), max(0, Y)
            if x2 > X and y2 > Y then p:rect(X, Y, x2 - X, y2 - Y, p.c.accent) end
        end end
    end
    line(x, y, w, one) line(x, y + h - one, w, one) line(x, y, one, h) line(x + w - one, y, one, h)
end

--- A gesture on it; x, y from its corner m.
function Wall:_mapTouch(m, ges, ox, oy)
    local name = ges.ges
    local function place(pos) return max(0, min(m.w, pos.x - ox - m.x)) / m.k, max(0, min(m.h, pos.y - oy - m.y)) / m.k end
    if name == "touch" then self.mapping = nil return true end
    if ges.span and ges.start_span then
        if not self.mapping then
            self:_step()
            local s, t = place(ges.start_pos or ges.pos)
            local l = self.lens
            self.over = false
            self.mapping = { goal = l and abs(wrap(l.s - self.s, self.wall.S)) < self.W / 4 and abs(wrap(l.t - self.t, self.wall.T)) < self.H / 4 and l.goal or 1 }
            self.mapping.s, self.mapping.t = s, t
        end
        local g = self.mapping
        local goal = g.goal * max(1, ges.span) / max(1, ges.start_span)
        self.lens = { s = g.s, t = g.t, r = min(self.W, self.H) / 4 / max(1, goal), goal = goal }
        self.moving = true
        self:_go(g.s, g.t)
        if name == "pinch" or name == "spread" then self.mapping = nil self:_lensDone() end
        return true
    end
    if self.mapping and self.mapping.goal then self.mapping = nil self:_lensDone() return true end
    if name == "hold" then return true end
    if not self.mapping then self:_step() self.mapping = {} end
    self.moving = name == "pan" or name == "hold_pan" or nil
    self:_go(place(ges.end_pos or ges.pos))
    if not self.moving then
        self.mapping = nil
        self:_changed()
    end
    return true
end

--- The balls in the corners. What lies on them is smaller where the ball turns away, never deformed; places that nothing has are dots.
function Wall:_controls(p, bb)
    local q, W, H = Style.q(1), self.W, self.H
    for _i, o in ipairs(self.corners) do
        for y = max(0, o.y - o.r), H - 1 do
            local w = floor(math.sqrt(max(0, o.r ^ 2 - (o.y - y - 0.5) ^ 2)))
            p:rect(o.flip < 0 and 0 or W - w, y, w, 1, p.c.bar)
        end
        local one = max(1, Style.dp(1))
        for _j, d in ipairs(self:_onBall(o, self.ball.rest)) do
            if d.x >= 0 and d.x < W - one and d.y < H - one then p:rect(floor(d.x), floor(d.y), one, one, p.c.pill) end
        end
        for _j, d in ipairs(self:_onBall(o)) do
            local n = floor((d.it.id == "map" and 1.2 or 0.6) * q * d.k)
            local x, y = floor(d.x - n / 2), floor(d.y - n / 2)
            local on = d.it.on
            if d.it.state then on = d.it.state() end
            if n < 6 or x < 0 or x + n > W or y + n > H then goto next end -- not whole: it comes when the ball is turned
            if d.it.id == "map" then local m = self:_mapIn(x, y, n, n) m.ball = true self:_map(bb, m)
            elseif d.it.icon then p:icon(d.it.icon, x, y, n, on and p.c.accent or d.it.id == "out" and self.over and (self.outside or not Ring.there()) and p.c.pill or nil)
            else Style.paintIcon(p.bb, d.it.icon_file, p.x + x, p.y + y, n, on and p.c.accent) end
            ::next::
        end
    end
end

--- The thing on a ball that lies at x, y.
function Wall:_ballItem(o, x, y)
    local best, near
    for _i, d in ipairs(self:_onBall(o)) do
        local far = (d.x - x) ^ 2 + (d.y - y) ^ 2
        if far < (Style.q(1) * max(0.5, d.k)) ^ 2 and (not near or far < near) then best, near = d.it, far end
    end
    return best
end

--- The finger goes on over a ball: what lies under it stays under it.
function Wall:_turnBall(o, x0, y0, x, y)
    local function point(a, b)
        a, b = o.flip * (a - o.x) / o.r, (b - o.y) / o.r
        local far = math.sqrt(a * a + b * b)
        if far > 0.98 then a, b = a * 0.98 / far, b * 0.98 / far end
        return Ball.lift(a, b)
    end
    local turned = self.ball.turned
    turned[o.side] = Ball.turn(turned[o.side], point(x0, y0), point(x, y))
    self:_dirty()
end

--- Measures again what the device uses: when the overview is opened, a second later (processing is the difference between two looks) and after a touch.
function Wall:_measure(opened)
    if self.gone or not self.over or self.full then return end
    require("apps/kos/deviceuse").look(self)
    if opened then UIManager:scheduleIn(2.1, function() self:_measure() end) end
    self:_dirty()
end

--- Between the halves of the keyboard (apps/kos/gappad.lua): above the person's own keys, in the same room.
function Wall:_keyboardRoom()
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    local kb = ok and KbdPlace.keyboard
    local pad = kb and kb.visible and kb.gap_widget
    local top = pad and pad.is_gap_pad and pad.dimen and pad.h and pad.h - pad:stripH()
    return top and top >= 2 * Style.q(1) and pad.w >= 2 * Style.q(1) and pad or nil
end

function Wall:_inKeyboard()
    local GapPad = require("apps/kos/gappad")
    local pad = self.window and not self.gone and self:_keyboardRoom() or nil
    -- the table ends where the keyboard begins: nothing lies over anything
    local KbdPlace = package.loaded["apps/kos/kbdplace"]
    local place = self.window and not self.gone and KbdPlace and KbdPlace.get()
    local lies = place and place.visible and place.rect and place.mode ~= "floating" and place.rect.w > 0.9 * self.dimen.w and not require("ui/dock").isDocked(KbdPlace.keyboard)
    local r = (pad or lies) and place and place.rect -- also one without a gap
    local covered = r and max(0, min(self.dimen.h, self.dimen.y + self.dimen.h - r.y)) or 0
    if (pad ~= nil) == (self.inKeyboard ~= nil) and covered == (self.covered or 0) then self.inKeyboard = pad return false end
    self.inKeyboard, self.covered = pad, covered
    GapPad.above = pad and {
        paint = function(_a, bb, x, y, w, h)
            local m = self:_mapIn(x, y, w, h)
            self.gapMap = m
            self:_map(bb, m)
            return m
        end,
        touch = function(_a, ges) return self.gapMap and self:_mapTouch(self.gapMap, ges, 0, 0) end,
    } or nil
    return true
end

--- Pages nobody sees stand still.
function Wall:_follow()
    local Seen = require("apps/kos/ui/seen")
    local pages = {}
    for _i, p in ipairs(self.sheets) do if p.page and self.live[p.id] then
        pages[p] = Seen.screen(self.live[p.id])
        require("apps/kos/wallwidget").follow(p, pages[p])
    end end
    if not next(pages) then return end
    self.follows = self.follows or function() if not self.gone then self:_follow() end end
    Seen.waitFor(function() -- also when something comes over the table, which paints nothing here
        if self.gone then return true end
        for p, was in pairs(pages) do if self.live[p.id] and Seen.screen(self.live[p.id]) ~= was then return true end end
        return false
    end, self.follows)
end

--- Where each icon is seen and how large: { i, it, x, y, k, icon, low }.
function Wall:_icons()
    local v, wall, W, H = self.view, self.wall, self.W, self.H
    if self.drawn and self.drawn.view == v and self.drawn.wall == wall and self.drawn.items == self.items then return self.drawn end
    local base, list = self.cell * 0.55, { view = v, wall = wall, items = self.items }
    for i, it in ipairs(self.items) do
        local s, t = wall:place(i)
        if s then
            local ds, dt = wrap(s - self.s, wall.S), wrap(t - self.t, wall.T)
            local k = v.scale(ds, dt, wall.cw)
            local x, y = v.to(ds, dt)
            local most = min(W, H) -- larger than the screen nothing is seen of it
            if self.over then -- inside its own cell, also where that is squeezed on one side only or meets the other end of the table
                local lx, ly = v.to(ds - wall.cw / 2, dt)
                local rx, ry = v.to(ds + wall.cw / 2, dt)
                local ux, uy = v.to(ds, dt - wall.ch / 2)
                local bx, by = v.to(ds, dt + wall.ch / 2)
                local x0, x1, y0, y1 = max(0, lx), min(W, rx), max(0, uy), min(H, by)
                -- the largest upright square inside the slanted cell: squares of two cells never meet
                local room = abs((rx - lx) * (by - uy) - (ry - ly) * (bx - ux)) / max(1, abs(rx - lx) + abs(ry - ly), abs(bx - ux) + abs(by - uy))
                room = min(room, x1 - x0, y1 - y0)
                most = 0.8 * room
                if room < 0.9 * min(wall.cw, wall.ch) * k then
                    k = min(k, 0.8, most / base)
                    x, y = (x0 + x1) / 2, (y0 + y1) / 2
                end
            end
            local round = self.ring -- whole on the round surface
            if round then most = min(most, math.sqrt(2) * max(0, round.r - math.sqrt((x - round.x) ^ 2 + (y - round.y) ^ 2))) end
            local _x, low = v.to(ds, dt + wall.ch / 2)
            list[#list + 1] = { i = i, it = it, x = x, y = y, k = min(k, max(1, W / wall.cw)), icon = most < 8 and floor(most) or rung(min(base * k, most)), low = low }
        end
    end
    local function under(o) -- nothing is drawn under a window that stands before the table
        local a = o.icon / 2 + 1
        for _i, g in ipairs(self.standing or {}) do
            if o.x - a < g.x + g.w and g.x < o.x + a and o.y - a - (o.k > 0.8 and 0.16 * wall.ch * o.k or 0) < g.y + g.h and g.y < o.y + a then return true end
        end
    end
    if self.standing then for _i, o in ipairs(list) do if under(o) then o.icon, o.k = 0, 0 end end end -- it looks for another place, as the smallest do
    self:_fill(list, base)
    for n = #list, 1, -1 do if list[n].icon < 3 or under(list[n]) then table.remove(list, n) end end
    self.drawn = list
    return list
end

--- masih, 2026-12-31 19:20: where lines bend their place does not stay empty: other lines of space-time come in from infinity, and go back there.
-- New lines run between the bent ones, at every quarter of a cell. Where they cross with room around them, the smallest icons (those at the edge,
-- which is infinity) come to stand, as large as that room is, at most 1. Such a crossing is a place of the table: it moves with it, and when
-- it is squeezed itself its icon is at the edge again. What is small although it has room grows where it is.
function Wall:_fill(list, base)
    local v, wall, W, H, f = self.view, self.wall, self.W, self.H, self.ring and self.ring.f or 1 / (self.over and self.far or 1) -- f: seen from outside or from farther away all is smaller
    local cell, whole = self.cell * f, base
    base = base * f
    local gap, boxes, balls = cell / 12, {}, {}
    local function box(x0, y0, x1, y1, o) boxes[#boxes + 1] = { x = (x0 + x1) / 2, y = (y0 + y1) / 2, a = (x1 - x0) / 2, b = (y1 - y0) / 2, o = o } return boxes[#boxes] end
    for _i, o in ipairs(list) do
        local r = o.k > 0.8 * f and self.cell * o.k / 2 or o.icon / 2
        o.box = box(o.x - r, o.y - r, o.x + r, o.y + r, o)
    end
    for _i, at in ipairs(wall.sheets) do
        local ds, dt, x0, y0, x1, y1 = wrap(at.s - self.s, wall.S), wrap(at.t - self.t, wall.T), 1 / 0, 1 / 0, -1 / 0, -1 / 0
        for i = -1, 1, 0.25 do for j = -1, 1, abs(i) == 1 and 0.25 or 2 do
            local x, y = v.to(ds + i * at.w / 2, dt + j * at.h / 2)
            x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
        end end
        box(x0, y0, x1, y1)
    end
    for _i, o in ipairs(self.pins) do box(o.x - o.size / 2, o.y - o.size / 2, o.x + o.size / 2, o.y + o.size / 2) end
    for _i, p in ipairs(self.sheets) do if p.pin then
        local w, h = size(p)
        box(p.pin.x, p.pin.y, p.pin.x + w * p.pin.k, p.pin.y + h * p.pin.k)
    end end
    for _i, g in ipairs(self.standing or {}) do box(g.x, g.y, g.x + g.w, g.y + g.h) end
    for _i, o in ipairs(self.corners or {}) do balls[#balls + 1] = o end
    local least = 0.4 * cell + gap -- twice the room of the smallest that is worth it
    local enough = 0.45 * least -- less than that no one asks for
    local function to(b, x, y) return max(abs(x - b.x) - b.a, abs(y - b.y) - b.b) end
    local function room(x, y, own) -- half of the largest square around x, y that touches nothing
        local c = min(x, W - x, y, H - y)
        local round = self.ring -- its corners stay on the round surface
        if round then c = min(c, (round.r - math.sqrt((x - round.x) ^ 2 + (y - round.y) ^ 2)) / math.sqrt(2)) end
        for _i, o in ipairs(balls) do -- its nearest corner stays outside the circle
            local dx, dy = abs(x - o.x), abs(y - o.y)
            local d = dx + dy
            c = min(c, max(max(dx, dy) - o.r, (d - math.sqrt(max(0, 2 * o.r ^ 2 - (dx - dy) ^ 2))) / 2))
        end
        if c < enough then return c end
        for i = 1, #boxes do -- the innermost of all loops: written out
            local b = boxes[i]
            if b ~= own then
                local dx, dy = x - b.x, y - b.y
                if dx < 0 then dx = -dx end
                if dy < 0 then dy = -dy end
                dx, dy = dx - b.a, dy - b.b
                if dy > dx then dx = dy end
                if dx < c then
                    if dx < enough then return dx end
                    c = dx
                end
            end
        end
        return c
    end
    local function stand(o, x, y, c)
        o.k = f * min(1, 2 * (c - gap / 2) / cell)
        o.x, o.y, o.half, o.icon, o.low = x, y, self.cell * o.k / 2, rung(whole * o.k), y + self.cell * o.k / 2
        o.box.x, o.box.y, o.box.a, o.box.b = x, y, o.half, o.half
    end
    local small, by = {}, {}
    for _i, o in ipairs(list) do by[o.i] = o end
    -- those that came before stay as long as there is room
    local kept = self.guests or {}
    self.guests = {}
    local going = self.growing and self.growing.i
    if going and kept[going] then self.guests[going] = kept[going] end
    local order = {}
    for i, g in pairs(kept) do if by[i] and i ~= self.stays and by[i].icon < 0.35 * base then order[#order + 1] = i g.n = g.n or 0 end end
    table.sort(order, function(a, b) return kept[a].n < kept[b].n end)
    for _i, i in ipairs(order) do
        local g, o = kept[i], by[i]
        local x, y = v.to(wrap(g.s - self.s, wall.S), wrap(g.t - self.t, wall.T))
        local c = room(x, y, o.box)
        if 2 * c >= 0.9 * least then stand(o, x, y, c) self.guests[i] = g end
    end
    for _i, o in ipairs(list) do if not o.half and o.icon < 0.5 * base then
        o.c = room(o.x, o.y, o.box)
        if 2 * o.c >= least then small[#small + 1] = o end
    end end
    table.sort(small, function(a, b) return a.c > b.c end)
    for _i, o in ipairs(small) do
        local c = room(o.x, o.y, o.box)
        if 2 * c >= least and base * min(1, (2 * c - gap) / cell) > o.icon then stand(o, o.x, o.y, c) end
    end
    local far = {}
    for _i, o in ipairs(list) do if not o.half and o.i ~= self.stays and o.icon < 0.35 * base then far[#far + 1] = o end end
    if #far == 0 then return end
    table.sort(far, function(a, b) if a.icon ~= b.icon then return a.icon < b.icon end return a.i < b.i end)
    local sites = {}
    for c = 0, 4 * wall.cols - 1 do for r = 0, 4 * wall.rows - 1 do
        local s, t = c * wall.cw / 4, r * wall.ch / 4
        local ds, dt = wrap(s - self.s, wall.S), wrap(t - self.t, wall.T)
        local fx, fy = v.cx + v.X.x(ds), v.cy + v.Y.x(dt) -- before the bend: at the very edge no room can be
        if fx > cell / 6 and fx < 2 * v.cx - cell / 6 and fy > cell / 6 and fy < 2 * v.cy - cell / 6 then
            local x, y = v.to(ds, dt)
            local d = room(x, y)
            if 2 * d >= least then sites[#sites + 1] = { s = s, t = t, x = x, y = y, c = d } end
        end
    end end
    local n = 0
    for _i, g in pairs(self.guests) do n = max(n, g.n) end
    for _i, o in ipairs(far) do
        local best
        for _j, a in ipairs(sites) do if 2 * a.c >= least and (not best or min(a.c, (cell + gap) / 2) > min(best.c, (cell + gap) / 2) + 0.5) then best = a end end
        if not best then return end
        n = n + 1
        self.guests[o.i] = { s = best.s, t = best.t, n = n }
        stand(o, best.x, best.y, best.c)
        for _j, a in ipairs(sites) do a.c = min(a.c, to(o.box, a.x, a.y)) end
    end
end

--- Where an icon stands on the table: its own place, or the one between the lines where it came to.
function Wall:_home(i)
    local g = self.guests and self.guests[i]
    if g then return g.s, g.t end
    return self.wall:place(i)
end

--- The opening in the surface: each of its points lies where the table is seen there, so it goes to infinity with the table and its curves turn.
-- The whole table always has the area of the page (function endlessPlane); what the opening gives up on its way the others get.
function Wall:_hole(p, at)
    local v, S, T, r = self.view, self.wall.S, self.wall.T, at.w / 2 - Style.q(1) / 4
    local s, t = wrap(at.s - self.s, S), wrap(at.t - self.t, T)
    local k = v.scale(s, t, at.w)
    for a = -1, 1 do for b = -1, 1 do -- over the seam it goes on at the other side
        local ds, dt = s + a * S, t + b * T
        if abs(ds) - r < S / 2 and abs(dt) - r < T / 2 then
            require("apps/kos/deviceuse").paint(p, function(x, y)
                x, y = v.to(max(-S / 2, min(S / 2, ds + x)), max(-T / 2, min(T / 2, dt + y)))
                return max(1, min(self.W - 2, x)), max(1, min(self.H - 2, y))
            end, r, k, abs(ds) + r < S / 2 and abs(dt) + r < T / 2 and rung(0.8 * Style.q(1) * k) or 0)
        end
    end end
end

--- The timeline around the round surface: painted once, then it is one picture for as long as nothing of it changes.
function Wall:_disk(bb, p)
    local o, d = self.ring, self.disk
    if not o then
        if d then d.bb:free() self.disk = nil end
        return
    end
    local as = table.concat({ Ring.turn or 0, o.x, o.y, o.r, self.W, self.H, bb:getInverse(), tonumber(pixels(bb)[0]) }, " ")
    if not d or d.as ~= as then
        if d then d.bb:free() end
        Ring.paint(p, o, self.W, self.H)
        d = { as = as, bb = BB.new(self.dimen.w, self.dimen.h, bb:getType()) }
        d.bb:setInverse(bb:getInverse())
        d.bb:blitFrom(bb, 0, 0, 0, 0, self.dimen.w, self.dimen.h)
        self.disk = d
    else bb:blitFrom(d.bb, 0, 0, 0, 0, self.dimen.w, self.dimen.h) end
end

--- What a program changed in its own picture (d), and nothing else of the table.
function Wall:_patch(p, d, r)
    if p.pin then return self:_flat(self.canvas, p, p.pin.x, p.pin.y, p.pin.k, r) end
    if self.over or not self.warp then return self:_pictures(self.canvas, r, p) end
    local parts = self.ways and self.ways.view == self.view and self.ways.parts[p.id]
    if not parts or not self.under then self.stale = true return end
    local function reach(part, a, b) -- the columns (rows) that show a to b of its picture, and one more for what runs together
        local from, to
        for i = part.from, part.to do if part[i] > a - 2 and part[i] < b + 2 then from, to = from or i, i end end
        return from, to
    end
    for _i, col in ipairs(parts[1]) do
        local x0, x1 = reach(col, d.x, d.x2)
        if x0 then for _j, row in ipairs(parts[2]) do
            local y0, y1 = reach(row, d.y, d.y2)
            if y0 then
                self:_pictures(self.under, { x = x0, y = y0, w = x1 - x0 + 1, h = y1 - y0 + 1 }, p)
                bent(self.canvas, self.under, self.warp, self.W, self.H, self.moving, { x0 = x0, x1 = x1, y0 = y0, y1 = y1, x = r.x, y = r.y, w = r.w, h = r.h })
            end
        end end
    end
end

function Wall:_paint()
    self:_follow()
    local bb, W, H = self.canvas, self.W, self.H
    local p, q = Style.painter(bb, 0, 0), Style.q(1)
    local r = { x = 0, y = 0, w = W, h = H }
    p:rect(0, 0, self.dimen.w, self.dimen.h, p.c.card)
    local ground = pixels(bb)[0]
    self:_disk(bb, p)
    self:_pictures(bb, r)
    if self.warp and not self.over and #self.wall.sheets > 0 then
        self.under = self.under or BB.new(self.dimen.w, self.dimen.h, bb:getType())
        self.under:setInverse(bb:getInverse())
        bent(self.under, bb, self.warp, W, H, self.moving)
        self.canvas, self.under = self.under, bb
        bb = self.canvas
        p = Style.painter(bb, 0, 0)
    end
    self:_dots(bb, p, ground)
    -- the programs: as large as their quantum is
    local v, wall = self.view, self.wall
    local rim = max(2, floor(require("apps/kos/ui/quantum").px() / 6)) -- as in _dots
    local aloft = self.aloft -- an icon between the fingers and the table
    for _i, o in ipairs(self:_icons()) do if not (aloft and aloft.it == o.it) then
        local it, icon, k, x, y = o.it, o.icon, o.k, o.x, o.y
        local a, b = floor(x - icon / 2), floor(y - icon / 2 - (k > 0.8 and 0.16 * wall.ch * k or 0)) -- with its name in the middle of its square
        a, b = max(0, min(W - icon, a)), max(0, min(H - icon, b)) -- none is cut where the table meets itself
        local u, w = max(rim, a), max(rim, b) -- no dot lies nearer to the rim, only the edge of a sheet: that stays
        p:rect(u, w, min(W - rim, a + icon) - u, min(H - rim, b + icon) - w, p.c.card)
        self:_icon(p, it, a, b, icon)
        if self.aimed and self.aimed.it == it then p:rect(a, b + icon, icon, max(2, Style.dp(2)), p.c.accent) end
        if k > 0.8 then
            local w, under = floor(wall.cw * k) - 2, b + icon + 1
            local look = { size = max(10, floor(10 * k)), align = "center" }
            local low = min(o.low, H)
            while look.size > 7 and under + (p:measure(it.name, look) > w and 2 or 1) * p:lineHeight(look) > low do look.size = look.size - 1 end
            if look.size > 7 and under + p:lineHeight(look) <= H then -- the name stays in its own cell too
                p:rect(floor(x - w / 2), under, w, floor(p:lineHeight(look)), p.c.card)
                p:name(it.name, floor(x - w / 2), under, w, p.c.text, look)
            end
        end
        if o.half and o.half > q / 2 then -- the lines that came with it cross at its corners
            local n = max(1, floor(Screen:getDPI() / 160 + 0.5))
            for i = -1, 1, 2 do for j = -1, 1, 2 do
                local u, w = floor(x + i * o.half), floor(y + j * o.half)
                if u >= 0 and w >= 0 and u + n <= W and w + n <= H then p:rect(u, w, n, n, p.c.stroke) end
            end end
        end
    end end
    for _i, at in ipairs(wall.sheets) do -- one that grows, or whose program is still starting: its icon in its place
        local sheet = at.id ~= "grow" and at.id ~= "hole" and not self:_seen(at.id) and self:sheet(at.id)
        local it = at.id == "grow" and self.growing and self.growing.it or sheet and (sheet.page and self:_item(sheet) or sheet.app and { app = require("apps/kos/appregistry").app(sheet.app) })
        if at.id == "hole" then self:_hole(p, at)
        elseif at.id == "landing" then
            local x0, y0 = v.to(wrap(at.s - self.s, wall.S) - at.w / 2, wrap(at.t - self.t, wall.T) - at.h / 2)
            local x1, y1 = v.to(wrap(at.s - self.s, wall.S) + at.w / 2, wrap(at.t - self.t, wall.T) + at.h / 2)
            local o = self:_rect(at.id)
            if o then x0, y0, x1, y1 = o.x, o.y, o.x + o.w, o.y + o.h end
            x0, y0, x1, y1 = max(0, floor(x0)), max(0, floor(y0)), min(W, floor(x1)), min(H, floor(y1))
            if x1 - x0 > 4 and y1 - y0 > 4 then for _j, e in ipairs(require("apps/kos/dragshape").edges({ x = x0, y = y0, w = x1 - x0, h = y1 - y0 }, max(1, Style.dp(1)))) do p:rect(e.x, e.y, e.w, e.h, p.c.stroke) end end
        elseif it and (it.app or it.page or not sheet) then
            local x0, y0 = v.to(wrap(at.s - self.s, wall.S) - at.w / 2, wrap(at.t - self.t, wall.T) - at.h / 2)
            local x1, y1 = v.to(wrap(at.s - self.s, wall.S) + at.w / 2, wrap(at.t - self.t, wall.T) + at.h / 2)
            local o = sheet and self:_rect(at.id) -- where its line stands, also where the table bends around the ball
            if o then x0, y0, x1, y1 = o.x, o.y, o.x + o.w, o.y + o.h - q * o.k end
            local icon = rung(0.55 * min(x1 - x0, y1 - y0))
            if x1 - x0 >= 8 then self:_icon(p, it, floor((x0 + x1 - icon) / 2), floor((y0 + y1 - icon) / 2), icon) end
        end
    end
    for _i, at in ipairs(wall.sheets) do if at.id ~= "grow" and at.id ~= "hole" and at.id ~= "landing" then
        local sheet = self:sheet(at.id)
        local ds, dt = wrap(at.s - self.s, wall.S), wrap(at.t + (at.h - q) / 2 - self.t, wall.T)
        if self.over then self:_bar(p, sheet, function(x, y) return self:_spot(sheet, x, y) end)
        elseif abs(ds) + at.w / 2 < wall.S / 2 and abs(dt) + q / 2 < wall.T / 2 then -- not across the place behind you
            self:_bar(p, sheet, function(x, y) return v.to(ds - at.w / 2 + x, dt + y - at.h + q / 2) end)
        end
    end end
    for _i, o in ipairs(self.pins) do
        local it = self:_item(o)
        if it then self:_icon(p, it, floor(o.x - o.size / 2), floor(o.y - o.size / 2), floor(o.size)) end
    end
    for _i, sheet in ipairs(self.sheets) do
        if sheet.pin and sheet ~= self.carried then
            self:_flat(bb, sheet, sheet.pin.x, sheet.pin.y, sheet.pin.k)
            self:_bar(p, sheet, function(x, y) return self:_spot(sheet, x, y) end)
        end
    end
    self:_arrow(p)
    local c = self.carried
    if c then
        self:_flat(bb, c, c.at.x, c.at.y, c.at.k)
        self:_bar(p, c, function(x, y) return c.at.x + x * c.at.k, c.at.y + y * c.at.k end)
    end
    if aloft then
        local n = floor(self.cell * 0.7)
        local x, y = floor(max(0, min(W - n, aloft.x - n / 2))), floor(max(0, min(H - n, aloft.y - n / 2)))
        p:rect(x, y, n, n, p.c.card)
        self:_icon(p, aloft.it, x, y, n)
    end
    self:_controls(p, bb)
end

function Wall:_arrow(p)
    local o = self.pointer -- of the touchpad
    local on = o and self:sheet(o.id)
    if not on or on == self.carried then return end
    local x, y = self:_spot(on, o.x * on.zoom, o.y * on.zoom)
    local n = Style.dp(14)
    for i = 0, min(n, self.H - 1 - floor(y)) do p:rect(floor(x), floor(y) + i, max(1, floor(i * 0.7)), 1, i % 2 == 0 and p.c.text or p.c.accent) end
end

function Wall:getSize() return self.dimen end

--- A program on the whole screen.
function Wall:_paintFull(bb, x, y)
    self:_follow()
    local p = self:sheet(self.full)
    local s = p and self.live[p.id]
    if not s or s.ended then self.full = nil return false end
    if s.w ~= self.dimen.w or s.h ~= self.dimen.h then s:resize(self.dimen.w, self.dimen.h) end
    local W, H = self.dimen.w, self.dimen.h
    local d = s:paint()
    if d then self.fresh[p.id] = true end
    if s.starting or not s.bb then
        local out, icon = Style.painter(bb, x, y), Style.q(2)
        out:rect(0, 0, W, H, out.c.card)
        self:_icon(out, self:_item(p) or {}, floor((W - icon) / 2), floor((H - icon) / 2), icon)
        return true
    end
    if not atHome(s) then p.opened = true
    elseif p.opened then -- its last window was closed
        p.opened = nil
        -- what it showed last stays until then
        UIManager:nextTick(function() if not self.gone and self:sheet(p.id) then self:close(p, true) end end)
        return true
    end
    bb:blitFrom(s.bb, x, y, 0, 0, min(W, s.w), min(H, s.h))
    if d then
        local still = {} -- what is empty yet stays as it is while something plays beside it
        for _i, o in ipairs(self.voids or {}) do if self:_plain(s.bb, o.x, o.y, o.w) then still[#still + 1] = o end end
        self.voids = still
        self:_plays(p, d)
        self:_voidsLater()
    end
    for _i, o in ipairs(self.voids or {}) do self:_paintVoid(bb, x, y, o) end
    return true
end

---------------------------------------------------------------- what is empty in a program shows the table below it

--- masih, 2026-12-31 17:18: what is seen of a program has mass, its empty places are the space of the menu. Where a square of two quanta of its
-- picture is one colour and nothing there takes a tap (Room.free; a drag goes on to the program), the icon that lies below it on the table is seen, and can be tapped.
function Wall:_plain(bb, x0, y0, c)
    local d, ds = pixels(bb)
    if x0 + c > bb:getWidth() or y0 + c > bb:getHeight() then return false end
    local one = d[y0 * ds + x0]
    for y = y0, y0 + c - 1, 2 do
        local row = d + y * ds
        for x = x0, x0 + c - 1, 2 do if row[x] ~= one then return false end end
    end
    return true
end

--- Does it paint by itself, a second after the last touch or later? All it paints so is one area that stands still (`plays`): no icon of the table
-- in it, and none is laid out anew for a picture of it; that comes with the next touch (masih, 2027-01-01: nothing changes that nobody touches).
function Wall:_plays(p, d)
    local time = require("ui/time")
    local now = time.now()
    if now - (self.touched_at or 0) < time.s(1) then return false end
    local a = self.plays
    if not a or a.id ~= p.id then a = { id = p.id, x = d.x, y = d.y, x2 = d.x2, y2 = d.y2 } self.plays = a end
    a.x, a.y, a.x2, a.y2, a.at = min(a.x, d.x), min(a.y, d.y), max(a.x2, d.x2), max(a.y2, d.y2), now
    local still = {}
    for _i, o in ipairs(self.voids or {}) do if not self:_played(o) then still[#still + 1] = o end end
    self.voids = still
    return true
end

function Wall:_played(o)
    local a = self.plays
    return a and a.id == self.full and o.x < a.x2 and a.x < o.x + o.w and o.y < a.y2 and a.y < o.y + o.h
end

function Wall:_findVoids()
    local p = self.full and self:sheet(self.full)
    local s = p and self.live[p.id]
    if not s or s.ended or s.starting or not s.bb or not p.opened then return end
    if p.page then return end -- a page answers a finger everywhere, only Android knows where
    local bb, c, q = s.bb, 2 * Style.q(1), Style.q(1)
    local W, H, squares = bb:getWidth(), bb:getHeight(), {}
    local function plain(x, y) return self:_plain(bb, x, y, c) end
    local taken = {}
    for j = floor(H / q) - 2, 0, -1 do for i = 0, floor(W / q) - 2 do -- from the lower end, where the thumb is
        if not (taken[j * 1000 + i] or taken[j * 1000 + i + 1] or taken[j * 1000 + 1000 + i] or taken[j * 1000 + 1001 + i]) and not self:_played{ x = i * q, y = j * q, w = c, h = c } and plain(i * q, j * q) then
            squares[#squares + 1] = { x = i * q, y = j * q, w = c, h = c }
            for a = 0, 1 do for b = 0, 1 do taken[(j + b) * 1000 + i + a] = true end end
        end
    end end
    if #squares == 0 then return end
    local free
    if s.own then free = s:ask("empty", squares) else free = s:run(function() return require("apps/kos/emptyroom").free(squares) end) end
    local out, used = {}, {}
    for k, o in ipairs(squares) do if free and free[k] then
        local best, near
        for i, it in ipairs(self.items) do -- the nearest on the table that is not seen yet
            local a, b = self.wall:place(i)
            if a and not used[i] and it.app then
                local far = wrap(a - self.s - o.x - c / 2 + W / 2, self.wall.S) ^ 2 + wrap(b - self.t - o.y - c / 2 + H / 2, self.wall.T) ^ 2
                if not near or far < near then best, near = i, far end
            end
        end
        if best then
            used[best] = true
            o.it = self.items[best]
            out[#out + 1] = o
        end
    end end
    return out
end

function Wall:_voidsLater()
    if self.voidTimer then return end
    local time = require("ui/time")
    local function seen() -- which icon in which place
        local out = {}
        for _i, o in ipairs(self.voids or {}) do out[#out + 1] = o.x .. " " .. o.y .. " " .. o.it.name end
        return table.concat(out, ",")
    end
    self.voidTimer = function() -- only once it is at rest
        self.voidTimer = nil
        if self.gone or not self.full then return end
        local a = self.plays
        if a and a.id == self.full and (self.touched_at or 0) < a.at then
            local left = 2 - time.to_s(time.now() - a.at)
            if left > 0 then
                self.voidTimer = self.voidAgain
                return UIManager:scheduleIn(left, self.voidTimer)
            end
            self.plays = nil -- it came to rest
        end
        local was = seen()
        self.voids = self:_findVoids() or {}
        if seen() ~= was then self:_dirty() end
    end
    self.voidAgain = self.voidTimer
    UIManager:scheduleIn(0.5, self.voidTimer)
end

function Wall:_paintVoid(bb, x, y, o)
    local p, icon = Style.painter(bb, x, y), rung(Style.q(1) * 1.1)
    local look = { size = 10, align = "center" }
    local line = floor(p:lineHeight(look))
    local top = o.y + max(0, floor((o.h - icon - line - 1) / 2))
    self:_icon(p, o.it, o.x + floor((o.w - icon) / 2), top, icon)
    p:name(o.it.name, o.x + 1, top + icon + 1, o.w - 2, p.c.text2, look)
end

function Wall:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self:around() -- docks may have moved the table itself
    if self:_inKeyboard() then -- it comes or goes: the table gets the column, or gives it back
        self.unlaid = true
        UIManager:setDirty("all", "ui")
    end
    if self.unlaid then
        if self.canvas and not self.full and self.q == Style.q(1) and self.dark == Style.dark() and self.canvas:getInverse() == bb:getInverse() then
            -- the picture as it is, cut off where the table ends now; where there is none yet lies the plain ground
            local w, h = min(self.dimen.w, self.canvas:getWidth()), min(self.dimen.h - (self.covered or 0), self.canvas:getHeight())
            local p = Style.painter(bb, x, y)
            p:rect(0, 0, self.dimen.w, self.dimen.h, p.c.card)
            bb:blitFrom(self.canvas, x, y, 0, 0, w, h)
            return self:_bendSoon()
        end
        self:_lay()
        self.stale = true
    end
    if self.full and self:_paintFull(bb, x, y) then self.measured = nil return end
    if not self.over then self.measured = nil
    elseif not self.measured then
        self.measured = true
        if not self.canvas then -- the first picture, while UniOS starts: painted once, what the processor does is seen at the next touch
            require("apps/kos/deviceuse").look(self)
            UIManager:scheduleIn(2.1, function() if not self.gone then require("apps/kos/deviceuse").look(self) end end)
        else UIManager:nextTick(function() self:_measure(true) end) end
    end
    if not self.canvas or self.canvas:getInverse() ~= bb:getInverse() or self.canvas:getWidth() ~= self.dimen.w or self.canvas:getHeight() ~= self.dimen.h then
        self:_free()
        self.canvas = BB.new(self.dimen.w, self.dimen.h, bb:getType() == BB.TYPE_BB8 and BB.TYPE_BB8 or BB.TYPE_BBRGB32)
        self.canvas:setInverse(bb:getInverse())
        self.stale = true
    end
    local dark, scale = Style.dark(), Style.q(1)
    if self.dark ~= dark then
        if self.dark ~= nil then for id, bb in pairs(self.still) do bb:free() self.still[id] = nil end end -- the kept pictures have the other colours: its icon stands there until it is loaded
        self.dark, self.stale = dark, true
    end
    if self.q ~= scale then
        if self.q then self:_lay() end
        self.q, self.stale = scale, true
    end
    for _i, p in ipairs(self.sheets) do
        local s = self.live[p.id]
        local d = s and not s.ended and s:paint()
        if d then self.fresh[p.id] = true self.mapOld = true end
        if d and not self.stale then
            local r = self:_where(p, d)
            r.x, r.y = r.x - x, r.y - y
            if self.carried then self.stale = true -- what lies over it has to be painted again
            else
                self:_patch(p, d, r)
                if self.pointer and self.pointer.id == p.id then self:_arrow(Style.painter(self.canvas, 0, 0)) end
            end
        end
    end
    if self.stale then
        self.stale = nil
        if next(self.still) and not self.moving then self:_thin() end
        self:_paint()
        self:_load()
    end
    bb:blitFrom(self.canvas, x, y, 0, 0, self.dimen.w, self.dimen.h)
    if self.zooming then self:_paintShrink(bb, x, y) end
end

function Wall:_free()
    if self.canvas then self.canvas:free() end
    if self.under then self.under:free() end
    if self.small then self.small.bb:free() end
    if self.disk then self.disk.bb:free() self.disk = nil end
    self.canvas, self.under, self.small = nil, nil, nil
end

---------------------------------------------------------------- the hand

--- A gesture as the corridor of p sees it. A finger that began inside may leave: its place then stays at the edge.
function Wall:_into(p, ges)
    local out = setmetatable({}, getmetatable(ges))
    for k, v in pairs(ges) do out[k] = v end
    for _i, name in ipairs{ "pos", "start_pos", "end_pos" } do
        local g = ges[name]
        if g then
            local x, y, dx, dy = g.x - self.dimen.x, g.y - self.dimen.y, nil, nil
            local o = not p.pin and self:_rect(p.id) -- in the overview it is upright, not bent: as _at sees it
            if p.pin then dx, dy = (x - p.pin.x) / p.pin.k, (y - p.pin.y) / p.pin.k
            elseif o then dx, dy = (x - o.x) / o.k, (y - o.y) / o.k
            else
                local at = self.by[p.id]
                local ds, dt = self.view.from(x, y)
                dx, dy = wrap(self.s + ds - at.s, self.wall.S) + at.w / 2, wrap(self.t + dt - at.t, self.wall.T) + at.h / 2
            end
            out[name] = Geom:new{ x = max(0, min(p.w - 1, floor(dx / p.zoom))), y = max(0, min(p.h - 1, floor(dy / p.zoom))), w = g.w or 0, h = g.h or 0 }
        end
    end
    if ges.relative and out.start_pos then out.relative = { x = out.pos.x - out.start_pos.x, y = out.pos.y - out.start_pos.y } end
    return out
end

local FRONT = 0.5 -- a sheet squeezed more than this comes in front before it takes touches

function Wall:_large(hit, x, y)
    local k = hit.slope
    if self.lens and not self.over and not hit.p.pin then k = k * self.warp.gain((self.bend or self.warp).toSource(x, y)) end
    return k >= FRONT
end

--- Two fingers with the middle at x0, y0 and `from` apart go to x, y and `to` apart: a lens on what lay between them, which stays between them.
-- On a lens that is there already it goes on with that one. Opened as far as closed before, the table is flat again.
function Wall:_twoFingers(x0, y0, from, x, y, to)
    local g = self.lensing
    from = max(1, from)
    if self.two and self.two.stepped then return end -- one level with one gesture
    if self.over then -- opened: into the table; closed: one looks outward
        local g = self.farther
        if not g and not self.outside then
            local ds, dt = self.view.from(max(0, min(self.W - 1, x0)), max(0, min(self.H - 1, y0)))
            g = { z = self.far or 1, s = (self.s + ds) % self.wall.S, t = (self.t + dt) % self.wall.T }
            local on = self.wall:at(g.s, g.t) -- it stays on what lies there, also when the table gets the shape of the page
            g.i, g.id, g.dx, g.dy = on.i, on.sheet and on.sheet.id, on.dx or 0, on.dy or 0
            if on.i then
                local s, t = self.wall:place(on.i)
                g.dx, g.dy = wrap(g.s - s, self.wall.S), wrap(g.t - t, self.wall.T)
            end
            self.farther = g
        end
        if self.outside and to > 1.15 * from or not self.outside and to < from / 1.15 and g.z > 0.9 * self:_farthest() and Ring.there() then
            if self.two then self.two.stepped = true end
            return self:_outside(not self.outside)
        end
        if self.outside then return end
        if to < from or g.z > 1.02 then
            self.moving = true
            return self:_from(g.z * from / max(1, to), g, max(1, min(self.W - 1, x)), max(1, min(self.H - 1, y)))
        end
        if to < 1.15 * from then return end
        self.farther, self.far = nil, nil
        self.over = false
        self:_look()
    end
    if not g then
        self:_step()
        x0, y0 = max(0, min(self.W - 1, x0)), max(0, min(self.H - 1, y0))
        local ds, dt = self.view.from(x0, y0)
        local v, was = self.view, self.lens
        local k = max(0.05, min(1, v.X.slope(ds), v.Y.slope(dt)))
        g = { s = (self.s + ds) % self.wall.S, t = (self.t + dt) % self.wall.T, r = from / 2 / k, goal = 1 }
        if was then
            local cx, cy = v.to(wrap(was.s - self.s, self.wall.S), wrap(was.t - self.t, self.wall.T))
            if (cx - x0) ^ 2 + (cy - y0) ^ 2 < max(from / 2, was.r * k * was.goal) ^ 2 then g.r, g.goal = g.r / was.goal, was.goal end
        end
        self.lensing = g
    end
    self.lens = { s = g.s, t = g.t, r = g.r, goal = g.goal * max(to, 1) / from } -- no range: the screen ends it, and the next two fingers go on
    self.moving = true
    x, y = max(1, min(self.W - 1, x)), max(1, min(self.H - 1, y))
    self:_look()
    for _i = 1, 5 do
        local a, b = self.view.from(x, y)
        local ds, dt = wrap(g.s - a - self.s, self.wall.S), wrap(g.t - b - self.t, self.wall.T)
        if abs(ds) < 1 and abs(dt) < 1 then break end
        self:_go(self.s + ds, self.t + dt)
    end
    self:_dirty()
end

function Wall:_lensDone()
    local g = self.farther
    if g and self.far and self.far < 1.03 then self:_from(1, g, g.x, g.y) end
    self.lensing, self.moving, self.hand, self.farther = nil, nil, nil, nil
    if self.lens and self.lens.goal < 0.8 then self.lens, self.over = nil, true self:_gather() end -- closed: the overview
    -- as large as it really became: the next two fingers go on from there, with a reach as much smaller
    if self.lens then self.lens.goal = self.warp.reached end
    if self.lens and abs(self.lens.goal - 1) < 0.06 then self.lens = nil end
    self:_changed()
end

local TWO = { inward_pan = true, outward_pan = true, pinch = true, spread = true }

function Wall:_begin(x, y)
    local hit = self:_at(x, y)
    local g = { hit = hit, x = x, y = y }
    if hit.strip then g.kind = hit.strip
    elseif self.over and hit.p and hit.x then g.kind = "roll" -- there a program is a thing on the table
    elseif hit.bar then g.kind = "carry"
    elseif hit.p and self:_large(hit, x, y) then g.kind = "sheet"
    elseif hit.pinned then g.kind = "pin"
    else g.kind = "roll" end
    if g.kind == "roll" then self:_beside(g) end
    return g
end

--- A finger beside the table moves it as if it were in the middle.
function Wall:_beside(g)
    if g.x >= self.W or g.y >= self.H then
        g.dx, g.dy = g.x >= self.W and floor(self.W / 2 - g.x) or 0, g.y >= self.H and floor(self.H / 2 - g.y) or 0
        g.x, g.y = g.x + g.dx, g.y + g.dy
    end
end

--- Where a sheet lies on the screen while it is carried.
function Wall:_lift(p, x, y)
    local a, b = self:_spot(p, 0, 0)
    local w, h = size(p)
    local c = self:_spot(p, w, 0)
    local _x, e = self:_spot(p, 0, h)
    local k = p.pin and p.pin.k or max(0.3, min(1, (c - a) / w, (e - b) / h))
    p.at = { k = k, x = x - (x - a) / max(1, c - a) * w * k, y = y - (y - b) / max(1, e - b) * h * k }
    self.carried = p
    self.place = { col = floor(self.s / self.wall.cw), dx = self.s % self.wall.cw, t = self.t } -- the table stays where it is, whatever moves on it
    p.from, self.cols = { p.c, p.r }, self.wall.cols
    self.near = WallMap.near(self.wall, self.s, self.t) -- the table bends no other way under what is carried over it, nor when it is let go
    self:_lay()
end

--- While something is carried all else gives way at once, as on Android's home screen (masih, 2027-01-01 18:16): each time it comes over another
-- cell, never faster than that can be calculated. The sheet is coarser for so long.
function Wall:_give(cell, bends)
    if self.given == cell then return end
    self.given = cell
    if self.giving then return end
    self.giving = true
    local time = require("ui/time")
    UIManager:scheduleIn(self.gave or 0.02, function()
        self.giving = nil
        if self.gone or not self.given then return end
        local t = time.now()
        self.quick = bends -- only what is pinned changes the sheet itself
        self:_lay()
        self:_dirty()
        self.gave = max(0.02, min(0.5, time.to_s(time.now() - t)))
    end)
end

--- The cell of the table under the middle of a carried sheet.
function Wall:_over(p)
    local w, h = size(p)
    local ds, dt = self.view.from(max(0, min(self.W - 1, p.at.x + w * p.at.k / 2)), max(0, min(self.H - 1, p.at.y + h * p.at.k / 2)))
    self:_cell(p, self.s + ds, self.t + dt)
    return p.c .. " " .. p.r
end

function Wall:_drop(p)
    local at = p.at
    self.quick, self.given = nil, nil
    if p.pin then
        p.at, self.carried = nil, nil
        p.pin.x, p.pin.y, p.pin.home = floor(at.x), floor(at.y), nil
        self:_apart(p)
    else
        self:_over(p)
        self:_lay()
        for _i, o in ipairs(self.wall.sheets) do -- all stay where they were seen last
            local q = o.id == "landing" and p or o.id == "hole" and self.hole or self:sheet(o.id)
            if q then q.c, q.r = o.c, o.r end
        end
        p.at, self.carried = nil, nil
        local c, r = unpack(p.from)
        p.placed = true
        for _i, o in ipairs(self.sheets) do if o.attach == p.id and not o.pin then o.c, o.r = o.c + p.c - c, o.r + p.r - r end end -- its keys come along
    end
    p.from = nil
    self:_changed()
end

--- An icon is carried: it changes places with the one under the finger, the others stay. Farther on that one goes back.
function Wall:_shift(g, x, y)
    self.aloft = { it = g.it, x = x, y = y }
    local i = self:_at(x, y).i
    if i and i ~= self:_nth(g.it) then
        local items = { unpack(g.items) }
        items[g.i], items[i] = items[i], items[g.i]
        self:_index(items)
        self:_lay()
    end
    self:_dirty()
end

function Wall:_nth(it) for i, o in ipairs(self.items) do if o == it then return i end end end

function Wall:_move(g, x, y)
    if g.dx then x, y = x + g.dx, y + g.dy end
    if g.kind == "resources" or g.kind == "ring" then g.kind = "roll" end -- every place moves the table
    local dx, dy = x - g.x, y - g.y
    self.moving = true
    if g.kind == "ball" then self:_turnBall(g.hit.ball, g.x, g.y, x, y)
    elseif g.kind == "roll" then
        if not g.s then -- the place of the table that the finger holds
            local a, b = self.view.from(max(0, min(self.W - 1, g.x)), max(0, min(self.H - 1, g.y)))
            g.s, g.t = self.s + a, self.t + b
        end
        for _i = 1, 5 do -- the table bends a little differently at each place
            local a, b = self.view.from(max(0, min(self.W - 1, x)), max(0, min(self.H - 1, y)))
            local ds, dt = wrap(g.s - a - self.s, self.wall.S), wrap(g.t - b - self.t, self.wall.T)
            if abs(ds) < 1 and abs(dt) < 1 then break end
            self:_go(self.s + ds, self.t + dt)
        end
    elseif g.kind == "carry" then
        local p = g.hit.p
        if self.carried ~= p then self:_lift(p, g.x, g.y) end
        p.at.x, p.at.y = p.at.x + dx, p.at.y + dy
        if p.pin then
            p.pin.x, p.pin.y = floor(p.at.x), floor(p.at.y)
            self:_give(floor(p.at.x / self.cell * 2 + 0.5) .. " " .. floor(p.at.y / self.cell * 2 + 0.5), true)
        else self:_give(self:_over(p)) end
        self:_dirty()
    elseif g.kind == "icon" then self:_shift(g, x, y)
    elseif g.kind == "pin" then
        local o = self.pins[g.hit.pinned]
        o.x, o.y = max(0, min(self.W, o.x + dx)), max(0, min(self.H, o.y + dy))
        self:_give(floor(o.x / self.cell * 2 + 0.5) .. " " .. floor(o.y / self.cell * 2 + 0.5), true)
        self:_dirty()
    end
    g.x, g.y = x, y
end

local END = { pan_release = true, swipe = true, hold_release = true, multiswipe = true }

--- On the whole screen all is the program's, except the icons in its empty places.
function Wall:_fullGesture(ges, pos, name)
    local p = self:sheet(self.full)
    local s = p and self.live[p.id]
    if not s or not self.dimen:contains(pos) and (ges.start_pos or name == "touch" or name == "tap" or name == "hold") then return false end -- it began beside it, on the taskbar
    if name == "tap" or name == "hold" then
        for _i, o in ipairs(self.voids or {}) do
            local x, y = pos.x - self.dimen.x, pos.y - self.dimen.y
            if x >= o.x and y >= o.y and x < o.x + o.w and y < o.y + o.h then
                if name == "tap" then
                    self:detach(true)
                    self:_step()
                    self:snap(self:show(o.it.app.id, nil, true))
                else self:_itemMenu(o.it) end
                return true
            end
        end
    end
    self:_rest()
    local used = s:send(Event:new("Gesture", Corridor.translate(ges, self.dimen))) ~= false
    if used and self.two then self.two.used = true end
    return used
end

-- masih, 2026-12-31 19:23: a program is thrown open or shut. The speed of a zoom is that of the logarithm of the distance between the fingers,
-- as doubling is one step whatever the size: e-folds in a second, over the last tenth of a second before the fingers leave.
local THROWN = 3 -- ours: a zoom that follows the fingers has about 1

local function speed(two, now)
    local last, from = two[#two], two[1]
    for _i, o in ipairs(two) do if now - o.at >= 1e5 then from = o end end -- microseconds
    return (last.ln - from.ln) / max(0.02, (now - from.at) / 1e6)
end

function Wall:_gesture(ges)
    local name, now = ges.ges, ges.time or require("ui/time").now()
    local two = self.two
    self.touched_at = require("ui/time").now()
    if name == "touch" then self.touched = now
    elseif TWO[name] and ges.span and ges.start_span then
        if not two then
            two = { far = self.far, place = self.place, over = self.over, outside = self.outside, lens = self.lens, { at = min(now, self.touched or now), ln = math.log(max(1, ges.start_span)) } }
            local a = ges.start_pos or ges.pos
            local x, y = a.x - self.dimen.x, a.y - self.dimen.y
            if self.full then two.p = self:sheet(self.full)
            elseif x >= 0 and y >= 0 and x < self.W and y < self.H then
                local hit = self:_at(x, y)
                two.p, two.it = hit.p, hit.item
            end
            self.two = two
        end
        two[#two + 1] = { at = now, ln = math.log(max(1, ges.span)) }
    end
    local out = self:_hands(ges)
    if two and name ~= "touch" and (name == "pinch" or name == "spread" or not TWO[name]) then
        self.two = nil
        local v = speed(two, now)
        if not two.used and abs(v) > THROWN then self:_thrown(two, v) end
        return true
    end
    return two and true or out
end

--- Open: the four corners of the screen. Shut: its icon, and nothing of it is left in the processor or the memory.
function Wall:_thrown(two, v)
    local p = two.p and self:sheet(two.p.id)
    if not p and not (two.it and two.it.app and v > 0) or p and p.kind and not p.page then return end
    if self.full and v > 0 then return end
    if not self.full then
        self.place = two.place
        self.over, self.outside, self.lens, self.far, self.lensing, self.moving, self.hand, self.farther = two.over, two.outside, two.lens, two.far, nil, nil, nil, nil
        self:_changed()
    end
    if v < 0 then self:close(p)
    elseif p then self:snap(p)
    else
        self:_step()
        self:snap(self:show(two.it.app.id, nil, true))
    end
end

function Wall:_hands(ges)
    if self.growth then self:_grown() end
    self:_still() -- a touch ends it at once
    local pos = ges.start_pos or ges.pos
    if not pos then return false end
    local ox, oy = self.dimen.x, self.dimen.y
    local name = ges.ges
    if self.full then return self:_fullGesture(ges, pos, name) end
    local two = TWO[name] and ges.span and ges.start_span
    if two and not self.lensing and not self.over then -- in the large picture one works with the programs
        local a = ges.start_pos or ges.pos
        if Geom.contains(self.dimen, Geom:new{ x = a.x, y = a.y, w = 0, h = 0 }) then
            local hit = self:_at(a.x - ox, a.y - oy)
            if hit.p and hit.x and self.live[hit.p.id] and self:_large(hit, a.x - ox, a.y - oy) then
                self.hand = nil
                if self:_send(hit.p, ges) ~= false then
                    self.two.used = true
                    return true
                end
            end
        end
    end
    if two then
        local a, b = ges.start_pos or ges.pos, ges.end_pos or ges.pos
        if self.lensing or (Geom.contains(self.dimen, Geom:new{ x = a.x, y = a.y, w = 0, h = 0 }) and a.x - ox < self.W) then
            if self.carried then self:_drop(self.carried) end
            self:_twoFingers(a.x - ox, a.y - oy, ges.start_span, b.x - ox, b.y - oy, ges.span)
            if name == "pinch" or name == "spread" then self:_lensDone() end
            return true
        end
    elseif self.lensing or self.farther then
        self:_lensDone()
        if name ~= "touch" then return true end
    end
    if name == "touch" then self.hand, self.aloft = nil, nil end
    local g = self.hand
    if not g then
        if not Geom.contains(self.dimen, Geom:new{ x = pos.x, y = pos.y, w = 0, h = 0 }) then return false end
        g = self:_begin(pos.x - ox, pos.y - oy)
        if name ~= "touch" then self.hand = g end
    end
    if name == "touch" then
        if g.kind == "sheet" then self:_send(g.hit.p, ges) end
        return true
    end
    if g.kind == "sheet" and not g.used and (name == "pan" or name == "swipe") then -- empty room in a program is the table's (masih, 2026-12-31)
        g.used = self:_send(g.hit.p, ges)
        if g.used then
            if name == "swipe" then self.hand = nil end
            return true
        end
        g.kind = "roll"
    end
    if g.kind == "sheet" then
        self:_send(g.hit.p, ges)
        if name ~= "pan" and name ~= "hold" and name ~= "hold_pan" then self.hand = nil end
        return true
    end
    if name == "pan" or name == "hold_pan" then
        if ges.from_mousewheel or ges.mousewheel_direction then return true end
        if not g.moved then self:_step() g.moved, g.s0, g.t0, self.aimed = true, self.s, self.t, nil end
        self:_move(g, ges.pos.x - ox, ges.pos.y - oy)
        return true
    end
    if END[name] then
        self.hand, self.moving, self.aloft, self.quick, self.given = nil, nil, nil, nil, nil
        if g.kind == "icon" then
            if g.moved then
                self.order = {}
                for i, it in ipairs(self.items) do self.order[i] = keyOf(it) end
                self:_changed()
            else
                self:_dirty()
                self:_itemMenu(g.it, g.x, g.y)
            end
            return true
        end
        if name ~= "hold_release" or g.moved then
            local to = ges.end_pos or ges.pos
            if name == "swipe" or name == "multiswipe" then -- the last bit of the way; a quick one has no steps between
                if not g.moved then self:_step() g.s0, g.t0 = self.s, self.t end
                if to then self:_move(g, to.x - ox, to.y - oy) end
                self.moving = nil
            end
            if g.kind == "pin" and g.moved then self:_apart(self.pins[g.hit.pinned]) end
            local from = ges.start_pos or pos
            if g.kind == "roll" and g.s0 and to and abs(to.x - from.x) > abs(to.y - from.y) and self:_broad() then self:_aim(g.s0, g.t0, to.x - ox, to.y - oy) end
            if self.carried then self:_drop(self.carried) else self:_changed() end
        end
        return true
    end
    self.hand = nil
    local x, y = ges.pos.x - ox, ges.pos.y - oy
    if name == "tap" then return self:_tap(g, x, y, ges)
    elseif name == "hold" then
        self.hand = g
        return self:_hold(g, x, y)
    end
    return true
end

function Wall:_send(p, ges)
    if not self.live[p.id] then -- it slept: this touch wakes it, the next ones are for the program
        if ges.ges == "pan" or ges.ges == "swipe" then return false end -- only a picture
        if ges.ges ~= "touch" then
            self.last = p.kind and self.last or p.id
            self:_wake(p)
        end
        return
    end
    self:_rest()
    local s = self.live[p.id]
    if not s or s.ended or s.starting and (ges.ges == "pan" or ges.ges == "swipe") then return false end
    if self.last ~= p.id and not p.kind then self.last = p.id self:_dirty() end -- the keys work on the last program, not on themselves
    return s:send(Event:new("Gesture", self:_into(p, ges))) ~= false
end

function Wall:_tap(g, x, y, ges)
    local hit = g.hit
    if g.kind ~= "ball" and g.kind ~= "resources" then Focus.press("table") end
    local meant = self:_meant(x, y)
    if meant and g.kind ~= "ball" then return self:_tapItem(meant) or true end
    if g.kind == "ball" then
        local it = self:_ballItem(hit.ball, x, y)
        if it then
            Focus.press(it.id)
            it.tap(function() self:_items() self:_dirty() end)
        end
    elseif g.kind == "resources" then require("apps/kos/deviceuse").open()
    elseif g.kind == "ring" then
        Ring.tap(self.ring, x, y)
        self:_dirty()
    elseif hit.pinned then
        local o = self.pins[hit.pinned]
        local it = self:_item(o)
        if it then self:_tapItem(it) end
    elseif hit.item then self:_tapItem(hit.item)
    elseif hit.bar and self:_large(hit, x, y) then
        local button = self:_onLine(hit.p, x, y) -- what is seen under the finger, also where the table bends
        if button == "close" then self:close(hit.p)
        elseif button == "star" then self:pin(hit.p)
        else self:_menuSheet(hit.p) end
    elseif self.over and hit.p and hit.x and (hit.p.app or hit.p.page) then self:snap(hit.p)
    elseif self.over and hit.p and hit.x and self.last == hit.p.id and (hit.p.widget or hit.p.control) then
        self:_send(hit.p, ges) -- it has no larger form: once in front, a tap is for what it shows
    elseif hit.p then -- small and at the side: first in front
        self:_step()
        self:ahead(hit.p)
    end
    return true
end

---------------------------------------------------------------- menus

local function menu(title, items) require("apps/kos/contextmenu").show{ title = title, items = items } end

local function ask(title, hint, done)
    local dialog
    dialog = require("ui/widget/inputdialog"):new{ title = title, input_hint = hint, buttons = {{
        { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
        { text = _("Done"), is_enter_default = true, callback = function()
            local text = dialog:getInputText():match("^%s*(.-)%s*$")
            UIManager:close(dialog)
            if text ~= "" then done(text) end
        end },
    }} }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Wall:_choose(title, done)
    local list = {}
    for _i, it in ipairs(self.items) do
        if it.app and fits(it.app) then list[#list + 1] = { text = it.name, callback = function() UIManager:close(self.list) done(it.app.id) end } end
    end
    self.list = require("ui/widget/menu"):new{ title = title, item_table = list, width = Screen:getWidth(), height = Screen:getHeight(), covers_fullscreen = true,
        close_callback = function() UIManager:close(self.list) end }
    UIManager:show(self.list)
end

function Wall:_menuSheet(p)
    local items = {}
    if not p.kind then
        items[#items + 1] = { text = _("Another program here"), callback = function() self:_choose(_("Another program here"), function(id) self:replace(p, id) end) end }
        for _i, kind in ipairs{ "keys", "pad" } do
            items[#items + 1] = { text = kind == "keys" and _("Keyboard below it") or _("Touchpad below it"), callback = function() self:attach(p, kind) end }
        end
    end
    if p.app then items[#items + 1] = { text = _("One more sheet"), callback = function() self:show(p.app, true) end } end
    items[#items + 1] = { text = _("Larger"), callback = function() self:zoom(p, 1.25) self:ahead(p) end }
    items[#items + 1] = { text = _("Smaller"), callback = function() self:zoom(p, 0.8) self:ahead(p) end }
    if p.zoom ~= (p.own or 1) then items[#items + 1] = { text = _("Its own size"), callback = function() self:zoom(p) self:ahead(p) end } end
    menu(p.app and self.of[p.app] and self.items[self.of[p.app]].name or p.name, items)
end

--- The keys or the touchpad as a sheet right below another one.
function Wall:attach(p, kind)
    self:_step()
    local WallKeys = require("apps/kos/wallkeys")
    local o = WallKeys.layout(kind, max(floor(p.w * p.zoom), 2 * floor(min(self.W, self.H) / self.cell / 2) * self.cell))
    for _i, old in ipairs(self.sheets) do if old.kind == kind and old.attach == p.id then return self:ahead(old) end end
    local ch, at = self.wall.ch, self.by[p.id]
    local c, r = at and at.c or p.c, (at and at.r or p.r) + math.ceil(select(2, size(p)) / ch)
    for _i, old in ipairs(self.sheets) do if old.attach == p.id then r = r + math.ceil(select(2, size(old)) / ch) end end
    o.attach = p.id
    local new = self:_new(o, nil, nil, c, r)
    self.last = p.id
    self:_changed()
    at = self.by[p.id]
    if at then self:_go(at.s, at.t + select(2, size(new)) / 2) end
    self:_save()
    return new
end

function Wall:add(kind, what, name)
    self:_step()
    self.extras[#self.extras + 1] = { kind = kind, what = what, name = name }
    self:_items()
    self:_changed()
end

--- A long press on a thing: its name first, then what else can be done with it.
function Wall:_itemMenu(it, x, y)
    local items = {}
    if x and (it.app or it.control or it.extra or it.page) then items[1] = { text = _("Pin it here"), callback = function()
        self:_step()
        self.pins[#self.pins + 1] = { app = it.app and it.app.id, control = it.control, extra = it.extra, page = it.page, x = floor(x), y = floor(min(self.H - Style.q(1), y)), size = floor(Style.q(1) * 1.1) }
        self:_apart(self.pins[#self.pins])
        self:_changed()
    end } end
    if it.app then
        if fits(it.app) then items[#items + 1] = { text = _("One more sheet"), callback = function() self:show(it.app.id, true) end } end
        items[#items + 1] = { text = _("Open in a window"), callback = function() require("apps/kos/appregistry"):launch(it.app) end }
    elseif it.control then
        if it.hold then items[#items + 1] = { text = _("Settings"), callback = it.hold } end
    elseif it.extra then
        items[#items + 1] = { text = _("Remove"), callback = function()
            for i, e in ipairs(self.extras) do if e == it.extra then table.remove(self.extras, i) break end end
            self:_items()
            self:_changed()
        end }
    end
    menu(it.name, items)
end

function Wall:_hold(g, x, y)
    local hit = g.hit
    if g.kind == "carry" or g.kind == "map" then return true end -- it may be dragged on
    if g.kind == "ball" then -- a long press says what it is (masih, 2026-12-31 17:14)
        local it = self:_ballItem(hit.ball, x, y)
        if it then menu(it.text, it.hold and { { text = _("Settings"), callback = it.hold } } or { { text = _("Open"), callback = function() it.tap(function() self:_dirty() end) end } }) end
        return true
    elseif g.kind == "resources" then return true
    elseif g.kind == "ring" then
        Ring.hold(self.ring, x, y, function() self:_dirty() end)
        return true
    end
    if hit.pinned then
        self:_step()
        table.remove(self.pins, hit.pinned)
        self.hand = nil
        self:_changed()
        return true
    end
    local it = hit.item
    if it and hit.i then -- it may be carried now; let go in its place it says what it is
        g.kind, g.it, g.i, g.items, g.x, g.y = "icon", it, hit.i, self.items, x, y
        self.aloft = { it = it, x = x, y = y }
        self:_dirty()
        return true
    end
    self.hand = nil
    if it then self:_itemMenu(it, x, y) return true end
    if hit.p then return true end
    local items = {
        { text = _("Search"), callback = function() ask(_("Search for"), nil, function(text) self:add("search", text, text) end) end },
        { text = _("Link"), callback = function() ask(_("Link"), "https://", function(text)
            if not text:match("^%a[%w+.-]*:") then text = "https://" .. text end
            self:add("link", text, text:match("^%a[%w+.-]*:/*([^/?#]+)") or text)
        end) end },
        { text = _("App of Android"), callback = function() ask(_("Its package"), "org.example.app", function(text) self:add("android", text, text:match("[^.]+$")) end) end },
    }
    local WallWidget = require("apps/kos/wallwidget")
    if WallWidget.available() then
        local ds, dt = self.view.from(x, y)
        local s, t = self.s + ds, self.t + dt
        table.insert(items, 1, { text = _("Widget"), callback = function() WallWidget.choose(function(o)
            if self.gone then return end
            self:_step()
            local q = Style.q(1)
            o.w, o.h = min(math.ceil(o.w / q), floor(0.78 * self.W / q)) * q, min(math.ceil(o.h / q), floor(0.72 * self.H / q)) * q
            self:ahead(self:_new(o, s, t))
        end) end })
    end
    if self.lens then items[#items + 1] = { text = _("Take the lens away"), callback = function() self:_step() self.lens = nil self:_changed() end } end
    items[#items + 1] = { text = Wall.sandboxes() and _("New sheets without a sandbox") or _("New sheets as sandboxes"),
        callback = function() G_reader_settings:saveSetting("kos_wall_own", not Wall.sandboxes()) end }
    if Wall.isHome() then -- what only the simple page had
        items[#items + 1] = { text = _("Home and windows"), callback = function() require("apps/kos/windesktop").menu(x / self.W, y / self.H) end }
    end
    menu(_("On the table"), items)
    return true
end

function Wall:handleEvent(event)
    local name = event.handler
    if name == "onGesture" then return self:_gesture(event.args[1]) end
    if name == "onKeyboardPlacementChanged" or name == "onWorkAreaChanged" then -- the table ends where the keyboard begins
        UIManager:nextTick(function() if not self.gone then self:_dirty() end end)
        return false
    end
    if name == "onKeyPress" or name == "onKeyRepeat" or name == "onTextInput" then
        local k = event.args[1]
        if name == "onKeyPress" and k.match and k:match({ Device.input.group.Back }) then
            local s = self.full and self.live[self.full]
            if not s then return self:back() end
            if s.starting or atHome(s) then self:detach() else s:send(event) end
            return true
        end
        local s = self:target()
        if s then s:send(event) return true end
    end
    return false
end

---------------------------------------------------------------- the window

function Wall:leave()
    if self.gone then return end
    if self.full then self:detach(true) end
    self:_save()
    self.gone = true
    self:_still()
    if self.resting then UIManager:unschedule(self.resting) end
    if self.inKeyboard then require("apps/kos/gappad").above = nil end
    for _i, p in ipairs(self.sheets) do self:_write(p) end
    for _i, p in ipairs(self.sheets) do self:_forget(p) end
    for _id, s in pairs(self.live) do if not s.ended then s:finish() end end
    for _i, p in ipairs(self.sheets) do if p.kind == "widget" or p.page then require("apps/kos/wallwidget").close(p) end end
    self.live = {}
    self:_free()
    if Wall.current == self then Wall.current = nil end
end

--- The table, when it is what the user is working on.
function Wall.inFront()
    local wall = Wall.current
    local window = wall and not wall.gone and wall.window
    window = window and (window.moved_to or window)
    return window and require("apps/kos/windows").isActive(window) and wall or nil
end

function Wall.open()
    if Wall.current and not Wall.current.gone then
        require("apps/kos/windows").raise(Wall.current.window.moved_to or Wall.current.window)
        return Wall.current
    end
    local wall, window
    local Windows = require("apps/kos/windows")
    local before = Windows.launching_app
    Windows.launching_app = before or require("apps/kos/appregistry").app("wall") -- also opened by the taskbar's button it has its icon in the list of windows
    window = require("apps/kos/appwindow"):open{
        title = _("Endless table"),
        edge = true, no_bar = true,
        in_switcher = not Wall.isHome() and nil, -- Home is no window among the others: nothing docks it, puts it away or minimizes it
        build = function(win, w, h)
            if wall then -- another size: the same table; it is laid out when it is painted
                if wall.dimen.w ~= w or wall.dimen.h ~= h then wall.dimen.w, wall.dimen.h, wall.unlaid = w, h, true end
            else wall = Wall:new{ width = w, height = h, window = win } end
            return wall
        end,
        confirm_close = function(_win, close)
            if Wall.isHome() and not (wall and wall.full) then return Wall.home() end -- there is nothing behind it
            local p = wall and wall.full and wall:sheet(wall.full)
            if p then return wall:close(p) end
            for _id, s in pairs(wall and wall.live or {}) do if not s.ended and s:unsaved() then return end end
            close()
        end,
        on_close = function() if wall then wall:leave() end end,
    }
    Windows.launching_app = before
    if wall and not wall.window then wall.window = window end
    return wall
end

return Wall
