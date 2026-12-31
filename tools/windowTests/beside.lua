-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- No text is larger than the icon beside it, the space between them is the widest character, and the font grows with each new word.
dofile(DIR .. "/pre.lua")
local UIManager, Font, Screen = require("ui/uimanager"), require("ui/font"), require("device").screen
local Blitbuffer, TextWidget = require("ffi/blitbuffer"), require("ui/widget/textwidget")
local Style, IconFont, WordIcons = require("apps/kos/winstyle"), require("apps/kos/iconfont"), require("apps/kos/wordicons")
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function now() return require("ui/time").to_us(require("ui/time").monotonic()) / 1000 end

local function size(text, face, bold)
    local t = TextWidget:new{ text = text, face = face, bold = bold, padding = 0 }
    local s = t:getSize()
    t:free()
    return s.w, s.h
end
local function ink(text)
    local w = TextWidget:new{ text = text, face = Font:getFace("cfont", 40), padding = 0 }
    local s = w:getSize()
    local bb = Blitbuffer.new(s.w, s.h, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    w:paintTo(bb, 0, 0)
    local dots = {}
    for y = 0, s.h - 1 do for x = 0, s.w - 1 do dots[#dots + 1] = bb:getPixel(x, y):getColor8().a < 128 and "1" or "0" end end
    bb:free() w:free()
    return table.concat(dots), select(2, table.concat(dots):gsub("1", "")) / #dots
end

local function pairsOf(w, out, depth) -- every row { icon, space, text }
    if type(w) ~= "table" or (depth or 0) > 25 then return out end
    for i = 1, #w do
        local a, b, c = w[i], w[i + 1], w[i + 2]
        if type(a) == "table" and type(b) == "table" and type(c) == "table" and c.text and c.face and a.getSize and b.width and not b.text then out[#out + 1] = { a, b, c } end
        pairsOf(a, out, (depth or 0) + 1)
    end
    return out
end

local dialog
local steps = {
    function()
        for _, s in ipairs{ 11, 14, 16, 20, 24 } do for _, bold in ipairs{ false, true } do
            local face = Font:getFace("cfont", s)
            local high, gap = Style.beside(face, bold)
            local _, line = size("Ág جی", face, bold)
            check(high >= line, ("size %d: icon %d, text %d"):format(s, high, line))
            for _, c in ipairs{ "W", "@", "M", "%", "ض", "ش" } do check(size(c, face, bold) <= gap, s .. ": " .. c .. " is not wider than the space") end
            check(gap <= 2 * high, "the space is one character: " .. gap .. " at " .. high)
        end end
        local title = require("ui/widget/titlebar").title_face_not_fullscreen
        check(select(2, size("Ág", title, true)) <= Style.beside(Font:getFace("cfont", 17)), "a title is not higher than the icons under it")
        -- a list with the size column alone leaves the names all its room; with dates the columns stay in line
        for _, wide in ipairs{ 300, 600 } do
            local items = { { text = "Audiobooks/", path = "/a", attr = {}, mandatory = "0 \u{F016}" }, { text = "b/", path = "/b", attr = {}, mandatory = "120 \u{F114} 1300 \u{F016}" } }
            require("apps/kos/winexplorer").decorate({ is_fm = true, width = Style.dp(wide), getCollate = function() return nil, "strcoll" end }, items)
            local few, many = items[1].mandatory_widget():getWidth(), items[2].mandatory_widget():getWidth()
            if wide == 300 then check(few < Style.dp(30) and few < many and many <= Style.dp(82), "sizes as wide as their text: " .. few .. " and " .. many)
            else check(few == many and few > Style.dp(82), "columns in line: " .. few .. " and " .. many) end
        end
        -- the row over a list in a tiny and low window: nothing lies on something else or outside
        for _, wide in ipairs{ 127, 170, 200, 260, 330 } do
            local w = Style.dp(wide)
            local fm = { embedded = true, dimen = { w = w, h = Style.dp(150) }, _nav = { back = {}, fwd = {} }, file_chooser = {}, getPathSegments = function() return { { text = "Q", path = "/Q" }, { text = "Documents" } } end }
            local head = require("apps/kos/winexplorer").header(fm)
            head.path = "/Q/Documents"
            head:paintTo(require("ffi/blitbuffer").new(w, head.height, require("ffi/blitbuffer").TYPE_BBRGB32), 0, 0)
            local buttons, ends = {}, 0
            for _, a in ipairs(head.hits) do if a.w == Style.dp(38) then buttons[#buttons + 1] = a end end
            table.sort(buttons, function(a, b) return a.x < b.x end)
            for _, a in ipairs(buttons) do
                check(a.x >= ends and a.x + a.w <= w, wide .. ": a button at " .. a.x .. " is free")
                ends = a.x + a.w
            end
            check(#buttons == (wide < 170 and 3 or 4), wide .. ": buttons " .. #buttons)
        end
        dialog = require("ui/widget/buttondialog"):new{ title = "Title of this", buttons = {
            {{ text = "Save", means = "save", callback = function() end }}, {{ text = "Copy", means = "copy", callback = function() end }},
            {{ text = "Settings", means = "settings", callback = function() end }, { text = "Delete", means = "delete", callback = function() end }}, {{ text = "ذخیره", callback = function() end }} } }
        UIManager:show(dialog)
    end,
    function()
        shot("dialog")
        local all = pairsOf(dialog, {})
        check(#all >= 4, "icons beside texts: " .. #all)
        for _, r in ipairs(all) do
            local high, wide = r[1]:getSize().h, r[2].width
            local _, gap = Style.beside(r[3].face, r[3].bold)
            local _, line = size(r[3].text, r[3].face, r[3].bold)
            check(line == high, r[3].text .. ": text " .. line .. ", icon " .. high)
            check(math.abs(wide - gap) <= 1, r[3].text .. ": space " .. wide .. ", widest character " .. gap)
        end
        UIManager:close(dialog)
        IconFont.sync(true)
        check(not IconFont.find("word.zebra"), "the word is not there yet")
        local later = IconFont.later
        local wait
        IconFont.later = function(s) wait = s return later(0.1) end
        check(WordIcons.words():typed{ word = "Zebra", lang = "en", aspect = 2.4, path = { { 0.1, 0.8 }, { 0.25, 0.2 }, { 0.6, 0.8 }, { 0.35, 0.2 }, { 0.05, 0.5 } } }, "a new word")
        local FileGate, who = require("apps/kos/filegate"), nil
        local W = WordIcons.words()
        local open = io.open
        io.open = function(path, ...) if tostring(path):find("words.jsonl", 1, true) then who = FileGate.program() end return open(path, ...) end
        W:_write{ kind = "note" }
        io.open = open
        check(who == FileGate.SYSTEM, "UniOS writes the words, whatever is open: " .. tostring(who))
        check(wait, "the font is asked for by itself")
        IconFont.later = later
    end,
    function() end,
    function()
        local char = IconFont.char("word.zebra")
        check(char, "a new word has a character")
        if not char then return end
        local dots, much = ink(char)
        check(dots ~= ink(IconFont.utf8(0x10E000)), "it is drawn, not a box")
        check(much > 0.02 and much < 0.4, "as a line: " .. much)
        UIManager:show(require("ui/widget/infomessage"):new{ show_icon = false, text = "zebra " .. char .. char .. char })
        shot("word")
        UIManager:close(UIManager:getTopmostVisibleWidget())
        local first = IconFont.address("word.zebra")
        -- a large dictionary
        local W, t = WordIcons.words(), now()
        math.randomseed(4)
        local changed = W.changed
        W.changed = nil
        for i = 1, 1500 do
            local path = {}
            for k = 1, 3 + i % 6 do path[k] = { math.random(), (math.random(3) - 0.5) / 3 } end
            local WS = require("apps/kos/wordsigns")
            local form = WS.toForm(WS.series(WS.glide(path, 2.4)))
            W:_load{ word = "w" .. i .. "x", form = form, kind = "word" }
        end
        log("1500 words made in ms", math.floor(now() - t))
        t = now() IconFont.sync(true) log("font with 1500 words, first time ms", math.floor(now() - t))
        W:_load{ word = "onemore", form = W.words.zebra.form, kind = "word" }
        t = now() IconFont.sync(true) local ms = now() - t log("one more word ms", math.floor(ms))
        W.changed = changed
        check(IconFont.address("word.zebra") == first, "an address stays")
        check(IconFont.char("word.onemore"), "one more")
        for f in lfs.dir(require("datastorage"):getDataDir() .. "/icons") do if f:find("ttf") then log(f, tostring(lfs.attributes(require("datastorage"):getDataDir() .. "/icons/" .. f, "size"))) end end
        t = now() IconFont.sync(true, function(c) check(not c, "nothing new: nothing is built") end) log("nothing new ms", math.floor(now() - t))
    end,
}
local at = 0
local function go()
    at = at + 1
    if not steps[at] then log(("beside: %d checks, %d failed"):format(n, failed)) return UIManager:quit(failed > 0 and 1 or 0) end
    local ok, err = xpcall(steps[at], debug.traceback)
    if not ok then check(false, tostring(err)) end
    UIManager:scheduleIn(1, go)
end
go()
