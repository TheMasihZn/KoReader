-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The program Truth shares all files: the question at the first start, the first device becomes حق, an exchange with another حق, a
-- device that is older takes the place of حق, and when the next exchange is due.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Truth, Sync, util = require("apps/kos/truth"), require("apps/kos/truthsync"), require("ffi/util")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Device.screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local dir = OUT .. "/share-" .. TAG
os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "/phone/DCIM' '" .. dir .. "/haqq/DCIM'")
local function put(name, text) local f = io.open(dir .. "/" .. name, "wb") f:write(text) f:close() os.execute("touch -d 2020-01-01 '" .. dir .. "/" .. name .. "'") end
local function get(name) local f = io.open(dir .. "/" .. name, "rb") if not f then return end local s = f:read("*a") f:close() return s end
put("phone/DCIM/mine.jpg", "mine") put("phone/DCIM/mine again.jpg", "mine") put("haqq/DCIM/theirs.jpg", "theirs")
Device.home_dir = dir .. "/phone"
G_reader_settings:delSetting("kos_truth_secret")
local App = dofile("plugins/truth.koplugin/main.lua")
local port = 11000 + (os.time() + #TAG * 77 + Device.screen:getWidth()) % 9000
App._port, App._quiet, App._own = port, true, "127.0.0.1"
Truth.SPARE = 0
Truth.usage = function(p) return p:find("/Truth") and 1e12 or 1, 1e12 end -- as if حق were full: no limit for the others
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
local function setting() return G_reader_settings:readSetting("kos_truth_secret") or {} end
local steps = {}
local function add(what, ready, f) steps[#steps + 1] = { what, ready, f } end

add("the question", now, function()
    app:ask()
    local d = top()
    check(find(d, "Share all files between"), "it asks")
    shot("question")
    check(not setting().asked and not setting().sync, "nothing happens before a yes, and it is not answered yet")
    UIManager:close(d)
    d.ok_callback()
end)
add("the first device", says("This phone is حق"), function()
    check(setting().role == "truth" and setting().sync and setting().code == nil and #setting().id == 32 and setting().born, "no other device: this one becomes حق")
    check(app.head.text:find("come by themselves", 1, true), "it waits for the others")
    shot("first")
    -- a second device, beside this process: it is newer
    local shown = app.head.text:match("%w%w%w%w%-%w%w%w%w%-%w%w%w%w%-%w%w%w%w")
    local o = { home = dir .. "/haqq", code = shown, address = "127.0.0.1", port = port, id = ("b2"):rep(16), name = "Second", state = dir .. "/s.state", book = dir .. "/s.book", tries = 5, born = os.time() + 100 }
    server = util.runInSubProcess(function()
        util.sleep(1)
        local j = Sync.join(o)
        o.tries = 5
        local r = j and Sync.sync(o)
        put("second", (j and j.answer or "?") .. " " .. (r and r.sent .. " " .. r.got or "?"))
    end)
end)
add("the second one was here", says("exchanged its files"), function()
    check(get("haqq/DCIM/mine.jpg") == "mine" or get("haqq/DCIM/mine again.jpg") == "mine", "it got the file")
    check(get("phone/Truth/Second/DCIM/theirs.jpg") == "theirs", "and gave its own")
end)
add("its answer", function() return get("second") end, function()
    check(get("second") == "stay 1 1", "one each way: " .. get("second"))
    local names = {}
    for _, row in ipairs(app:rows(app:facts())) do names[#names + 1] = row.text .. row.mandatory if row.text == "Duplicates" then row.callback() end end
    check(table.concat(names, " ") == "All files› Free up space› Second✓ Duplicates1", "the devices and the duplicates: " .. table.concat(names, " "))
    check(find(top(), "Nothing was deleted"), "what the duplicates take")
    shot("duplicates")
    UIManager:close(top())
    -- with the keyboard open little is left: the rows are seen
    do
        local win, size = app.window.moved_to or app.window, require("apps/kos/winstyle").q(1)
        for _, rows in ipairs{ 20, 10, 7 } do
            local y = win:build(win.width or Device.screen:getWidth(), size * rows).y
            local got = require("apps/kos/ui/place").solve(size * rows, { { 1, y[1]:getSize().h }, { 2, rest = y[2].rest }, { -1, y[-1]:getSize().h } }, 0, size)
            check(#got == 1 and got[1][2][3] >= size, ("the rows are seen, %d high: %d page(s), %d"):format(rows, #got, got[1][2] and got[1][2][3] or 0))
        end
        check(app.short and app.head.text:find("Code", 1, true), "with the code above them")
        win:refresh()
        check(not app.short, "with more room the whole text is back")
    end
    -- every file of every device, as folders
    local function row(words) for _, r in ipairs(app:rows(app:facts())) do if r.text == words then return r end end end
    local shown
    App._show = function(file) shown = file end
    row("All files").callback()
    row("DCIM/").callback()
    shot("all")
    check(row("theirs.jpg") and row("mine.jpg") and row("mine.jpg").mandatory:find("✓", 1, true), "all files are listed")
    row("theirs.jpg").callback()
    check(shown == dir .. "/phone/Truth/Second/DCIM/theirs.jpg", "a tap opens it")
    row("../").callback()
    row("../").callback()
    check(row("Duplicates"), "back to the devices")
    find(app.window, "Stop").callback()
    app:auto()
    check(not find(app.window, "Stop"), "stopped by hand, it stays so")
    -- now this phone is a further device of another حق, and older than that one
    app:forget()
    local d = top() d.ok_callback() UIManager:close(d)
    os.execute("rm -rf '" .. dir .. "/phone/Truth'")
    server = util.runInSubProcess(function()
        Truth.SPARE = 0
        local r = Truth.serve{ root = dir .. "/haqq/Truth", code = code, name = "حق", port = port, id = ("cc"):rep(16), born = 5 }
        if r and r.handover then put("handover", "yes") end
    end)
end)
add("another one listens", function() return os.execute("sleep 1") end, function()
    put("haqq/DCIM/late.jpg", "late")
    app:share()
    check(app.search, "it searches")
    app:share()
end)
add("it asks for the code", function() return find(top(), "code of your other device") end, function()
    shot("code")
    check(not app.search and not require("apps/kos/statusline").message(), "the line above the taskbar is empty again")
    top():setInputText(code)
    find(top(), "Connect").callback()
end)
add("a phone now", says("Last exchange"), function()
    check(setting().role == "phone" and setting().sync and get("phone/DCIM/late.jpg") == "late", "the other one is حق, and its files are here")
    check(setting().synced.sent >= 1 and setting().last == "127.0.0.1", "what it did is kept")
    check(find(app.window, "Sync now") and find(app.window, "Copy before reset"), "both ways to copy")
    shot("phone")
    -- a file that is only on another device, and old versions
    os.execute("rm '" .. dir .. "/phone/DCIM/late.jpg'")
    App._show = function(file) put("shown", file) end
    app.browse = "DCIM/"
    for _, r in ipairs(app:rows(app:facts())) do if r.text == "late.jpg" then check(r.mandatory:find("حق", 1, true), "it says where the file is") r.callback() end end
end)
add("a tap fetches it", function() return get("shown") end, function()
    check(get("shown") == dir .. "/phone/DCIM/late.jpg" and get("phone/DCIM/late.jpg") == "late", "from the other device, and shows it")
    app.browse = nil
    os.execute("mkdir -p '" .. dir .. "/phone/Download'")
    for i = 1, 3 do put("phone/Download/app-1." .. i .. ".apk", ("x"):rep(2000 + i)) end
    app:sync()
end)
add("old versions", function() return not find(app.window, "Stop") and get("haqq/Truth") == nil and io.open(dir .. "/haqq/Truth/" .. setting().name .. "/Download/app-1.3.apk") end, function() app:clean() end)
add("it asks first", function() return find(top(), "Remove 1 files") end, function()
    shot("clean")
    check(find(top(), "app-1.1.apk") and get("phone/Download/app-1.1.apk"), "what goes is shown, nothing is gone yet")
    local d = top()
    UIManager:close(d)
    d.ok_callback()
end)
add("and then removes", function() return find(top(), "1 files were removed") end, function()
    check(not get("phone/Download/app-1.1.apk") and get("phone/Download/app-1.2.apk") and get("phone/Download/app-1.3.apk"), "only the old one")
    UIManager:close(top())
    local t = { synced = { at = 1000 } }
    check(App.due(t, 1000 + 1800, 0, 0, true, 10) and not App.due(t, 1000 + 1700, 0, 0, true, 10), "every half hour with the charger")
    check(not App.due(t, 1000 + 7200, 0, 0, false, 90) and App.due(t, 1000 + 21600, 0, 0, false, 90) and not App.due(t, 1000 + 21600, 0, 0, false, 30), "every six hours without, not when the battery is low")
    check(not App.due(t, 1000 + 7200, 1000, 3, true, 10), "more seldom when حق is not found")
    local text = App.exchanged{ at = 1000, sent = 1, got = 2, replaced = 3, beside = 4, kept = 5, kept_bytes = 6e9, failed = 7, later = 8, later_bytes = 9e9 }
    check(text:find("device is full: 5 files, 6.0 GB", 1, true) and text:find("beside them: 4", 1, true) and text:find("Not done yet: 7", 1, true) and text:find("equally: 8 files, 9.0 GB", 1, true), "everything that is not as expected is said")
    -- this phone is older: it becomes حق
    app:forget()
    local d = top() d.ok_callback() UIManager:close(d)
    local t2 = setting() t2.born = 1 G_reader_settings:saveSetting("kos_truth_secret", t2)
    util.terminateSubProcess(server) util.isSubProcessDone(server, true)
    os.execute("rm -rf '" .. dir .. "/haqq/Truth'")
    server = util.runInSubProcess(function()
        local r = Truth.serve{ root = dir .. "/haqq/Truth", code = code, name = "حق", port = port, id = ("cc"):rep(16), born = 5 }
        if r and r.handover then put("handover", "yes") end
    end)
    util.sleep(1)
    find(app.window, "Type another code").callback()
    top():setInputText(code)
    find(top(), "Connect").callback()
end)
add("older, so حق", says("This phone is حق"), function()
    check(setting().role == "truth" and app.head.text:find(code, 1, true), "with the same code")
    check(get("handover") == "yes", "the other one gave it up")
    find(app.window, "Stop").callback()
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
        log("FAIL", "never: " .. s[1], app.head and app.head.text or "", tostring(app.wrong))
        UIManager:quit(1)
        return
    end
    UIManager:scheduleIn(0.3, go)
end
go()
