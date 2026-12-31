-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Stand-alone tests for pop-up window scaling, keyboard metrics, live LaTeX preview,
and Android-style Quick Toggles. Runs on stock Lua 5.1-5.4 or LuaJIT without KOReader:

    lua tools/corridor/kos_ui_test.lua    (from D:\koreader-kos)
]]

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local Scaling = dofile("frontend/apps/kos/scaling.lua")
local LatexPreview = dofile("frontend/apps/kos/latexpreview.lua")
local QuickTiles = dofile("frontend/apps/kos/quicktiles.lua")

-- 1. Pop-up window proportional scaling ---------------------------------------
do
    -- Fold 5 cover screen (904x2316 @ 360 dpi): fullscreen unchanged (1.0)
    check(Scaling.windowFitScale(904, 2316, 360, true, 904, 2316) == 1.0, "Fold cover full screen stays 1.0")
    -- Fold 5 unfolded (1812x2176 @ 360 dpi): fullscreen unchanged (1.0)
    check(Scaling.windowFitScale(1812, 2176, 360, true, 1812, 2176) == 1.0, "Fold unfolded full screen stays 1.0")
    -- Real Fold 5 pop-up window (815x979 on 1812x2176 @ 360 dpi): shrinks to ~0.45!
    local fold_pop = Scaling.windowFitScale(815, 979, 360, true, 1812, 2176)
    check(fold_pop < 0.50 and fold_pop >= 0.42, "Fold 5 pop-up 815x979 scales down to ~0.45, got " .. fold_pop)
    -- Android pop-up window without display size (540x720 @ 420 dpi = 205x274 dp): shrinks cleanly (~0.60)
    local pop = Scaling.windowFitScale(540, 720, 420, true)
    check(pop < 0.70 and pop > 0.50, "Pop-up 540x720 @ 420dpi scales down proportionally, got " .. pop)
    -- Very tiny pop-up hits the safe readability floor (0.42)
    local tiny = Scaling.windowFitScale(240, 320, 420, true)
    check(math.abs(tiny - Scaling.POPUP_MIN_SCALE) < 1e-9, "Tiny pop-up clamps to floor 0.42, got " .. tiny)
    -- Opt-out flag disables scaling
    check(Scaling.windowFitScale(815, 979, 360, false, 1812, 2176) == 1.0, "Disabled pop-up autoscale returns 1.0")
end

-- 2. VirtualKeyboard responsive metrics for pop-up windows --------------------
do
    -- Unfolded Fold: 1812x2176, 4 rows, ideal 640px -> fits comfortably, no shrinking
    local full = Scaling.keyboardMetrics(1812, 2176, 4, 10, 640, 6, 22)
    check(full.height == 640, "Full screen keeps ideal height 640, got " .. full.height)
    check(full.font_size == 22, "Full screen keeps font 22, got " .. full.font_size)

    -- Real Fold 5 pop-up window: 815x979 where unscaled keyboard wanted 967px -> capped <= 36% (352px)
    local fpop = Scaling.keyboardMetrics(815, 979, 4, 10, 967, 6, 22)
    check(fpop.height <= math.floor(979 * 0.36), "Fold pop-up keyboard height capped <= 36% (got " .. fpop.height .. ")")
    check(fpop.font_size < 16 and fpop.font_size >= 9, "Fold pop-up key font shrinks cleanly (got " .. fpop.font_size .. ")")

    -- Narrow pop-up window: 540x700 -> capped <= 36% (252px) and font shrinks
    local pop = Scaling.keyboardMetrics(540, 700, 4, 10, 967, 6, 22)
    check(pop.height <= math.floor(700 * 0.36), "Pop-up keyboard height capped <= 36% (got " .. pop.height .. ")")
    check(pop.font_size < 22 and pop.font_size >= 9, "Pop-up key font scales down cleanly (got " .. pop.font_size .. ")")
    check(pop.key_padding < 6 and pop.key_padding >= 1, "Pop-up key padding shrinks (got " .. pop.key_padding .. ")")
end

-- 3. Live LaTeX-as-you-type preview -------------------------------------------
do
    check(LatexPreview.render("hello world") == nil, "plain text needs no preview")
    local r1 = LatexPreview.render("\\alpha + \\beta \\leq \\gamma")
    check(r1 == "α + β ≤ γ", "greek/relations live preview: " .. tostring(r1))
    local r2 = LatexPreview.render("x^2 + \\frac{1}{y}")
    check(r2 and r2:find("x²", 1, true) and r2:find("(1)/(y)", 1, true), "powers and frac preview: " .. tostring(r2))
    local r3 = LatexPreview.render("\\lineh[3]\\resistance")
    check(r3 == "---w", "circuit symbols live preview: " .. tostring(r3))
end

-- 4. Android-style Quick Toggles grid & state ---------------------------------
do
    check(QuickTiles.columns(300) == 2, "narrow pop-up (dp) uses 2 columns")
    check(QuickTiles.columns(480) == 3, "small tablet (dp) uses 3 columns")
    check(QuickTiles.columns(900) == 4, "unfolded/DeX caps at 4 columns")

    local store = { keyboard_layout_default = "en", dock_keyboard = true }
    local ctx = {
        nilOrTrue = function(k) return store[k] ~= false end,
        isTrue = function(k) return store[k] == true end,
        read = function(k) return store[k] end,
        save = function(k, v) store[k] = v end,
        flipNilOrTrue = function(k) store[k] = (store[k] == false) end,
    }
    -- Toggle dock_keyboard off then on
    local dock_tile
    local kbd_tile
    for _, t in ipairs(QuickTiles.TILES) do
        if t.id == "dock_keyboard" then dock_tile = t end
        if t.id == "kbd_layout" then kbd_tile = t end
    end
    check(QuickTiles.state(dock_tile, ctx).active == true, "dock starts ON")
    QuickTiles.toggle(dock_tile, ctx)
    check(QuickTiles.state(dock_tile, ctx).active == false, "dock toggles OFF")
    check(QuickTiles.state(kbd_tile, ctx).value == "QWERTY", "keyboard starts QWERTY")
    QuickTiles.toggle(kbd_tile, ctx)
    check(QuickTiles.state(kbd_tile, ctx).value == "Q optimized" and QuickTiles.state(kbd_tile, ctx).active == true, "keyboard toggles to Q-Opt")
end

-- 5. Hide all .sdr sidecars (QTree + Universal Search) ------------------------
do
    local QTree = dofile("plugins/q.koplugin/qtree.lua")
    local Search = dofile("frontend/apps/kos/usearch.lua")
    check(QTree.isSdr("Book.pdf.sdr") == true, "QTree.isSdr catches .sdr dir")
    check(QTree.isSdr("books/Book.pdf.sdr/metadata.pdf.lua") == true, "QTree.isSdr catches files inside .sdr")
    check(QTree.isSdr("books/Book.PDF.SDR/meta.lua") == true, "QTree.isSdr is case-insensitive")
    check(QTree.isSdr("books/Book.pdf") == false, "QTree.isSdr keeps normal books")

    local tree = {
        ["/root"] = { "Book.pdf", "Book.pdf.sdr", "Notes.SDR", "sub" },
        ["/root/Book.pdf.sdr"] = { "metadata.pdf.lua" },
        ["/root/sub"] = { "paper.tex", "paper.tex.sdr" },
    }
    local modes = {
        ["/root/Book.pdf"] = "file",
        ["/root/Book.pdf.sdr"] = "directory",
        ["/root/Book.pdf.sdr/metadata.pdf.lua"] = "file",
        ["/root/Notes.SDR"] = "directory",
        ["/root/sub"] = "directory",
        ["/root/sub/paper.tex"] = "file",
        ["/root/sub/paper.tex.sdr"] = "directory",
    }
    local fake_lfs = {
        dir = function(p)
            local list = tree[p] or {}
            local i = 0
            return function() i = i + 1; return list[i] end
        end,
        attributes = function(p, field)
            if field == "mode" then return modes[p] end
            return modes[p] and { mode = modes[p] } or nil
        end,
    }
    local found = Search.scan(fake_lfs, "/root", {}, 0)
    local names = {}
    for _, it in ipairs(found) do names[it.name] = true end
    check(names["Book.pdf"] and names["paper.tex"], "Search.scan keeps real files")
    check(not names["Book.pdf.sdr"] and not names["metadata.pdf.lua"] and not names["Notes.SDR"] and not names["paper.tex.sdr"],
        "Search.scan hides all .sdr folders and their contents")
