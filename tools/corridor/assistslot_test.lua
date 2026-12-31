-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/assistslot_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local S = dofile("frontend/apps/kos/assistslot.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

check("landscape: side by side", S.dirFor(2400, 1080) == "row")
check("phone upright: stacked", S.dirFor(1080, 2340) == "column")
check("Fold 5 opened flat (1812x2176): side by side", S.dirFor(1812, 2176) == "row")
check("Fold 5 cover (904x2316): stacked", S.dirFor(904, 2316) == "column")
check("square: side by side", S.dirFor(1000, 1000) == "row")

local anchor = { name = "notes" }
local o = S.splitOpts(anchor, 1812, 2176, nil)
check("1/3 share", math.abs(o.share - 1 / 3) < 1e-9 and o.next_to == anchor and o.follow_orientation)
check("slot at the end by default", o.slot_first == false)
local start = { readSetting = function(_, k) return k == "kos_assist_side" and "start" or nil end }
check("slot at the start when set", S.splitOpts(anchor, 100, 100, start).slot_first == true)

-- a layout tree as Workspace:addPane builds it with share = 1/3
local app, face, other = { pane = { t = "app" } }, { pane = { t = "face" } }, { pane = { t = "other" } }
local tree = { dir = "row", children = { { dir = "column", children = { app, other }, sizes = { .5, .5 } }, face },
               sizes = { 2 / 3, 1 / 3 }, follow_orientation = true, slot = 2 }
check("slot pane found", S.slotPane(tree) == face.pane)
S.followOrientation(tree, 1080, 2340)
check("turns to stacked when the screen turns tall", tree.dir == "column")
check("inner splits keep their own direction", tree.children[1].dir == "column")
S.followOrientation(tree, 2340, 1080)
check("back to side by side", tree.dir == "row")
check("no slot in a plain tree", S.slotPane({ dir = "row", children = { app, other }, sizes = { .5, .5 } }) == nil)
check("single pane tree", S.slotPane(app) == nil)

print(string.format("assistslot: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
