-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The program Modules with a pretended phone: what is missing, what was left out, and the buttons in the last row.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local Modules = require("apps/kos/modules")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

local full = "base\tbase\t82\tUniOS\t\t\nused\tmusic\t84\tMusic\t\tmusic-84|1|1\nbad\tdice\t85\tDice\tit was changed after it was made\tdice-85|1|1\nused\tdice\t83\tDice\t\tdice-83|1|1\nold\tmusic\t83\tMusic\t\tmusic-83|1|1\n" ..
    "data\timage\t78\tLinux image\t\timage-78\nmissing\tide\t78\tIntelliJ\tUniOS_79_part2.bin, UniOS_78_part2of5.bin\tide-78\ndata\tmodel\t78\tGemma language model\t\tmodel-78\n"
local text, forgiven = full, 0
Modules._device = { list = function() return text end, running = function() return 0 end, forgive = function() forgiven = forgiven + 1 text = text:gsub("bad\t", "new\t") end, folder = function() return "/sdcard/UniOS" end }

local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function window() return W.list[#W.list] end

local app
for _, a in ipairs(Registry:getApps()) do if a.id == "modules" then app = a end end
check(app, "in the list of programs")
Registry:launch(app, { force = true })
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
add(1, function()
    check(find(window(), "Put into the folder UniOS: UniOS_79_part2.bin, UniOS_78_part2of5.bin"), "the missing files are named")
    check(find(window(), "IntelliJ"), "the list")
    shot("missing")
    local b = find(window(), "Try the left out again")
    check(b and b.callback, "another chance")
    check(b and b.dimen and b.dimen.y > window().dimen.y + window().dimen.h * 0.7, "the buttons are in the last row")
    if b then b.callback() end
end)
add(1, function()
    check(forgiven == 1 and find(window(), "Close UniOS") and not find(window(), "Try the left out"), "it is used from the next start on")
    text = "base\tbase\t82\tUniOS\t\t\n"
    find(window(), "Look again").callback()
end)
add(1, function()
    check(find(window(), "Everything is there."), "all is well")
    shot("well")
    text = ""
    find(window(), "Look again").callback()
end)
add(1, function()
    check(find(window(), "only in the Android app"), "on a computer")
    local files = {}
    for i = 1, 60 do files[i] = "UniOS_" .. i .. "_part2of5.bin" end
    text = "base\tbase\t82\tUniOS\t\t\nmissing\tide\t78\tIntelliJ\t" .. table.concat(files, ", ") .. "\tide-78\n"
    find(window(), "Look again").callback()
end)
add(1, function()
    shot("many")
    local short, b = find(window(), "60 files are missing"), find(window(), "Look again")
    check(short, "many missing files: how many there are")
    check(short and b and short.dimen.y + short:getSize().h < b.dimen.y, "the text ends above the buttons")
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("FAIL", err) UIManager:quit(1) return end
        go()
    end)
end
go()
