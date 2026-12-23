-- Unit tests for UniOS UX modules: layerpriority.lua, reachkbd.lua, ambientux.lua
package.path = "frontend/?.lua;frontend/?/init.lua;" .. package.path

local LayerPriority = require("apps/kos/layerpriority")
local ReachKbd = require("apps/kos/reachkbd")
local AmbientUX = require("apps/kos/ambientux")

local pass, fail = 0, 0
local function check(cond, msg)
    if cond then
        pass = pass + 1
    else
        fail = fail + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

-- 1. LayerPriority: overlap rules
check(not LayerPriority.canOverlap(1, 2), "positive priorities must not overlap")
check(not LayerPriority.canOverlap(3, 4), "positive priorities 3 & 4 must not overlap")
check(LayerPriority.canOverlap(0, 2), "priority 0 may overlap")
check(LayerPriority.canOverlap(-1, -100), "negative priorities may overlap")
check(LayerPriority.canOverlap(-math.huge, 5), "-inf priority may overlap")

local stack = LayerPriority.stackBars(1000, 2000, {
    { id = "taskbar", edge = "bottom", height = 60, priority = 3 },
    { id = "voice_back", edge = "bottom", height = 48, priority = 2 },
    { id = "bg_glow", edge = "bottom", height = 100, priority = 0 },
    { id = "status", edge = "top", height = 40, priority = 2 },
})
check(stack.rects.taskbar.y == 1940, "highest-priority bottom bar at outer edge")
check(stack.rects.voice_back.y == 1892, "second bottom bar stacked inward with no overlap")
check(stack.keyboard_bottom_y == 1892, "keyboard pushed up above bottom bar stack")
check(stack.rects.bg_glow.overlaps == true, "priority 0 bar allowed to overlap")
check(stack.top_inset == 40, "top inset matches positive top bar")

-- 2. LayerPriority: WordBuffer
local wb = LayerPriority.WordBuffer.new()
wb:push("s"); wb:push("a"); wb:push("l"); wb:push("a"); wb:push("m")
check(wb.word == "salam", "word buffer tracks active word")
wb:setCandidates({ "سلام", "salame" })
wb:replaceWord("سلام")
check(wb.stream == "سلام", "replaceWord updates stream")
wb:push(" ")
check(wb.word == "", "space resets current word while keeping stream")
check(wb.stream == "سلام ", "stream preserved after space")

-- 3. LayerPriority: Floating keyboard soft-wrap & deform
local lines = LayerPriority.softWrapLines(1000, 6, 30, 0, { x = 600, y = 40, w = 360, h = 80, margin = 10 })
check(lines[1].wrapped == false and lines[1].max_w == 1000, "top line unaffected")
check(lines[3].wrapped == true and lines[3].max_w == 590, "overlapping line soft-wraps to left side")

local deformed = LayerPriority.deformRects(
    { { id = "card", x = 100, y = 200, w = 200, h = 80 } },
    { x = 80, y = 180, w = 240, h = 120, margin = 4 },
    800, 1200
)
check(deformed[1].deformed == true, "overlapping view is deformed around floating keyboard")
check(deformed[1].y + deformed[1].h <= 176, "deformed view pushed cleanly above obstacle")

-- 4. LayerPriority: Button min bounds & cutout safe zone & DialogMemory
local btn = LayerPriority.ensureButtonBounds(20, 20, 60, 18, 6, 8, 6, 50, 20)
check(btn.w >= 102 and btn.h >= 32, "button background never smaller than icon + gap + text + pad")

