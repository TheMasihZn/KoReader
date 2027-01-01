-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The clock on the taskbar opens Quick settings in every state: in the file browser, in a book that another app opened
-- (the book is built before the file browser closes), after a book that failed to close, and with the plugin switched off.
dofile(DIR .. "/pre.lua")
local UIManager, Geom = require("ui/uimanager"), require("ui/geometry")
local Style, Loader, Taskbar = require("apps/kos/winstyle"), require("pluginloader"), require("apps/kos/wintaskbar")
local ReaderUI, FM = require("apps/reader/readerui"), require("apps/filemanager/filemanager")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function count() local c = 0 for _ in pairs(Loader.loaded_plugins) do c = c + 1 end return c end

-- a touch on the clock of a bar that is painted now; returns the programs it opened
local function clock(what)
    local w = require("device").screen:getWidth()
    local bar = Taskbar:new{ width = w }
    bar:paintTo(require("ffi/blitbuffer").new(w, Taskbar.height()), 0, 0)
    local right = require("apps/kos/ui/focus").hand() ~= "left"
    local opened, send = {}, UIManager.broadcastEvent
    UIManager.broadcastEvent = function(ui, e) if e.handler == "onKosOpenApp" then opened[#opened + 1] = e.args[1] return end return send(ui, e) end
    local x = right and Style.dp(40) or w - Style.dp(40)
    local ok, err = pcall(bar._touch, bar, { ges = "tap", pos = Geom:new{ x = x, y = math.floor(Taskbar.height() * 3 / 4), w = 0, h = 0 } }, "tap")
    UIManager.broadcastEvent = send
    check(ok, what .. ": no error: " .. tostring(err))
    return opened[1]
end

local f = io.open(OUT .. "/" .. TAG .. ".txt", "w") f:write(("word "):rep(500)) f:close()
local file = OUT .. "/" .. TAG .. ".txt"
require("document/credocument").getEPubCFIFromXPointer = function() end
local before
local steps = {
    function() before = count() check(clock("files") == "quicktoggles", "files: Quick settings open") end,
    function() ReaderUI:doShowReader(file) end, -- as device/android/device.lua does for a file from another app
    function()
        check(ReaderUI.instance and not FM.instance, "the book is open, the file browser is closed")
        check(count() >= before, "the book's plugins are there: " .. count() .. " of " .. before)
        for name, p in pairs(Loader.loaded_plugins) do if p.ui and p.ui ~= ReaderUI.instance then check(false, name .. " belongs to the closed file browser") end end
        check(clock("book") == "quicktoggles", "book: Quick settings open")
    end,
    function()
        local r = ReaderUI.instance
        local close = r.closeDocument
        r.closeDocument = function() error("made by the test") end
        check(not pcall(r.onClose, r), "closing fails")
        r.closeDocument = close
        check(clock("failed close") == "quicktoggles", "failed close: Quick settings open")
        r:onClose()
        check(count() == 0, "a closed book leaves no plugins: " .. count())
        r:showFileManager(file)
    end,
    function()
        check(count() == before, "the file browser has its plugins again")
        local quick = Loader.loaded_plugins.quicktoggles
        Loader.loaded_plugins.quicktoggles = nil
        check(clock("switched off") == nil, "switched off: nothing opens")
        local seen for _, w in ipairs(UIManager._window_stack) do seen = seen or tostring(w.widget.text or ""):find("isn't loaded", 1, true) and w.widget end
        check(seen, "switched off: a message says so")
        if seen then UIManager:close(seen) end
        Loader.loaded_plugins.quicktoggles = quick
    end,
}
local function run(i)
    if not steps[i] then log(TAG, n .. " checks, " .. failed .. " failed") UIManager:quit(failed == 0 and 0 or 1) return end
    local ok, err = xpcall(steps[i], debug.traceback) if not ok then check(false, err) end
    UIManager:scheduleIn(1.5, function() run(i + 1) end)
end
run(1)
