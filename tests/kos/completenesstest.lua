-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/completeness.lua: every program on its list has a plugin in this repository, and the check itself with a
-- pretended screen.  luajit tests/kos/completenesstest.lua [write]   (write makes the .output of the function again)
package.path = "frontend/?.lua;" .. package.path
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

---------------------------------------------------------------- a pretended UniOS
local stack, windows, queue, disk = {}, { list = {} }, {}, {}
local UIManager = { _window_stack = stack, _dirty = {} }
function UIManager:show(w) stack[#stack + 1] = { widget = w } end
function UIManager:close(w) for i = #stack, 1, -1 do if stack[i].widget == w then table.remove(stack, i) end end if w.bad_close then error("close") end end
function UIManager:nextTick(f) queue[#queue + 1] = f end
function UIManager:scheduleIn(_, f) self:_repaint() queue[#queue + 1] = f end
function UIManager:setDirty() end
function UIManager:_repaint() for _, w in ipairs(stack) do if w.widget.bad_paint then error("no such font") end end end
function windows.remove(w) for i = #windows.list, 1, -1 do if windows.list[i] == w then table.remove(windows.list, i) end end end
local apps, loaded, died
local AppRegistry = {}
function AppRegistry:getApps() return apps end
function AppRegistry:launch(app, o)
    assert(o.check and o.force)
    if app.does == "error" then return nil, "attempt to index a nil value" end
    if app.does == "dies" then died = true error("UniOS ends") end
    if app.does == "nothing" then return true end
    local w = { bad_paint = app.does == "bad paint", bad_close = app.does == "bad close", kos_app = app }
    function w:close() windows.remove(w) UIManager:close(w) end
    UIManager:show(w)
    if app.does == "window" then windows.list[#windows.list + 1] = w end
    return true
end
package.loaded["ui/uimanager"], package.loaded["apps/kos/windows"], package.loaded["apps/kos/appregistry"] = UIManager, windows, AppRegistry
package.loaded["datastorage"] = { getSettingsDir = function() return "/tmp/completenesstest" end }
package.loaded["gettext"] = setmetatable({}, { __call = function(_, s) return s end })
package.loaded["pluginloader"] = setmetatable({}, { __index = function() return loaded end })
os.execute("mkdir -p /tmp/completenesstest")
local M = require("apps/kos/completeness")

local function run()
    local out
    M.run(function(r) out = r end)
    while queue[1] do table.remove(queue, 1)() end
    return out
end

--- case: "id does, id does | part, part"; a program is looked up only when its id starts with "only".
local function case(line)
    local programs, parts, there = line:match("^(.-)|(.-)|(.-)$")
    apps, loaded, died, M.PROGRAMS, M.PARTS = {}, {}, nil, {}, {}
    for id, does in programs:gmatch("(%w+) ([%w ]+)") do
        M.PROGRAMS[#M.PROGRAMS + 1] = { id, id:match("^only") and "opening it would switch something" or nil }
        if does ~= "missing" then apps[#apps + 1] = { id = id, title = id:upper(), does = does } end
    end
    for id in parts:gmatch("%w+") do M.PARTS[#M.PARTS + 1] = id end
    for id in there:gmatch("%w+") do loaded[id] = {} end
    os.remove("/tmp/completenesstest/completeness.tsv")
    local out
    local ok = pcall(function() out = run() end)
    if not ok then -- UniOS ended; it starts again and goes on
        check(died, line)
        for i = #queue, 1, -1 do queue[i] = nil end
        M.running = nil
        for _, a in ipairs(apps) do if a.does == "dies" then a.does = "nothing" end end
        out = run()
    end
    check(#stack == 0 and #windows.list == 0, "nothing stays open: " .. line)
    local text = {}
    for i, r in ipairs(out) do text[i] = r.id .. " " .. r.state .. (r.detail ~= "" and " (" .. r.detail:gsub("^[^:]*:%d+: ", "") .. ")" or "") end
    return table.concat(text, ", ")
end

local programs, parts = M.PROGRAMS, M.PARTS
local dir = "functions/completeness.function/completeness"
local out = {}
for line in io.lines(dir .. ".input") do out[#out + 1] = case(line) end
local text = table.concat(out, "\n") .. "\n"
if arg[1] == "write" then local f = assert(io.open(dir .. ".output", "w")) f:write(text) f:close() end
local f = assert(io.open(dir .. ".output")) local want = f:read("*a") f:close()
check(text == want, "the cases of the function:\n" .. text)

---------------------------------------------------------------- a window that was open stays, and is not opened again
apps, loaded = { { id = "a", title = "A", does = "window" } }, {}
M.PROGRAMS, M.PARTS = { { "a" } }, {}
os.remove("/tmp/completenesstest/completeness.tsv")
local mine = { kos_app = apps[1] }
UIManager:show(mine) windows.list[1] = mine
check(run()[1].detail == "it was open already" and #stack == 1 and windows.list[1] == mine, "an open window stays")
check(select(1, M.count(M.results(), 1)) == 1, "the result is on disk")

---------------------------------------------------------------- the real list
local function exists(p) local h = io.open(p) if h then h:close() return true end end
local registry = assert(io.open("frontend/apps/kos/appregistry.lua")):read("*a")
local listed = {}
for _, p in ipairs(programs) do
    check(not listed[p[1]], "twice on the list: " .. p[1])
    listed[p[1]] = true
    check(exists("plugins/" .. p[1] .. ".koplugin/main.lua") or registry:find('id = "' .. p[1] .. '"', 1, true), "not in this repository: " .. p[1])
end
for _, id in ipairs(parts) do listed[id] = true check(exists("plugins/" .. id .. ".koplugin/main.lua"), "not in this repository: " .. id) end
-- The other way round: a new program must be put on the list.
for meta in io.popen("grep -l 'app *= *{' plugins/*/_meta.lua"):lines() do
    local id = meta:match("plugins/(.-)%.koplugin")
    check(listed[id], id .. " is a program of UniOS and not on the list in apps/kos/completeness.lua")
end
print(n .. " checks, " .. failed .. " failures")
os.exit(failed == 0 and 0 or 1)
