--[[--
UniOS Momentary Left/Right-Hand Mirror Flip (Text & Font Never Flipped).

Allows holding the phone with either hand by mirroring horizontal positions and window/item
order via a quick gesture (e.g. four-finger swipe left/right).

Strict invariant:
  * Fonts, glyphs, and text strings are NEVER mirrored or flipped.
  * Underlying arrays/data are never mutated (order() returns a shallow copy).

Pure Lua (5.1-5.4 / LuaJIT), zero UI deps.
]]

local HandFlip = {
    hand = "right", -- "right" (default) | "left" (mirrored for left hand)
}

function HandFlip.isFlipped()
    return HandFlip.hand == "left"
end

function HandFlip.set(side)
    if side == "left" or side == true then
        HandFlip.hand = "left"
    else
        HandFlip.hand = "right"
    end
    return HandFlip.state()
end

function HandFlip.toggle()
    return HandFlip.set(HandFlip.hand == "left" and "right" or "left")
end

--- Handles a momentary four-finger swipe ("left" -> left-hand mirror, "right" -> normal right-hand).
function HandFlip.onFourFingerSwipe(direction)
    if direction == "left" then
        return HandFlip.set("left")
    elseif direction == "right" then
        return HandFlip.set("right")
    end
    return HandFlip.state()
end

--- Current mirror state, explicitly guaranteeing fonts and text stay unflipped.
function HandFlip.state()
    return {
        hand = HandFlip.hand,
        flipped = HandFlip.isFlipped(),
        flip_font = false,
        mirror_glyphs = false,
        keep_reading_order = true,
    }
end

--- Mirrors a box's horizontal x coordinate inside container_w when in left-hand mode.
function HandFlip.mirrorX(x, w, container_w)
    if not HandFlip.isFlipped() then return x end
    return (container_w or 0) - (x or 0) - (w or 0)
end

--- Mirrors a rect's x position while keeping w, h, y, and text orientation untouched.
function HandFlip.mirrorRect(rect, container_w)
    if not rect then return nil end
    return {
        x = HandFlip.mirrorX(rect.x, rect.w, container_w),
        y = rect.y,
        w = rect.w,
        h = rect.h,
        flip_font = false,
        mirror_glyphs = false,
    }
end

--- Returns a shallow copy of list in reversed order when flipped (never mutates input).
function HandFlip.order(list)
    local out = {}
    local n = #(list or {})
    if not HandFlip.isFlipped() then
        for i = 1, n do out[i] = list[i] end
        return out
    end
    for i = 1, n do out[i] = list[n - i + 1] end
    return out
end

--- Text transform invariant: fonts and glyphs must never be flipped.
function HandFlip.textTransform()
    return {
        flip_font = false,
        mirror_glyphs = false,
        keep_reading_order = true,
    }
end

return HandFlip
