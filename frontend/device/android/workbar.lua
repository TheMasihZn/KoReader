-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The bar that shows how long UniOS will be busy, while it is busy (masih, 2027-01-01: "show us a progress bar, so that we know when the
program will be ready"). It stands in the line for everything that comes and goes, above the taskbar (apps/kos/statusline.lua).

While UniOS computes, UniOS can't paint; the thread of touchguard.lua does it. Here, in time, the pieces are painted for it.
How long something takes is known from the last time it took long (settings/longwork.tsv). Who knows it better says so:
apps/kos/work.lua calls Guard.progress(0 to 1).
]]
local ffi = require("ffi")
local Workbar = {}
local known, guard, last = {}, nil, nil

--- From the lines of longwork.tsv: how long each piece of work took the last time, in ms. Pure.
function Workbar.read(text)
    local out = {}
    for what, seconds in ("\n" .. text):gmatch("\n[^\t\n]*\t[^\t\n]*\t[^\t\n]*\t[^\t\n]*\t([^\n]-) ([%d%.]+)%f[\n%z]") do out[what] = tonumber(seconds) * 1000 end
    return out
end

function Workbar.took(what, ms) known[what] = ms end

local function begins(what)
    local ms = 0
    if next(known) then
        if type(what) == "function" then
            local d = debug.getinfo(what, "S")
            what = d.short_src .. ":" .. d.linedefined
        end
        ms = known[what] or 0
    end
    guard.expect(ms)
end

local function paint(w, h, ground)
    local BB, Style, _ = require("ffi/blitbuffer"), require("apps/kos/winstyle"), require("gettext")
    local c, size = Style.palette(Style.dark()), 12
    local texts, px, pw, stride = {}, {}, {}, 0
    for i = 0, 9 do texts[i + 1] = tostring(i) end
    texts[11], texts[12], texts[13] = "  " .. _("Working") .. "  ", " s", " / "
    local probe = Style.painter(BB.new(1, 1, BB.TYPE_BBRGB32), 0, 0)
    for i, t in ipairs(texts) do
        px[i], pw[i] = stride, math.min(w, probe:measure(t, { size = size }))
        stride = stride + pw[i]
    end
    px[14], pw[14] = stride, 2
    stride = stride + 2
    probe.bb:free()
    local bb = BB.new(stride, h, BB.TYPE_BBRGB32)
    local p = Style.painter(bb, 0, 0)
    bb:fill(ground) -- what the line has now: with a sky behind it, no colour of the palette is the right one
    for i, t in ipairs(texts) do p:text(t, px[i], 0, nil, c.text, { size = size, middle = h - math.floor(h / 8) }) end
    p:rect(px[14], 0, 1, h, c.stroke)
    p:rect(px[14] + 1, 0, 1, h, c.accent)
    if require("device").screen.bb:getInverse() == 1 then bb:invertRect(0, 0, stride, h) end -- what the window shows at night
    return bb, { w = w, h = h, stride = tonumber(bb.stride) / 4, pieces = bb.data, px = px, pw = pw }
end

-- Before each wait for the user; paints again only when the place, the size or the colours have changed.
local function place()
    local manager = package.loaded["ui/uimanager"]
    if type(manager) == "table" then manager.begins = begins end -- not in install: the UI can't be loaded while the device still is
    local screen = require("device").screen
    local Style, StatusLine = package.loaded["apps/kos/winstyle"], package.loaded["apps/kos/statusline"]
    if not Style or not StatusLine or not screen.bb then return end
    local Taskbar = package.loaded["apps/kos/wintaskbar"]
    local d = Taskbar and Taskbar.current and Taskbar.current.dimen
    if not d or screen.bb:getRotation() ~= 0 then return end
    local view = screen.viewport or { x = 0, y = 0 }
    local h = StatusLine.place(d.w, StatusLine.height(), d.w > d.h * 8).h
    local key = table.concat({ d.x + view.x, d.y + view.y, d.w, h, tostring(Style.dark()), screen.bb:getInverse() }, " ")
    if key == last then return end
    last = key
    local bb, t = paint(d.w, h, screen.bb:getPixel(d.x, d.y))
    t.x, t.y = d.x + view.x, d.y + view.y
    guard.bar(t)
    bb:free()
end

function Workbar.install(Guard, path)
    guard = Guard
    local f = io.open(path, "rb")
    if f then
        local size = f:seek("end")
        f:seek("set", math.max(0, size - 20000)) -- the newest lines are enough
        known = Workbar.read(f:read("*a") or "")
        f:close()
    end
    Guard.before = place
end

return Workbar
