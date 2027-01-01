-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The longest gaps between two looks at the user's touches, in every program and on the endless table. SLOW=1: without the compiler, as
-- inside sandboxes on Android. WHO=1: names the functions of each long gap. Android ends a program after 5 to 10 s.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Windows, Registry = require("apps/kos/windows"), require("apps/kos/appregistry")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_win_controls", "bottom")
Device.hasKeys = function() return true end
local time = require("ui/time")
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
if os.getenv("SLOW") then jit.off() jit.flush() end
-- On Android pictures are copied by C at night too; here only by day.
if Device.screen.night_mode then Device.screen:toggleNightMode() end
local LIMIT = tonumber(os.getenv("GAP") or 500) -- ms
local what, last, seen, n, failed = "start", time.now(), {}, 0, 0
if os.getenv("WHO") then
    jit.off() jit.flush()
    debug.sethook(function()
        local leaf, line = debug.getinfo(2, "Sl"), {}
        if not leaf then return end
        for level = 2, 40 do
            local i = debug.getinfo(level, "Sln")
            if not i then break end
            if i.what ~= "C" then line[#line + 1] = i.short_src:match("[^/]*$") .. ":" .. (i.currentline or 0) end
        end
        for i, l in ipairs(line) do if i <= 14 then seen[l] = (seen[l] or 0) + 1 end end
        seen[1] = (seen[1] or 0) + 1
    end, "", 20000)
end
local backend = Device.input.input
local wait = backend.waitForEvent
local worst = {}
backend.waitForEvent = function(...)
    local gap = time.to_ms(time.now() - last)
    if gap > (worst[what] or 0) then worst[what] = gap end
    if gap > LIMIT then
        log("GAP", ("%d ms"):format(gap), what)
        local list = {}
        for l, c in pairs(seen) do if l ~= 1 then list[#list + 1] = { l, c } end end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for i = 1, math.min(16, #list) do log("   ", ("%3d %%"):format(list[i][2] * 100 / seen[1]), list[i][1]) end
    end
    seen = {}
    local a, b, c = wait(...)
    last = time.now()
    return a, b, c
end
local steps = {}
local function step(name, fn) steps[#steps + 1] = { name, fn } end
local only = os.getenv("ONLY")
if not only or only == "table" then
    local wall, sheet
    step("table opens", function() Registry:launch(Registry.app("wall")) end)
    step("table at rest", function() wall = require("apps/kos/wall").current end)
    for _, id in ipairs{ "texteditor", "settings", "dice" } do
        step("new sheet " .. id, function() sheet = wall:_new({ app = id, name = id }, wall.s, wall.t) end)
        step("sheet comes " .. id, function() end)
        step("in front " .. id, function() wall.over = false wall:_changed() wall:ahead(sheet) end)
        step("overview " .. id, function() wall.over = true wall:_changed() end)
    end
    step("closes", function() wall.window = nil for _, w in ipairs{ unpack(Windows.list) } do w:close() end end)
end
if only ~= "table" then
    local part, parts = (os.getenv("PART") or "1/1"):match("(%d+)/(%d+)")
    for k, app in ipairs(Registry:getApps()) do
        if app.id ~= "wall" and (only == app.id or not only and k % parts == part - 1) then
            step("opens " .. tostring(app.id), function() Registry:launch(app, { new = true }) end)
            step("stands " .. tostring(app.id), function() end)
            step("closes " .. tostring(app.id), function() for _, w in ipairs{ unpack(Windows.list) } do pcall(w.close, w) end end)
        end
    end
end
local i = 0
local function go()
    i = i + 1
    local s = steps[i]
    if not s then
        local list = {}
        for k, v in pairs(worst) do list[#list + 1] = { k, v } if v > LIMIT then failed = failed + 1 end end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for j = 1, math.min(25, #list) do log("WORST", ("%6d ms"):format(list[j][2]), list[j][1]) end
        log(#list .. " checks, " .. failed .. " failed")
        UIManager:quit(failed == 0 and 0 or 1)
        return
    end
    what = s[1]
    local ok, err = xpcall(s[2], debug.traceback)
    if not ok then log("ERROR", s[1], tostring(err)) end
    UIManager:scheduleIn(0.4, go)
end
go()
