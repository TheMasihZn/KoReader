-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A window that paints itself anew leaves what lies below alone, and looks as after painting everything (apps/kos/workspace.lua).
dofile(DIR .. "/pre.lua")
require("apps/kos/scaling").install(require("device"))
local UIManager, Screen = require("ui/uimanager"), require("device").screen
local Registry, Windows = require("apps/kos/appregistry"), require("apps/kos/windows")
local ffi = require("ffi")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function pixels() return ffi.string(Screen.bb.data, tonumber(Screen.bb.stride) * Screen.bb.h) end
local function places(a, b) -- how many bytes differ, and where first
    local pa, pb, d, first = ffi.cast("uint8_t *", a), ffi.cast("uint8_t *", b), 0, nil
    for i = 0, #a - 1 do if pa[i] ~= pb[i] then d = d + 1 first = first or i end end
    local stride = tonumber(Screen.bb.stride)
    return d, first and ("%d,%d"):format(first % stride / 4, first / stride) or ""
end
local function top(id) for _i, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id then return w.moved_to or w end end end
for _i, id in ipairs{ "dice", "corridor", "bodies" } do Registry:launch(Registry.app(id), { split = { place = "float" } }) end
UIManager:scheduleIn(3, function()
    local home = 0
    local below = UIManager._window_stack[1].widget -- what lies below all windows
    local paint = below.paintTo
    below.paintTo = function(...) home = home + 1 return paint(...) end
    for _i, w in ipairs(Windows.list) do
        w = w.moved_to or w
        check(w.workspace and not w.workspace.covers_fullscreen, "a window over Home")
        UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        check(home > 0, "what lies below was painted once")
        local before, b = home, pixels()
        for _j = 1, 3 do UIManager:setDirty(w, "ui") UIManager:forceRePaint() end
        local d, where = places(b, pixels())
        check(home == before and d == 0, ("%s: Home painted %d times, %d bytes differ from %s"):format(Windows.displayTitle(w), home - before, d, where))
        w:refresh() UIManager:forceRePaint() -- built anew, as Tasks does by itself
        check(home == before, ("%s: Home painted %d times when it was built anew"):format(Windows.displayTitle(w), home - before))
    end
    Screen:shot(OUT .. "/" .. TAG .. ".png")
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
