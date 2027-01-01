-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Is UniOS complete? Every program made so far is on a list; this looks whether each one is in this build and opens.

  * M.PROGRAMS   what must be there. Add a program here when it is finished; never take one off because it is missing.
  * M.run(done)  opens the programs one after the other, looks whether a window came without an error, and closes what
                 it opened. Windows that were open before stay as they are.
  * the pages, Android screens and big files of the APK are checked by Android (zn.masih.apps.BuiltInCheckActivity),
    which leaves its result in builtin-check.tsv next to apps.tsv.

The results are in <settings>/completeness.tsv: state, kind, id, title, detail. States: ok (opened), there (in this build,
not opened, the reason is in detail), removed (taken off by the user), fail, opening (UniOS ended while it was opening).

In words: functions/completeness.function
]]
local M = {}

local SWITCH = "opening it would switch something on or off"
-- { id [, why it is only looked up and not opened] }
M.PROGRAMS = {
    -- part of KOReader, shown as programs by UniOS (apps/kos/appregistry.lua)
    { "files" }, { "history" }, { "favorites" }, { "collections" }, { "dictionary" }, { "wikipedia" }, { "audio" },
    { "windows" }, { "assistant" }, { "settings" }, { "texteditor" },
    { "terminal", "opening it would start a shell" },
    { "hostwindows" }, { "corridor" }, { "wall" }, { "cluster" },
    { "httpinspector", SWITCH }, -- KOReader's SSH server is not in its Android version, so it is not on this list
    -- made for UniOS
    { "alm" }, { "alphabet" }, { "animator" }, { "appinstaller" }, { "bodies" }, { "book" }, { "canvas" }, { "characters" }, { "colabai" }, { "completeness", "it is this program" }, { "connect", "it is an app of its own, opened by Android" }, { "debugger" }, { "dice" }, { "docs" },
    { "dioderectifier" }, { "djai", "it is a screen of Android, looked up there" }, { "energy" }, { "entropy" }, { "errorinbox" }, { "experiments" }, { "focus" }, { "formulas" }, { "frames" }, { "gaze", "it is a screen of Android, looked up there" }, { "gdrive" },
    { "gemma" }, { "handwriting" }, { "icons" }, { "ideoutputs" }, { "jsonview" }, { "keyboardlayout" }, { "laptop", "it is a screen of Android, looked up there" }, { "latexsymbols" }, { "latexview" },
    { "lightlab" }, { "livestate" }, { "lockscreen", "it is a screen of Android, looked up there" }, { "logcat" }, { "models", "it is a screen of Android, looked up there" }, { "masterrecord" }, { "modules" }, { "music" }, { "pendulums" }, { "phase" }, { "plainlist", "it is a screen of Android, looked up there" }, { "pointspeak" }, { "privbridge" }, { "qui" },
    { "quicktoggles" }, { "readingcomfort" }, { "reminders" }, { "restbot" }, { "servicecenter" }, { "share" },
    { "sandbox", "it is an app of its own, opened by Android" }, { "sheets" }, { "size" }, { "snapshot" }, { "studio" }, { "tasks" }, { "telegram" }, { "themes" }, { "thumbinput" }, { "truth" }, { "updates" }, { "versions" },
    { "viewer3d" }, { "voicenotes" }, { "voicewave", SWITCH }, { "voxelroom" }, { "whatsbuilt" }, { "zorinremote" },
}
--- Programs without a window: a tap only switches something on or off.
function M.isSwitch(id)
    for _i, p in ipairs(M.PROGRAMS) do if p[1] == id then return p[2] == SWITCH end end
    return false
end

-- Parts without a window of their own: their plugin must be loaded.
M.PARTS = { "applauncher", "folderfile", "overview", "preview", "q", "qe", "qsettings" }

local WAIT = 1.2

---------------------------------------------------------------------- results (pure)

local function clean(s) return (tostring(s or ""):gsub("[%c]+", " ")) end

function M.write(results)
    local out = {}
    for i, r in ipairs(results) do
        out[i] = table.concat({ clean(r.state), clean(r.kind), clean(r.id), clean(r.title), clean(r.detail):sub(1, 300) }, "\t") .. "\n"
    end
    return table.concat(out)
end

