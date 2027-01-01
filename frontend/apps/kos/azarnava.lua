-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Azar-Nava (`apps/kos/azarnava.lua`): the assistant's face. A fuse winds from the edges of its window in to a core
dot; a spark burns along it toward the core, and when it gets there the core flashes and a new fuse is laid.

    idle        the spark creeps (one fuse a minute)
    listening   it burns faster and the core pulses
    speaking    it races, with a few sparks flying off it

Minimal pixels: the fuse is a dotted line of small squares, the core one dot, in the theme's text colour (night mode
inverts it like everything else). On e-ink it redraws once a second; on colour screens ten times a second, and only
while the face is on screen.

    local AzarNava = require("apps/kos/azarnava")
    AzarNava.setState("listening")
    AzarNava.speakingFor(3.5)     -- speaking now, back to idle after 3.5 s (Speech.say does this)
    UIManager:show(AzarNava:new{ width = w, height = h })   -- or as a pane: AzarNava.paneParams()

`AzarNava.frame(w, h, t, state)` is pure (tools/corridor/azarnava_test.lua).
]]

local AzarNava = {
    state = "idle",
    SPEED = { idle = 1 / 60, listening = 1 / 8, speaking = 1 / 3 }, -- fuses per second
    listeners = {},
}

local STATES = { idle = true, listening = true, speaking = true }

local function now()
    local ok, time = pcall(require, "ui/time")
    if ok and time and time.now and time.to_s then return time.to_s(time.now()) end
    return os.clock()
end

function AzarNava.setState(s)
    if not STATES[s] then return end
    AzarNava.state = s
    AzarNava.until_t = nil
    for w in pairs(AzarNava.listeners) do pcall(w.onStateChanged, w) end
end

--- Speaking now; back to idle after `seconds` (unless something else changed the state meanwhile).
function AzarNava.speakingFor(seconds)
    AzarNava.setState("speaking")
    local stamp = {}
    AzarNava.until_t = stamp
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and UIManager and UIManager.scheduleIn then
        UIManager:scheduleIn(math.max(0.5, seconds or 1), function()
            if AzarNava.until_t == stamp then AzarNava.setState("idle") end
        end)
    end
end

-- Geometry (pure) ----------------------------------------------------------------------------------

