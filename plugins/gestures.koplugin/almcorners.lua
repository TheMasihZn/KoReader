-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Long-press on any corner asks ALM by default (all four corners, file browser and reader).

defaults.lua carries this for new installs; apply() upgrades saved gesture settings once:
a corner that is empty or still on the old stock default (refresh) switches to ALM,
a corner the user set to anything else stays as it is.

No KOReader modules needed, so tools/corridor/gestures_alm_test.lua can load it on a PC.
]]
local AlmCorners = {
    action = "alm_ask",
    modes = { "gesture_fm", "gesture_reader" },
    corners = { "hold_top_left_corner", "hold_top_right_corner",
                "hold_bottom_left_corner", "hold_bottom_right_corner" },
}

-- Empty, or exactly the old stock FM default { refresh_content = true }.
function AlmCorners.isStock(cur)
    if cur == nil or next(cur) == nil then return true end
    local k, v = next(cur)
    return k == "refresh_content" and v == true and next(cur, k) == nil
end

--- Switches stock corners in saved gesture data to ALM; returns how many changed.
function AlmCorners.apply(data)
    local changed = 0
    for _, mode in ipairs(AlmCorners.modes) do
        local saved = data and data[mode]
        if saved then
            for _, ges in ipairs(AlmCorners.corners) do
                if AlmCorners.isStock(saved[ges]) then
                    saved[ges] = { [AlmCorners.action] = true }
                    changed = changed + 1
                end
            end
        end
    end
    return changed
end

return AlmCorners