function M.read(text)
    local out = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local state, kind, id, title, detail = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
        if state then out[#out + 1] = { state = state, kind = kind, id = id, title = title, detail = detail } end
    end
    return out
end

--- How many work, how many do not, how many are not checked yet.
function M.count(results, wanted)
    local good, bad = 0, 0
    for _, r in ipairs(results) do
        if r.state == "fail" or r.state == "opening" then bad = bad + 1 else good = good + 1 end
    end
    return good, bad, math.max(0, (wanted or 0) - good - bad)
end

--- Where to go on: a check that ended with UniOS itself keeps its results; the program it ended at counts as failed.
function M.resume(results)
    local out, last = {}, results[#results]
    if not last or last.state ~= "opening" then return out end
    for i, r in ipairs(results) do out[i] = r end
    out[#out] = { state = "fail", kind = last.kind, id = last.id, title = last.title, detail = "UniOS ended while it was opening" }
    return out
end

---------------------------------------------------------------------- files

local function file() return require("datastorage"):getSettingsDir() .. "/completeness.tsv" end

local function readFile(path)
    local f = path and io.open(path, "rb")
    if not f then return "" end
    local text = f:read("*a")
    f:close()
    return text
end

function M.results() return M.read(readFile(file())) end

--- What Android found, or an empty list before its first check.
function M.androidResults()
    local list = require("apps/kos/claudeprograms").listFile()
    return M.read(readFile(list and list:gsub("apps%.tsv$", "builtin-check.tsv")))
end

local function save(results)
    local path = file()
    local f = io.open(path .. ".part", "wb")
    if not f then return end
    f:write(M.write(results))
    f:close()
    os.rename(path .. ".part", path)
end

---------------------------------------------------------------------- the check

--- All that is open now, as a set.
local function open(UIManager, Windows)
    local set = {}
    for _, w in ipairs(UIManager._window_stack) do set[w.widget] = true end
    for _, w in ipairs(Windows.list) do set[w] = true end
    return set
end

local function isOpen(Windows, id)
    for _, w in ipairs(Windows.list) do if w.kos_app and w.kos_app.id == id then return true end end
end

--- Closes what was not open before. Returns whether there was anything.
local function closeNew(UIManager, Windows, before)
    local found = false
    for _ = 1, 20 do -- closing one can show or close another
        local target
        for _, w in ipairs(Windows.list) do if not before[w] then target = w break end end
        if target then
            found = true
            pcall(target.close, target, true)
            Windows.remove(target)
        else
            local ws = package.loaded["apps/kos/workspace"]
            for i = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[i].widget
                if not before[w] and not (ws and w == ws.instance and next(ws.instance:getPanes() or {})) then target = w break end
            end
            if not target then break end
            if not target.toast or target.name == "alm_glance" then found = true end -- ALM's window is its card
            pcall(UIManager.close, UIManager, target)
            for i = #UIManager._window_stack, 1, -1 do -- a widget whose own close failed must not stay in the way
                if UIManager._window_stack[i].widget == target then table.remove(UIManager._window_stack, i) end
            end
        end
    end
    return found
end

--- Opens every program once. done(results) is called at the end; a check that was cut short goes on where it stopped.
function M.run(done)
    if M.running then return end
    M.running = true
    local UIManager = require("ui/uimanager")
    local Windows = require("apps/kos/windows")
    local AppRegistry = require("apps/kos/appregistry")
    local loaded = require("pluginloader").loaded_plugins or {}
    local apps = {}
    for _, a in ipairs(AppRegistry:getApps()) do apps[a.id] = a end
    local results = M.resume(M.results())
    local known = {}
    for _, r in ipairs(results) do known[r.id] = true end
    local todo = {}
    for _, p in ipairs(M.PROGRAMS) do if not known[p[1]] then todo[#todo + 1] = p end end
    for _, id in ipairs(M.PARTS) do
        if not known[id] then results[#results + 1] = { state = loaded[id] and "there" or "fail", kind = "part", id = id, title = id, detail = loaded[id] and "it has no window of its own" or "not loaded" } end
    end

    -- An error while a window is painted would end UniOS; during the check it is a result.
    local original, paint_error = UIManager._repaint, nil
    UIManager._repaint = function(...)
        local ok, err = pcall(original, ...)
        if not ok then
            paint_error = paint_error or tostring(err)
            for i = #UIManager._window_stack, 1, -1 do UIManager._dirty[UIManager._window_stack[i].widget] = nil end
        end
    end

    local at = 0
    local shown = require("apps/kos/work").start{ key = "completeness", owner = "completeness", step = require("gettext")("Opening the programs") }
    local function step()
        at = at + 1
        shown:progress(at - 1, #todo)
        local p = todo[at]
        if not p then
            shown:finish()
            UIManager._repaint = original
            M.running = nil
            save(results)
            UIManager:setDirty("all", "full")
            return done(results)
        end
        local id, only = p[1], p[2]
        local app = apps[id]
        local r = { kind = "program", id = id, title = app and app.title or id, detail = "" }
        local function finish(state, detail)
            r.state, r.detail = state, detail or ""
            save(results)
            UIManager:nextTick(step)
        end
        results[#results + 1] = r
        if not app then return finish("fail", "not in this build, or switched off under Plugins") end
        if only then return finish("there", only) end
        if isOpen(Windows, id) then return finish("ok", "it was open already") end
        r.state = "opening"
        save(results) -- on disk before it opens: a crash must leave this line behind
        local before, StatusLine = open(UIManager, Windows), require("apps/kos/statusline")
        local said = StatusLine.message()
        paint_error = nil
        local ok, err = AppRegistry:launch(app, { force = true, check = true })
        UIManager:scheduleIn(WAIT, function()
            local came = closeNew(UIManager, Windows, before)
            if not ok then finish("fail", err or "it did not start")
            elseif paint_error then finish("fail", paint_error)
            elseif not came and StatusLine.message() == said and id ~= "files" then finish("fail", "no window came") -- a message is an answer too
            else finish("ok") end
        end)
    end
    UIManager:nextTick(step)
end

return M
