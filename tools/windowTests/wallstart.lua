-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What the endless table does before it can be touched (functions/endlessWall.function): time by function, its own without what it calls.
local UIManager = require("ui/uimanager")
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local clock, t0 = os.clock, os.clock()
local own, calls, depth = {}, {}, {}
local function wrap(t, name, label)
    local real = t[name]
    if type(real) ~= "function" then return log("no", label) end
    t[name] = function(...)
        local began = clock()
        depth[#depth + 1] = 0
        local function done(...)
            local all = clock() - began
            local inner = table.remove(depth)
            own[label] = (own[label] or 0) + all - inner
            calls[label] = (calls[label] or 0) + 1
            if #depth > 0 then depth[#depth] = depth[#depth] + all end
            return ...
        end
        return done(real(...))
    end
end
local function report(what)
    local ids, sum = {}, 0
    for id, s in pairs(own) do ids[#ids + 1] = id sum = sum + s end
    table.sort(ids, function(a, b) return own[a] > own[b] end)
    log(("%s: %.3f s in all"):format(what, sum))
    for i = 1, math.min(16, #ids) do log(("   %-28s %.3f s  %d x"):format(ids[i], own[ids[i]], calls[ids[i]])) end
    own, calls = {}, {}
end
if os.getenv("NOJIT") then jit.off() jit.flush() end
local Wall = require("apps/kos/wall")
log(("the code is read: %.3f s"):format(clock() - t0))
for name, f in pairs(Wall) do if type(f) == "function" and name ~= "new" and name ~= "extend" then wrap(Wall, name, name) end end
for _i, m in ipairs{ { "apps/kos/ui/wallmap", "M" }, { "apps/kos/wallpages", "P" }, { "apps/kos/programgrid", "G" }, { "apps/kos/wallcontrol", "C" }, { "apps/kos/focusring", "F" }, { "apps/kos/deviceuse", "D" }, { "apps/kos/wallring", "R" }, { "apps/kos/ui/ball", "B" } } do
    local ok, t = pcall(require, m[1])
    if ok and type(t) == "table" then for name, f in pairs(t) do if type(f) == "function" then wrap(t, name, m[2] .. "." .. name) end end end
end
if os.getenv("WHY") then -- who asks for a painting
    for _i, name in ipairs{ "_dirty", "_paint" } do local real = Wall[name] Wall[name] = function(w, ...)
        local o = {} for l = 3, 9 do local i = debug.getinfo(l, "Sl") if i and not i.short_src:match("wallstart") then o[#o + 1] = i.short_src:match("[^/]*$") .. ":" .. i.currentline end end
        log(("%.2f"):format(clock()), name, table.concat(o, " "))
        return real(w, ...)
    end end
end
wrap(UIManager, "forceRePaint", "UIManager:forceRePaint")
local wait = function() end
local n, wall, paintings = 0, nil, 0
local _paint = Wall._paint
Wall._paint = function(...) paintings = paintings + 1 return _paint(...) end
local failed = 0
local function asleep() -- no program runs before somebody touches it: a sandbox takes 25 MB and seconds
    local live, sheets = 0, 0
    for _id in pairs(wall.live) do live = live + 1 end
    for _i, p in ipairs(wall.sheets) do sheets = sheets + 1 end
    log("sheets", sheets, "running", live, "paintings", paintings)
    if sheets < 3 or live > 0 then failed = failed + 1 log("FAIL a program was started without a touch") end
    if paintings ~= 1 then failed = failed + 1 log("FAIL painted more than once at the start") end
end
local steps = {
    function() local a = clock() wall = Wall.home() log(("home: %.3f s"):format(clock() - a)) report("made") end,
    function() report("first picture and after") end, wait,
    function() report("a second later") wall:show("settings", true) wall:show("dice", true) wall:show("calendar", true) wall:_gather() wall:_changed() end, wait, wait,
    function() wall:leave() UIManager:close(wall.window) Wall.current = nil end, wait,
    function() own, calls, paintings = {}, {}, 0 local a = clock() wall = Wall.home() log(("home with three sheets: %.3f s"):format(clock() - a)) report("made") end,
    function() report("first picture and after") end, wait, function() report("a second later") asleep() end,
}
local function step()
    n = n + 1
    if not steps[n] then log("2 checks, " .. failed .. " failed") UIManager:quit(failed) return end
    local ok, err = xpcall(steps[n], debug.traceback)
    if not ok then log("FAIL", tostring(err)) UIManager:quit(1) return end
    UIManager:scheduleIn(1, step)
end
step()
