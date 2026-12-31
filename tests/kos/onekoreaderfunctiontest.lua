-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Runs the examples of the saved functions oneKoreader and cornerAsksAlm (functions/*.function) on the real code.
From the repository root; oneKoreader works on real folders, so it needs KOReader's lfs:
    <koreader>/luajit tests/kos/onekoreaderfunctiontest.lua <koreader>/libs/libkoreader-lfs.so [--print name]
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")
local lfs = arg[1] and assert(package.loadlib(arg[1], "luaopen_lfs"))() or require("lfs")
local RUN = {}

-- oneKoreader -------------------------------------------------------------------------------------

local function swap(s, from, to)
    local a, b = s:find(from, 1, true)
    while a do
        s = s:sub(1, a - 1) .. to .. s:sub(b + 1)
        a, b = s:find(from, a + #to, true)
    end
    return s
end
local function each(v, fn)
    if type(v) == "string" then return fn(v) end
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[fn(k) or k] = each(x, fn) end
    return t
end
local function lua(v)
    if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
    local out = {}
    for k, x in pairs(v) do out[#out + 1] = "[" .. lua(k) .. "]=" .. lua(x) end
    return "{" .. table.concat(out, ",") .. "}"
end

function RUN.oneKoreader(case)
    local Unify = dofile("koreaderunify.lua")
    if case.atStart then Unify.AT_START = case.atStart end
    if case.seconds then Unify.AT_TIME = case.seconds end
    local root = os.tmpname(); os.remove(root); lfs.mkdir(root)
    local main, sources = root .. "/main", {}
    local function out(s) return type(s) == "string" and swap(swap(s, main, "$MAIN"), root .. "/", "$") or s end
    local function back(s) return type(s) == "string" and s:gsub("%$MAIN", function() return main end):gsub("%$(old%d)", root .. "/%1") or s end
    local function put(dir, files)
        lfs.mkdir(dir)
        for rel, content in pairs(files) do
            local acc = dir
            for part in rel:gmatch("([^/]+)/") do acc = acc .. "/" .. part; lfs.mkdir(acc) end
            local size = type(content) == "string" and content:match("^size:(%d+)$")
            if type(content) == "table" then content = "return " .. lua(each(content, back)) end
            local f = assert(io.open(dir .. "/" .. rel, "wb"))
            f:write(size and ("x"):rep(tonumber(size)) or content); f:close()
        end
    end
    if case.main then put(main, case.main) end
    for i, files in ipairs(case.old) do sources[i] = root .. "/old" .. i; put(sources[i], files) end
    local state
    for _ = 1, case.starts or 1 do state = Unify.run(main, sources, lfs) end
    local waiting = {}
    for i, p in ipairs(state.pending) do waiting[i] = out(p[2]) end
    if case.finish then Unify.finish(main, lfs) end
    local files = {}
    local function walk(dir, rel)
        for n in lfs.dir(dir) do if n ~= "." and n ~= ".." and rel .. n ~= Unify.MARKER then
            local p = dir .. "/" .. n
            if lfs.attributes(p, "mode") == "directory" then walk(p, rel .. n .. "/") else
                local f = io.open(p, "rb"); local s = f:read("*a"); f:close()
                local chunk = s:match("^return ") and loadstring(s)
                files[rel .. n] = chunk and each(chunk(), out) or (#s > 1000 and "size:" .. #s or s)
            end
        end end
    end
    if lfs.attributes(main, "mode") then walk(main, "") end
    os.execute('rm -rf "' .. root .. '"')
    return { files = files, waiting = waiting }
end

-- cornerAsksAlm -----------------------------------------------------------------------------------

function RUN.cornerAsksAlm(case)
    local result = "pass"
    local layer = { layer = true }
    package.loaded["apps/kos/workspace"] = { instance = layer }
    package.loaded["ui/widget/container/inputcontainer"] = { _onGesture = case.touchOff and true or nil }
    package.loaded["device"] = { screen = { getWidth = function() return case.screen[1] end, getHeight = function() return case.screen[2] end } }
    package.loaded["ui/event"] = { new = function(_, name) return name end }
    package.loaded["gettext"] = function(s) return s end
    package.loaded["ui/widget/infomessage"] = { new = function(_, o) return o end }
    package.loaded["ui/uimanager"] = { show = function(_, o) result = o.text end }
    package.loaded["apps/filemanager/filemanager"] = { instance = { handleEvent = function(_, e)
        if case.almOff then return false end
        result = e == "AlmGlance" and "answer" or e
        return true
    end } }
    _G.G_reader_settings = { nilOrTrue = function() return case.setting ~= false end }
    local E = 1 / 8
    local zones = { DTAP_ZONE_TOP_LEFT = { x = 0, y = 0, w = E, h = E }, DTAP_ZONE_TOP_RIGHT = { x = 1 - E, y = 0, w = E, h = E },
        DTAP_ZONE_BOTTOM_LEFT = { x = 0, y = 1 - E, w = E, h = E }, DTAP_ZONE_BOTTOM_RIGHT = { x = 1 - E, y = 1 - E, w = E, h = E } }
    _G.G_defaults = { readSetting = function(_, k) return zones[k] end }
    local top = case.top == "layer" and layer
        or { covers_fullscreen = case.top.full, modal = case.top.modal, name = case.top.name }
    local k = case.top.keyboard
    local function box(b) return { x = b[1], y = b[2], w = b[3], h = b[4] } end
    if k then top.is_keyboard, top.dimen = true, box(k) end
    local two = case.top.halves
    if two then top.halves_rect = { left = box(two[1]), right = box(two[2]) } end
    local taken = dofile("frontend/apps/kos/almcorner.lua").handle(
        { ges = case.gesture or "hold", pos = { x = case.pos[1], y = case.pos[2] } }, top)
    assert(taken == (result ~= "pass"), "taken and result disagree")
    return result
end

---------------------------------------------------------------------------------------------------

local function lines(name, part)
    local t = {}
    for l in assert(io.open(("functions/%s.function/%s.%s"):format(name, name, part))):lines() do t[#t + 1] = l end
    return t
end
if arg[2] == "--print" then
    for _, l in ipairs(lines(arg[3], "input")) do print(JSON.encode(RUN[arg[3]](JSON.decode(l)))) end
    return
end
local bad, n = 0, 0
for _, name in ipairs({ "oneKoreader", "cornerAsksAlm" }) do
    local want, cases = lines(name, "output"), lines(name, "input")
    assert(#want == #cases, name .. ": one answer for each example")
    for i, l in ipairs(cases) do
        n = n + 1
        local got = JSON.encode(RUN[name](JSON.decode(l)))
        if got ~= want[i] then bad = bad + 1; print(("FAIL %s, example %d: got %s"):format(name, i, got)) end
    end
end
print(("onekoreaderfunctiontest: %d examples, %d failed"):format(n, bad))
os.exit(bad == 0 and 0 or 1)
