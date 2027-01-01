-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What was computed once is kept; "Clear space" deletes it and nothing else (masih, 2027-01-01 20:15).
dofile(DIR .. "/pre.lua")
local UIManager, time, lfs, util = require("ui/uimanager"), require("ui/time"), require("libs/libkoreader-lfs"), require("util")
local Made = require("apps/kos/made")
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then f = f + 1 L("FAIL", what) end end
local function slow(text) local e = time.now() + time.ms(20) while time.now() < e do end return text end
local function put(path, text) util.makePath(path:match("^(.*)/")) util.writeToFile(text, path) end
local root = OUT .. "/made-" .. os.time()
UIManager:scheduleIn(2, function()
    local ok, err = xpcall(function()
        check(Made.fits(2e9, 100e9) and not Made.fits(0.9e9, 100e9), "a large device: 1 GB stays free")
        check(Made.fits(1e9, 8e9) and not Made.fits(0.7e9, 8e9), "a small one: a tenth stays free")
        check(Made.name("a") ~= Made.name("b") and #Made.name("a") == 16, "names")
        Made.root = root
        local made = 0
        local function make() made = made + 1 return slow("line\nand\0bytes" .. made) end
        local a, how = Made.get("fire", "16 px\nred", make)
        check(how == "made" and made == 1, "the first time it is made")
        local b, again = Made.get("fire", "16 px\nred", make)
        check(a == b and again == "read" and made == 1, "the second time only read, byte for byte")
        Made.get("fire", "17 px", make)
        check(made == 2, "another key is another result")
        Made.get("quick", "x", function() return "y" end) Made.get("quick", "x", function() made = made + 10 return "y" end)
        check(made == 12 or Made.peek("quick", "x") == "y", "what is cheaper to make than to read may be made again")
        check(Made.get("none", "x", function() return nil end) == nil and not Made.peek("none", "x"), "no result is not kept")
        local large = ("picture\0"):rep(50000)
        Made.get("fire", "large", function() return slow(large) end)
        local file = Made.under(root .. "/cache/made/fire")
        local sum = 0 for _i, p in ipairs(file) do sum = sum + lfs.attributes(p, "size") end
        check(Made.peek("fire", "large") == large and sum < 20000, "a large one is packed: " .. #large .. " in " .. sum)
        Made.drop("fire", "17 px")
        check(not Made.peek("fire", "17 px") and Made.peek("fire", "16 px\nred"), "done with one: only it goes")
        -- next to what is made again lies what is not
        local stays = { "/cache/inside/1/page.html", "/cache/taken/letter.txt", "/cache/tasks/out", "/settings/wall/arrangement.lua", "/settings.reader.lua", "/icons/own.svg", "/cache/wallpaper-notes.txt" }
        local goes = { "/cache/kos-icons/drawn.bin", "/cache/kos-icons/words/w.svg", "/cache/lastframe/dice.png", "/settings/wall/t-1.still", "/cache/kosThumbs/a.png", "/cache/wallpaper-10x10-day.raw", "/cache/cr3cache/b.cr3" }
        for _i, p in ipairs(stays) do put(root .. p, "mine") end
        for _i, p in ipairs(goes) do put(root .. p, "made again") end
        os.execute(("ln -s '%s/icons' '%s/cache/lastframe/link'"):format(root, root))
        local parts, all = Made.sizes()
        check(all >= 10 * #goes, "it says how much: " .. all)
        check(parts[1].bytes >= parts[2].bytes, "the largest first")
        local count, bytes = Made.clear()
        check(bytes == all and count >= #goes + 1, "that much was freed: " .. bytes .. " of " .. all)
        for _i, p in ipairs(goes) do check(not lfs.attributes(root .. p), "gone: " .. p) end
        for _i, p in ipairs(stays) do check(util.readFromFile(root .. p) == "mine", "stays: " .. p) end
        check(select(2, Made.sizes()) == 0, "nothing is left of it")
        check(Made.get("fire", "16 px\nred", make) and Made.peek("fire", "16 px\nred"), "it is made again when it is needed")
        Made.root = nil
        -- the real one: every icon of the screen is made again
        require("apps/kos/appregistry"):launch(require("apps/kos/appregistry").app("wall")) UIManager:forceRePaint()
        Made.clear() UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        local shown
        local show = UIManager.show
        UIManager.show = function(s, w, ...) shown = w return show(s, w, ...) end
        put(require("datastorage"):getDataDir() .. "/cache/made/test/x", "12345")
        UIManager:broadcastEvent(require("ui/event"):new("KosClearSpace"))
        check(shown and tostring(shown.text):find("Free ") and shown.ok_text == "Clear space", "the button asks: " .. tostring(shown and shown.text))
        UIManager:forceRePaint() require("device").screen:shot(OUT .. "/" .. TAG .. "-ask.png")
        if shown and shown.ok_callback then shown.ok_callback() end
        check(not lfs.attributes(require("datastorage"):getDataDir() .. "/cache/made/test/x"), "and does it")
    end, debug.traceback)
    check(ok, tostring(err))
    L(("%d checks, %d failed"):format(n, f))
    UIManager:quit(f == 0 and 0 or 1)
end)
