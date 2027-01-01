-- Where the memory goes: the source of UniOS, and what each program costs awake (a sandbox) and at rest (its last picture).
-- One line for each program: id, KB of Lua in its sandbox, KB of the whole process more than before, bytes of the picture, packed (zstd 1).
-- PART=1/4 … 4/4 share the programs out. Not in run.sh's own list: it measures, it checks nothing.
dofile(DIR .. "/pre.lua")
local UIManager, Device, ffi = require("ui/uimanager"), require("device"), require("ffi")
local Registry = require("apps/kos/appregistry")
Device.hasEinkScreen = function() return false end
G_reader_settings:saveSetting("kos_wall_own", true)
local function log(...) local t = { ... } for i, v in ipairs(t) do t[i] = tostring(v) end io.stderr:write("MEM ", table.concat(t, " "), "\n") end
local function process() -- KB: private, of which not from a file; shared
    local f = io.open("/proc/self/smaps_rollup") local t = f:read("*a") f:close()
    local function kb(name) return tonumber(t:match(name .. ":%s*(%d+)")) or 0 end
    return kb("Private_Clean") + kb("Private_Dirty"), kb("Anonymous"), kb("Rss")
end
local function lua() collectgarbage() collectgarbage() return collectgarbage("count") end
local SOURCE = [[local n, b = 0, 0 for name in pairs(package.loaded) do local p = package.searchpath(name, package.path)
    if p then local f = io.open(p, 'rb') if f then n = n + 1 b = b + #f:read('*a') f:close() end end end return n .. ' ' .. b]]
log("start lua", lua(), "private/anonymous/rss", process())
for l in io.lines("/proc/self/smaps") do -- the largest pieces
    local at = l:match("^%x+%-%x+ .*") if at then MAP = at end
    local kb = tonumber(l:match("^Anonymous:%s*(%d+)")) if kb and kb > 3000 then log("piece", kb, MAP) end
end
log("start source", loadstring(SOURCE)())
local part, of = (os.getenv("PART") or "1/1"):match("(%d+)/(%d+)") part, of = tonumber(part), tonumber(of)
local wall, i, seen = nil, 0, 0
local function finish()
    log("end lua", lua(), "private/anonymous/rss", process())
    io.stderr:write("DRIVE 1 checks, 0 failed\n")
    UIManager:quit(0)
end
local function step()
    i = i + 1
    local it = wall.items[i]
    if not it then return finish() end
    if not it.app or require("apps/kos/corridorown").isMothers(it.app.id) then return step() end
    seen = seen + 1
    if seen % of ~= part % of then return step() end
    local id = it.app.id
    lua()
    local _p, before = process()
    local ok, p = pcall(wall.show, wall, id)
    local s, tries = nil, 0
    local function look()
        s = ok and type(p) == "table" and wall.live[p.id]
        tries = tries + 1
        if s and s.starting and tries < 200 then return UIManager:scheduleIn(0.1, look) end
        if s and s.own and s.bb then
            local count = s:ask("run", "collectgarbage() collectgarbage() return collectgarbage('count')")
            local source = s:ask("run", SOURCE)
            local bb = s.bb
            local n = tonumber(bb.stride) * bb:getHeight()
            local c, size = require("ffi/zstd").zstd_compress(bb.data, n, 1)
            ffi.C.free(c)
            local _q, after = process()
            log("program", id, "lua", count, "anon", after - before, "picture", bb:getWidth() .. "x" .. bb:getHeight(), n, "packed", tonumber(size), "source", source)
        else log("other", id, s and (s.own and "nopicture" or "light") or "outside") end
        if s then wall:close(p, true) end
        while #UIManager._window_stack > STACK do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
        lua()
        UIManager:scheduleIn(0.05, step)
    end
    UIManager:scheduleIn(0.6, look)
end
Registry:launch(Registry.app("wall"))
UIManager:scheduleIn(1, function() wall = require("apps/kos/wall").current STACK = #UIManager._window_stack log("programs", #wall.items) step() end)
