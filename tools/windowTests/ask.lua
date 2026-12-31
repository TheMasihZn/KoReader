-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The model and the terminal, linked (plugins/terminal.koplugin/ask.lua), with a pretended model and a real shell.
-- ASK_MODEL=<url>: a real one instead, for pictures.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Screen = require("device").screen
local LocalModel = require("apps/kos/localmodel")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function exists(p) local f = io.open(p) if f then f:close() end return f ~= nil end
local place = OUT .. "/ask"
os.execute("rm -rf '" .. place .. "'; mkdir -p '" .. place .. "'; echo hello > '" .. place .. "/a.txt'; echo x > '" .. place .. "/b.txt'")

LocalModel._device = { status = function() return "ready" end, start = function() end, stop = function() end }
if os.getenv("ASK_MODEL") then
    LocalModel.ENDPOINT = os.getenv("ASK_MODEL")
else
    -- it answers by the last thing it was told
    LocalModel.ask = function(_endpoint, body)
        local messages = require("json").decode(body).messages
        local last = messages[#messages].content
        if last == "read a" then return "+run: cat " .. place .. "/a.txt" end
        if last:find("^exit 0\nhello") then return "+say: It says hello." end
        if last == "delete b" or last == "delete it" then return "+run: rm " .. place .. "/b.txt" end
        if last == "leave" then return "+run: exit 7" end
        if last:find("^exit 7") then return "+say: It ended with 7." end
        if last == "broken" then return "+run: echo 'half" end
        if last:find("^exit") then return "+say: Done." end
        return "-no"
    end
end

local terminal
for _, w in ipairs(UIManager._window_stack) do if w.widget.terminal then terminal = w.widget.terminal end end
check(terminal, "the plugin")
local function shown() return terminal.input_widget and terminal.input_widget:getText() or "" end
local function dialog(title) -- the front dialog, when its title has these words
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if type(w.title) == "string" and w.title:find(title, 1, true) then return w end
    end
end
local function press(d, text)
    for _, row in ipairs(d.buttons) do for _, b in ipairs(row) do if b.text == text then return b.callback() end end end
    check(false, "button " .. text)
end
local function ask(s) UIManager:broadcastEvent(Event:new("TerminalAsk", s)) end

local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
if os.getenv("ASK_MODEL") then
    add(1, function() terminal:launchApp() end)
    add(1, function() ask("چند تا پی دی اف توی دانلود دارم؟") end)
    add(20, function() shot("reads") ask("make a folder called trips in Documents") end)
    add(15, function() shot("asks") press(dialog("change something"), "Run once") end)
    add(20, function() shot("done") end)
else
    add(1, function() ask("read a") end)
    add(4, function()
        check(shown():find("cat " .. place .. "/a.txt", 1, true) or shown():gsub("\n", ""):find("a.txt", 1, true), "the command is shown")
        check(shown():find("hello", 1, true), "its output is shown")
        check(shown():find("It says hello", 1, true), "the model's sentence")
        check(not terminal.asking, "finished")
        shot("read")
        ask("delete b")
    end)
    add(2, function()
        local d = dialog("change something")
        check(d, "a yes is needed for rm")
        check(exists(place .. "/b.txt"), "nothing has run before the yes")
        shot("yes")
        if d then press(d, "Don't run") end
        check(not terminal.asking, "a no ends it")
    end)
    add(1, function()
        check(exists(place .. "/b.txt"), "nothing runs after a no")
        ask("delete it")
    end)
    add(2, function() local d = dialog("change something") if d then press(d, "Run once") end end)
    add(3, function()
        check(not exists(place .. "/b.txt"), "it runs after the yes")
        ask("leave")
    end)
    add(2, function() local d = dialog("change something") if d then press(d, "Run once") end end)
    add(3, function()
        check(terminal:atPrompt() and shown():find("It ended with 7", 1, true), "exit does not end the terminal's shell")
        ask("broken")
    end)
    add(2, function() local d = dialog("change something") check(d, "half a quote needs a yes") if d then press(d, "Run once") end end)
    add(3, function()
        check(not terminal.asking, "a command the shell can't read ends too")
        terminal:transmit("sleep 100\r")
    end)
    add(1, function() check(not terminal:atPrompt(), "a program runs") ask("read a") end)
    add(3, function()
        check(shown():find("Another program", 1, true), "it does not type into a running program")
        terminal:transmit("\003")
        shot("end")
    end)
end
add(1, function()
    log(n .. " checks, " .. failed .. " failed")
    io.stderr:write(n .. " checks, " .. failed .. " failed\n")
    UIManager:quit(0)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("ERROR", err) UIManager:quit(1) return end
        go()
    end)
end
go()
