-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Three fingers on a window: pull them together or apart to resize it, move them to move it.

On a window that is shown as a blueprint two fingers zoom and move its content (apps/kos/blueprint.lua); they are kept
from the detector as well.

KOReader's gesture detector knows two fingers at most. This looks at the touches before the detector: from the third
finger on they are kept from it until all fingers are up, and Windows.threeFinger(phase, x, y, scale) gets them instead
(phase "start", "move", "end"; x, y = where the middle of the fingers is; scale = 1 at the start).

`track` is pure (tests/kos/windowstest.lua).
]]

local ThreeFinger = {}

local function middle(down)
    local n, x, y = 0, 0, 0
    for _, p in pairs(down) do n, x, y = n + 1, x + p.x, y + p.y end
    if n == 0 then return 0, 0, 0, 0 end
    x, y = x / n, y / n
    local spread = 0
    for _, p in pairs(down) do spread = spread + math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2) end
    return n, x, y, spread / n
end

--- Pure: takes the touches of one input frame into `state` (start with {}).
-- @return keep (true: the detector must not see this frame), phase or nil, x, y, scale
function ThreeFinger.track(state, tevs)
    state.down = state.down or {}
    for _, t in ipairs(tevs) do
        if t.slot ~= nil then
            if t.id == -1 then state.down[t.slot] = nil
            elseif t.x and t.y then state.down[t.slot] = { x = t.x, y = t.y } end
        end
    end
    local n, x, y, spread = middle(state.down)
    if n >= 3 and not state.on then
        state.on, state.spread, state.fingers = true, math.max(spread, 1), n
        state.last = { x, y, 1 }
        return true, "start", x, y, 1
    end
    if not state.on then return false end
    local phase
    if not state.over then
        if n == state.fingers then
            state.last = { x, y, spread / state.spread }
            phase = "move"
        else -- a finger came up: what they showed until then counts
            state.over = true
            phase = "end"
        end
    end
    if n == 0 then state.on, state.over = nil, nil end
    if phase then return true, phase, state.last[1], state.last[2], state.last[3] end
    return true
end

function ThreeFinger.install()
    local input = require("device").input
    local detector = input and input.gesture_detector
    if not detector or detector._kos_three then return end
    detector._kos_three = true
    local state = {}
    local Blueprint = require("apps/kos/blueprint")
    local feedEvent = detector.feedEvent
    detector.feedEvent = function(self, tevs)
        local ok, keep, phase, x, y, scale = pcall(ThreeFinger.track, state, tevs)
        if not ok then state = {} return feedEvent(self, tevs) end
        if keep then
            if phase == "start" then
                self:dropContacts()
                pcall(Blueprint.cancel)
            end
            if phase then
                local fine, err = pcall(require("apps/kos/windows").threeFinger, phase, x, y, scale)
                if not fine then require("logger").err("ThreeFinger:", err) end
            end
            return {}
        end
        local fine, mine, begins = pcall(Blueprint.fingers, state.down)
        if not fine then require("logger").err("Blueprint:", mine) end
        if fine and mine then
            if begins then self:dropContacts() end
            return {}
        end
        local gestures = feedEvent(self, tevs)
        if next(state.down) == nil then require("apps/kos/windows").fingersUp() end
        return gestures
    end
end

return ThreeFinger
