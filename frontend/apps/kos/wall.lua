--[[--
The endless table (masih, 2026-12-31): you stand still, the table moves, like a cloth that two people pull. It has no end in
either direction and comes back to where it began. On it stand all programs as icons, and open programs as sheets, each in a
corridor of its own (apps/kos/corridor.lua). Where things stand and how the table bends: apps/kos/ui/wallmap.lua.

    drag the table                 it follows the finger; nothing goes on moving after that
    tap an icon                    the program opens in a sheet beside it, or the sheet it has comes in front of you
    hold an icon                   pin it, open one more, open it in a window
    hold an empty place            a widget (apps/kos/wallwidget.lua), an icon for a search, a link or an app of Android (an intent)
    touch a sheet in front         goes into the program; a small one comes in front first
    the line below a sheet         drag: carry the sheet; tap the name: replace, zoom, attach keys; pin; close
    two fingers on a sheet         zoom
    the strip at the lower end     left: the whole way round, touch or drag; then the wheel for up and down, then one step back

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
local Corridor = require("apps/kos/corridor")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HostScreen = require("apps/kos/hostscreen")
local Style = require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local WallMap = require("apps/kos/ui/wallmap")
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
    return app.id ~= "wall" and not (app.card or app.action or app.event or app.tap_only) and HostScreen.can(app)
end

function Wall:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local kept = copy(G_reader_settings:readSetting(key()) or {})
    self.key = key()
    self.place = kept.place or { t = 0 }     -- where you stand: { sheet = id, dx, t } or { col, dx, t }
    self.sheets = kept.sheets or {}          -- { id, app | kind, col, t, w, h, zoom, pin = { x, y, k } }
    self.pins = kept.pins or {}              -- { app | extra, x, y, size }
    self.extras = kept.extras or {}          -- icons of the user: { kind = "search"|"link"|"android", what, name }
    self.rows, self.last, self.steps = kept.rows, kept.last, {}
    self.lens = kept.lens                    -- the lens of two fingers: { s, t, r, goal }
    self.live = {}                           -- id -> corridor
    self.still = {}                          -- id -> the picture of one that is not awake
    self.fresh = {}                          -- id -> its picture on the disk is older than what is seen
    self:_items()
    self:_lay()
    Wall.current = self
    for _i, p in ipairs(self.sheets) do
        if p.kind ~= "widget" then self.still[p.id] = self:_read(p) end -- a widget updates itself
        if not self.still[p.id] then UIManager:nextTick(function() self:_wake(p) end) end -- one after the other
    end
end

function Wall:_items()
    local Registry, items = require("apps/kos/appregistry"), {}
    for _i, group in ipairs(require("apps/kos/programgrid").groups(Registry:getApps(), {})) do
        for _j, app in ipairs(group.apps) do if app.id ~= "wall" then items[#items + 1] = { app = app, name = app.title } end end
    end
    for _i, e in ipairs(self.extras) do items[#items + 1] = { extra = e, name = e.name } end
    self.items, self.of = items, {}
    for i, it in ipairs(items) do if it.app then self.of[it.app.id] = i end end
end

function Wall:_save()
    G_reader_settings:saveSetting(self.key, copy{ place = self.place, sheets = self.sheets, pins = self.pins, extras = self.extras, rows = self.rows, last = self.last, lens = self.lens })
end

--- Before something changes: what "back" leads to.
function Wall:_step()
    self.steps[#self.steps + 1] = copy{ place = self.place, sheets = self.sheets, pins = self.pins, lens = self.lens }
    if #self.steps > STEPS then table.remove(self.steps, 1) end
end

function Wall:back()
    local was = table.remove(self.steps)
    if not was then return false end
    self.place, self.pins, self.lens = was.place, was.pins, was.lens
    local by = {}
    for _i, p in ipairs(was.sheets) do by[p.id] = p end
    for _i, p in ipairs(self.sheets) do -- a sheet that was closed stays closed, a new one stays
        local o = by[p.id]
        if o then p.col, p.t, p.zoom, p.pin = o.col, o.t, o.zoom, o.pin end
    end
    self:_changed()
    return true
end

function Wall:_strip() return Style.q(2) end

local function size(p) return floor(p.w * p.zoom), floor(p.h * p.zoom) + Style.q(1) end -- with the line below it

--- The places of everything, and where you stand among them.
function Wall:_lay()
    local q = Style.q(1)
    self.W, self.H = self.dimen.w, max(q, self.dimen.h - self:_strip())
    local list, need, together = {}, 0, {}
    for _i, p in ipairs(self.sheets) do
        if not p.pin and p ~= self.carried then
            local w, h = size(p)
            list[#list + 1] = { id = p.id, col = p.col, t = p.t, w = w, h = h }
            local of = p.attach or p.id -- a program with its keys is one tall thing
            together[of] = (together[of] or 0) + h
            need = max(need, together[of])
        end
    end
    local l, on = self.lens, nil
    if l and self.wall then -- it stays on what it lies on when others come or go
        local at, g = self.wall:at(l.s, l.t).sheet, self.wall:segment(l.s)
        on = at and { id = at.id, ds = wrap(l.s - at.s, self.wall.S), dt = wrap(l.t - at.t, self.wall.T) } or { col = g.col or g.after, ds = l.s - g.s }
    end
    self.wall = WallMap.wall{ count = #self.items, cw = 2 * q, ch = 3 * q, W = self.W, H = self.H, sheets = list, rows = self.rows, need = need }
    self.rows = self.wall.rows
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
        if p.pin and p ~= self.carried then
            local w, h = size(p)
            shapes[#shapes + 1] = { x = p.pin.x, y = p.pin.y, w = w * p.pin.k, h = h * p.pin.k }
        end
    end
    for _i, p in ipairs(self.pins) do shapes[#shapes + 1] = { cx = p.x, cy = p.y, r = p.size * 0.8 } end
    local told = #shapes > 0 and require("json").encode{ shapes, self.W, self.H } or nil
    if told ~= self.told then
        self.told, self.bend = told, told and WallMap.bend(shapes, self.W, self.H) or nil
    end
    self:_look()
end

--- You stand at s, t.
function Wall:_look()
    self.view = WallMap.view(self.wall, self.s, self.t, self.W, self.H, self.bend)
    self.warp = self.bend
    local l = self.lens -- { s, t, r, goal }: lies on the table and goes with it, smaller where the table is squeezed
    if l then
        local ds, dt = wrap(l.s - self.s, self.wall.S), wrap(l.t - self.t, self.wall.T)
        local v = self.view
        self.warp = WallMap.magnify(v.cx + v.X.x(ds), v.cy + v.Y.x(dt), max(1, l.r * min(1, v.X.slope(ds), v.Y.slope(dt))), l.goal, self.W, self.H, self.bend)
        self.view = WallMap.view(self.wall, self.s, self.t, self.W, self.H, self.warp)
    end
end

function Wall:_go(s, t)
    self.s, self.t = floor(s + 0.5) % self.wall.S, floor(t + 0.5) % self.wall.T
    local g = self.wall:segment(self.s)
    self.place = { t = self.t }
    if g.col then self.place.col, self.place.dx = g.col, self.s - g.s
    else
        self.place.col, self.place.dx = g.after, 0
        for _i, p in ipairs(self.wall.sheets) do
            if abs(wrap(self.s - p.s, self.wall.S)) <= g.w / 2 and p.s >= g.s and p.s < g.s + g.w then self.place.sheet, self.place.dx = p.id, wrap(self.s - p.s, self.wall.S) break end
        end
    end
    self:_look()
    self:_dirty()
end

function Wall:_dirty()
    self.stale = true
    if self.window then UIManager:setDirty(self.window.moved_to or self.window, "ui") end
end

function Wall:_changed()
    self:_lay()
    self:_save()
    self:_dirty()
end

function Wall:sheet(id) for i, p in ipairs(self.sheets) do if p.id == id then return p, i end end end

--- In front of you: its middle in the middle.
function Wall:ahead(p)
    self.last = p.id
    local at = self.by[p.id]
    if at then self:_go(at.s, at.t + (at.h < self.H and 0 or floor((at.h - self.H) / 2))) end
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
    local hit = self.wall:_at(pos.x, pos.y)
    return hit and hit.p == self.p and hit.x and Geom:new{ x = hit.x, y = hit.y, w = 0, h = 0 } or nil
end
function Shown:keys() -- a keyboard on the table is enough
    for _i, p in ipairs(self.wall.sheets) do if p.kind == "keys" then return true end end
    return false
end
function Shown:region(d) return self.wall:_where(self.p, d) end

--- Each program is a sandbox: a second UniOS from the source in Q, with files and errors of its own (apps/kos/corridorown.lua). Off by the
-- person's choice, or where it does not start, the program runs in a light corridor of this UniOS.
function Wall.sandboxes() return G_reader_settings:nilOrTrue("kos_wall_own") end

local function sandbox(self, p, app)
    if p.kind or not app or not Wall.sandboxes() then return end
    local Own = require("apps/kos/corridorown")
    if Own.isMothers(app.id) then return end
    local ok, s, why = pcall(Corridor.sheet, { own = ("Table %s %d %s"):format(self.key, p.id, app.id), app = app, w = p.w, h = p.h, title = app.title,
        window = self.window, view = setmetatable({ wall = self, p = p }, Shown) })
    if ok and s then return s end
    logger.warn("Wall: no sandbox for", app.id, ok and why or s)
end

function Wall:_wake(p)
    if self.gone or self.live[p.id] or not self:sheet(p.id) then return end
    local app = p.app and require("apps/kos/appregistry").app(p.app)
    local ok, s = true, sandbox(self, p, app)
    if not s then ok, s = pcall(Corridor.sheet, { app = app, w = p.w, h = p.h, slot = "wall." .. p.id, title = app and app.title or p.name or "",
        window = self.window, view = setmetatable({ wall = self, p = p }, Shown), bare = p.kind ~= nil }) end
    if not ok then logger.err("Wall: a sheet did not open:", s) return end
    self.live[p.id] = s
    self:_forget(p) -- from now on its own picture is there
    if p.kind == "widget" then require("apps/kos/wallwidget").open(p, s)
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

--- Some seconds after the last touch the pictures of what was touched are written down.
function Wall:_rest()
    if not self.resting then self.resting = function() if not self.gone then for _i, p in ipairs(self.sheets) do self:_write(p) end end end end
    UIManager:unschedule(self.resting)
    UIManager:scheduleIn(3, self.resting)
end

--- What is seen of a sheet: the picture of the live one, or what was kept.
function Wall:_seen(id)
    local s = self.live[id]
    return s and s.bb or self.still[id]
end

function Wall:_new(o, col, t)
    local q, id = Style.q(1), 0
    for _i, p in ipairs(self.sheets) do id = max(id, p.id) end
    -- as large as fits in front of you without being bent; whole quanta. It stays that size: only its picture is zoomed.
    local w = o.w or floor((self.W > self.H and 0.45 or 0.78) * self.W / q) * q
    local h = o.h or floor(0.72 * self.H / q) * q
    local p = { id = id + 1, app = o.app, kind = o.kind, name = o.name, col = col, t = floor(t / q + 0.5) * q, w = max(w, 4 * q), h = max(h, 2 * q), zoom = 1, attach = o.attach, widget = o.widget }
    self.sheets[#self.sheets + 1] = p
    self:_lay()
    self:_wake(p)
    return p
end

function Wall:show(id, more)
    local i = self.of[id]
    local app = i and self.items[i].app
    if not app then return end
    if not fits(app) then return require("apps/kos/appregistry"):launch(app) end
    self:_step()
    if not more then for _i, p in ipairs(self.sheets) do if p.app == id then
        if p.pin then self.last = p.id return self:_dirty() end
        return self:ahead(p)
    end end end
    local s, t = self.wall:place(i)
    local p = self:_new({ app = id }, floor((i - 1) / self.rows), t, s)
    self:ahead(p)
    return p
end

--- True when something in it is not saved: it has been asked what to do then, and `go` follows a yes.
local function unsaved(s, go)
    if not s:unsaved() then return false end
    if s.own then
        UIManager:show(require("ui/widget/confirmbox"):new{ text = _("Something in it is not saved."), ok_text = _("Close it"), ok_callback = go })
    end -- in a light one its own window asks; closed again after that, it goes
    return true
end

function Wall:close(p, sure)
    local s = self.live[p.id]
    local function gone()
        self.live[p.id] = nil
        local _p, i = self:sheet(p.id)
        if not i then return end
        table.remove(self.sheets, i)
        self:_forget(p, true)
        if p.kind == "widget" then require("apps/kos/wallwidget").close(p, true) end
        if self.last == p.id then self.last = nil end
        if self.pointer and self.pointer.id == p.id then self.pointer = nil end
        for j = #self.sheets, 1, -1 do if self.sheets[j].attach == p.id then self:close(self.sheets[j]) end end
        if self.place.sheet == p.id then self.place = { col = p.col, dx = Style.q(1), t = self.place.t } end
        self:_changed()
    end
    if not s then return gone() end
    if not sure and unsaved(s, function() self:close(p, true) end) then return end
    s:finish()
    gone()
end

--- Another program in the same place.
function Wall:replace(p, id, sure)
    local s = self.live[p.id]
    if s and not sure and unsaved(s, function() self:replace(p, id, true) end) then return end
    if s then s:finish() end
    if p.kind == "widget" then require("apps/kos/wallwidget").close(p, true) end
    self.live[p.id] = nil
    self:_forget(p, true)
    p.widget = nil
    p.app, p.kind, p.name = id, nil, nil
    self:_wake(p)
    self:_changed()
end

function Wall:zoom(p, by)
    self:_step()
    p.zoom = max(0.25, min(3, by and p.zoom * by or 1))
    if abs(p.zoom - 1) < 0.06 then p.zoom = 1 end -- whole pixels again
    self:_changed()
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
    self:_changed()
end

function Wall:_intent(e)
    local ok = Corridor.intent(e.kind == "link" and { url = e.what } or e.kind == "android" and { package = e.what } or { search = e.what })
    if not ok then UIManager:show(require("ui/widget/infomessage"):new{ text = T(_("Nothing here opens %1."), e.name) }) end
end

function Wall:_tapItem(it)
    if it.app then self:show(it.app.id) else self:_intent(it.extra) end
end

---------------------------------------------------------------- where is what

--- A place on the screen: { p = sheet, x, y in its corridor | bar = 0 … 1 }, { pinned = i }, { item, i }, { strip = "round"|"wheel"|"back" } or {}.
function Wall:_at(x, y)
    if y >= self.H then
        local q = Style.q(1)
        return { strip = x >= self.W - 2 * q and "back" or x >= self.W - 4 * q and "wheel" or "round" }
    end
    for i, p in ipairs(self.pins) do if (x - p.x) ^ 2 + (y - p.y) ^ 2 < (p.size * 0.8) ^ 2 then return { pinned = i } end end
    local q = Style.q(1)
    local function inside(p, dx, dy, slope) -- from its upper left corner, in lengths of the wall
        local w, h = size(p)
        if dy >= h - q then return { p = p, bar = max(0, min(1, dx / w)), slope = slope } end
        return { p = p, x = max(0, min(p.w - 1, floor(dx / p.zoom))), y = max(0, min(p.h - 1, floor(dy / p.zoom))), slope = slope }
    end
    for _i, p in ipairs(self.sheets) do
        if p.pin then
            local w, h = size(p)
            local dx, dy = (x - p.pin.x) / p.pin.k, (y - p.pin.y) / p.pin.k
            if dx >= 0 and dy >= 0 and dx < w and dy < h then return inside(p, dx, dy, 1) end
        end
    end
    local ds, dt = self.view.from(x, y)
    local hit = self.wall:at(self.s + ds, self.t + dt)
    if hit.sheet then
        return inside(self:sheet(hit.sheet.id), hit.dx + hit.sheet.w / 2, hit.dy + hit.sheet.h / 2, min(self.view.X.slope(ds), self.view.Y.slope(dt)))
    elseif hit.i then return { item = self.items[hit.i], i = hit.i } end
    return {}
end

--- A place in a sheet (from its upper left corner, on the wall) on the screen, as far as it is from there.
function Wall:_spot(p, x, y)
    if p.pin then return p.pin.x + x * p.pin.k, p.pin.y + y * p.pin.k end
    local at = self.by[p.id]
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
    for i = 0, n - 1 do
        local k = col.step or abs((col[min(x0 + i + 1, col.to)] or 0) - (col[max(x0 + i - 1, col.from)] or 0)) / 2
        wide[i] = max(1, min(8, floor(k + 0.3)))
        most = max(most, wide[i])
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

local function bent(to, from, bend, W, H, quick)
    local d, ds = pixels(to)
    local s, ss = pixels(from)
    local N = 8
    local nx = math.ceil(W / N)
    local t, grey, lens = tableOf(bend, W, H, N, quick), from:getType() == BB.TYPE_BB8, bend.lens
    for y = 0, H - 1 do
        local j = floor(y / N)
        local b = (y - j * N) / N
        local p = d + y * ds
        for i = 0, nx - 1 do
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
                if quick then p[x] = s[e * ss + a]
                else
                    local g, h = min(W - 1, a + 1), min(H - 1, e + 1)
                    local c1, c2, c3, c4 = s[e * ss + a], s[e * ss + g], s[h * ss + a], s[h * ss + g]
                    if c1 == c2 and c3 == c4 and c1 == c3 then p[x] = c1
                    elseif lens then p[x] = between(c1, c2, c3, c4, max(0, min(1, u - a)), max(0, min(1, v - e)))
                    elseif grey then p[x] = rshift(c1 + c2 + c3 + c4 + 2, 2)
                    else p[x] = mean4(tobit(c1), tobit(c2), tobit(c3), tobit(c4)) end
                end
            end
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
            local far = max(self.view.X.slope(ds), self.view.Y.slope(dt)) * p.zoom < 0.5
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
    local xs, ys, had = {}, {}, {}
    for _i, g in ipairs(wall.seg) do if g.col then
        for _j, s in ipairs{ g.s, g.s + wall.cw } do
            local key = floor(s % wall.S + 0.5) % floor(wall.S + 0.5)
            if not had[key] then had[key] = true xs[#xs + 1] = v.cx + v.X.x(wrap(s - self.s, wall.S)) end
        end
    end end
    for r = 0, wall.rows - 1 do ys[#ys + 1] = v.cy + v.Y.x(wrap(r * wall.ch - self.t, wall.T)) end
    table.sort(xs)
    table.sort(ys)
    local at = {}
    for i, x in ipairs(xs) do
        at[i] = {}
        for j, y in ipairs(ys) do
            local a, b = x, y
            if self.warp then a, b = self.warp.forward(x, y) end
            at[i][j] = { a, b }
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
            if not (crowds(o, column[j - 1]) or crowds(o, column[j + 1]) or crowds(o, at[i - 1] and at[i - 1][j]) or crowds(o, at[i + 1] and at[i + 1][j])) then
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

--- The line below a sheet, painted on the screen itself: nothing in it is deformed.
function Wall:_bar(p, sheet, spot)
    local q = Style.q(1)
    local w, h = size(sheet)
    local x0, y = spot(0, h - q / 2)
    local x1 = spot(w, h - q / 2)
    local _x, top = spot(w / 2, h - q)
    local _x2, low = spot(w / 2, h)
    local high = low - top
    if x1 - x0 < 0.6 * q or high < 6 then return end
    local icon = rung(min(high, q) * 0.55)
    local cell = min(q, (x1 - x0) / 3, high)
    local app = sheet.app and self.of[sheet.app] and self.items[self.of[sheet.app]].app
    local function put(at, draw) draw(floor(at - icon / 2), floor(y - icon / 2)) end
    p:rect(floor(x0), floor(top), floor(x1) - floor(x0), floor(low) - floor(top), p.c.bar)
    put(x0 + cell / 2, function(a, b) if app then p:app(app, a, b, icon) else p:icon(sheet.kind == "pad" and "ui.edit" or sheet.kind == "widget" and "view" or "kbd.docked", a, b, icon) end end)
    put(x1 - cell / 2, function(a, b) p:icon("close", a, b, icon) end)
    if x1 - x0 > 3.5 * cell then put(x1 - 1.5 * cell, function(a, b) p:icon("star", a, b, icon, sheet.pin and p.c.accent or nil) end) end
    if high > 0.7 * q and x1 - x0 > 4 * q then
        p:text(app and app.title or sheet.name or "", floor(x0 + cell), floor(y - q / 2), floor(x1 - x0 - 3 * cell), p.c.text2, { size = 13, middle = q })
    end
    if self.last == sheet.id then -- the one in use, as a field that is typed in
        local one = max(1, Style.dp(1))
        p:rect(floor(x0), floor(low) - 2 * one, floor(x1) - floor(x0), 2 * one, p.c.accent)
    end
end

--- The strip under the hand: the whole way round with what is open on it, the wheel, and one step back.
function Wall:_controls(p)
    local q, W, H = Style.q(1), self.W, self.H
    local wall, long = self.wall, W - 4 * q
    p:rect(0, H, W, 2 * q, p.c.bar)
    local one = max(1, Style.dp(1))
    local y = H + q
    for _i, g in ipairs(wall.seg) do
        local a, b = floor(g.s / wall.S * long), floor((g.s + g.w) / wall.S * long)
        if g.col then p:rect(floor((a + b) / 2), y - Style.dp(4), one, Style.dp(8), p.c.pill) end
    end
    for _i, at in ipairs(wall.sheets) do
        local a, b = floor((at.s - at.w / 2) / wall.S * long), floor((at.s + at.w / 2) / wall.S * long)
        p:rect(a + one, y - Style.dp(4), max(one, b - a - 2 * one), Style.dp(8), self.last == at.id and p.c.accent or p.c.pill)
    end
    local x = floor(self.s / wall.S * long)
    p:rect(x - one, y - Style.dp(10), 2 * one, Style.dp(20), p.c.text)
    -- the wheel: its teeth are the rows, seen from the side
    local cx, r = W - 3 * q, q * 0.8
    for i = 0, wall.rows - 1 do
        local a = 2 * math.pi * ((i + 0.5) * wall.ch - self.t) / wall.T
        if math.cos(a) > 0.1 then
            local half = floor(Style.dp(9) * math.cos(a) + 0.5)
            p:rect(cx - half, floor(y + r * math.sin(a)), 2 * half, one, p.c.pill)
        end
    end
    p:rect(cx - Style.dp(10), y - one, Style.dp(20), 2 * one, p.c.text)
    local icon = floor(q * 0.55)
    p:icon("back", W - q - floor(icon / 2), y - floor(icon / 2), icon, #self.steps == 0 and p.c.pill or nil)
end

function Wall:_paint()
    local bb, W, H = self.canvas, self.W, self.H
    local p, q = Style.painter(bb, 0, 0), Style.q(1)
    local r = { x = 0, y = 0, w = W, h = H }
    p:rect(0, 0, W, H, p.c.card)
    local ground = pixels(bb)[0]
    self:_pictures(bb, r)
    if self.warp and #self.wall.sheets > 0 then
        self.under = self.under or BB.new(self.dimen.w, self.dimen.h, bb:getType())
        self.under:setInverse(bb:getInverse())
        bent(self.under, bb, self.warp, W, H, self.moving)
        self.canvas, self.under = self.under, bb
        bb = self.canvas
        p = Style.painter(bb, 0, 0)
    end
    self:_dots(bb, p, ground)
    -- the programs: as large as their quantum is
    local base, v, wall = q * 1.1, self.view, self.wall
    for i, it in ipairs(self.items) do
        local s, t = wall:place(i)
        local ds, dt = wrap(s - self.s, wall.S), wrap(t - self.t, wall.T)
        local k = v.scale(ds, dt, wall.cw)
        local icon = rung(min(base * k, W, H)) -- larger than the screen nothing is seen of it
        k = min(k, max(1, W / wall.cw))
        local x, y = v.to(ds, dt)
        local a, b = floor(x - icon / 2), floor(y - icon / 2)
        p:rect(a, b, icon, icon, p.c.card)
        self:_icon(p, it, a, b, icon)
        if k > 0.8 then
            local w, under = floor(wall.cw * k) - 2, b + icon + 1
            p:rect(floor(x - w / 2), under, w, floor(p:lineHeight{ size = max(10, floor(10 * k)) }), p.c.card)
            p:name(it.name, floor(x - w / 2), under, w, p.c.text, { size = max(10, floor(10 * k)), align = "center" })
        end
    end
    for _i, at in ipairs(wall.sheets) do
        local sheet = self:sheet(at.id)
        local ds, dt = wrap(at.s - self.s, wall.S), wrap(at.t + (at.h - q) / 2 - self.t, wall.T)
        if abs(ds) + at.w / 2 < wall.S / 2 and abs(dt) + q / 2 < wall.T / 2 then -- not across the place behind you
            self:_bar(p, sheet, function(x, y) return v.to(ds - at.w / 2 + x, dt + y - at.h + q / 2) end)
        end
    end
    for _i, o in ipairs(self.pins) do
        local it = o.app and self.of[o.app] and self.items[self.of[o.app]] or o.extra and { extra = o.extra }
        if it then self:_icon(p, it, floor(o.x - o.size / 2), floor(o.y - o.size / 2), floor(o.size)) end
    end
    for _i, sheet in ipairs(self.sheets) do
        if sheet.pin and sheet ~= self.carried then
            self:_flat(bb, sheet, sheet.pin.x, sheet.pin.y, sheet.pin.k)
            self:_bar(p, sheet, function(x, y) return self:_spot(sheet, x, y) end)
        end
    end
    local o = self.pointer -- of the touchpad
    local on = o and self:sheet(o.id)
    if on and on ~= self.carried then
        local x, y = self:_spot(on, o.x * on.zoom, o.y * on.zoom)
        local n = Style.dp(14)
        for i = 0, n do p:rect(floor(x), floor(y) + i, max(1, floor(i * 0.7)), 1, i % 2 == 0 and p.c.text or p.c.accent) end
    end
    local c = self.carried
    if c then
        self:_flat(bb, c, c.at.x, c.at.y, c.at.k)
        self:_bar(p, c, function(x, y) return c.at.x + x * c.at.k, c.at.y + y * c.at.k end)
    end
    self:_controls(p)
end

function Wall:getSize() return self.dimen end

function Wall:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    if not self.canvas or self.canvas:getInverse() ~= bb:getInverse() then
        self:_free()
        self.canvas = BB.new(self.dimen.w, self.dimen.h, bb:getType() == BB.TYPE_BB8 and BB.TYPE_BB8 or BB.TYPE_BBRGB32)
        self.canvas:setInverse(bb:getInverse())
        self.stale = true
    end
    local dark, scale = Style.dark(), Style.q(1)
    if self.dark ~= dark then
        if self.dark ~= nil then for _i, p in ipairs(self.sheets) do self:_wake(p) end end -- the kept pictures have the other colours
        self.dark, self.stale = dark, true
    end
    if self.q ~= scale then
        if self.q then self:_lay() end
        self.q, self.stale = scale, true
    end
    for _i, p in ipairs(self.sheets) do
        local s = self.live[p.id]
        local d = s and not s.ended and s:paint()
        if d then self.fresh[p.id] = true end
        if d and not self.stale then
            local r = self:_where(p, d)
            r.x, r.y = r.x - x, r.y - y
            if self.warp or self.carried or self.pointer then self.stale = true -- what lies over it has to be painted again
            else self:_pictures(self.canvas, r, p) end
        end
    end
    if self.stale then
        self.stale = nil
        if next(self.still) and not self.moving then self:_thin() end
        self:_paint()
    end
    bb:blitFrom(self.canvas, x, y, 0, 0, self.dimen.w, self.dimen.h)
end

function Wall:_free()
    if self.canvas then self.canvas:free() end
    if self.under then self.under:free() end
    self.canvas, self.under = nil, nil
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
            if p.pin then dx, dy = (x - p.pin.x) / p.pin.k, (y - p.pin.y) / p.pin.k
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
    if self.lens and not hit.p.pin then k = k * self.warp.gain((self.bend or self.warp).toSource(x, y)) end
    return k >= FRONT
end

--- Two fingers with the middle at x0, y0 and `from` apart go to x, y and `to` apart: a lens on what lay between them, which stays between them.
-- On a lens that is there already it goes on with that one. Opened as far as closed before, the table is flat again.
function Wall:_twoFingers(x0, y0, from, x, y, to)
    local g = self.lensing
    from = max(1, from)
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
    self.lensing, self.moving, self.hand = nil, nil, nil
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
    elseif hit.bar then g.kind = "carry"
    elseif hit.p and self:_large(hit, x, y) then g.kind = "sheet"
    elseif hit.pinned then g.kind = "pin"
    else g.kind = "roll" end
    return g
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
    self:_lay()
end

function Wall:_drop(p)
    local w, h = size(p)
    local at, q = p.at, Style.q(1)
    p.at, self.carried = nil, nil
    if p.pin then p.pin.x, p.pin.y = floor(max(0, min(self.W - w * at.k, at.x))), floor(max(0, min(self.H - h * at.k, at.y)))
    else
        local ds, dt = self.view.from(max(0, min(self.W - 1, at.x + w * at.k / 2)), max(0, min(self.H - 1, at.y + h * at.k / 2)))
        local g = self.wall:segment(self.s + ds)
        p.col, p.t = g.col or g.after, floor((self.t + dt) / q + 0.5) * q % self.wall.T
    end
    self:_changed()
end

function Wall:_move(g, x, y)
    local dx, dy = x - g.x, y - g.y
    self.moving = true
    if g.kind == "roll" then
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
    elseif g.kind == "round" then
        g.s = (g.s or self.s) + dx * self.wall.S / (self.W - 4 * Style.q(1))
        self:_go(g.s, self.t)
    elseif g.kind == "wheel" then
        g.t = (g.t or self.t) + dy * self.wall.T / (4 * Style.q(1))
        self:_go(self.s, g.t)
    elseif g.kind == "carry" then
        local p = g.hit.p
        if self.carried ~= p then self:_lift(p, g.x, g.y) end
        p.at.x, p.at.y = p.at.x + dx, p.at.y + dy
        self:_dirty()
    elseif g.kind == "pin" then
        local o = self.pins[g.hit.pinned]
        o.x, o.y = max(0, min(self.W, o.x + dx)), max(0, min(self.H, o.y + dy))
        self:_dirty()
    end
    g.x, g.y = x, y
end

local END = { pan_release = true, swipe = true, hold_release = true, multiswipe = true }

function Wall:_gesture(ges)
    local pos = ges.start_pos or ges.pos
    if not pos then return false end
    local ox, oy = self.dimen.x, self.dimen.y
    local name = ges.ges
    if TWO[name] and ges.span and ges.start_span then
        local a, b = ges.start_pos or ges.pos, ges.end_pos or ges.pos
        if self.lensing or (Geom.contains(self.dimen, Geom:new{ x = a.x, y = a.y, w = 0, h = 0 }) and a.y - oy < self.H) then
            if self.carried then self:_drop(self.carried) end
            self:_twoFingers(a.x - ox, a.y - oy, ges.start_span, b.x - ox, b.y - oy, ges.span)
            if name == "pinch" or name == "spread" then self:_lensDone() end
            return true
        end
    elseif self.lensing then
        self:_lensDone()
        if name ~= "touch" then return true end
    end
    if name == "touch" then self.hand = nil end
    local g = self.hand
    if not g then
        if name ~= "pan" and name ~= "hold_pan" and not Geom.contains(self.dimen, Geom:new{ x = pos.x, y = pos.y, w = 0, h = 0 }) then return false end
        g = self:_begin(pos.x - ox, pos.y - oy)
        if name ~= "touch" then self.hand = g end
    end
    if name == "touch" then
        if g.kind == "sheet" then self:_send(g.hit.p, ges) end
        return true
    end
    if g.kind == "sheet" then
        self:_send(g.hit.p, ges)
        if name ~= "pan" and name ~= "hold" and name ~= "hold_pan" then self.hand = nil end
        return true
    end
    if name == "pan" or name == "hold_pan" then
        if ges.from_mousewheel or ges.mousewheel_direction then return true end
        if not g.moved then self:_step() g.moved = true end
        self:_move(g, ges.pos.x - ox, ges.pos.y - oy)
        return true
    end
    if END[name] then
        self.hand, self.moving = nil, nil
        if name ~= "hold_release" or g.moved then
            local to = ges.end_pos or ges.pos
            if name == "swipe" or name == "multiswipe" then -- the last bit of the way; a quick one has no steps between
                if not g.moved then self:_step() end
                if to then self:_move(g, to.x - ox, to.y - oy) end
                self.moving = nil
            end
            if self.carried then self:_drop(self.carried) else self:_changed() end
        end
        return true
    end
    self.hand = nil
    local x, y = ges.pos.x - ox, ges.pos.y - oy
    if name == "tap" then return self:_tap(g, x, y)
    elseif name == "hold" then
        self.hand = g
        return self:_hold(g, x, y)
    end
    return true
end

function Wall:_send(p, ges)
    if not self.live[p.id] then -- it slept: this touch wakes it, the next ones are for the program
        if ges.ges ~= "touch" then
            self.last = p.kind and self.last or p.id
            self:_wake(p)
        end
        return
    end
    self:_rest()
    local s = self.live[p.id]
    if not s or s.ended then return end
    if self.last ~= p.id and not p.kind then self.last = p.id self:_dirty() end -- the keys work on the last program, not on themselves
    s:send(Event:new("Gesture", self:_into(p, ges)))
end

function Wall:_tap(g, x, y)
    local hit = g.hit
    if g.kind == "round" then
        self:_step()
        self:_go(x / (self.W - 4 * Style.q(1)) * self.wall.S, self.t)
        self:_save()
    elseif g.kind == "wheel" then
        self:_step()
        self:_go(self.s, self.t + (y - self.H < Style.q(1) and -1 or 1) * self.wall.ch)
        self:_save()
    elseif g.kind == "back" then self:back()
    elseif hit.pinned then
        local o = self.pins[hit.pinned]
        self:_tapItem(o.app and self.items[self.of[o.app]] or { extra = o.extra })
    elseif hit.item then self:_tapItem(hit.item)
    elseif hit.bar and self:_large(hit, x, y) then
        local w = size(hit.p) * (hit.p.pin and hit.p.pin.k or 1)
        local cell = Style.q(1) * (hit.p.pin and hit.p.pin.k or 1)
        if (1 - hit.bar) * w < cell then self:close(hit.p)
        elseif (1 - hit.bar) * w < 2 * cell then self:pin(hit.p)
        else self:_menuSheet(hit.p) end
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
    items[#items + 1] = { text = _("Larger"), callback = function() self:zoom(p, 1.25) self:ahead(p) end }
    items[#items + 1] = { text = _("Smaller"), callback = function() self:zoom(p, 0.8) self:ahead(p) end }
    if p.zoom ~= 1 then items[#items + 1] = { text = _("Its own size"), callback = function() self:zoom(p) self:ahead(p) end } end
    menu(p.app and self.of[p.app] and self.items[self.of[p.app]].name or p.name, items)
end

--- The keys or the touchpad as a sheet right below another one.
function Wall:attach(p, kind)
    self:_step()
    local q = Style.q(1)
    local _w, h = size(p)
    local WallKeys = require("apps/kos/wallkeys")
    local o = WallKeys.layout(kind, p.w)
    for _i, old in ipairs(self.sheets) do if old.kind == kind and old.attach == p.id then return self:ahead(old) end end
    local below = h / 2 + (o.h + q) / 2
    for _i, old in ipairs(self.sheets) do if old.attach == p.id then below = below + select(2, size(old)) end end
    o.attach = p.id
    local new = self:_new(o, p.col, p.t + below)
    new.t = p.t + floor(below + (select(2, size(new)) - o.h - q) / 2) -- exactly below it, as high as it has become
    self.last = p.id
    self:_changed()
    local at = self.by[p.id]
    if at then self:_go(at.s, at.t + below / 2) end
    self:_save()
    return new
end

function Wall:add(kind, what, name)
    self:_step()
    self.extras[#self.extras + 1] = { kind = kind, what = what, name = name }
    self:_items()
    self:_changed()
end

function Wall:_hold(g, x, y)
    local hit = g.hit
    if g.kind == "carry" or g.kind == "round" or g.kind == "wheel" then return true end -- it may be dragged on
    if g.kind == "back" then
        self:_step()
        self.last = nil
        self:_go(self.wall.cw, 0)
        return true
    end
    if hit.pinned then
        self:_step()
        table.remove(self.pins, hit.pinned)
        self.hand = nil
        self:_changed()
        return true
    end
    self.hand = nil
    local it = hit.item
    if it then
        local items = { { text = _("Pin it here"), callback = function()
            self:_step()
            self.pins[#self.pins + 1] = { app = it.app and it.app.id, extra = it.extra, x = floor(x), y = floor(min(self.H - Style.q(1), y)), size = floor(Style.q(1) * 1.1) }
            self:_changed()
        end } }
        if it.app then
            if fits(it.app) then items[#items + 1] = { text = _("One more sheet"), callback = function() self:show(it.app.id, true) end } end
            items[#items + 1] = { text = _("Open in a window"), callback = function() require("apps/kos/appregistry"):launch(it.app) end }
        else
            items[#items + 1] = { text = _("Remove"), callback = function()
                for i, e in ipairs(self.extras) do if e == it.extra then table.remove(self.extras, i) break end end
                self:_items()
                self:_changed()
            end }
        end
        menu(it.name, items)
        return true
    end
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
        local g_, t = self.wall:segment(self.s + ds), self.t + dt
        table.insert(items, 1, { text = _("Widget"), callback = function() WallWidget.choose(function(o)
            if self.gone then return end
            self:_step()
            local q = Style.q(1)
            o.w, o.h = min(math.ceil(o.w / q), floor(0.78 * self.W / q)) * q, min(math.ceil(o.h / q), floor(0.72 * self.H / q)) * q
            self:ahead(self:_new(o, g_.col or g_.after, t))
        end) end })
    end
    if self.lens then items[#items + 1] = { text = _("Take the lens away"), callback = function() self:_step() self.lens = nil self:_changed() end } end
    items[#items + 1] = { text = Wall.sandboxes() and _("New sheets without a sandbox") or _("New sheets as sandboxes"),
        callback = function() G_reader_settings:saveSetting("kos_wall_own", not Wall.sandboxes()) end }
    menu(_("On the table"), items)
    return true
end

function Wall:handleEvent(event)
    local name = event.handler
    if name == "onGesture" then return self:_gesture(event.args[1]) end
    if name == "onKeyPress" or name == "onKeyRepeat" or name == "onTextInput" then
        local k = event.args[1]
        if name == "onKeyPress" and k.match and k:match({ Device.input.group.Back }) then return self:back() end
        local s = self:target()
        if s then s:send(event) return true end
    end
    return false
end

---------------------------------------------------------------- the window

function Wall:leave()
    if self.gone then return end
    self:_save()
    self.gone = true
    if self.resting then UIManager:unschedule(self.resting) end
    for _i, p in ipairs(self.sheets) do self:_write(p) end
    for _i, p in ipairs(self.sheets) do self:_forget(p) end
    for _id, s in pairs(self.live) do if not s.ended then s:finish() end end
    for _i, p in ipairs(self.sheets) do if p.kind == "widget" then require("apps/kos/wallwidget").close(p) end end
    self.live = {}
    self:_free()
    if Wall.current == self then Wall.current = nil end
end

function Wall.open()
    if Wall.current and not Wall.current.gone then
        require("apps/kos/windows").raise(Wall.current.window.moved_to or Wall.current.window)
        return Wall.current
    end
    local wall, window
    window = require("apps/kos/appwindow"):open{
        title = _("Endless table"),
        edge = true,
        build = function(win, w, h)
            if wall then -- another size: the same table
                wall.dimen.w, wall.dimen.h = w, h
                wall:_free()
                wall:_lay()
                wall.stale = true
            else wall = Wall:new{ width = w, height = h, window = win } end
            return wall
        end,
        confirm_close = function(_win, close)
            for _id, s in pairs(wall and wall.live or {}) do if not s.ended and s:unsaved() then return end end
            close()
        end,
        on_close = function() if wall then wall:leave() end end,
    }
    if wall and not wall.window then wall.window = window end
    return wall
end

return Wall