end

-- 6. Lossless .record header + embedded .sdr + centralized type detection -----
do
    local RH = dofile("frontend/apps/kos/recordheader.lua")
    local Mathc = dofile("frontend/apps/kos/mathc.lua")

    -- Byte-for-byte lossless round-trip (including trailing newlines and special chars)
    local body = "# Landauer\nTemperature = 300 [GUESS]\nEnergy = k_B·Temperature·ln(2) [KNOWN PHYSICS]\n"
    local wrapped = RH.assemble({ type = "formulas", author = "Masih" }, body)
    local h, out_body = RH.split(wrapped)
    check(h and h.type == "formulas" and h.author == "Masih", "RecordHeader parses header keys")
    check(out_body == body, "RecordHeader body is byte-for-byte lossless")

    -- Embed and extract .sdr metadata inside .record header without losing body
    local with_sdr = RH.attachSdr(wrapped, { page = 7, percent = 0.5, note = "line 1\nline 2" })
    local sdr = RH.extractSdr(with_sdr)
    local _, body2 = RH.split(with_sdr)
    check(sdr and sdr.page == 7 and sdr.percent == 0.5 and sdr.note == "line 1\nline 2", "RecordHeader lossless .sdr round-trip")
    check(body2 == body, "RecordHeader attachSdr preserves body byte-for-byte")

    -- Same-name lossless sidecar path for binary files
    check(RH.sidecarPath("/sdcard/Q/thesis.pdf") == "/sdcard/Q/thesis.pdf.record", "sidecarPath uses .record")
    check(RH.sidecarPath("/sdcard/Q/notes.record") == "/sdcard/Q/notes.record", "sidecarPath idempotent on .record")

    -- Centralized type detection (header type -> content signature -> extension)
    check(RH.detectType("anything.record", with_sdr) == "formulas", "detectType honors .record header type:")
    check(RH.detectType("unknown.txt", "<svg viewBox='0 0 48 48'/>") == "svg", "detectType detects SVG signature")
    check(RH.detectType("unknown.dat", "\\documentclass{article}") == "latex", "detectType detects LaTeX signature")
    check(RH.detectType("demo.formulas", nil) == "formulas", "detectType falls back to extension")

    -- Mathc compiles a .formulas file that carries a lossless ---record + sdr header!
    local compiled = assert(Mathc.compile(with_sdr))
    local vals, errs = compiled:eval()
    check(next(errs) == nil and vals.Energy and math.abs(vals.Energy - 2.87096e-21) < 1e-23,
        "Mathc compiles .formulas with embedded .record/.sdr header cleanly")
end

-- 7. Exact box-model measurement for Search bar & InputDialog -----------------
do
    -- Real Android dp factor ignores legacy kos_dp_calibration inflation
    local fake_fb = {
        getWidth = function() return 1812 end,
        getHeight = function() return 2176 end,
        getDPI = function() return 360 end,
        device = { getDisplaySize = function() return 1812, 2176 end },
    }
    -- 360 dpi / 160 = 2.25 px/dp -> 400 dp = 900 px (not 1208 px inflated)
    check(Scaling.dpToPx(400, fake_fb) == 900, "dpToPx(400) @ 360dpi == 900 px, got " .. Scaling.dpToPx(400, fake_fb))
    -- In Fold 5 pop-up (815x979 on 1812x2176): fit ~ 0.45 -> 400 dp shrinks proportionally
    local pop_fb = {
        getWidth = function() return 815 end,
        getHeight = function() return 979 end,
        getDPI = function() return 360 end,
        device = { getDisplaySize = function() return 1812, 2176 end },
    }
    local pop_400 = Scaling.dpToPx(400, pop_fb)
    check(pop_400 < 450 and pop_400 > 380, "dpToPx(400) in Fold pop-up shrinks to ~405 px, got " .. pop_400)

    -- Search bar exact FrameContainer box-model invariants across screen sizes & text scales
    local cases = {
        { name = "Fold unfolded", avail_w = 1720, avail_h = 400, content_h = 46, max_w = 900, min_h = 90, border = 3, pad_x = 27, pad_y = 14, radius = 41 },
        { name = "Fold cover",    avail_w = 812,  avail_h = 400, content_h = 46, max_w = 900, min_h = 90, border = 3, pad_x = 27, pad_y = 14, radius = 41 },
        { name = "Fold pop-up",   avail_w = 750,  avail_h = 180, content_h = 26, max_w = 405, min_h = 41, border = 2, pad_x = 13, pad_y = 7,  radius = 20 },
        { name = "200% text",     avail_w = 812,  avail_h = 400, content_h = 130, max_w = 900, min_h = 90, border = 3, pad_x = 27, pad_y = 14, radius = 41 },
        { name = "Tiny split",    avail_w = 160,  avail_h = 50,  content_h = 30, max_w = 400, min_h = 60, border = 4, pad_x = 30, pad_y = 12, radius = 40 },
    }
    for _, c in ipairs(cases) do
        local m = Scaling.measureSearchBar(c.avail_w, c.avail_h, c.content_h, c)
        check(m.bar_w <= c.avail_w and m.bar_w >= 1, c.name .. ": bar_w fits avail_w")
        check(m.bar_h <= c.avail_h and m.bar_h >= 1, c.name .. ": bar_h fits avail_h")
        check(m.inner_w + 2 * m.pad_x + 2 * m.border == m.bar_w, c.name .. ": exact horizontal box model")
        check(m.inner_h + 2 * m.pad_y + 2 * m.border == m.bar_h, c.name .. ": exact vertical box model")
        check(2 * (m.radius + m.border) <= m.bar_h, c.name .. ": rounded corners never exceed bar_h")
        if c.content_h + 2 * m.border <= c.avail_h then
            check(m.inner_h >= c.content_h, c.name .. ": inner_h fits measured text/icon without clipping")
        end
    end

    -- InputDialog exact width + text_width bounds (never overflows screen or dialog frame)
    for _, sc in ipairs({
        { name = "Fold unfolded", w = 1812, h = 2176, max_w = 1035 },
        { name = "Fold cover",    w = 904,  h = 2316, max_w = 1035 },
        { name = "Fold pop-up",   w = 815,  h = 979,  max_w = 466 },
        { name = "Narrow pane",   w = 320,  h = 480,  max_w = 466 },
    }) do
        local dm = Scaling.measureDialog(sc.w, sc.h, {
            max_dialog_w = sc.max_w,
            border = 5,
            margin_pad = 12,
            input_chrome_w = 56,
            condensed = true,
        })
        check(dm.outer_width <= sc.w, sc.name .. ": dialog outer_width <= screen_w")
        check(dm.text_width + 56 <= dm.width, sc.name .. ": InputText fits inside dialog width")
    end
end

