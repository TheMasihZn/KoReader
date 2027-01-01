-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Characters beside the symbols of Holy Cart, one set of icons for all devices, and icon or word by what tells more.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local AppIcons, IconFont, Characters = require("apps/kos/appicons"), require("apps/kos/iconfont"), require("apps/kos/characters")
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function read(p) local f = io.open(p, "rb") if not f then return nil end local s = f:read("*a") f:close() return s end

-- a Q of its own, with what another device of masih told
local Q = OUT .. "/q-" .. TAG
os.execute("rm -rf '" .. Q .. "' && mkdir -p '" .. Q .. "/.q/icons/svg'")
G_reader_settings:saveSetting("q_root", Q)
G_reader_settings:saveSetting("q_instance_id", "here")
local RING = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48"><path fill="#000" d="M4 4L44 4L44 44L4 44Z"/><path fill="#fff" d="M10 10L38 10L38 38L10 38Z"/></svg>\n'
local ring = require("ffi/sha2").md5(RING)
local function put(p, s) local f = io.open(p, "wb") f:write(s) f:close() end
put(Q .. "/.q/icons/svg/" .. ring .. ".svg", RING)
put(Q .. "/.q/icons/tablet.icons", "100\tkos.line.fromTablet\t" .. ring .. "\tU+102345\town\n100\tkos.app.onlyThere\t" .. ring .. "\tU+102346\tprogram\n")

local window, state
local function panel(w) -- the panel of the icon window, wherever it lies in it
    local found
    local function look(x, depth)
        if type(x) ~= "table" or depth > 12 or found then return end
        if x.hits and x.draw then found = x return end
        for i = 1, #x do look(x[i], depth + 1) end
    end
    look(w, 0)
    return found
end
local function hold(on) return function() end end
local steps = {
    function() IconFont.sync(true) end,
    hold(),
    function()
        check(AppIcons.userFile("kos.line.fromTablet"), "the other device's icon is here")
        check(IconFont.address("kos.line.fromTablet") == "U+102345", "with its address: " .. tostring(IconFont.address("kos.line.fromTablet")))
        check(IconFont.address("kos.app.onlyThere") == "U+102346" and not AppIcons.userFile("kos.app.onlyThere"), "a program that is only there: in the font, not in the way")
        AppIcons.save("kos.app.files", RING)
        AppIcons.reset("kos.line.fromTablet")
        IconFont.sync(true)
        local j = read(Q .. "/.q/icons/here.icons") or ""
        check(j:find("\tkos.app.files\t" .. ring .. "\tU+100", 1, true), "told to the others: " .. j)
        check(j:find("\tkos.line.fromTablet\t-\tU+102345\town", 1, true), "also what was taken away")
        IconFont.sync(true)
        check(read(Q .. "/.q/icons/here.icons") == j, "told once")
        AppIcons.reset("kos.app.files")
        require("pluginloader"):getPluginInstance("characters"):launchApp()
    end,
    function()
        window = UIManager:getTopmostVisibleWidget()
        shot("all")
        local p = panel(window)
        check(p, "the program Characters opens")
    end,
    function()
        UIManager:close(window)
        window = require("apps/kos/iconeditor").open{ title = "Characters", about = "Characters and symbols", family = "arrows" }
    end,
    function()
        shot("arrows")
        local p = panel(window)
        local at = {}
        for _, h in ipairs(p and p.hits or {}) do if h.hold then at[#at + 1] = h end end
        check(#at >= 9, "a page of arrows: " .. #at)
        if at[5] then at[5].tap() end
    end,
    function()
        shot("picked")
        local input, copied = require("device").input, nil
        local before = input.setClipboardText
        input.setClipboardText = function(t) copied = t end
        local p = panel(window)
        for _, h in ipairs(p.hits) do if not h.hold and h.w > p.width * 0.8 and h.y > p.dimen.y + p.height * 0.6 then h.tap() break end end
        input.setClipboardText = before
        check(copied and #copied >= 2, "copied: " .. tostring(copied))
        UIManager:close(window)
        window = require("apps/kos/iconeditor").open{ name = "kos.app.files", title = "Files", about = "Opens: Files", family = "nature" }
    end,
    function()
        local p = panel(window)
        for _, h in ipairs(p.hits) do if h.hold then h.tap() break end end
    end,
    function()
        shot("icon")
        local p = panel(window)
        -- "Use this icon": the left one of two in the row before the last
        local best
        for _, h in ipairs(p.hits) do if not h.hold and h.w > p.width * 0.4 and h.w < p.width * 0.6 and h.x < p.dimen.x + p.width * 0.2 and h.y > p.dimen.y + p.height * 0.7 then best = best or h end end
        check(best, "there is a button for it")
        if best then best.tap() end
        check(AppIcons.userFile("kos.app.files") and (read(AppIcons.userFile("kos.app.files")) or ""):find("<path", 1, true), "a character is the icon of a program now")
        AppIcons.reset("kos.app.files")
    end,
    function()
        -- icon and word, too narrow for both
        local ButtonTable = require("ui/widget/buttontable")
        local Frame = require("ui/widget/container/framecontainer")
        local function make(w, words)
            local row = {}
            for _, x in ipairs(words) do row[#row + 1] = { text = x[1], means = x[2], callback = function() end } end
            return ButtonTable:new{ width = w, buttons = { row, {} }, windows_look = true }
        end
        local names = { { "Parameters", "parameters" }, { "Reset", "reset" }, { "Dictionary", "dictionary" }, { "Notification", "notification" } }
        local ways = {}
        for _, dp in ipairs{ 720, 400, 340, 300, 260, 200, 150, 110 } do
            local t = make(require("apps/kos/winstyle").dp(dp), names)
            local out = {}
            for _, line in ipairs(t.buttons_layout) do for _, b in ipairs(line) do out[#out + 1] = b.told_by or "fits" end end
            ways[dp] = table.concat(out, " ")
            log(dp, ways[dp])
            t:free()
        end
        check(ways[720] == "fits fits fits fits", "enough room: nothing is decided")
        local row = { fits = 0, icon = 0 }
        for dp, way in pairs(ways) do
            check(way == "fits fits fits fits" or way == "icon icon icon icon", dp .. ": one decision for the whole row, " .. way)
            row[way:match("%a+")] = row[way:match("%a+")] + 1
        end
        check(row.fits > 0 and row.icon > 0 and ways[110]:find("icon"), "too narrow: the icons alone")
        local group = require("ui/widget/verticalgroup"):new{ align = "left" }
        for _, dp in ipairs{ 720, 400, 340, 300, 260, 200, 150, 110 } do group[#group + 1] = make(Screen:scaleBySize(dp), names) end
        window = Frame:new{ background = require("ffi/blitbuffer").COLOR_WHITE, group }
        UIManager:show(window)
    end,
    function() shot("narrow") UIManager:close(window) end,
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
