-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Stand-alone checks for the pure-Lua parts of the corridor plugins.
Runs on any Lua 5.1-5.4 / LuaJIT without KOReader:

    lua tools/corridor/test.lua            (from the repository root)
]]

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local Optimizer = dofile("plugins/keyboardlayout.koplugin/optimizer.lua")
local QTree = dofile("plugins/q.koplugin/qtree.lua")

-- Optimizer ---------------------------------------------------------------
do
    local r = assert(Optimizer.run{ iters = 100000, restarts = 6, seed = 42 })
    local q = Optimizer.stats(r, r.qwerty)
    local o = Optimizer.stats(r, r.best)
    print(("optimizer: QWERTY %.1f ms/char, optimized %.1f ms/char"):format(q.cost, o.cost))
    -- reference numbers of LaTeX/keyboard/optimize.lua on the built-in sample
    check(math.abs(q.cost - 107.0) < 0.05, "QWERTY cost should be 107.0 ms/char, got " .. q.cost)
    check(o.cost < 52, "optimized cost should be about 50 ms/char, got " .. o.cost)
    check(math.abs(q.home - 0) >= 0, "stats computed")
    local layout = Optimizer.layoutString(r.best)
    check(#layout == 30, "layout has 30 keys")
    local sorted1, sorted2 = {}, {}
    for c in layout:gmatch(".") do sorted1[#sorted1 + 1] = c end
    for c in Optimizer.QWERTY:gmatch(".") do sorted2[#sorted2 + 1] = c end
    table.sort(sorted1); table.sort(sorted2)
    check(table.concat(sorted1) == table.concat(sorted2), "layout is a permutation of QWERTY")

    local fixed = assert(Optimizer.run{ iters = 20000, restarts = 2, seed = 7, fix = ",./;" })
    local fl = Optimizer.layoutString(fixed.best)
    for _, k in ipairs({ ",", ".", "/", ";" }) do
        check(fl:find(k, 1, true) == Optimizer.QWERTY:find(k, 1, true), "fixed key " .. k .. " stays")
    end
    local none, err = Optimizer.run{ text = "1234 !!" }
    check(none == nil and err, "empty corpus is an error")
    local report = Optimizer.report(r)
    check(report:find("estimated travel time saved", 1, true), "report has summary")
end

-- QTree -----------------------------------------------------------------------
local function fakeFs(files)
    local hashed = 0
    return {
        walk = function(_, cb)
            local rels = {}
            for rel in pairs(files) do rels[#rels + 1] = rel end
            table.sort(rels)
            for _, rel in ipairs(rels) do cb(rel, #files[rel].data, files[rel].mtime) end
        end,
        md5 = function(abs)
            hashed = hashed + 1
            local rel = abs:match("^[^/]+/(.*)$")
            -- not a real md5, only needs to be equal for equal data
            local h = 0
            for i = 1, #files[rel].data do h = (h * 31 + files[rel].data:byte(i)) % 4294967291 end
            return ("%032x"):format(h)
        end,
        hashed = function() return hashed end,
    }
end

do
    local files = {
        ["a.txt"] = { data = "alpha", mtime = 1 },
        ["dir/b.tex"] = { data = "beta", mtime = 2 },
        [".q/sessions/x/manifest.tsv"] = { data = "meta", mtime = 3 },
        ["dir/c.pdf.qpart"] = { data = "half", mtime = 4 },
    }
    local fs = fakeFs(files)
    local cache = {}
    local m, stats = QTree.scan(fs, "Q", cache)
    check(stats.files == 2, "scan skips .q metadata")
    check(m["a.txt"] and m["dir/b.tex"] and not m[".q/sessions/x/manifest.tsv"], "manifest paths")
    check(fs.hashed() == 2, "first scan hashes every file")
    QTree.scan(fs, "Q", cache)
    check(fs.hashed() == 2, "second scan uses the cache")
    files["a.txt"] = { data = "alpha2", mtime = 5 }
    QTree.scan(fs, "Q", cache)
    check(fs.hashed() == 3, "changed file is rehashed")

    local text = QTree.serialize(m)
    local back = QTree.parse(text)
    check(QTree.serialize(back) == text, "serialize/parse round trip")
    check(QTree.parse("garbage\n#comment\n")["garbage"] == nil, "broken lines skipped")

    local A = { ["x"] = { md5 = "aa", size = 1, mtime = 1 }, ["y"] = { md5 = "bb", size = 1, mtime = 1 },
                ["z"] = { md5 = "cc", size = 1, mtime = 1 } }
    local B = { ["x"] = { md5 = "aa", size = 1, mtime = 2 }, ["y"] = { md5 = "b2", size = 1, mtime = 1 } }
    local state = QTree.entangle{ fold5 = A, pc = B }
    check(#state.entangled == 1 and state.entangled[1] == "x", "x entangled (mtime ignored)")
    check(#state.diverged == 1 and state.diverged[1] == "y", "y diverged")
    check(#state.partial == 1 and state.partial[1] == "z", "z partial")
    check(math.abs(state.ratio - 1 / 3) < 1e-9, "ratio 1/3")
    check(QTree.entangle{}.ratio == 1, "empty Q is fully entangled")
    check(QTree.report(state):find("missing on pc", 1, true), "report names the missing instance")

    check(QTree.instanceId("SM F946B", "koreadersecondinstance") == "SM_F946B-koreadersecondinstance", "instance id")
    check(QTree.isVolatileAppCache("apps/koreader/cache/page1.dat") and QTree.isVolatileAppCache("apps/koreader/ota/update.tar"), "app caches stay out of Q")
    check(not QTree.isVolatileAppCache("apps/koreader/settings.reader.lua"), "app settings stay in Q")
    local json = QTree.presence{ b = 2, a = 'q"\n' }
    check(json == '{\n  "a": "q\\"\\n",\n  "b": 2\n}\n', "presence json escaping and order")
end

-- latexsym (LaTeX -> Unicode, port of LaTeX/src/Main.java) ---------------------
do
    local latexsym = dofile("plugins/latexsymbols.koplugin/latexsym.lua")
    check(latexsym.compile("\\alpha + \\beta \\leq \\gamma \\rightarrow \\infty") == "α + β ≤ γ → ∞", "greek and relations")
    check(latexsym.compile("\\linev\\lineh[3]\\vsource\\lineh[5]\\resistance\\lineh\\linev") == "¦---⏲-----w-¦", "circuit repeats")
    check(latexsym.compile("\\foo \\alpha[2] x") == "\\foo α x", "unknown command kept, count ignored")
    for _, s in ipairs(latexsym.SYMBOLS) do
        if not s[1]:find(" ", 1, true) then
            check(latexsym.compile("\\" .. s[1]) == s[2], "symbol \\" .. s[1])
        end
    end
end

-- KeyGate (which hardware keys KOReader keeps on Android) -----------------------
do
    local KeyGate = dofile("frontend/device/android/keygate.lua")
    local event_map = dofile("frontend/device/android/event_map.lua")
    local reader = { event_map = event_map, volume_keys_in_use = true }
    local browser = { event_map = event_map, volume_keys_in_use = false }
    local D = KeyGate.decide
    check(D(4, 0, browser) == true, "Back is always KOReader's (it walks its own stack, then closes)")
    check(D(24, 0, browser) == false and D(25, 0, browser) == false, "volume goes to Android in the file browser")
    check(D(24, 0, reader) == true and D(25, 0, reader) == true, "volume turns pages in the reader")
    check(D(29, 0, browser) == true, "mapped letter A stays in KOReader")
    check(D(29, 0x10000, browser) == false, "Meta+A is a system shortcut")
    check(D(61, 0, reader) == false and D(57, 0, reader) == false, "Tab and Alt (unmapped) go to Android: Alt+Tab works")
    check(D(164, 0, reader) == false and D(85, 0, reader) == false, "mute and media keys go to Android")
    check(D(29, 0, {}) == false, "no event map: nothing to keep")

    local ctx = reader
    local gate = KeyGate.new(function() return ctx end)
    check(gate:filter(24, KeyGate.ACTION_DOWN, 0, 0) == true, "volume down-press kept while reading")
    ctx = browser -- the reader closes while the key is held
    check(gate:filter(24, KeyGate.ACTION_DOWN, 0, 1) == true, "repeat follows its first press")
    check(gate:filter(24, KeyGate.ACTION_UP, 0, 0) == true, "release follows its press: no half key strokes")
    check(gate:filter(24, KeyGate.ACTION_DOWN, 0, 0) == false, "next press decides anew")
    check(gate:filter(24, KeyGate.ACTION_UP, 0, 0) == false, "and its release follows it")
    check(next(gate.held) == nil, "no key left held")
end

-- Dock (no UI element hidden under another) -----------------------------------
do
    local Dock = dofile("frontend/ui/dock.lua")
    local function tiles(p, w, h, what)
        local r = { p.content, p.dialog, p.keyboard }
        local total = 0
        for i = 1, 3 do
            total = total + r[i].h
            check(r[i].x == 0 and r[i].w == w and r[i].h >= 0, what .. ": strip " .. i .. " spans the width")
            for j = i + 1, 3 do
                check(not Dock.intersects(r[i], r[j]), what .. ": strips " .. i .. " and " .. j .. " do not overlap")
            end
        end
        check(total == h, what .. ": strips fill the screen")
        check(p.content.y == 0 and p.dialog.y == p.content.h and p.keyboard.y == p.content.h + p.dialog.h, what .. ": top to bottom")
    end
    local p = Dock.plan(1812, 2176, 700, 300)
    tiles(p, 1812, 2176, "Fold unfolded")
    check(p.content.h == 1176 and p.keyboard.y == 1476, "content gets what keyboard and dialog leave")
    tiles(Dock.plan(904, 2316, 760, 0), 904, 2316, "keyboard alone")
    local big = Dock.plan(1812, 2176, 967, 2682)
    tiles(big, 1812, 2176, "dialog taller than the screen")
    check(big.dialog.h == 0 and big.content.h == 1209 and big.keyboard.y == 1209,
        "too tall a dialog stays in the content area; the keyboard keeps its strip")
    local tight = Dock.plan(1000, 1000, 600, 200)
    check(tight.dialog.h == 0 and tight.content.h == 400, "a strip that would leave content under 25% is not given")
    local ok = Dock.plan(1000, 1000, 500, 250)
    check(ok.dialog.h == 250 and ok.content.h == 250, "exactly 25% left for content: the dialog gets its strip")
    check(Dock.intersects({x=0,y=0,w=10,h=10}, {x=5,y=5,w=10,h=10}), "overlap is detected")
    check(not Dock.intersects({x=0,y=0,w=10,h=10}, {x=0,y=10,w=10,h=10}), "touching edges do not overlap")
end

-- Quick settings tiles (Android notification-shade toggles) ---------------------
dofile("tools/corridor/quicktiles_test.lua")(check)

-- Windows look (desktop, taskbar, Start menu) ------------------------------------
dofile("tools/corridor/winlook_test.lua")(check)
dofile("tools/corridor/grid_test.lua")(check)
dofile("tools/corridor/appicons_test.lua")(check)
dofile("tools/corridor/winexplorer_test.lua")(check)
dofile("tools/corridor/choosefile_test.lua")(check)
dofile("tools/corridor/lastframe_test.lua")(check)
dofile("tools/corridor/gaze_test.lua")(check)
dofile("tools/corridor/uiparts_test.lua")(check)

-- Saved functions: their examples, on the code -----------------------------------
dofile("tools/corridor/functioncases_test.lua")(check)

-- Controls around the hand, the keyboard that is always open ----------------------
dofile("tools/corridor/focus_test.lua")(check)

-- Q lists as a folder tree ------------------------------------------------------
dofile("tools/corridor/qtree_tree_test.lua")(check)

-- Q emoji and "all one" ---------------------------------------------------------
dofile("tools/corridor/qemoji_test.lua")(check)

-- Q policy, NFC tags, NFC mailbox -----------------------------------------------
dofile("tools/corridor/qrules_test.lua")(check)

print(("%d checks, %d failures"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