--- The fuse: a square spiral from the window's edges in to the core, as evenly spaced points (edge first).
function AzarNava.fuse(w, h, cell)
    cell = cell or math.max(2, math.floor(math.min(w, h) / 64))
    local cx, cy = w / 2, h / 2
    local gap = cell * 3
    local core_r = math.max(cell * 2, math.min(w, h) / 24)
    -- corners of the spiral, outermost first
    local hx, hy = w / 2 - cell * 2, h / 2 - cell * 2
    local corners = { { cx - hx, cy - hy } }
    while hx > core_r + gap and hy > core_r + gap do
        corners[#corners + 1] = { cx + hx, cy - hy }
        corners[#corners + 1] = { cx + hx, cy + hy }
        corners[#corners + 1] = { cx - hx, cy + hy }
        hx, hy = hx - gap, hy - gap
        corners[#corners + 1] = { cx - hx - gap, cy - hy } -- up the left side, stopping one gap short
        corners[#corners + 1] = { cx - hx, cy - hy }
    end
    corners[#corners + 1] = { cx, cy }
    -- resample every `cell` pixels
    local pts = {}
    local carry = 0
    for i = 1, #corners - 1 do
        local a, b = corners[i], corners[i + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local len = math.sqrt(dx * dx + dy * dy)
        local d = carry
        while d < len do
            pts[#pts + 1] = { x = math.floor(a[1] + dx * d / len + 0.5), y = math.floor(a[2] + dy * d / len + 0.5) }
            d = d + cell * 2
        end
        carry = d - len
    end
    return pts, { x = math.floor(cx + 0.5), y = math.floor(cy + 0.5), r = math.floor(core_r + 0.5) }, cell
end

--- What to draw at time `t` (seconds): { unburnt = {points}, spark = point|nil, flying = {points}, core = {x,y,r},
-- core_lit = bool, progress = 0..1 }. Points before the spark are burnt and not drawn.
function AzarNava.frame(w, h, t, state)
    state = STATES[state] and state or "idle"
    local pts, core, cell = AzarNava.fuse(w, h)
    local progress = (t * AzarNava.SPEED[state]) % 1
    local n = #pts
    local at = math.min(n, math.floor(progress * n) + 1)
    local unburnt = {}
    for i = at + 1, n do unburnt[#unburnt + 1] = pts[i] end
    local spark = pts[at]
    local flying = {}
    if state == "speaking" and spark then
        for k = 1, 3 do
            local a = t * 7 + k * 2.1
            flying[#flying + 1] = { x = math.floor(spark.x + math.cos(a) * cell * (2 + k)),
                                    y = math.floor(spark.y + math.sin(a) * cell * (2 + k)) }
        end
    end
    local core_lit = progress > 0.97 or (state == "listening" and math.floor(t * 2) % 2 == 0)
    return { unburnt = unburnt, spark = spark, flying = flying, core = core, core_lit = core_lit,
             progress = progress, cell = cell }
end

-- Widget ---------------------------------------------------------------------------------------------

local ok_ui = pcall(require, "ffi/blitbuffer") and pcall(require, "ui/widget/widget")
if ok_ui then
    local Widget = require("ui/widget/widget")
    local Blitbuffer = require("ffi/blitbuffer")
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local Device = require("device")

    local Face = Widget:extend{ width = 300, height = 300 }

    function Face:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
        self.t0 = now()
        self.eink = Device.hasEinkScreen and Device:hasEinkScreen() or false
        AzarNava.listeners[self] = true
        self._tick = function()
            if not self.alive then return end
            local Seen = require("apps/kos/ui/seen")
            if self.show_parent and not Seen.now(self.show_parent) then return Seen.wait(self.show_parent, self._tick) end
            UIManager:setDirty(self, function() return "fast", self.dimen end)
            UIManager:scheduleIn(self.eink and 1 or 0.1, self._tick)
        end
        self.alive = true
        UIManager:scheduleIn(0.1, self._tick)
    end

    function Face:onStateChanged()
        UIManager:setDirty(self, function() return "fast", self.dimen end)
    end

    function Face:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local f = AzarNava.frame(self.width, self.height, now() - self.t0, AzarNava.state)
        local c = f.cell
        local dim = Blitbuffer.Color8(0x99)
        local ink = Blitbuffer.COLOR_BLACK
        for _, p in ipairs(f.unburnt) do bb:paintRect(x + p.x, y + p.y, c, c, dim) end
        if f.spark then bb:paintRect(x + f.spark.x - c, y + f.spark.y - c, c * 3, c * 3, ink) end
        for _, p in ipairs(f.flying) do bb:paintRect(x + p.x, y + p.y, c, c, ink) end
        local r = f.core.r * (f.core_lit and 1.4 or 1)
        require("apps/kos/winstyle").circle(bb, x + f.core.x, y + f.core.y, math.floor(r + 0.5), ink)
    end

    function Face:onCloseWidget()
        self.alive = false
        AzarNava.listeners[self] = nil
        UIManager:unschedule(self._tick)
        require("apps/kos/ui/seen").forget(self._tick)
    end

    AzarNava.Face = Face

    --- A face of this size (also what `AzarNava:new{}` gives).
    function AzarNava:new(o) return Face:new(o) end

    --- Window/pane parameters (AppWindow:open / Workspace:addPane) for the assistant panel.
    function AzarNava.paneParams()
        return {
            title = "Azar-Nava",
            build = function(window, width, height) return Face:new{ show_parent = window, width = width, height = height } end,
        }
    end
end

return AzarNava
