-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests of the keyboard placement (apps/kos/kbdplace), no device needed:
--   luajit tools/corridor/kbdplace_test.lua        (from the repository root)
package.path = "frontend/?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local settings = {}
G_reader_settings = {
    readSetting = function(_, k) return settings[k] end,
    saveSetting = function(_, k, v) settings[k] = v end,
}
local events, dirty = {}, 0
package.loaded["ui/uimanager"] = {
    broadcastEvent = function(_, ev) table.insert(events, ev) end,
    setDirty = function() dirty = dirty + 1 end,
    nextTick = function(_, fn) fn() end,
}
package.loaded["ui/event"] = { new = function(_, name, arg) return { name = name, arg = arg } end }
local attached, released = 0, 0
local docked_kb
package.loaded["ui/dock"] = {
    installed = true,
    isDocked = function(kb) return kb == docked_kb end,
    release = function() released = released + 1; docked_kb = nil end,
    attach = function(kb) attached = attached + 1; docked_kb = kb end,
}

local K = require("apps/kos/kbdplace")

-- floatRect: default centred, above the bottom, on screen
local r = K.floatRect(1000, 2000, 400, nil)
check(r.w == 720 and r.x == 140, "default width and centred")
check(r.y + r.h <= 2000 and r.y == 2000 - 400 - 160, "default height above the bottom")
-- saved fractions survive a different screen (fold/unfold), clamped on screen
r = K.floatRect(2000, 1000, 400, { x = 0.9, y = 0.9, w = 0.5 })
check(r.w == 1000 and r.x == 1000 and r.y == 600, "fractions clamped on a new screen")
r = K.floatRect(1000, 2000, 400, { w = 0.1 })
check(r.w == 400, "minimum width")
-- moved stays on screen
local m = K.moved({ x = 100, y = 100, w = 500, h = 300 }, -500, 5000, 1000, 2000)
check(m.x == 0 and m.y == 1700, "drag clamped to screen")
-- snapping
check(K.shouldSnap({ x = 0, y = 1660, w = 500, h = 300 }, 2000), "near bottom snaps")
check(not K.shouldSnap({ x = 0, y = 1000, w = 500, h = 300 }, 2000), "middle stays floating")
-- toFrac round trip
local f = K.toFrac({ x = 250, y = 500, w = 500, h = 1 }, 1000, 2000)
check(f.x == 0.25 and f.y == 0.25 and f.w == 0.5, "fractions")
-- splitIndex by width
check(K.splitIndex({ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }) == 5, "10 equal keys split 5|5")
check(K.splitIndex({ 1.5, 1, 1, 1, 1, 1, 1, 1, 1.5 }) == 4 or K.splitIndex({ 1.5, 1, 1, 1, 1, 1, 1, 1, 1.5 }) == 5, "wide edges")
check(K.splitIndex({ 1.5, 1, 1, 3, 1, 1, 1.5 }) == 3 or K.splitIndex({ 1.5, 1, 1, 3, 1, 1, 1.5 }) == 4, "space bar row")
check(K.splitIndex({ 1, 1 }) == 1, "two keys")
-- nextMode cycle
check(K.nextMode("docked") == "split" and K.nextMode("split") == "floating" and K.nextMode("floating") == "reach"
    and K.nextMode("reach") == "docked", "cycle")
