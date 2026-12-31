-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The program Modules with Google Drive (driveStandIn.py): signing in, a piece fetched, paused, gone on with, broken off, skipped,
-- all by itself, the settings of another device, and a guest who syncs nothing.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local Modules, Pieces, Drive = require("apps/kos/modules"), require("apps/kos/pieces"), require("apps/kos/drive")
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Device.screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local HOST = os.getenv("UNIOS_DRIVE_STANDIN")

local function ask(what, q)
    local s = {}
    for k, v in pairs(q or {}) do s[#s + 1] = k .. "=" .. Drive.escape(v) end
    local body = require("socket.http").request(HOST .. "/test/" .. what .. "?" .. table.concat(s, "&"))
    return require("json").decode(body)
end
local dir = OUT .. "/folder-" .. TAG
os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "'")
local installed = {}
Modules._device = { folder = function() return dir end, running = function() return 0 end, forgive = function() end, install = function(p) installed[#installed + 1] = p return 1 end,
    list = function()
        local rows = { "base\tbase\t92\tUniOS\t\t", "used\thome\t92.1\tHome\t\thome-92.1|1|1", "data\timage\t78\tLinux image\t\timage-78" }
        for name in lfs.dir(dir) do
            local id, version, kind = name:match("^UniOS%-(%w+)%-([%d%.]+)%.(%w+)$")
            if id then rows[#rows + 1] = ("%s\t%s\t%s\t%s\t%s\t%s"):format(kind == "apk" and "appnew" or "new", id, version, id, kind == "apk" and dir .. "/" .. name or "", name) end
        end
        return table.concat(rows, "\n") .. "\n"
    end }
local function put(name, text) local f = io.open(dir .. "/" .. name, "wb") f:write(text) f:close() end
local function size(name) return lfs.attributes(dir .. "/" .. name, "size") end

local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function window() return W.list[#W.list] end
local function top() return UIManager:getTopmostVisibleWidget() end
local function row(id) for _, p in ipairs(Pieces.rows()) do if p.id == id then return p end end return {} end
local app
for _, a in ipairs(Registry:getApps()) do if a.id == "modules" then app = a end end

local steps = {}
local function add(what, ready, f) steps[#steps + 1] = { what, ready, f } end
local function now() return true end

add("as it begins", now, function()
    require("apps/kos/pieces").setAutomatic(false)
    put("client_secret_1.json", '{"installed":{"client_id":"me.apps","client_secret":"half-secret"}}')
    ask("add", { name = "UniOS-home-92.2.qap", size = "600000", about = '{"title":"Home","about":"Home holds the open windows.","base":"92"}' })
    ask("add", { name = "UniOS-keyboard-92.3.qap", size = "400000", about = '{"title":"Keyboard","needs":{"look":"92.3"}}' })
    ask("add", { name = "UniOS-look-92.3.qap", size = "300000", about = '{"title":"Look"}' })
    ask("add", { name = "UniOS-music-93.1.qap", size = "300000", about = '{"title":"Music","base":"93"}' })
    ask("add", { name = "UniOS-door-93.apk", size = "200000", about = '{"title":"UniOS Door"}' })
    ask("settings", { name = "fold.qset", text = "99999999999999\t1\tfold\tsettings.reader.lua\tpieces_test\tset\t\"from the fold\"\n" })
    ask("foreign", { name = "UniOS-gift-92.6.qap" })
    ask("record", { name = "fold-000000000001.record", text = "of the fold\n" })
    Registry:launch(app, { force = true })
end)
add("not signed in", function() return find(window(), "Sign in with Google") end, function()
    check(#ask("log").log == 0, "nothing goes to Google before the user signs in")
    -- the browser of this test: another program that answers the address
    local opened
    Device.openLink = function(_, link)
        opened = link
        local port, state = link:match("redirect_uri=http%%3A%%2F%%2F127%.0%.0%.1%%3A(%d+)"), link:match("state=([^&]+)")
        os.execute(("(sleep 1; curl -s 'http://127.0.0.1:%s/?state=wrong&code=4/no' >/dev/null; curl -s 'http://127.0.0.1:%s/?state=%s&code=4%%2Fyes&scope=x' >'%s/answer.html') &"):format(port, port, state, dir))
        return true
    end
    find(window(), "Sign in with Google").callback()
    check(opened and opened:find("code_challenge_method=S256", 1, true) and not opened:find("half-secret", 1, true), "the address asks, and holds no secret")
end)
add("signed in, the list", function() return #Pieces.rows() == 6 and find(window(), "Look") end, function()
    check(Drive.account().refresh_token == "for ever", "the account is kept")
    check(row("home").state == "offer" and row("music").state == "needbase" and row("door").state == "offer", "what is offered")
    check(find(window(), "Download all") and not find(window(), "Sign in with Google"), "buttons")
    shot("offered")
    ask("speed", { bytes = "60000" })
    Pieces.act(row("home"))
end)
add("one runs", function() return row("home").state == "run" and row("home").have > 100000 and row("home").speed end, function()
    check(not size("UniOS-home-92.2.qap") and size("UniOS-home-92.2.qap.qpart"), "half a file has another name")
    check(row("look").state == "offer", "only the one that was tapped")
    shot("running")
    Pieces.act(row("home"))
    check(row("home").state == "pause", "a tap pauses it")
    steps.half = size("UniOS-home-92.2.qap.qpart")
end)
local waited = 0
add("it rests", function() waited = waited + 1 return waited > 12 end, function()
    check(math.abs(size("UniOS-home-92.2.qap.qpart") - steps.half) < 20000, "nothing more comes")
    steps.half = size("UniOS-home-92.2.qap.qpart")
    ask("speed", { bytes = "1000000000" })
    ask("cut", { times = "1", bad = "1" }) -- first an error of the server, then the connection breaks
    Pieces.act(row("home"))
end)
add("it goes on, breaks off, and goes on by itself", function() return size("UniOS-home-92.2.qap") end, function()
    local text = table.concat(ask("log").log, "\n")
    check(text:find("get UniOS-home-92.2.qap from " .. steps.half, 1, true), "it goes on where it was")
    local _, times = text:gsub("get UniOS%-home", "")
    local same = 0
    for from in text:gmatch("get UniOS%-home%-92%.2%.qap from (%d+)") do if from == tostring(steps.half) then same = same + 1 end end
    check(same == 2, "what the error said is not kept in the file")
    check(times == 4, "started, an error, went on, went on after the break: " .. times)
    check(Drive.md5(dir .. "/UniOS-home-92.2.qap") and size("UniOS-home-92.2.qap") > 599000 and not size("UniOS-home-92.2.qap.qpart"), "whole")
    Pieces.skip(row("door"))
    check(row("door").state == "skip", "skipped")
    Pieces.start(row("keyboard"))
    check(row("look").state ~= "offer", "what it needs comes with it")
end)
add("both are there", function() return size("UniOS-keyboard-92.3.qap") and size("UniOS-look-92.3.qap") end, function()
    check(not size("UniOS-door-93.apk"), "the skipped one stays away")
    check(#installed == 0, "nothing is installed by itself while the user does it by hand")
    ask("add", { name = "UniOS-dice-92.4.qap", size = "100000", about = '{"title":"Dice"}' })
    put("UniOS-mine-92.5.qap", "made on this device")
    local list = Modules._device.list
    Modules._device.list = function() return list():gsub("new\tmine", "used\tmine") .. "" end
    Pieces.setAutomatic(true)
end)
add("all by itself", function() return size("UniOS-dice-92.4.qap") and ask("log").files["UniOS-mine-92.5.qap"] and G_reader_settings:readSetting("pieces_test") end, function()
    check(ask("log").files["UniOS-mine-92.5.qap"] == "made on this device", "what this device has goes to the others")
    check(G_reader_settings:readSetting("pieces_test") == "from the fold", "the settings of another device")
    check(not size("UniOS-door-93.apk"), "still skipped")
    ask("add", { name = "UniOS-door-94.apk", size = "100000", about = '{"title":"UniOS Door"}' })
end)
add("a round is over", function() return not steps.wait or steps.wait() end, function() Pieces.sync() end)
add("the next app", function() return size("UniOS-door-94.apk") and #installed > 0 end, function()
    check(#installed == 1 and installed[1] == dir .. "/UniOS-door-94.apk", "a new app is handed to Android, once")
    local all = ask("log").files
    local mine
    for name, text in pairs(all) do if name:find("%.qset$") and name ~= "fold.qset" then mine = text end end
    check(mine and not mine:find("for ever", 1, true) and not mine:find("half%-secret"), "this device's settings are there, its key is not")
    local root = require("apps/kos/qsettings").place():gsub("/%.q/settings$", "") .. "/masterRecord/"
    local f = io.open(root .. "fold-000000000001.record")
    check(f and f:read("*a") == "of the fold\n", "the record of another device")
    if f then f:close() end
    check(#ask("log").theirs == 2, "a folder that somebody else shared gets nothing: " .. table.concat(ask("log").theirs, ", "))
    check(size("UniOS-gift-92.6.qap"), "but its packages are looked at, each is checked by its signature")
    local Gate = require("apps/kos/filegate")
    local allowed = {}
    for _, a in ipairs(Gate.list()) do if a.answer == "allow" then allowed[a.program] = true end end
    check(allowed.updates and allowed.sync, "signing in was the permission to write")
    shot("done")
    require("apps/kos/filewatch").leave() -- by itself it is written after a minute
end)
add("this device's record is at Drive", function()
    for name, text in pairs(ask("log").files) do if name:find("%-%d+%.record$") and not name:find("^fold") and text:find("---record", 1, true) then return true end end
    Pieces.sync()
end, function()
    check(#ask("log").theirs == 2, "a folder that somebody else shared still gets nothing")
    ask("revoke")
    Pieces._reset()
    Pieces.sync()
end)
add("taken back at Google", function() return find(window(), "Google asks you") or steps.said end, function() check(true, "") end)
add("a guest", now, function()
    G_reader_settings:delSetting(Drive.SETTING)
    G_reader_settings:makeTrue(Drive.GUEST)
    local before = #ask("log").log
    local why
    Pieces.sync(function(_, w) why = w end)
    check(why == "signin" and Drive.guest() and #ask("log").log == before, "a guest asks nothing")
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
        log("step", s[1])
        at, since = at + 1, os.time()
        local fine, err = xpcall(s[3], debug.traceback)
        if not fine then log("FAIL", err) UIManager:quit(1) return end
    elseif os.time() - since > 40 then
        for _, p in ipairs(Pieces.rows()) do log(p.id, p.version, p.state, tostring(p.why), tostring(p.have)) end
        log("FAIL", "never: " .. s[1], tostring((Pieces.looked() or {}).why))
        UIManager:quit(1)
        return
    end
    UIManager:scheduleIn(0.3, go)
end
go()
