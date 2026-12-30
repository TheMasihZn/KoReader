-- UniOS's windows on another system (apps/kos/hostscreen.lua, hostserver.lua). HOSTVIEW=<seconds>: stays on for a viewer, the key in $OUT/key.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Host = require("apps/kos/hostscreen")
local Server = require("apps/kos/hostserver")
local Windows = require("apps/kos/windows")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
if os.getenv("HOSTVIEW") then
    G_reader_settings:saveSetting("kos_service_hostwindows", true)
    assert(Server.start())
    local f = io.open(OUT .. "/key", "w") f:write(Server.address()) f:close()
    UIManager:scheduleIn(tonumber(os.getenv("HOSTVIEW")), function() UIManager:quit(0) end)
    return
end
local function app(id) return require("apps/kos/appregistry").app(id) end
local function shot(s, name) s:run(function() UIManager:forceRePaint() Device.screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end) end
local function open() local c = 0 for _ in pairs(Host.all()) do c = c + 1 end return c end

-- pure
check(Server.accept("dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", "RFC 6455's own example")
check(Server.same("ABCD efgh", "abcd-efgh") and not Server.same("", "") and not Server.same("abc", "abd"), "keys")
local masked = "\129\133\55\250\33\61\127\159\77\81\88"
local kind, data, last, rest = Server.unpack(masked .. "x")
check(kind == 1 and data == "Hello" and last and rest == "x", "a masked frame")
check(Server.unpack(masked:sub(1, 8)) == nil and Server.unpack("\129\5Hello!") == false, "half a frame, an unmasked one")

local stack, list, width = #UIManager._window_stack, #Windows.list, Device.screen:getWidth()
local s, calls, tiles
local steps = {
    function() s = Host.launch(app("dice"), { w = 700, h = 900 }) end,
    function() end,
    function()
        check(s and s.root and open() == 1, "a program opens in a screen of its own")
        check(s.w == 700 and s.h <= 900, "at the size asked for, or lower")
        check(#UIManager._window_stack == stack and #Windows.list == list, "nothing of it on the device")
        check(Device.screen:getWidth() == width and not Host.current, "the device's screen is its own again")
        shot(s, "dice")
        local x, y, w, h, bytes = s:frame()
        check(x == 0 and y == 0 and w == s.w and h == s.h and #bytes > 1000, "its first picture is whole")
        s:damaged(0, 0, s.w, s.h)
        check(s:frame() == nil, "what is the same isn't sent again")
        s:resize(900, 1000)
    end,
    function()
        check(s.root.dimen.w == 900 and s.root.dimen.h == 1000, "it follows the size of its window")
        shot(s, "dice-larger")
        s:run(function() calls = Host.current UIManager:scheduleIn(0.1, function() tiles = Host.current end) end)
    end,
    function()
        check(calls == s and tiles == s, "what it starts later runs in it too")
        s:run(function() UIManager:show(require("ui/widget/infomessage"):new{ text = "Only here" }) end)
        check(#UIManager._window_stack == stack and #s.ui._window_stack == 2, "a message shows up in its window")
        s:pointer("down", 20, 20) s:pointer("up", 20, 20)
    end,
    function()
        check(#s.ui._window_stack == 1, "a tap over there closes it")
        s:close()
    end,
    function()
        check(open() == 0, "its ✕ ends it")
        local ok = pcall(function() Host.launch(app("dice"), { w = 700, h = 900 }):run(function() error("on purpose") end) end)
        check(not ok and not Host.current and Device.screen:getWidth() == width, "a fault leaves the device's screen right")
    end,
    function()
        Host.closeAll()
        check(open() == 0 and #Windows.list == list + 1, "when nobody looks the program is on the device")
        check(UIManager:getTopmostVisibleWidget().dimen.w == width, "in the device's size")
        Windows.list[#Windows.list]:close()
        s = Host.launch(app("texteditor"), { w = 800, h = 900 })
        check(s, "the text editor opens")
        s:run(function()
            local d d = require("ui/widget/inputdialog"):new{ title = "Name", input = "", buttons = {{{ text = "OK", id = "close", callback = function() UIManager:close(d) end }}} }
            UIManager:show(d) d:onShowKeyboard() calls = d
        end)
        s:text("سلام Q") s:key("Backspace") s:text("!")
    end,
    function()
        check(calls:getInputText() == "سلام !", "typing over there: " .. calls:getInputText())
        shot(s, "typing")
        Host.closeAll()
        while #UIManager._window_stack > stack do UIManager:close(UIManager:getTopmostVisibleWidget()) end
        s = Host.monitor()
        UIManager:setDirty("all", "ui")
    end,
    function()
        local _x, _y, w = s:frame()
        check(w == width, "the whole screen as one monitor")
        s:close()
    end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step " .. i, err) end
    UIManager:scheduleIn(0.6, nextStep)
end
nextStep()