-- the area the thumb reaches
local ra = K.reachArea(904, 2316, 360, nil)
check(ra.kind == "polygon" and #ra.points == 14, "default reach area: a quarter disc")
local rr = math.floor(ra.points[2][1] + 0.5)
check(rr == 904 - 859, "radius 95% of a narrow screen (65 mm would be wider)")
local saved = K.reachArea(1000, 2000, 160, { kind = "rect", x = 0.1, y = 0.5, w = 0.5, h = 0.25 })
check(saved.x == 100 and saved.y == 1000 and saved.w == 500 and saved.h == 500, "saved area in fractions")

-- the mode in force: chosen, or split on a wide screen when never chosen
check(K.effectiveMode(nil, 904, 360) == "docked", "Fold cover (402 dp): docked")
check(K.effectiveMode(nil, 1812, 360) == "split", "Fold unfolded (805 dp): split")
check(K.effectiveMode("docked", 1812, 360) == "docked", "a chosen mode wins")
check(K.effectiveMode("bogus", 1812, 360) == "split", "a bad setting counts as never chosen")
-- the free middle of a split keyboard
local gr = K.gapRect(1812, 2176, 600, 610, 500)
check(gr.x == 600 and gr.w == 602 and gr.y == 1676 and gr.h == 500, "gap between the halves")
check(K.gapRect(1000, 2000, 500, 500, 400) == nil, "no gap when the halves touch")

-- modes and settings
check(K.mode() == "docked", "default docked")
settings.keyboard_mode = "bogus"
check(K.mode() == "docked", "bad setting falls back")
settings.keyboard_mode = nil
check(not K.overlays(), "docked does not overlay")

-- a keyboard on screen
local kb = { visible = true, resized = 0 }
function kb:onScreenResize() self.resized = self.resized + 1 end
K.announce(kb, { x = 0, y = 1600, w = 1000, h = 400 })
local g = K.get()
check(g.mode == "docked" and g.visible == true and g.rect.h == 400, "get() while docked")
check(events[#events].name == "KeyboardPlacementChanged" and events[#events].arg.visible == true, "event sent")

docked_kb = kb
K.setMode("split")
check(K.overlays(), "split is drawn over the windows (see-through middle), no dock strip")
K.announce(kb, { x = 0, y = 1600, w = 1000, h = 400 }, { x = 350, y = 1600, w = 300, h = 400 })
check(K.get().gap.w == 300, "get() tells the gap")
K.setMode("docked")
check(attached == 1, "back to docked attaches")
attached, released, kb.resized = 0, 0, 0
docked_kb = kb
K.setMode("floating")
check(settings.keyboard_mode == "floating" and K.overlays(), "floating saved and overlays")
check(released == 1 and attached == 0 and kb.resized == 1, "floating undocks and relayouts")
K.setMode("docked")
check(attached == 1 and docked_kb == kb, "docked attaches again")
K.setMode("nope")
check(settings.keyboard_mode == "docked", "unknown mode ignored")

-- the layout manager's slot
K.dockInto({ x = 0, y = 0, w = 300, h = 900 })
check(K.get().mode == "slot" and K.overlays(), "slot mode")
local resized = kb.resized
K.dockInto({ x = 0, y = 0, w = 300, h = 900 })
check(kb.resized == resized, "same rect again is a no-op")
K.dockInto(nil)
check(K.get().mode == "docked" and not K.overlays(), "slot cleared")
check(kb.resized == resized + 1, "clearing the slot relayouts")

-- visibility
local n = #events
kb.visible = false
K.forget(kb)
check(#events == n + 1 and events[#events].arg.visible == false, "closing sends visible=false")
check(K.get().visible == false, "no keyboard, not visible")

-- where the keys are
local kr = K.keyRects({ mode = "split", visible = true, rect = { x = 0, y = 900, w = 1000, h = 300 }, gap = { x = 350, y = 900, w = 250, h = 300 } })
check(#kr == 2 and kr[1].w == 350 and kr[2].x == 600 and kr[2].w == 400, "split: two halves")
check(#K.keyRects({ mode = "floating", visible = true, rect = { x = 5, y = 5, w = 9, h = 9 } }) == 1, "floating: one rectangle")
check(#K.keyRects({ mode = "docked", visible = true, rect = { x = 5, y = 5, w = 9, h = 9 } }) == 0, "docked: its own strip")
check(#K.keyRects({ mode = "floating", visible = false, rect = { x = 5, y = 5, w = 9, h = 9 } }) == 0, "closed: none")

-- apart: each half where it was put, never closer than APART_MIN_PX
check(K.nextMode("apart") == "floating" and K.MODES.apart, "apart is a mode; its key goes on to floating")
local L, R = K.apartRects(1000, 2000, { w = 300, h = 400 }, { w = 300, h = 400 }, nil, 1900)
check(L.x == 0 and L.y == 1500 and R.x == 700 and R.y == 1500, "apart, nothing saved: bottom corners above the lift")
L, R = K.apartRects(1000, 2000, { w = 300, h = 400 }, { w = 300, h = 400 }, { left = { 0.1, 0.8 }, right = { 0.3, 0.8 } }, 1900)
check(L.x == 100 and L.y == 1600 and L.y + L.h == 2000, "a saved half may go down to the screen's edge")
check(not K.tooClose(L, R, K.APART_MIN_PX), "overlapping saved halves are pushed apart")
check(R.x == 100 + 300 + K.APART_MIN_PX, "the right half gives way sideways, the shortest way")
local mv = K.keepApart({ x = 310, y = 10, w = 300, h = 400 }, { x = 0, y = 0, w = 300, h = 400 }, 1000, 2000)
check(mv.x == 324 and mv.y == 10, "dragged half stops 24 px from the other")
mv = K.keepApart({ x = 900, y = 1900, w = 300, h = 400 }, nil, 1000, 2000)
check(mv.x == 700 and mv.y == 1600, "dragged half stays on screen")
local g = K.apartGap({ x = 0, y = 1500, w = 300, h = 400 }, { x = 700, y = 1600, w = 300, h = 400 })
check(g and g.x == 300 and g.w == 400 and g.y == 1600 and g.h == 300, "gap between apart halves: their shared height")
check(K.apartGap({ x = 0, y = 0, w = 300, h = 400 }, { x = 0, y = 500, w = 300, h = 400 }) == nil, "one above the other: no gap")
local fr = K.apartFrac({ x = 100, y = 1000 }, { x = 500, y = 1500 }, 1000, 2000)
check(fr.left[1] == 0.1 and fr.left[2] == 0.5 and fr.right[1] == 0.5 and fr.right[2] == 0.75, "apart fractions")
local kr = K.keyRects({ mode = "apart", visible = true, rect = { x = 0, y = 0, w = 1000, h = 900 },
    halves = { left = { x = 0, y = 0, w = 300, h = 400 }, right = { x = 600, y = 500, w = 300, h = 400 } } })
check(#kr == 2 and kr[2].x == 600 and kr[2].y == 500, "keyRects: the two halves as they are")
check(K.seamFor(783) == 31 and K.seamFor(100) == 8, "seam: 4% of a half's height, at least 8 px")

print(string.format("kbdplace: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
