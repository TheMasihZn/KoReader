-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every key is a whole number of q wide and high (apps/kos/ui/quantum.lua), in every mode of the keyboard, for small and large q.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local U, Dev = require("ui/uimanager"), require("device")
local Screen = Dev.screen
require("apps/kos/scaling").install(Dev)
local Quantum, Place = require("apps/kos/ui/quantum"), require("apps/kos/kbdplace")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local W, H = Screen:getWidth(), Screen:getHeight()
local zooms, pads = { "small", "normal", "large", "huge" }, { 0, 1, 3 }
local normal = Quantum.px()
local step = { small = math.max(2, math.floor(normal * 0.6)), normal = normal, large = math.floor(normal * 1.4), huge = math.floor(math.min(Screen:getWidth() / 6, Screen:getHeight() / 12) / Quantum.per(1)) } -- the largest of the program Size
local sizes = {}
require("apps/kos/systeminput").available = function() return true end
local function look(name)
    local d = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    U:show(d) d:onShowKeyboard() U:forceRePaint()
    local kb = Place.keyboard
    check(kb and kb.layout, name .. ": a keyboard") if not kb then return U:close(d) end
    local q, side = kb.key_q, nil
    for i, row in ipairs(kb.layout) do
        local wide = 0
        for _j, k in ipairs(row) do
            wide = wide + k.width
            side = side or k.width
            check(k.width % q == 0 and k.height % q == 0, name .. (": %s is %d x %d, q %d"):format(k.label or k.key, k.width, k.height, q))
            local r = k.dimen
            check(not r or r.x >= 0 and r.x + r.w <= W and r.y >= 0 and r.y + r.h <= H, name .. ": " .. (k.label or k.key) .. " lies on the screen")
        end
        if Place.mode() == "docked" then check(wide <= kb.dimen.w, name .. ": row " .. i .. " is " .. wide .. " of " .. kb.dimen.w) end
    end
    local narrow, wide = kb:_systemInputStrip(q), kb:_systemInputStrip(W)
    check(narrow.text == "⌨" and #wide.text > 3, name .. ": the phone keyboard's sign alone, or all its words")
    log(name, "q", q, "key", kb.layout[2][1].width .. "x" .. kb.layout[2][1].height, "keyboard", kb.dimen.w .. "x" .. kb.dimen.h, "screen", W .. "x" .. H)
    if Place.mode() == "docked" then sizes[#sizes + 1] = kb.layout[2][1].width * 1 end
    Screen:shot(OUT .. "/" .. TAG .. "-" .. name:gsub(" ", "-") .. ".png")
    U:close(d)
end
local steps = {}
for _i, z in ipairs(zooms) do steps[#steps + 1] = function() Quantum.set{ step = step[z], padding = 1 } Place.setMode("docked") look("docked " .. z) end end
for _i, p in ipairs(pads) do steps[#steps + 1] = function() Quantum.set{ step = normal, padding = p } Place.setMode("docked") look("padding " .. p) end end
steps[#steps + 1] = function() for i = 2, 4 do check(sizes[i] >= sizes[i - 1] or sizes[i] >= 0.9 * W / 10, "a larger q gives a larger key until the row is full: " .. sizes[i - 1] .. ", " .. sizes[i]) end Quantum.set{ step = normal, padding = 1 } end
for _i, m in ipairs{ "split", "apart", "floating" } do steps[#steps + 1] = function() Place.setMode(m) look(m) end end
steps[#steps + 1] = function() Place.setMode("reach")
    local d = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    U:show(d) d:onShowKeyboard() U:forceRePaint()
    local kb = Place.keyboard
    for _j, k in ipairs(kb.layout[1]) do check(k.width % kb.key_q == 0 and k.height % kb.key_q == 0, "reach: " .. k.width .. "x" .. k.height .. ", q " .. kb.key_q) end
    Screen:shot(OUT .. "/" .. TAG .. "-reach.png") U:close(d) Place.setMode("docked")
end
steps[#steps + 1] = function() G_reader_settings:saveSetting("keyboard_layout_default", "fa") G_reader_settings:saveSetting("keyboard_layout", "fa") look("persian") end
local function go(i)
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return U:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then check(false, tostring(err)) end
    U:scheduleIn(0.4, function() go(i + 1) end)
end
go(1)