-- 8. Q append-only ledger, catch-up planner, and auto-generated update scripts -
do
    local QTree = dofile("plugins/q.koplugin/qtree.lua")
    local m1 = {
        ["notes/a.md"] = { md5 = "1111aaaa", size = 100, mtime = 1000 },
    }
    local m2 = {
        ["notes/a.md"] = { md5 = "2222bbbb", size = 120, mtime = 2000 },
        ["books/thesis.pdf"] = { md5 = "3333cccc", size = 5000, mtime = 2001 },
    }
    -- Rev 1 (initial add)
    local d1 = QTree.diff({}, m1)
    check(#d1.added == 1 and #d1.updated == 0, "QTree.diff rev 1 detects 1 added file")
    local tsv1 = QTree.formatLedgerDelta(1, "2026-12-10T07:50:00Z", "fold5", "fp11111111", d1, true)
    -- Rev 2 (update + add, lossless: no deletes)
    local d2 = QTree.diff(m1, m2)
    check(#d2.added == 1 and d2.added[1].path == "books/thesis.pdf", "QTree.diff rev 2 detects added file")
    check(#d2.updated == 1 and d2.updated[1].path == "notes/a.md", "QTree.diff rev 2 detects updated file")
    local tsv2 = QTree.formatLedgerDelta(2, "2026-12-10T07:55:00Z", "fold5", "fp22222222", d2, false)

    local ledger = QTree.parseLedger(tsv1 .. tsv2)
    check(ledger.latest_seq == 2, "parseLedger tracks latest_seq == 2")
    check(ledger.latest_by_path["notes/a.md"].md5 == "2222bbbb", "parseLedger keeps latest md5 per path")
    check(ledger.latest_by_path["books/thesis.pdf"].seq == 2, "parseLedger tracks added file seq")

    -- Brand-new device (seq 0, empty manifest) sees 2 files to download
    local p_new = QTree.planCatchUp(ledger, {}, 0)
    check(not p_new.up_to_date and p_new.behind_by == 2 and #p_new.to_download == 2, "new device plans 2 downloads")
    -- Device at rev 1 sees 2 files (1 outdated + 1 missing)
    local p_old = QTree.planCatchUp(ledger, m1, 1)
    check(not p_old.up_to_date and p_old.behind_by == 1 and #p_old.to_download == 2, "rev-1 device detects outdated + missing")
    -- Up-to-date device at rev 2 with matching md5s
    local p_ok = QTree.planCatchUp(ledger, m2, 2)
    check(p_ok.up_to_date and p_ok.behind_by == 0 and #p_ok.to_download == 0, "synced device reports UP TO DATE")

    -- Generated append-only step scripts (.sh and .ps1) use parallel async-safe .qpart downloads & exclude .sdr
    local base = QTree.stepBaseName(2, "fp22222222")
    check(base == "0002-fp222222", "stepBaseName formats 4-digit seq + 8-char fp")
    local sh = QTree.renderUpdateStepSh(2, "2026-12-10T07:55:00Z", "fold5", "fp22222222", d2)
    check(sh:find("--partial-suffix=.qpart", 1, true) ~= nil, "sh step uses atomic .qpart suffix")
    check(sh:find("books/thesis.pdf", 1, true) ~= nil and sh:find("notes/a.md", 1, true) ~= nil, "sh step lists delta files")
    check(sh:find('*.sdr/**', 1, true) ~= nil, "sh step excludes .sdr")
    local ps1 = QTree.renderUpdateStepPs1(2, "2026-12-10T07:55:00Z", "fold5", "fp22222222", d2)
    check(ps1:find("books/thesis.pdf", 1, true) ~= nil and ps1:find("--partial-suffix=.qpart", 1, true) ~= nil, "ps1 step valid")

    local master_sh = QTree.masterUpdateHeaderSh() .. QTree.masterUpdateAppendLineSh(2, base, 1, 1, "2026-12-10T07:55:00Z", "fold5")
    check(master_sh:find('Q_ASYNC_WORKER=1 nohup bash', 1, true) ~= nil, "master q-update.sh runs asynchronously by default")
    check(master_sh:find('apply_step 2 "0002-fp222222.sh"', 1, true) ~= nil, "master q-update.sh appends step invocation")
    local master_ps1 = QTree.masterUpdateHeaderPs1() .. QTree.masterUpdateAppendLinePs1(2, base, 1, 1, "2026-12-10T07:55:00Z", "fold5")
    check(master_ps1:find('Start-Process -FilePath "powershell.exe"', 1, true) ~= nil, "master q-update.ps1 runs asynchronously by default")
    check(master_ps1:find('Apply-QStep 2 "0002-fp222222.ps1"', 1, true) ~= nil, "master q-update.ps1 appends step invocation")

    -- Entangled node count = number of entangled devices
    local ent = QTree.entangle{
        fold1 = m2,
        pc = m2,
        s23 = m1,
    }
    check(ent.total_devices == 3, "entangle tracks 3 total devices")
    check(ent.node_count == 2 and ent.entangled_nodes == 2, "node_count equals entangled device count (2), got " .. tostring(ent.node_count))
    check(#ent.catching_up_ids == 1 and ent.catching_up_ids[1] == "s23", "catching_up_ids identifies lagging device s23")
    check(QTree.report(ent):find("nodes (entangled devices): 2 / 3 seen", 1, true) ~= nil, "report displays entangled node count")
end

-- 9. 3-Row Jagged Thumb-Arc Keyboard + Q-Script Writing System ----------------
do
    local ThumbKbd = dofile("frontend/apps/kos/thumbkbd.lua")
    local layout = dofile("frontend/ui/data/keyboardlayouts/thumb_keyboard.lua")

    check(layout.thumb_arc == true and #layout.keys == 3, "thumb_keyboard has strictly 3 staggered rows")
    check(layout.keys[1].offset ~= layout.keys[2].offset and layout.keys[2].offset ~= layout.keys[3].offset,
        "all 3 rows have distinct jagged offsets")

    -- Fold 5 unfolded (1812x2176 @ 360 dpi = 805 dp): splits open at center dead zone, every key inside thumb reach!
    local unfolded = ThumbKbd.planGeometry(1812, 2176, layout.keys, 6, 0, 360)
    check(unfolded.center_gap > 0, "unfolded Fold opens center split gap so thumbs stay in reach")
    check(unfolded.height <= math.floor(2176 * 0.33), "thumb keyboard height <= 33% of screen")
    check(unfolded.all_inside_reach == true, "ALL 24 keys on unfolded Fold sit strictly inside thumb reach envelope")
    check(unfolded.rows[1].center_gap ~= unfolded.rows[2].center_gap and unfolded.rows[3].center_gap ~= unfolded.rows[2].center_gap,
        "jagged thumb-arc offsets stagger row 1 outward and row 3 inward on split Fold")

    -- Fold 5 cover (904x2316 @ 360 dpi = 402 dp): center gap closes seamlessly, rows remain jagged & inside reach
    local cover = ThumbKbd.planGeometry(904, 2316, layout.keys, 4, 0, 360)
    check(cover.center_gap == 0, "narrow cover screen closes center split gap")
    check(cover.rows[1].left_pad ~= cover.rows[2].left_pad and cover.rows[3].left_pad ~= cover.rows[2].left_pad,
        "cover screen preserves jagged row offsets")
    check(cover.all_inside_reach == true, "ALL 24 keys on cover screen sit inside thumb reach envelope")

    -- Fold 5 pop-up (815x979 @ 360 dpi): stays compact and inside thumb reach
    local popup = ThumbKbd.planGeometry(815, 979, layout.keys, 3, 0, 360)
    check(popup.height <= math.floor(979 * 0.33), "pop-up thumb keyboard fits <= 33% height")
    check(popup.all_inside_reach == true, "ALL 24 keys in pop-up sit inside thumb reach envelope")

    -- Q-Script v1 reversible geometric-phonetic writing system
    local encoded = ThumbKbd.toQScript("q art sin")
    check(encoded ~= "q art sin" and ThumbKbd.fromQScript(encoded) == "q art sin",
        "Q-Script v1 lossless round-trip transliteration: " .. encoded)
end

-- 10. Always-Visible Home-Return Arrow (StartPage) -----------------------------
do
    local StartPage = dofile("frontend/apps/kos/startpage.lua")
    local Wave = dofile("plugins/voicewave.koplugin/wave.lua")

    -- Target start page respects overview_as_home (default on -> ShowOverview, false -> ShowAppLauncher)
    check(StartPage.targetEvent(nil) == "ShowOverview", "StartPage defaults to ShowOverview")
    check(StartPage.targetEvent({ nilOrTrue = function(_, k) return k == "overview_as_home" end }) == "ShowOverview",
        "StartPage routes to ShowOverview when overview_as_home is true")
    check(StartPage.targetEvent({ nilOrTrue = function() return false end }) == "ShowAppLauncher",
        "StartPage routes to ShowAppLauncher when overview_as_home is false")
    check(StartPage.arrowEnabled(nil) == true, "Home-return arrow enabled by default")
    check(StartPage.arrowEnabled({ nilOrTrue = function() return false end }) == false,
        "Home-return arrow respects kos_home_arrow=false")

    -- Strip button placement: strictly inside strip and strictly left of the 4 voice pills across all screens
    local strips = {
        { name = "Fold5 unfolded", x = 0, y = 2006, w = 1812, h = 170 },
        { name = "Fold5 cover",    x = 0, y = 2146, w = 904,  h = 170 },
        { name = "Fold5 popup",    x = 0, y = 895,  w = 815,  h = 84  },
        { name = "Narrow popup",   x = 0, y = 700,  w = 420,  h = 84  },
    }
    for _, s in ipairs(strips) do
        local btn = StartPage.buttonRect(s)
        check(btn ~= nil and btn.x == s.x and btn.y == s.y and btn.h == s.h and btn.w > 0,
            s.name .. ": buttonRect valid inside bottom strip")
        local pill_w = math.max(6, math.floor(s.h * 0.2))
        local gap = math.max(4, math.floor(pill_w * 0.7))
        local pills = Wave.layout(s.w, s.h, { 0, 0, 0, 0 }, pill_w, gap)
        check(btn.x + btn.w <= s.x + pills[1].x,
            s.name .. ": Home arrow never overlaps centered voice pills (" .. (btn.x + btn.w) .. " <= " .. (s.x + pills[1].x) .. ")")
        check(StartPage.hitTest(s, btn.x + math.floor(btn.w / 2), btn.y + math.floor(btn.h / 2)) == true,
            s.name .. ": hitTest hits center of Home arrow")
        check(StartPage.hitTest(s, s.x + pills[1].x + 2, btn.y + math.floor(btn.h / 2)) == false,
            s.name .. ": hitTest ignores voice pills center")
        check(StartPage.hitTest(s, btn.x + 10, s.y - 5) == false,
            s.name .. ": hitTest ignores content above strip")
    end

    -- Arrow geometry: crisp return-to-start arrow (↩) strictly bounded inside [0, size] x [0, size]
    for _, sz in ipairs({ 18, 32, 64, 80 }) do
        local rects = StartPage.arrowRects(sz)
        check(#rects >= 6, "arrowRects(" .. sz .. ") produces return-arrow strokes")
        local ok_bounds = true
        for _, r in ipairs(rects) do
            if r[1] < 0 or r[2] < 0 or r[3] <= 0 or r[4] <= 0 or (r[1] + r[3]) > sz or (r[2] + r[4]) > sz then
                ok_bounds = false
            end
        end
        check(ok_bounds, "arrowRects(" .. sz .. ") stays strictly inside [0, " .. sz .. "]")
    end
end

-- 11. JSON & JSONL Support with Pretty Print -----------------------------------
do
    local JsonPretty = dofile("frontend/apps/kos/jsonpretty.lua")
    local RH = dofile("frontend/apps/kos/recordheader.lua")

    -- Centralized file-type detection
    check(RH.detectType("/sdcard/Q/keyboard/custom-layouts.json") == "json", "detectType recognizes .json")
    check(RH.detectType("/sdcard/Q/logs/events.jsonl") == "json", "detectType recognizes .jsonl")
    check(RH.detectType("/sdcard/Q/map.geojson") == "json", "detectType recognizes .geojson")
    check(RH.detectType("/sdcard/Q/unknown", '{"a":1}') == "json", "detectType recognizes JSON object signature")
    check(RH.detectType("/sdcard/Q/unknown", '[{"k":"v"}]') == "json", "detectType recognizes JSON array signature")

    -- Lossless parsing & pretty printing (preserves {}, [], null, key order, exact number lexemes, escapes + surrogates)
    local sample = '{"z":1e-5,"empty_obj":{},"empty_arr":[],"flag":true,"nil":null,"nums":[1,2,3],"u":"\\u03b1\\uD83D\\uDE00","a":{"k":"line1\\nline2"}}'
    local pretty2, node = JsonPretty.pretty(sample, { indent = 2 })
    check(pretty2 ~= nil and node ~= nil, "JsonPretty.pretty parses complex RFC 8259 JSON")
    check(pretty2:find('"empty_obj": {}', 1, true) ~= nil, "preserves empty object {}")
    check(pretty2:find('"empty_arr": []', 1, true) ~= nil, "preserves empty array []")
    check(pretty2:find('"nil": null', 1, true) ~= nil, "preserves null")
    check(pretty2:find('"z": 1e-5', 1, true) ~= nil, "preserves exact scientific number lexeme")
    check(pretty2:find('"nums": [1, 2, 3]', 1, true) ~= nil, "formats short leaf arrays cleanly inline")
    check(pretty2:find('"u": "α😀"', 1, true) ~= nil, "decodes \\uXXXX and UTF-16 surrogate pair to UTF-8")
    check(pretty2:find('"z"', 1, true) < pretty2:find('"a"', 1, true), "preserves original key order by default")

    -- Sorted keys + 4-space indent
    local pretty4 = JsonPretty.pretty(sample, { indent = 4, sort_keys = true })
    check(pretty4:find('    "a": {', 1, true) ~= nil, "4-space indent works")
    check(pretty4:find('"a"', 1, true) < pretty4:find('"z"', 1, true), "sort_keys sorts object keys A-Z")

    -- Lossless minify round-trip
    local mini = JsonPretty.minify(pretty2)
    check(mini ~= nil and not mini:find("\n", 1, true), "minify produces single-line JSON")
    local reparsed = JsonPretty.pretty(mini, { indent = 2 })
    check(reparsed == pretty2, "pretty -> minify -> pretty is 100% lossless round-trip")

    -- Exact line:col syntax error reporting
    local bad, berr = JsonPretty.parse('{\n  "ok": 1,\n  "bad": [1, 2, ]\n}')
    check(bad == nil and type(berr) == "string" and berr:find("Line 3", 1, true) ~= nil,
        "syntax error reports exact line number: " .. tostring(berr))

    -- Multi-record JSONL / NDJSON pretty-print
    local jsonl_src = '{"id":1,"name":"alpha"}\n{"id":2,"name":"beta"}\n'
    local jl_pretty, jl_node = JsonPretty.pretty(jsonl_src, { is_jsonl = true, indent = 2 })
    check(jl_pretty ~= nil and jl_node.kind == "jsonl" and #jl_node.records == 2, "parses 2-record JSONL")
    check(jl_pretty:find("// [1/2]", 1, true) ~= nil and jl_pretty:find("// [2/2]", 1, true) ~= nil,
        "pretty-prints JSONL records with numbered headers")

    -- .record-wrapped JSON lossless round-trip
    local wrapped = RH.assemble({ type = "json", ["sdr.scroll"] = 42 }, '{"hello":"world"}')
    local wp, wn, wh = JsonPretty.pretty(wrapped, { indent = 2 })
    check(wp ~= nil and wn.kind == "object" and wh and wh.type == "json" and wh["sdr.scroll"] == 42,
        "splits .record header and pretty-prints embedded JSON losslessly")
    local reassembled = JsonPretty.reassemble(wh, wp .. "\n")
    local h2, b2 = RH.split(reassembled)
    check(h2 and h2["sdr.scroll"] == 42 and JsonPretty.parse(b2) ~= nil,
        "reassembles .record header + pretty JSON losslessly")

    -- Stats, summary, and line search
    local sum = JsonPretty.summary(node)
    check(sum:find("JSON object", 1, true) ~= nil and sum:find("depth 3", 1, true) ~= nil,
        "summary reports kind and depth: " .. sum)
    local hits = JsonPretty.search(pretty2, "empty_")
    check(#hits == 2, "search finds both matching keys (got " .. #hits .. ")")
end

-- 12. Futuristic Material + Institutional Gray + Background-Invariant Contrast -
do
    local Material = dofile("frontend/apps/kos/material.lua")

    -- Institutional Gray tonal ladder (pure black at 0, pure white at 100, cool-slate vs neutral in midtones)
    local t0 = Material.tone(0, "cool")
    local t100 = Material.tone(100, "cool")
    local t50_cool = Material.tone(50, "cool")
    local t50_neut = Material.tone(50, "neutral")
    check(t0[1] == 0 and t0[2] == 0 and t0[3] == 0, "tone(0) is pure OLED black")
    check(t100[1] == 255 and t100[2] == 255 and t100[3] == 255, "tone(100) is pure white")
    check(t50_cool[3] > t50_cool[1], "cool Institutional Gray has subtle slate-blue shift in midtones")
    check(t50_neut[1] == t50_neut[2] and t50_neut[2] == t50_neut[3], "neutral Institutional Gray is strictly achromatic")

    -- WCAG luminance & contrast ratio sanity
    check(math.abs(Material.contrastRatio({ 0, 0, 0 }, { 255, 255, 255 }) - 21) < 0.05, "black vs white CR == 21:1")

    -- Background-invariant dynamic contrast across wildly different backgrounds
    local backgrounds = {
        { name = "OLED black",    rgb = { 0, 0, 0 } },
        { name = "Deep slate",    rgb = { 18, 22, 28 } },
        { name = "Mid gray",      rgb = { 128, 128, 128 } },
        { name = "Light stone",   rgb = { 235, 238, 242 } },
        { name = "Pure white",    rgb = { 255, 255, 255 } },
        { name = "Red wallpaper", rgb = { 190, 40, 40 } },
        { name = "Blue wall",     rgb = { 30, 80, 190 } },
    }
    for _, bg in ipairs(backgrounds) do
        local s_soft = Material.solveContrast(bg.rgb, "soft", "cool")
        local s_bal  = Material.solveContrast(bg.rgb, "balanced", "cool")
        local s_crisp = Material.solveContrast(bg.rgb, "crisp", "cool")
        check(s_soft.ratio >= 4.5, bg.name .. ": soft contrast >= 4.5:1 (got " .. string.format("%.2f", s_soft.ratio) .. ")")
        check(s_bal.ratio >= s_soft.ratio - 0.05, bg.name .. ": balanced >= soft contrast")
        check(s_crisp.ratio >= s_bal.ratio - 0.05, bg.name .. ": crisp >= balanced contrast")
    end

    -- Soft vs crisp on OLED black hits distinct calibrated Institutional Grays (not harsh max white for soft!)
    local soft_dark = Material.solveContrast({ 12, 14, 18 }, "soft", "cool")
    local crisp_dark = Material.solveContrast({ 12, 14, 18 }, "crisp", "cool")
    check(soft_dark.ratio >= 4.7 and soft_dark.ratio <= 5.2, "soft mode calibrates gently near 4.8:1")
    check(crisp_dark.ratio >= 12.0, "crisp mode reaches >= 12:1")
    check(soft_dark.fg[1] < crisp_dark.fg[1], "soft text is softer Institutional Gray than crisp text")

    -- Surface kits for dark and light modes produce valid contrast-solved palettes
    local dk = Material.surfaceKit{ dark = true, contrastMode = "balanced", grayTint = "cool", elevation = 2 }
    local lt = Material.surfaceKit{ dark = false, contrastMode = "soft", grayTint = "neutral", elevation = 3 }
    check(dk.contrast_ratio >= 7.0 and lt.contrast_ratio >= 4.7, "surfaceKit solves dark & light contrast dynamically")
    check(dk.bg_top[1] == dk.bg_bot[1] and lt.bg_top[1] == lt.bg_bot[1], "flat: one colour from top to bottom, dark and light")
end

-- 13. On-Demand Colab AI + Shared Q LLM Memory + Embedded Micro-App Server ----
do
    local ColabAI = dofile("frontend/apps/kos/colabai.lua")
    local JsonPretty = dofile("frontend/apps/kos/jsonpretty.lua")

    -- Endpoint detection & request building
    check(ColabAI.detectMode("", "") == "colab_web", "empty config defaults to on-demand colab.research.google.com launch")
    check(ColabAI.detectMode("my-tunnel.trycloudflare.com", "") == "colab_chat", "bare tunnel normalizes to colab_chat")
    check(ColabAI.detectMode("http://127.0.0.1:8080/v1/chat/completions", "") == "colab_openai", "local llama-server / OpenAI URL detected")
    check(ColabAI.detectMode("", "AIzaTestKey") == "gemini_api", "Gemini API key fallback detected")

    local req_colab = ColabAI.buildRequest{
        endpoint = "https://abc.trycloudflare.com/",
        token = "sec123",
        model = "gemma-3-1b",
        messages = { { role = "user", content = "hello colab" } },
    }
    check(req_colab.url == "https://abc.trycloudflare.com/chat", "Colab /chat URL normalized")
    check(req_colab.headers["Authorization"] == "Bearer sec123", "Bearer token attached")
    check(JsonPretty.parse(req_colab.body) ~= nil, "Colab request body is valid JSON")

    local req_gem = ColabAI.buildRequest{
        api_key = "KEY123",
        model = "gemini-2.5-flash",
        messages = { { role = "user", content = "hi" } },
    }
    check(req_gem.url:find("generativelanguage.googleapis.com", 1, true) ~= nil, "Gemini API URL built")
    check(JsonPretty.parse(req_gem.body) ~= nil, "Gemini request body is valid JSON")

    -- Multi-backend reply extraction
    check(ColabAI.extractReply('{"reply":"from colab"}') == "from colab", "extracts Colab /chat reply")
    check(ColabAI.extractReply('{"choices":[{"message":{"content":"from local gemma"}}]}') == "from local gemma",
        "extracts OpenAI/llama-server reply")
    check(ColabAI.extractReply('{"candidates":[{"content":{"parts":[{"text":"from gemini"}]}}]}') == "from gemini",
        "extracts Gemini API reply")

    -- Shared append-only LLM memory JSONL round-trip
    local mem = ColabAI.formatLogLine{ device = "fold5", session = "s1", mode = "colab_chat", model = "gemma", role = "user", content = "q1" }
        .. "\n"
        .. ColabAI.formatLogLine{ device = "s23", session = "s1", mode = "colab_chat", model = "gemma", role = "assistant", content = "a1" }
    local turns = ColabAI.parseSharedMemory(mem, 10)
    check(#turns == 2 and turns[1].device == "fold5" and turns[2].content == "a1", "shared Q/ai/memory.jsonl parses across devices")

    -- Generated .ipynb Colab notebook is valid JSON
    local nb = JsonPretty.parse(ColabAI.notebookJson())
    check(nb ~= nil and nb.kind == "object", "exported Colab .ipynb is valid JSON")

    -- Embedded 127.0.0.1 micro-app HTTP server router (blocks traversal & .sdr, serves apps & /api/log)
    local fake_fs = {
        listApps = function() return { "calc" } end,
        readFile = function(rel) return rel == "calc/index.html" and "<h1>Calc</h1>" or nil end,
        readLog  = function() return mem end,
    }
    check(ColabAI.handleMicroAppRequest("GET /api/health HTTP/1.1\r\n\r\n", fake_fs):find("200 OK", 1, true) ~= nil, "micro-app /api/health 200")
    check(ColabAI.handleMicroAppRequest("GET /calc HTTP/1.1\r\n\r\n", fake_fs):find("<h1>Calc</h1>", 1, true) ~= nil, "micro-app /calc serves index.html")
    check(ColabAI.handleMicroAppRequest("GET /../secret HTTP/1.1\r\n\r\n", fake_fs):find("403 Forbidden", 1, true) ~= nil, "micro-app blocks ../ traversal")
    check(ColabAI.handleMicroAppRequest("GET /book.sdr/meta.lua HTTP/1.1\r\n\r\n", fake_fs):find("403 Forbidden", 1, true) ~= nil, "micro-app hides .sdr")
end

-- 14. Adaptive Ping-Pong Cadence Predictor & Reusable Service Center ----------
do
    local SC = dofile("frontend/apps/kos/servicecenter.lua")
    local PP = SC.PingPong

    -- Simulate ping-pong conversation: replies at +60s, +120s, +90s (avg 90s)
    local st = PP.new("ali")
    PP.recordSent(st, 1000)
    check(PP.recordReply(st, 1060) == 60, "first ping-pong turnaround == 60s")
    PP.recordSent(st, 1100)
    check(PP.recordReply(st, 1220) == 120, "second ping-pong turnaround == 120s")
    PP.recordSent(st, 1300)
    check(PP.recordReply(st, 1390) == 90, "third ping-pong turnaround == 90s")
    check(math.abs(st.mean - 90) < 0.01, "arithmetic mean == 90s")

    -- Send new message at t=1400; predicted check wakes slightly before expected reply
    PP.recordSent(st, 1400)
    local p0 = PP.predictNextCheck(st, 1400)
    check(p0.sample_count == 3 and p0.total_span_s == 400, "tracks 3 samples and 400s total conversation span")
    check(p0.wait_s >= 40 and p0.wait_s <= 90, "first check targets ~85% of expected reply window (" .. p0.wait_s .. "s)")

    -- If no reply at check time, adaptive backoff widens timeout smoothly
    PP.recordMiss(st)
    local p1 = PP.predictNextCheck(st, 1400 + p0.wait_s)
    PP.recordMiss(st)
    local p2 = PP.predictNextCheck(st, 1400 + p0.wait_s + p1.wait_s)
    check(p2.wait_s > p1.wait_s, "consecutive misses back off smoothly (" .. p1.wait_s .. "s -> " .. p2.wait_s .. "s)")
    check(PP.formatDuration(3665) == "1h 01m" and PP.formatDuration(125) == "2m 05s", "duration formatting clean")

    -- Reusable service registry round-trip (JSON encode -> decode)
    local list = SC.defaultServices()
    check(#list >= 8, "ships >= 8 built-in reusable Colab / Google / LLM / one-liner services")
    local added, aerr = SC.upsert(list, {
        name = "Colab: String Derivative Job",
        kind = "colab_job",
        target = "/run_job",
        payload = "compute_second_derivative",
    })
    check(added ~= nil and aerr == nil and added.id == "colab-string-derivative-job", "upsert adds reusable service with clean id")
    local enc = SC.encodeRegistry(list)
    local dec = SC.decodeRegistry(enc)
    check(dec ~= nil and #dec == #list and dec[#dec].payload == "compute_second_derivative",
        "registry JSON encode/decode is lossless")
    check(SC.formatRunLog({ service_id = "colab-pingpong", status = "ok" }):find('"service_id":"colab-pingpong"', 1, true) ~= nil,
        "append-only runs.jsonl log line valid")
end

-- 15. InfiniFrame Perceptual Smoothness & Strategic Pixel Alignment -----------
do
    local IF = dofile("frontend/apps/kos/infiniframe.lua")

    -- Critically damped spring converges cleanly with zero overshoot
    local p, v, settled = 0, 0, false
    local overshot = false
    for _ = 1, 40 do
        p, v, settled = IF.stepSpring(p, v, 100, 1 / 60, 22)
        if p > 100.01 then overshot = true end
    end
    check(not overshot, "critically damped spring never overshoots target")
    check(settled and p == 100 and v == 0, "spring settles cleanly to exact target")

    -- Minimum-frame-budget adaptive pacing: 0 Hz at rest, low Hz on slow drift, 60 Hz burst on fast motion
    check(IF.nextInterval(0.2) == nil, "velocity < rest threshold yields nil (true 0 Hz idle)")
    local dt_slow = IF.nextInterval(20)
    local dt_fast = IF.nextInterval(400)
    check(dt_slow and dt_fast and dt_slow > dt_fast, "adaptive pacing uses fewer frames on slow motion (" .. tostring(dt_slow) .. "s vs " .. tostring(dt_fast) .. "s)")
    check(math.abs(dt_fast - (1 / 60)) < 1e-6, "fast motion bursts cleanly to 60 Hz ceiling")

    -- Sub-pixel optical edge decomposition preserves exact total coverage
    local tr, ta, sy, sh, br, ba = IF.subpixelSpan(10.3, 15.7)
    check(tr == 10 and math.abs(ta - 0.7) < 0.01, "subpixelSpan leading edge row=10 alpha=0.70")
    check(sy == 11 and sh == 4, "subpixelSpan interior solid rows 11..14 (4 px)")
    check(br == 15 and math.abs(ba - 0.7) < 0.01, "subpixelSpan trailing edge row=15 alpha=0.70")
    check(math.abs((ta + sh + ba) - (15.7 - 10.3)) < 1e-6, "subpixel total coverage equals exact continuous height 5.4 px")

    -- Harmonic mutual spacing & pixel alignment
    local sp = IF.mutualSpacing(5)
    check(sp.unit % 2 == 0 and sp.gutter == sp.unit * 2 and sp.card_pad == sp.unit * 3,
        "mutualSpacing aligns all gaps to integer multiples of base quantum")
    local mid = IF.blendRgb({ 200, 100, 0 }, { 0, 0, 100 }, 0.5)
    check(mid[1] == 100 and mid[2] == 50 and mid[3] == 50, "blendRgb computes exact optical edge blend")
end

-- 16. VoiceLyrics (Spotify-Lyrics Background + Voice Type/Paste Commands) -----
do
    local VL = dofile("frontend/apps/kos/voicelyrics.lua")

    -- Command parsing (English & Persian)
    local c1 = VL.parseCommand("hello universe")
    check(c1.action == "lyric" and c1.text == "hello universe", "normal utterance streams as Spotify lyric")
    local c2 = VL.parseCommand("type Landauer limit")
    check(c2.action == "type" and c2.text == "Landauer limit", "'type <text>' parses direct type command")
    local c3 = VL.parseCommand("type this")
    check(c3.action == "type_last", "'type this' targets last spoken lyric")
    local c4 = VL.parseCommand("تایپ کن سلام دنیا")
    check(c4.action == "type" and c4.text == "سلام دنیا", "Persian 'تایپ کن <text>' parses cleanly")
    local c5 = VL.parseCommand("paste")
    check(c5.action == "paste", "'paste' parses paste command")
    local c6 = VL.parseCommand("پیست کن")
    check(c6.action == "paste", "Persian 'پیست کن' parses paste command")
    local c7 = VL.parseCommand("clear lyrics")
    check(c7.action == "clear", "'clear lyrics' parses clear command")
    local c8 = VL.parseCommand("send it")
    check(c8.action == "enter", "'send it' parses submit/enter command")

    -- Rolling Spotify-lyrics focal window (faded past + bold active + interim)
    local st = VL.newState()
    VL.pushLine(st, "line one")
    VL.pushLine(st, "line two")
    VL.pushLine(st, "active spoken line")
    st.interim = "speaking now..."
    local vis = VL.visibleLines(st, 3)
    check(#vis == 4, "visibleLines returns 2 past + 1 active + 1 interim")
    check(vis[1].role == "past" and vis[1].weight < vis[2].weight, "older lyrics fade softer than recent past")
    check(vis[3].role == "active" and vis[3].weight == 1.0 and vis[3].text == "active spoken line", "active line glows at weight 1.0")
    check(vis[4].role == "interim", "live interim line sits gently below active line")

    -- Append-only JSONL feed parsing
    local chunk = VL.formatJsonlLine("first lyric", "mic") .. "\ntype hello\n"
    local parsed = VL.parseChunk(chunk)
    check(#parsed == 2 and parsed[1] == "first lyric" and parsed[2] == "type hello", "parseChunk reads both JSONL and plain lines")
end

-- 17. 6th-Power Rule of Elegance & Minimal-Pixel-Update Solver ----------------
do
    local IF = dofile("frontend/apps/kos/infiniframe.lua")
    check(IF.easeSixth(0) == 0 and IF.easeSixth(1) == 1, "easeSixth endpoints exact 0 and 1")
    check(math.abs(IF.easeSixth(0.5) - (1 - 0.5 ^ 6)) < 1e-9, "easeSixth follows exact 1 - (1 - u)^6 law")
    check(IF.smoothSixth(0) == 0 and math.abs(IF.smoothSixth(0.5) - 0.5) < 1e-9 and IF.smoothSixth(1) == 1,
        "smoothSixth symmetric sextic curve passes through 0, 0.5, 1")
    local diff = IF.minimalPixelDiff(10, 50, 12, 54)
    check(diff.unchanged == 38, "minimalPixelDiff leaves 38 overlapping interior pixels untouched")
    check(#diff.erase == 1 and diff.erase[1].y == 10 and diff.erase[1].h == 2, "minimalPixelDiff erases only 2 vacated rows")
    check(#diff.paint == 1 and diff.paint[1].y == 50 and diff.paint[1].h == 4, "minimalPixelDiff paints only 4 newly entered rows")
end

-- 18. FourierSeed (Signal Processing Strictly as Generative Artistic Seed) ----
do
    local FS = dofile("frontend/apps/kos/fourierseed.lua")
    local samples = {}
    for n = 0, 63 do
        samples[n + 1] = 0.8 * math.sin(2 * math.pi * 5 * n / 64)
    end
    local seed = FS.fromSamples(samples)
    check(seed.energy > 0.1 and seed.bloom6 > seed.energy, "6th-power bloom amplifies real harmonic signal")
    check(seed.harmonic > 0.4, "pure sine signal yields high harmonic tonality ratio")
    local bseed = FS.fromBands(0.6, { 0.2, 0.7, 0.9 }, nil, 0.05)
    local ribbon = FS.artisticRibbon(bseed, 200, 60, 14)
    check(#ribbon == 14 and ribbon[1].x >= 0 and ribbon[1].x < 200 and ribbon[1].y >= 0 and ribbon[1].y < 60,
        "artisticRibbon generates bounded 14-node Lissajous ribbon")
end

-- 19. PngToSvg (Closest Vector SVG Transformation Rule of Thumb) --------------
do
    local PS = dofile("frontend/apps/kos/pngtosvg.lua")
    local grid = {
        { "#112233", "#112233", "#eeeeee", "#eeeeee" },
        { "#112233", "#112233", "#eeeeee", "#eeeeee" },
        { "#112233", "#112233", nil,       nil       },
    }
    local svg, stats = PS.gridToSvg(grid, 4, 3, { quantize_step = 1 })
    check(svg:find("<svg", 1, true) ~= nil and svg:find("<path", 1, true) ~= nil, "gridToSvg emits clean vector <svg><path> markup")
    check(stats.color_count == 2 and stats.rect_count == 2, "2D maximal rectangle merger collapses 10 pixels into 2 exact rectangles")
    local hdr = PS.parsePngHeader("\137PNG\r\n\26\n\0\0\0\13IHDR\0\0\1\0\0\0\0\128\8\6\0\0\0")
    check(hdr and hdr.width == 256 and hdr.height == 128 and hdr.color_type == 6, "parsePngHeader reads exact PNG IHDR dimensions")
end

-- 20. OledWear (Non-Black Ambient Home vs Black Lock & Equal Pixel Wear) ------
do
    local OW = dofile("frontend/apps/kos/oledwear.lua")
    local st = OW.newScreenState()
    local t1, t2 = OW.backdropTone(st, 10)
    check(t1 > 0 and t2 > 0, "Ambient Home screen is NEVER total dead blackness (#000000)")
    st.mode = "black_lock"
    local b1, b2 = OW.backdropTone(st, 10)
    check(b1 == 0 and b2 == 0, "Black Lock Screen owns total pure blackness (0, 0)")

    local tr = OW.newWearTracker(4, 4)
    for _k = 1, 64 do
        OW.allocateLeastWornZone(tr, 1.0)
    end
    check(math.abs(OW.uniformity(tr) - 1.0) < 1e-9, "Equal Pixel-Wear law converges to 1.000 uniformity (all pixels age equally)")
    local orb = OW.orbitPosition(22.5, 400, 200, 80, 20, 45)
    check(orb.x >= 0 and orb.x <= 320 and orb.y >= 0 and orb.y <= 180, "orbitPosition stays strictly inside safe bounds")
end

-- 21. TouchCache (Pre-Rendered Immediate-Touch Optimistic Frame Cache) --------
do
    local TC = dofile("frontend/apps/kos/touchcache.lua")
    local cache = TC.new(8)
    local events = {}
    TC.registerZone(cache, "btn_drive", { x = 10, y = 20, w = 100, h = 40 },
        function() return "CACHED_FRAME_T0" end,
        function(_r, done) done("LIVE_FRAME_T1") end
    )
    local hit = TC.hitZone(cache, 50, 35)
    check(hit and hit.id == "btn_drive", "TouchCache hitZone locates pre-rendered touch target")
    TC.triggerTouch(cache, hit, function(frame, stage)
        events[#events + 1] = stage .. ":" .. tostring(frame)
    end)
    check(#events == 2 and events[1] == "cached:CACHED_FRAME_T0" and events[2] == "live:LIVE_FRAME_T1",
        "TouchCache presents pre-rendered cached frame FIRST at t=0, then patches live update")
end

-- 22. ThumbKbd Resting-Finger Pre-Mapping & Inline In-Reach Alternates --------
do
    local TK = dofile("frontend/apps/kos/thumbkbd.lua")
    local map = TK.mapRestingFingers(1812, 2176, 374) -- Fold 5 unfolded inner screen
    check(map.fingers.left_thumb and map.fingers.right_thumb, "mapRestingFingers maps left & right resting thumbs first")
    check(TK.isInsideThumbZone(map.fingers.left_thumb.rest.x, map.fingers.left_thumb.rest.y, 1812, 2176, 374),
        "resting left thumb anchor lies inside comfortable reach envelope")
    local layout = dofile("frontend/ui/data/keyboardlayouts/thumb_keyboard.lua")
    local plan = TK.planGeometry(1812, 2176, layout.keys, 4, 6, 374)
    local boxes = {}
    for r = 1, #plan.rows do boxes[r] = plan.rows[r].keys end
    local inline = TK.inlineAlternates(boxes, 1, 2, { "w", north = "2", east = "@", south = "◇", west = "~" }, 1812, 2176, 374)
    check(#inline.slots == 4, "inlineAlternates maps all 4 hidden keys onto existing neighbor slots")
    local all_inline_reachable = true
    for _i, s in ipairs(inline.slots) do
        local b = boxes[s.row][s.col]
        if not TK.isInsideThumbZone(b.cx, b.cy, 1812, 2176, 374) then all_inline_reachable = false end
    end
    check(all_inline_reachable, "100% of inline alternate keys remain inside resting thumb reach (no out-of-reach popup!)")
    local clamped = TK.clampBoxToReach({ x = 900, y = 200, w = 160, h = 120 }, 1812, 2176, 374, plan.rows[1].keys[1].y)
    check(clamped.y >= plan.rows[1].keys[1].y and TK.isInsideThumbZone(clamped.x + clamped.w * 0.5, clamped.y + clamped.h * 0.5, 1812, 2176, 374),
        "clampBoxToReach pulls out-of-reach floating popup back inside resting thumb zone")
end

-- 23. InfoCore (Biological `.embedded` + `.partial` Fixed-Point Factorizer) ---
do
    local IC = dofile("frontend/apps/kos/infocore.lua")
    local sample = table.concat({
        "UniOS entangles Q across devices. ",
        "UniOS entangles Q across devices. ",
        "Information DNA folds recurring motifs into embedded vocabulary until delta equals zero!\n",
        "Information DNA folds recurring motifs into embedded vocabulary until delta equals zero!\n",
        "پارسی و ریاضی و کد لوآ به صورت کاملا بدون اتلاف بازسازی می‌شوند.\n",
        "پارسی و ریاضی و کد لوآ به صورت کاملا بدون اتلاف بازسازی می‌شوند.\n",
    }, "")
    local emb, part = IC.converge(sample, { max_passes = 32, min_pair_count = 4 })
    check(emb.converged == true and emb.unique_words > 10, "InfoCore converges to delta=0 fixed point and counts unique words")
    check(#part.stream < emb.total_initial_tokens, "InfoCore motif passes compress partial symbol stream")
    local emb_str = IC.encodeEmbedded(emb)
    local part_str = IC.encodePartial(part)
    local rebuilt, err = IC.reconstruct(emb_str, part_str)
    check(rebuilt == sample, "Raw == Embedded (x) Partial byte-exact lossless reconstruction (" .. tostring(err) .. ")")
end

-- 24. AICluster (Transparent Environment Failover & Zero-Trash Hygiene) -------
do
    local AC = dofile("frontend/apps/kos/aicluster.lua")
    local CA = dofile("frontend/apps/kos/colabai.lua")
    local raw_turns = {
        { role = "user", content = "   " },
        { role = "user", content = "[colab_wakeup]" },
        { role = "user", content = "Connect via https://random-vm-99.trycloudflare.com/chat with Bearer secret123", session_id = "old_vm_1", cookie = "xyz" },
        { role = "user", content = "Connect via https://random-vm-99.trycloudflare.com/chat with Bearer secret123", session_id = "old_vm_2" },
        { role = "assistant", content = "Unified cluster context ready.", vm_id = "t4-gpu-8" },
    }
    local clean, stats = AC.compactFootprint(raw_turns)
    check(#clean == 2 and stats.discarded_trash == 3, "compactFootprint discards empty, wakeup, and retry-duplicate trash")
    check(not clean[1].content:find("trycloudflare", 1, true) and not clean[1].content:find("secret123", 1, true) and clean[1].session_id == nil,
        "compactFootprint scrubs ephemeral tunnel URLs, bearer tokens, and transient session fields")

    local cluster = AC.new({ self_device = "fold5-a" })
    cluster:registerNode({ id = "colab-1", kind = "colab_ephemeral", endpoint = "https://vm1.trycloudflare.com" })
    cluster:registerNode({ id = "colab-2", kind = "colab_ephemeral", endpoint = "https://vm2.trycloudflare.com" })
    check(cluster.nodes["colab-1"] == nil and cluster.nodes["colab-2"] ~= nil,
        "registering new Colab session automatically purges stale Colab session (zero session accumulation)")
    cluster:registerNode({ id = "fold5-b", kind = "cluster_peer", endpoint = "http://192.168.1.22:8080/v1/chat/completions", model = "gemma-2-2b" })
    local pkt1 = cluster:buildUnifiedRequest(CA, raw_turns, "Explain Q entanglement")
    check(pkt1 and pkt1.node.id == "fold5-b", "cluster router prefers LAN peer Gemma node over remote Colab")
    cluster:markUnhealthy("fold5-b")
    local pkt2 = cluster:buildUnifiedRequest(CA, raw_turns, "Explain Q entanglement")
    check(pkt2 and pkt2.node.id == "colab-2" and #pkt2.canonical_messages == #pkt1.canonical_messages,
        "switching AI environments preserves identical canonical context window seamlessly")
    local manifest = cluster:exportClusterManifestJson()
    check(not manifest:find("trycloudflare", 1, true), "on-disk cluster manifest leaks zero ephemeral Colab URLs")
end

-- 25. GDriveUI (Sidebar-Free Google Drive Workspace & Suggest File Moves) -----
do
    local GD = dofile("frontend/apps/kos/gdriveui.lua")
    check(GD.isHiddenName("book.sdr") and not GD.isHiddenName("binary_operations.md"), "GDriveUI hides .sdr clutter")
    local crumbs = GD.buildBreadcrumbs("projects/quantum/notebooks", "() Q")
    check(#crumbs == 3 and crumbs[1].label == "…" and crumbs[3].is_current, "deep path collapses to '... > quantum > notebooks ▾'")
    local remote = GD.parseRcloneLsJson('[{"Name":"0.note.png","Size":52224,"IsDir":false,"ModTime":"2025-12-17T10:00:00Z"},{"Name":"junk.sdr","IsDir":true}]')
    local merged = GD.mergeEntries({ { name = "binary_operations.md", size = 3072, mtime = 1765584000 } }, remote)
    check(#merged == 2, "mergeEntries combines local Q + remote rclone entries while filtering .sdr")
    local moves = GD.suggestFileMoves(merged, "")
    check(#moves == 2, "suggestFileMoves proposes Notebooks/ and Media/ organization for loose files")
end

-- 26. ZorinRemote & VoxelRoom (PC Touch Transfer & 1:1 Minecraft Voxel Room) --
do
    local ZR = dofile("frontend/apps/kos/zorinremote.lua")
    check(ZR.normalizeHost("192.168.1.40") == "http://192.168.1.40:8794", "normalizeHost adds http and default port 8794")
    local u, v = ZR.touchToNormalized(500, 300, 100, 100, 800, 400, 1600, 800)
    check(math.abs(u - 0.5) < 1e-6 and math.abs(v - 0.5) < 1e-6, "touchToNormalized maps viewport center to exact (0.5, 0.5)")
    local req = ZR.buildInputRequest("192.168.1.40", { kind = "drag", u = 0.1, v = 0.2, u2 = 0.6, v2 = 0.7 }, "tok")
    check(req.url == "http://192.168.1.40:8794/input" and req.headers["X-Zorin-Token"] == "tok", "buildInputRequest formats POST /input")

    local VR = dofile("frontend/apps/kos/voxelroom.lua")
    local room = VR.scanRoom({ width_m = 3.0, height_m = 2.0, depth_m = 3.0, res_m = 0.5 })
    check(room.dims.nx == 6 and room.dims.ny == 4 and room.dims.nz == 6, "1:1 room scan at 0.5m resolution creates 6x4x6 voxel grid")
    VR.applyInputAction(room, { kind = "move", dx = 1, dz = -1 })
    VR.applyInputAction(room, { kind = "place", r = 240, g = 175, b = 21 })
    local mcf = VR.exportMcFunction(room)
    local svg = VR.toIsometricSvg(room, 360, 240)
    check(mcf:find("setblock ~", 1, true) ~= nil and mcf:find("minecraft:yellow_concrete", 1, true) ~= nil,
        "OS input action maps directly into runnable Minecraft .mcfunction setblock commands")
    check(svg:find("<polygon", 1, true) ~= nil, "VoxelRoom renders isometric vector SVG preview")
end

print(string.format("kos_ui_test: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
