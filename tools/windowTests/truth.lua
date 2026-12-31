-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The program Truth: a phone is copied to حق (a process of its own), a file that can't be copied is said, the steps before a reset,
-- the files come back, and the window of حق itself.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local Truth, util = require("apps/kos/truth"), require("ffi/util")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Device.screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local dir = OUT .. "/truth-" .. TAG
os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "/phone/DCIM' '" .. dir .. "/haqq'")
local function put(name, text) local f = io.open(dir .. "/" .. name, "wb") f:write(text) f:close() end
local function get(name) local f = io.open(dir .. "/" .. name, "rb") if not f then return end local s = f:read("*a") f:close() return s end
put("phone/DCIM/holiday.jpg", ("x"):rep(3000000)) put("phone/notes.txt", "notes")
Device.home_dir = dir .. "/phone"
local App = dofile("plugins/truth.koplugin/main.lua")
App._port = 21000 + (os.time() + #TAG * 77 + Device.screen:getWidth()) % 9000
local code, server = Truth.newCode("0123456789"), nil
local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do local hit = find(widget[i], words, (depth or 0) + 1) if hit then return hit end end
end
local function top() return UIManager:getTopmostVisibleWidget() end
local app = App:new{ ui = { menu = { registerToMainMenu = function() end } } }
local function says(words) return function() return app.head and app.head.text:find(words, 1, true) end end
local function now() return true end
local steps = {}
local function add(what, ready, f) steps[#steps + 1] = { what, ready, f } end

add("start", now, function()
    local there
    for _, a in ipairs(Registry:getApps()) do there = there or a.id == "truth" end
    check(there, "it is among the programs")
    server = util.runInSubProcess(function() Truth.SPARE = 0 Truth.serve{ root = dir .. "/haqq/Truth", code = code, name = "حق", port = App._port } end)
    app:launchApp()
end)
add("painting", says("Choose what this phone is"), function()
    UIManager:forceRePaint()
    local seen, dirty = {}, UIManager.setDirty
    UIManager.setDirty = function(_, w, mode, region) seen[#seen + 1] = region or false end
    local first = app.head.text
    app:say(first)
    check(#seen == 0, "the same text paints nothing")
    app:say((first:gsub("^One", "Two")))
    check(#seen == 1 and seen[1] and seen[1].h == app.head:getSize().h and seen[1].h < app.window.dimen.h / 2, "a new text paints its own lines only")
    app.window._minimized = true
    app:say("unseen")
    app.window._minimized = nil
    check(#seen == 1, "nor a window out of sight")
    UIManager.setDirty = dirty
    app:say(("many words "):rep(200))
    check(#app.head.text < 200, "more lines arrange the window anew")
end)
add("the choice", says("Choose what this phone is"), function()
    shot("choice")
    package.loaded.android = { app = { activity = { sdkVersion = 34 } }, jni = { context = function(_, _, f) return f({ callStaticBooleanMethod = function() return false end }) end } }
    check(not App.sees(), "Android says no")
    app:start("phone", function() end)
    check(app.head.text:find("All files access", 1, true), "nothing starts without the right to all files")
    package.loaded.android.jni.context = function() error("x") end
    check(not App.sees(), "no answer is no")
    package.loaded.android.jni.context = function(_, _, f) return f({ callStaticBooleanMethod = function() return true end }) end
    check(App.sees(), "Android says yes")
    package.loaded.android, app.wrong = nil, nil
    app:again()
    find(app.window, "Copy before reset").callback()
    local d = top()
    check(find(d, "The code that") ~= nil, "it asks for the code")
    d:setInputText("ABC")
    find(d, "Connect").callback()
    check(G_reader_settings:readSetting("kos_truth_secret").role == nil, "half a code is not taken")
    UIManager:close(top())
    d:setInputText(code:lower() .. " 127.0.0.1")
    find(d, "Connect").callback()
end)
add("copied, steps open", says("steps are open"), function()
    check(get("haqq/Truth/" .. Truth.folderName(Device.model) .. "/notes.txt") == "notes", "it lies on حق")
    shot("steps")
    local t = G_reader_settings:readSetting("kos_truth_secret")
    check(t.code == nil, "the code is not in the settings")
    t.result.no_apps = true
    check(App.headline(t):find("named no apps", 1, true), "no list of apps is said")
    t.result.no_apps, t.result.odd = nil, 3
    check(App.headline(t):find("3 links", 1, true), "links are counted")
    t.result.odd, t.result.none = nil, true
    check(App.headline(t):find("saw no file", 1, true), "no file at all")
    t.result.none = nil
    check(t.result.whole and t.result.files == 2 and require("apps/kos/qsettings").isLocalKey("kos_truth_secret"), "the code stays on this device")
    check(not app.head.text:find("can be reset", 1, true), "no yes before the steps are done")
    os.execute("mkdir -p '" .. dir .. "/phone/Download/SandboxMemory'")
    put("phone/Download/SandboxMemory/org.x-2026-12-30-1200.memory", "sealed") put("phone/Download/SandboxMemory/note.txt", "x")
    check(App.memory(dir .. "/phone") == 1 and App.memory(dir .. "/haqq") == 0, "the sealed files of the sandbox")
    t.result.keys = 2
    for _, row in ipairs(app:rows(t)) do
        check(util.utf8len and util.utf8len(row.text) <= 18 or #row.text <= 19, "a phone has room for " .. row.text)
        if row.text:find("SSH") then row.callback() end
    end
    check(find(top(), "on this phone: 2"), "keys that stay are said")
    UIManager:close(top())
    for _, row in ipairs(app:rows(t)) do if row.text:find("Sandbox") then row.callback() end end
    check(find(top(), "1 saved files are here"), "with their date")
    UIManager:close(top())
    t.done = { chats = true, codes = true, people = true, bank = true, sandbox = true, account = true, second = true, walled = true, notes = true, folders = true, card = true, keys = true }
    check(App.headline(t):find("can be reset", 1, true), "all done")
    t.result.at = os.time() - 7200
    check(not App.headline(t):find("can be reset", 1, true) and App.headline(t):find("once more", 1, true), "an old copy is not enough")
    t.result.whole = false
    check(App.headline(t):find("Do not reset", 1, true), "not whole")
    t.result.whole, t.result.at, t.done = true, os.time(), nil
    os.remove(dir .. "/phone/DCIM/holiday.jpg") -- the reset
    find(app.window, "Bring files back").callback()
end)
add("which phone", function() return find(top(), "of which phone") end, function()
    shot("which")
    find(top(), Truth.folderName(Device.model) .. " ·").callback()
end)
add("back", function() return find(top(), "are here again") end, function()
    check(#(get("phone/DCIM/holiday.jpg") or "") == 3000000, "the picture is back")
    UIManager:close(top())
    util.terminateSubProcess(server)
    app:forget()
    local d = top()
    check(find(d, "No file is deleted"), "asked first")
    d.ok_callback()
    UIManager:close(d)
end)
add("chosen anew", says("Choose what this phone is"), function()
    find(app.window, "This phone is").callback()
    check(find(top(), "are free") ~= nil, "it says how much room there is")
    local d = top()
    UIManager:close(d)
    d.ok_callback()
end)
add("حق waits", says("Waiting for a phone"), function()
    check(app.head.text:find("%w%w%w%w%-%w%w%w%w%-%w%w%w%w%-%w%w%w%w"), "the code is shown")
    shot("haqq")
    find(app.window, "Stop").callback()
    check(app.head.text:find("does not take files", 1, true), "stopped")
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)

local at, since = 1, os.time()
local function go()
    local s = steps[at]
    if not s then return end
    local ok, ready = xpcall(s[2], debug.traceback)
    if not ok then log("FAIL", ready) UIManager:quit(1) return end
    if ready then
        at, since = at + 1, os.time()
        local fine, err = xpcall(s[3], debug.traceback)
        if not fine then log("FAIL", s[1], err) UIManager:quit(1) return end
    elseif os.time() - since > 40 then
        log("FAIL", "never: " .. s[1], app.head and app.head.text or "")
        UIManager:quit(1)
        return
    end
    UIManager:scheduleIn(0.3, go)
end
go()
