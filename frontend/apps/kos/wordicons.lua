-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The words' characters (apps/kos/wordsigns.lua) on this device: every word typed on a UniOS keyboard or on the phone's gets
one by itself (apps/kos/wordfeed.lua), and any word has one as an icon.

    WordIcons.install()          listens to the keyboards, unless the user switched it off (setting kos_words_auto)
    WordIcons.words()            the store, <home>/kosMagic/words.jsonl
    WordIcons.of(word)           the character of a word, typed or not; nil if it has no line
    WordIcons.file(word|record)  the same as an SVG file, black ink on nothing: for AppIcons.widget, Style.paintIcon, a ring
    IconFont.char("word.hello")  the same as a character of the system's font, which is built again after each new word
    WordIcons.watch(fn)          fn(record) after each new one; returns a function that ends it
]]

local AppIcons = require("apps/kos/appicons")
local WordFeed = require("apps/kos/wordfeed")
local WordSigns = require("apps/kos/wordsigns")

local WordIcons = {}

local words, feed
local watchers = {}

--- The keys of a layout file of UniOS's keyboard, for a language nobody has typed in yet.
local function board(lang)
    local ok, layout = pcall(require, "ui/data/keyboardlayouts/" .. lang .. "_keyboard")
    if not ok or type(layout) ~= "table" or not layout.keys then return end
    local SwipeType = require("apps/kos/swipetype")
    local keys = {}
    for r = 1, 3 do
        local wide, at = 0, 0
        for _, k in ipairs(layout.keys[r] or {}) do wide = wide + (k.width or 1) end
        for _, k in ipairs(layout.keys[r] or {}) do
            local c = k[2]
            c = type(c) == "table" and c[1] or c
            if type(c) == "string" and #SwipeType.chars(c) == 1 and SwipeType.isLetter(c) then
                keys[SwipeType.lower(c)] = { (at + (k.width or 1) / 2) / wide, (r - 0.5) / 3 }
            end
            at = at + (k.width or 1)
        end
    end
    return keys
end

function WordIcons.words()
    if not words then
        local dir = require("apps/kos/home").get() .. "/kosMagic"
        -- what one types is kept by UniOS, whichever program is open: no question about it
        local FileGate = require("apps/kos/filegate")
        FileGate.as(FileGate.SYSTEM, function() require("util").makePath(dir) end)
        words = WordSigns.new(dir .. "/words.jsonl", { device = tostring(require("device").model or "device") })
        local write = words._write
        words._write = function(self, r) FileGate.as(FileGate.SYSTEM, function() write(self, r) end) end
        words.changed = function() require("apps/kos/iconfont").later(5) end
    end
    return words
end

function WordIcons.of(word)
    local W = WordIcons.words()
    local r = W:icon(word)
    if r or W.words[WordSigns.fold(word)] then return r end
    local langs = { "en", "fa" }
    for _, l in ipairs(G_reader_settings:readSetting("keyboard_layouts") or {}) do langs[#langs + 1] = l:sub(1, 2) end
    for _, lang in ipairs(langs) do
        if not W.boards[lang] then
            local keys = board(lang)
            if keys then W:keepBoard(lang, keys, 2.4) end
        end
    end
    return W:icon(word)
end

function WordIcons.file(what)
    local r = type(what) == "table" and what or WordIcons.of(what)
    if not r then return nil end
    local dir = require("datastorage"):getDataDir() .. "/cache/kos-icons/words"
    local file = ("%s/%s.svg"):format(dir, require("ffi/sha2").md5(r.form))
    if require("libs/libkoreader-lfs").attributes(file, "mode") ~= "file" then
        require("util").makePath(dir)
        local f = io.open(file, "wb")
        if not f then return nil end
        f:write(WordSigns.svg(r.series))
        f:close()
    end
    return file
end

--- The word's character becomes the icon of a program.
function WordIcons.useFor(record, app) return AppIcons.save("kos.app." .. app.id, WordSigns.svg(record.series)) end

function WordIcons.watch(fn)
    watchers[fn] = true
    return function() watchers[fn] = nil end
end

local function typed(entry)
    -- a character the user made themselves for just this word is enough
    for _, r in ipairs(require("apps/kos/thumbinput").alphabet():list()) do
        if #r.meaning == 1 and WordSigns.fold(r.meaning[1]) == WordSigns.fold(entry.word) then return end
    end
    local r = WordIcons.words():typed(entry)
    if r then for fn in pairs(watchers) do pcall(fn, r) end end
end

function WordIcons.isOn() return G_reader_settings:nilOrTrue("kos_words_auto") end

function WordIcons.install()
    if WordIcons.isOn() and not feed then feed = WordFeed.subscribe(typed)
    elseif feed and not WordIcons.isOn() then WordFeed.unsubscribe(feed) feed = nil end
end

function WordIcons.setOn(on)
    G_reader_settings:saveSetting("kos_words_auto", on)
    WordIcons.install()
end

return WordIcons
