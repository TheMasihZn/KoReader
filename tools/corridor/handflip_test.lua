-- Unit tests for frontend/apps/kos/handflip.lua
package.path = "frontend/?.lua;frontend/?/init.lua;" .. package.path

local HandFlip = require("apps/kos/handflip")

local pass, fail = 0, 0
local function check(cond, msg)
    if cond then
        pass = pass + 1
    else
        fail = fail + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

-- Default right-hand mode
HandFlip.set("right")
check(not HandFlip.isFlipped(), "default mode is right-hand (not flipped)")
check(HandFlip.mirrorX(50, 100, 1000) == 50, "mirrorX is identity in right-hand mode")

local wins = { "files", "alm", "terminal" }
local right_order = HandFlip.order(wins)
check(right_order[1] == "files" and right_order[3] == "terminal", "order unchanged in right-hand mode")

-- Four-finger swipe left activates left-hand mirror mode
local st_left = HandFlip.onFourFingerSwipe("left")
check(st_left.flipped and st_left.hand == "left", "four-finger swipe left enables mirror mode")
check(st_left.flip_font == false and st_left.mirror_glyphs == false and st_left.keep_reading_order == true,
    "fonts and text are NEVER flipped in mirror mode")

check(HandFlip.mirrorX(50, 100, 1000) == 850, "mirrorX flips slot horizontally")

local mr = HandFlip.mirrorRect({ x = 20, y = 40, w = 120, h = 60 }, 500)
check(mr.x == 360 and mr.y == 40 and mr.w == 120 and mr.h == 60, "mirrorRect moves x only")
check(mr.flip_font == false and mr.mirror_glyphs == false, "mirrorRect keeps text unflipped")

local left_order = HandFlip.order(wins)
check(left_order[1] == "terminal" and left_order[2] == "alm" and left_order[3] == "files",
    "window order reversed in left-hand mode")
check(wins[1] == "files", "order() does not mutate original list")

local tt = HandFlip.textTransform()
check(tt.flip_font == false and tt.mirror_glyphs == false and tt.keep_reading_order == true,
    "textTransform invariant holds")

-- Four-finger swipe right restores normal right-hand mode
local st_right = HandFlip.onFourFingerSwipe("right")
check(not st_right.flipped and st_right.hand == "right", "four-finger swipe right restores right-hand mode")

-- Toggle works cleanly
check(HandFlip.toggle().flipped == true, "toggle switches right -> left")
check(HandFlip.toggle().flipped == false, "toggle switches left -> right")

print(string.format("handflip_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
