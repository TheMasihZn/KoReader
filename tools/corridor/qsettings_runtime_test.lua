-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Settings in Q, end to end on real files: two Qs (two phones of the same model) share one Q folder.
A minimal LuaSettings and lfs stand in for KOReader's; the journal, applied files and settings files are real.
Run from the repo root:  lua tools/corridor/qsettings_runtime_test.lua [temp dir]
]]
local pass, fail = 0, 0
local function check(ok, what)
    if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end

local windows = package.config:sub(1, 1) == "\\"
local tmp = arg and arg[1] or ((os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/") .. "/qsettings_rt_" .. os.time())

local function exists(p) local f = io.open(p, "rb"); if f then f:close(); return true end return false end
local dirs = {}
local function mkdir(p)
    if dirs[p] then return true end
    if windows then os.execute('mkdir "' .. p:gsub("/", "\\") .. '" 2>nul') else os.execute('mkdir -p "' .. p .. '"') end
    dirs[p] = true
    return true
end
local function list(dir)
    local cmd = windows and ('dir /b "' .. dir:gsub("/", "\\") .. '" 2>nul') or ('ls -1 "' .. dir .. '" 2>/dev/null')
    local p = io.popen(cmd)
    local names = {}
    for l in p:lines() do names[#names + 1] = l end
    p:close()
    return names
end
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(p, what)
        if what == "mode" then
            if dirs[p] then return "directory" end
            return exists(p) and "file" or nil
        end
        if what == "modification" then return exists(p) and 1000 or nil end
    end,
    mkdir = mkdir,
    dir = function(d) local n, i = list(d), 0; return function() i = i + 1; return n[i] end end,
}

-- each phone gets its own LuaSettings module (QSettings patches it) and its own QSettings state
local function newLuaSettings(Q)
    local LS = {}
    function LS:extend(o) o = o or {}; setmetatable(o, self); self.__index = self; return o end
    function LS:open(path)
        local ok, t = pcall(dofile, path)
        return LS:extend{ file = path, data = (ok and type(t) == "table") and t or {} }
    end
    function LS:flush()
        local f = io.open(self.file, "wb"); f:write("return ", Q.serialize(self.data), "\n"); f:close()
        return self
    end
    function LS:saveSetting(k, v) self.data[k] = v; return self end
    function LS:readSetting(k) return self.data[k] end
    function LS:nilOrTrue(k) return self.data[k] ~= false end
    function LS:isTrue(k) return self.data[k] == true end
    return LS
end

local function phone(name, data_dir)
    mkdir(data_dir); mkdir(data_dir .. "/settings")
    package.loaded["apps/kos/qsettings"] = nil
    local Q = dofile("frontend/apps/kos/qsettings.lua")
    local LS = newLuaSettings(Q)
    local gs = LS:open(data_dir .. "/settings.reader.lua")  -- opened before the hook, like reader.lua
    Q.hook(LS, data_dir, gs)
    return { name = name, Q = Q, LS = LS, gs = gs, dir = data_dir }
end

local function journal(root, inst)
    local lines = {}
    local f = io.open(root .. "/.q/settings/" .. inst .. ".qset", "rb")
    if f then for l in f:lines() do lines[#lines + 1] = l end f:close() end
    return lines
end
local function has(lines, key)
    for _, l in ipairs(lines) do if l:find("\t" .. key .. "\t", 1, true) then return true end end
    return false
end

local root = tmp .. "/Q"
mkdir(tmp); mkdir(root); mkdir(root .. "/.q"); mkdir(root .. "/.q/settings"); mkdir(root .. "/.q/sessions")

-- phone A has a setting before Settings in Q starts (it gets seeded)
local A = phone("A", root .. "/apps/koreader")
A.gs:saveSetting("language", "fa"); A.gs:saveSetting("q_root", "/sdcard/Q"); A.gs.data.font = "serif"
G_reader_settings = A.gs
check(A.Q.start(root, "SM-F946B-koreader-aaaaaa"), "A starts")
mkdir(root .. "/.q/sessions/SM-F946B-koreader-aaaaaa")
local jA = journal(root, "SM-F946B-koreader-aaaaaa")
check(has(jA, "language") and has(jA, "font"), "A seeded its existing settings")
check(not has(jA, "q_root"), "A's Q root stays on A")

-- A changes a setting: one new line
A.gs:saveSetting("latex_everywhere", false); A.gs:flush()
jA = journal(root, "SM-F946B-koreader-aaaaaa")
check(has(jA, "latex_everywhere"), "A's change is in A's journal")
local fontLines = 0
for _, l in ipairs(jA) do if l:find("\tfont\t", 1, true) then fontLines = fontLines + 1 end end
check(fontLines == 1, "seeded values are not journaled again on the next flush, got " .. fontLines)

-- phone B: same model, other tag, other app folder; its gestures file is open in memory (like a plugin)
local B = phone("B", root .. "/apps/koreader-second")
local gesturesB = B.LS:open(B.dir .. "/settings/gestures.lua")
G_reader_settings = B.gs
check(B.Q.start(root, "SM-F946B-koreader-bbbbbb"), "B starts")
check(B.gs.data.language == "fa" and B.gs.data.font == "serif" and B.gs.data.latex_everywhere == false,
      "B got A's settings in memory")
local onDisk = dofile(B.dir .. "/settings.reader.lua")
check(onDisk.language == "fa" and onDisk.latex_everywhere == false, "B's settings file has them too")
check(B.gs.data.q_root == nil, "A's Q root did not reach B")
local jB = journal(root, "SM-F946B-koreader-bbbbbb")
check(not has(jB, "language") and not has(jB, "latex_everywhere"), "B did not echo A's values back")

-- B changes a gesture in its open plugin file; A (file not open there) gets it on the next pull
gesturesB.data.gesture_fm = { hold_top_left_corner = { alm_ask = true } }
gesturesB:flush()
G_reader_settings = A.gs
local n = A.Q.applyRemote()
check(n == 1, "A pulls 1 change from B, got " .. tostring(n))
local gA = dofile(A.dir .. "/settings/gestures.lua")
check(gA.gesture_fm and gA.gesture_fm.hold_top_left_corner.alm_ask == true, "A's gestures file now has B's corner")
check(A.Q.applyRemote() == 0, "second pull changes nothing")

-- B deletes a setting A made; A follows
G_reader_settings = B.gs
B.gs.data.font = nil; B.gs:flush()
G_reader_settings = A.gs
A.Q.applyRemote()
check(A.gs.data.font == nil, "a deletion travels too")

-- switch off: changes are not journaled while off
G_reader_settings = A.gs
A.gs:saveSetting("q_settings_sync", false); A.gs:saveSetting("theme", "dark"); A.gs:flush()
check(not has(journal(root, "SM-F946B-koreader-aaaaaa"), "theme"), "switched off: nothing journaled")

-- a journal from before keys stayed at home: the next start takes them out and leaves the rest
local own = root .. "/.q/settings/SM-F946B-koreader-aaaaaa.qset"
local before = journal(root, "SM-F946B-koreader-aaaaaa")
local f = io.open(own, "ab")
f:write(A.Q.line{ t = 1, seq = 1, instance = "SM-F946B-koreader-aaaaaa", file = "settings.reader.lua", key = "colab_ai_token", op = "set", value = "secret-one" }, "\n")
f:close()
A.gs:saveSetting("colab_ai_token", "secret-one"); A.gs:flush()
local A2 = phone("A", root .. "/apps/koreader")
G_reader_settings = A2.gs
A2.Q.start(root, "SM-F946B-koreader-aaaaaa")
local after = journal(root, "SM-F946B-koreader-aaaaaa")
check(not has(after, "colab_ai_token") and #after == #before and table.concat(after) == table.concat(before), "the key left the journal, everything else stayed")
check(A2.gs.data.colab_ai_token == "secret-one", "the setting itself stays")

print(string.format("qsettings_runtime_test: %d checks, %d failures (%s)", pass + fail, fail, tmp))
if fail > 0 then os.exit(1) end
