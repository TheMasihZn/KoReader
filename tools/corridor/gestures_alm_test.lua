-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Long-press on any corner is ALM's (gestures.koplugin defaults.lua + almcorners.lua).
Run from the repo root:  lua tools/corridor/gestures_alm_test.lua
]]
local pass, fail = 0, 0
local function check(ok, what)
    if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end

local AlmCorners = dofile("plugins/gestures.koplugin/almcorners.lua")

-- defaults.lua: every hold corner in both modes is ALM (Device stubbed: every has...() is false)
package.loaded["device"] = setmetatable({}, { __index = function() return function() return false end end })
local defaults = dofile("plugins/gestures.koplugin/defaults.lua")
for _, mode in ipairs(AlmCorners.modes) do
    for _, ges in ipairs(AlmCorners.corners) do
        local v = defaults[mode] and defaults[mode][ges]
        check(v and v.alm_ask == true and next(v, "alm_ask") == nil, mode .. "." .. ges .. " defaults to alm_ask only")
    end
end

-- isStock
check(AlmCorners.isStock(nil), "nil corner is stock")
check(AlmCorners.isStock({}), "empty corner is stock")
check(AlmCorners.isStock({ refresh_content = true }), "old FM refresh default is stock")
check(not AlmCorners.isStock({ refresh_content = true, history = true }), "refresh plus another action is user-set")
check(not AlmCorners.isStock({ toggle_bookmark = true }), "other action is user-set")

-- apply: stock corners switch, user corners stay, missing modes are skipped
local data = {
    gesture_fm = { hold_top_right_corner = { refresh_content = true },
                   hold_bottom_left_corner = { history = true } },
    gesture_reader = { hold_top_left_corner = {} },
}
local changed = AlmCorners.apply(data)
check(changed == 7, "7 of 8 corners switched (one user-set), got " .. changed)
check(data.gesture_fm.hold_top_right_corner.alm_ask == true, "FM top-right refresh -> ALM")
check(data.gesture_fm.hold_bottom_left_corner.history == true and data.gesture_fm.hold_bottom_left_corner.alm_ask == nil,
      "user-set FM bottom-left kept")
check(data.gesture_reader.hold_top_left_corner.alm_ask == true, "reader empty corner -> ALM")
check(data.gesture_reader.hold_bottom_right_corner.alm_ask == true, "reader unset corner -> ALM")
check(AlmCorners.apply(data) == 0, "second apply changes nothing")
check(AlmCorners.apply({ custom_multiswipes = {} }) == 0, "no gesture modes: nothing to do")
check(AlmCorners.apply(nil) == 0, "nil data: nothing to do")

-- always: apps/kos/almcorner.lua decides before any window sees the touch
local AC = dofile("frontend/apps/kos/almcorner.lua")
local zones = { { x = 0, y = 0, w = 1/8, h = 1/8 }, { x = 7/8, y = 7/8, w = 1/8, h = 1/8 } }
check(AC.inCorner({ x = 5, y = 5 }, 800, 1000, zones) and AC.inCorner({ x = 799, y = 999 }, 800, 1000, zones), "corners hit")
check(not AC.inCorner({ x = 400, y = 5 }, 800, 1000, zones) and not AC.inCorner({ x = 5, y = 999 }, 800, 1000, zones), "elsewhere not")
check(AC.isTaken({ name = "ScreenSaver" }, { x = 5, y = 5 }) and AC.isTaken(nil, { x = 5, y = 5 }), "not on the lock screen")
check(not AC.isTaken({ covers_fullscreen = true }, { x = 5, y = 5 }) and not AC.isTaken({ modal = true }, { x = 5, y = 5 }), "over windows and dialogs")
local kbd = { is_keyboard = true, dimen = { x = 0, y = 600, w = 800, h = 400 } }
check(AC.isTaken(kbd, { x = 5, y = 990 }) and not AC.isTaken(kbd, { x = 5, y = 5 }), "a key keeps its hold, the corner above the keyboard is ALM's")

print(string.format("gestures_alm_test: %d checks, %d failures", pass + fail, fail))
if fail > 0 then os.exit(1) end
