-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every icon is a character of any text, and a new icon becomes one by itself (functions/iconFont.function).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local TextWidget = require("ui/widget/textwidget")
local IconFont, AppIcons = require("apps/kos/iconfont"), require("apps/kos/appicons")
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

--- A text drawn by UniOS as rows of dark (1) and light (0), or nil when it is empty.
local function drawn(text, size)
    local w = TextWidget:new{ text = text, face = Font:getFace("cfont", size or 40), fgcolor = Blitbuffer.COLOR_BLACK, padding = 0 }
    local s = w:getSize()
    local bb = Blitbuffer.new(s.w, s.h, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    w:paintTo(bb, 0, 0)
    local ink, rows = 0, {}
    for y = 0, s.h - 1 do
        local row = {}
        for x = 0, s.w - 1 do
            local dark = bb:getPixel(x, y):getColor8().a < 128
            row[x + 1] = dark and "1" or "0"
            if dark then ink = ink + 1 end
        end
        rows[y + 1] = table.concat(row)
    end
    bb:free() w:free()
    return table.concat(rows, "\n"), ink / math.max(1, s.w * s.h), s.w
end

local SQUARE = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48"><path fill="#000" d="M8 8L40 8L40 40L8 40Z"/></svg>\n'
local RING = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48"><path fill="#000" d="M4 4L44 4L44 44L4 44Z"/><path fill="#fff" d="M10 10L38 10L38 38L10 38Z"/></svg>\n'
local played, ringed, address
local steps = {
    function()
        check(IconFont.char("play") and #IconFont.char("play") == 4, "Play has a character")
        local none = drawn(IconFont.utf8(0x10E000))
        played = drawn(IconFont.char("play"))
        local other, ink = drawn(IconFont.char("pause"))
        check(played ~= none and other ~= none and played ~= other, "it is drawn as an icon, not as a box")
        check(ink > 0.03 and ink < 0.6, "with some ink: " .. ink)
        local _, _, wide = drawn("A" .. IconFont.char("play") .. "B")
        local _, _, narrow = drawn("AB")
        check(wide > narrow, "between letters too")
        UIManager:show(require("ui/widget/infomessage"):new{ show_icon = false, text = "Icons in a text: " .. IconFont.char("play") .. " Play  "
            .. IconFont.char("pause") .. " Pause  " .. IconFont.char("folder") .. " Folder\n" .. IconFont.char("kos.app.gemma") .. " Gemma  "
            .. IconFont.char("kos.app.dice") .. " Dice  " .. IconFont.char("koreader.home") .. " پخش " .. IconFont.char("play") })
    end,
    function() shot("text") UIManager:close(UIManager:getTopmostVisibleWidget()) end,
    -- an icon that was not there before
    function()
        check(not IconFont.find("kos.line.madeUp"), "not there yet")
        AppIcons.save("kos.line.madeUp", SQUARE)
    end,
    function() end, function() end, function() end,
    function()
        address = IconFont.address("kos.line.madeUp")
        check(address == IconFont.text(require("apps/kos/iconshare").claim("kos.line.madeUp", {})), "found by itself, with an address: " .. tostring(address))
        local _, ink = drawn(IconFont.char("kos.line.madeUp") or "")
        check(ink > 0.3, "and drawn: " .. ink)
        AppIcons.save("kos.menu.play", RING) -- instead of a built-in one
    end,
    function() end, function() end, function() end,
    function()
        check(IconFont.address("kos.line.madeUp") == address, "its address stays")
        ringed = drawn(IconFont.char("play"))
        check(ringed ~= played, "a replaced icon is replaced in every text, at the same address")
        AppIcons.reset("kos.menu.play")
        AppIcons.reset("kos.line.madeUp")
    end,
    function() end, function() end, function() end,
    function()
        check(drawn(IconFont.char("play")) == played, "and back")
        check(IconFont.address("kos.line.madeUp") == address, "the address of an icon that is gone stays taken")
        AppIcons.save("kos.line.another", SQUARE)
    end,
    function() end, function() end, function() end,
    function()
        check(IconFont.address("kos.line.another") == IconFont.text(require("apps/kos/iconshare").claim("kos.line.another", {})), "the next one gets its own address: " .. tostring(IconFont.address("kos.line.another")))
        local fonts = 0
        for f in lfs.dir(AppIcons.userDir()) do if f:match("%.ttf$") then fonts = fonts + 1 end end
        check(fonts == 1, "only one font is kept: " .. fonts)
        IconFont.sync(true, function(changed) check(not changed, "nothing new: nothing is built") end)
        require("apps/kos/iconeditor").open{ name = "kos.app.gemma", title = "Gemma", about = "Opens: Gemma" }
    end,
    function() shot("editor") end,
}
local i = 0
local function nxt()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("FAIL step", i, err) end
    UIManager:scheduleIn(1, nxt)
end
nxt()