local sz = LayerPriority.safeZones(1812, 2176, { x = 1350, y = 16, w = 48, h = 48 })
check(sz.top == 68, "top margin includes Fold UDC camera cutout")
check(#sz.top_slots == 2, "top margin exposes reusable left/right slots")

local dm = LayerPriority.DialogMemory.new()
dm:remember("alm", 120, 340, 400, 220)
local recalled = dm:recall("alm", 800, 1200)
check(recalled.remembered and recalled.x == 120 and recalled.y == 340, "dialog reopens where last closed")
local clamped = dm:recall("alm", 300, 500)
check(clamped.w == 300 and clamped.x == 0, "recalled dialog clamps to smaller window")

-- 5. ReachKbd: StateDial
local dial = ReachKbd.StateDial.new({ "min", "normal", "max" }, 2)
check((dial:current()) == "normal", "dial starts at initial state")
check((dial:next()) == "max", "dial advances cyclically")
check((dial:next()) == "min", "dial wraps around")
check((dial:prev()) == "max", "dial steps backward with wrap")

-- 6. ReachKbd: fitToRegion (circle + tall rectangle)
local circle_fit = ReachKbd.fitToRegion({ shape = "circle", cx = 100, cy = 100, r = 90 }, nil, { min_key_w = 36, min_key_h = 36, pad = 4 })
check(#circle_fit.placed > 0 and #circle_fit.dropped > 0, "tight circle places core keys and drops low priority")
for i = 1, #circle_fit.placed do
    check(circle_fit.placed[i].w >= 36 and circle_fit.placed[i].h >= 36, "placed key respects minimum size")
end
local has_left = false
for i = 1, #circle_fit.placed do
    if circle_fit.placed[i].key == "left" then has_left = true end
end
check(not has_left, "lowest-priority left arrow dropped in tight circle")

local tall_fit = ReachKbd.fitToRegion({ shape = "rect", cx = 100, cy = 220, w = 140, h = 400 }, nil, { min_key_w = 36, min_key_h = 36, pad = 4 })
check(#tall_fit.placed >= 20, "tall rectangle accommodates keys vertically")

-- 7. ReachKbd: CharCatalog & deterministic color encoding
local cat = ReachKbd.CharCatalog.new({
    { char = "A", meaning = "alpha", stroke_hint = "triangle", signature = { 1, 0, 1, 0 } },
    { char = "O", meaning = "omega", stroke_hint = "loop",     signature = { 0, 1, 0, 1 } },
})
local pred = cat:predict({ 0.9, 0.1, 0.95, 0 }, 1)
check(pred[1].char == "A" and pred[1].score > 0.9, "predict ranks closest character first")
local c1 = ReachKbd.encodeColor(cat.entries[1])
local c2 = ReachKbd.encodeColor(cat.entries[1])
check(c1:match("^#%x%x%x%x%x%x$") and c1 == c2, "color encoding is deterministic #RRGGBB")

-- 8. AmbientUX: GradientCache, DwellDetector, Relumino, ALM corner, ReaderGuard, SettingsSync
local gc = AmbientUX.GradientCache.new()
local pal1, hit1 = gc:getPalette(20, 40, 80)
local pal2, hit2 = gc:getPalette(20, 40, 80)
check(not hit1 and hit2 and pal1 == pal2, "gradient palette computed once and cached")
check(pal1.opposite.r == 235 and pal1.opposite.g == 215 and pal1.opposite.b == 175, "opposite color exact")
local bubbles = gc:bubblesAt(20, 40, 80, 5, 1000, 2000, 1.0)
check(#bubbles == 5, "deterministic bubbles generated from cached palette")
check(AmbientUX.placeholderAlpha(true, true) < AmbientUX.placeholderAlpha(false, false), "loading selected text lowers alpha")

local dwell = AmbientUX.DwellDetector.new({ is_eink = false, v_threshold = 30, hold_ms = 400 })
check(not dwell:sample(100, 100, 0).triggered, "first sample does not trigger")
check(not dwell:sample(101, 100, 200).triggered, "short dwell does not trigger")
check(not dwell:sample(101, 101, 450).triggered, "250 ms dwell still below 400 ms threshold")
check(dwell:sample(101, 101, 650).triggered, "v -> 0 held >= 400 ms triggers dwell")

local dwell_eink = AmbientUX.DwellDetector.new({ is_eink = true })
check(dwell_eink.hold_ms > dwell.hold_ms, "e-ink dwell threshold dialed down")

local st_in = AmbientUX.reluminoStyle("input", true)
local st_ed = AmbientUX.reluminoStyle("edittext", true)
check(st_in.outline_safe and st_in.font_weight == "bold" and st_ed.font_weight == "regular", "Relumino differentiates input vs edittext by weight only")
check(AmbientUX.shouldRescale("desktop_long_press") and AmbientUX.shouldRescale("menu_open"), "manual rescale triggers work")

local alm = AmbientUX.randomAlmEntry({ { key = "q", meaning = "core" }, { key = "u", meaning = "unios" } }, "top_left", 1)
check(alm.show_dialog == false and alm.text == "u: unios", "corner ALM lookup returns inline entry with no dialog")

local act = AmbientUX.readerAction("delete_file", "red", true)
check(act.requires_thumb_confirm and act.user_responsibility, "irreversible reader action requires thumb confirm")

local synced = AmbientUX.reconcileSettings(
    { pointer_speed = { value = 7, updated_at = 200 }, theme = { value = "dark", updated_at = 50 } },
    { pointer_speed = { value = 4, updated_at = 100 }, theme = { value = "gray", updated_at = 300 } }
)
check(synced.push_to_host.pointer_speed == 7, "newer local setting pushes to host")
check(synced.pull_to_local.theme == "gray", "newer host setting pulls to local")

print(string.format("unios_ux_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
