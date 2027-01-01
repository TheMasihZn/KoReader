-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Part of tools/corridor/test.lua: where controls stand (apps/kos/ui/focus.lua) and
-- whether the keyboard that is always open belongs to a page (apps/kos/restkeyboard.lua)
local Focus = require("apps/kos/ui/focus")
return function(check)

local near, inside, first = true, true, true
for _, hand in ipairs(Focus.HANDS) do for w = 260, 1400, 95 do for h = 130, 1200, 107 do
    for _, saved in ipairs{ false, { 0.5, 0.5 }, { 0.8, 0.6 }, { 0.1, 0.2 }, { -1, 3 } } do
        local area = { x = 12, y = 40, w = w, h = h }
        local slots = Focus.place(area, hand, saved or nil, 56, 8, 40)
        first = first and #slots >= 1
        for i, a in ipairs(slots) do
            inside = inside and a.x >= 12 + 27 and a.x <= 12 + w - 27 and a.y >= 40 + 27 and a.y <= 40 + h - 27
            for j = i + 1, #slots do
                near = near and (a.x - slots[j].x) ^ 2 + (a.y - slots[j].y) ^ 2 >= 63 ^ 2
            end
        end
    end
end end end
check(near, "no two controls come closer than the least distance")
check(inside, "every control is whole on the page")
check(first, "there is always one")
local s = Focus.place({ x = 0, y = 0, w = 400, h = 400 }, "right", nil, 56, 8, 40)
check(s[1].x == 372 and s[1].y == 372, "right hand: from the lower right corner")
check(Focus.place({ x = 0, y = 0, w = 400, h = 400 }, "left", nil, 56, 8, 40)[1].x == 28, "left hand: from the lower left corner")
local b = Focus.place({ x = 0, y = 0, w = 400, h = 400 }, "both", nil, 56, 8, 40)
check(b[1].x == 372 and b[2].x == 28, "both hands: by turns")
local rings = {}
for _, p in ipairs(s) do rings[p.ring] = (rings[p.ring] or 0) + 1 end
check(rings[1] == 2 and rings[2] == 4 and rings[3] == 5, "a corner holds 2, 4 and 5 controls in its first rings")
check(#Focus.place({ x = 0, y = 0, w = 600, h = 600 }, "right", { 0.5, 0.5 }, 56, 8, 7) == 7, "six stand around a free point")

local function order(...) return table.concat(Focus.rank(...), "") end
check(order({ "a", "b", "c" }, {}) == "abc", "without presses: the more global one first")
check(order({ "a", "b", "c" }, { c = 4 }) == "abc", "too few presses change nothing")
check(order({ "a", "b", "c" }, { c = 9 }) == "cab", "what is pressed most is nearest")
check(order({ "a", "b", "c" }, { a = 10, b = 14 }) == "abc", "a small difference changes nothing")
check(Focus.blocked({ { x = 50, y = 50 } }, 56, 8, 75, 40, 20, 20) and not Focus.blocked({ { x = 50, y = 50 } }, 56, 8, 83, 40, 20, 20), "programs keep off the controls")

local Rest = require("apps/kos/restkeyboard")
check(Rest.decide({}, "settings") and Rest.decide({}, "home"), "the keyboard is open under every program")
check(not Rest.decide({}, "book") and Rest.decide({ book = false }, "book"), "a book has it when it was called")
check(not Rest.decide({ settings = true }, "settings"), "what was put away stays away")
local home, dialog, toast = { name = "kos_desktop" }, {}, { toast = true }
check(Rest.pageOf{ { widget = { name = "filemanager" } }, { widget = home }, { widget = dialog }, { widget = toast } } == 2, "the page lies under dialogs and toasts")

local K = require("apps/kos/kbdplace")
check(K.effectiveMode(nil, 904, 360, "both") == "split" and K.effectiveMode(nil, 1812, 360, "right") == "docked", "two hands: two halves; one hand: all keys together")
check(K.effectiveMode("reach", 904, 360, "both") == "reach", "a chosen shape stays")
check(K.handWidth(1812, 360, "right") == 990 and K.handWidth(904, 360, "right") == 904 and K.handWidth(1812, 360, "both") == 1812, "one hand on a wide screen: 440 dp")
check(K.splitGap(904, 360) == 90, "a phone keeps its width for the keys")

    -- a heading on the program page keeps clear of the controls
    local Grid = require("apps/kos/programgrid")
    local function beyond(limit) return function(x) return x >= limit end end
    local x, w = Grid.free(0, 800, 80, "right", beyond(560))
    check(x == 0 and w == 560, "a heading ends where the controls begin: " .. x .. "," .. w)
    x, w = Grid.free(0, 800, 80, "left", function(cx) return cx < 160 or cx == 400 end)
    check(x == 160 and w == 240, "for the left hand it begins after them: " .. x .. "," .. w)
    x, w = Grid.free(40, 800, 80, "right", nil)
    check(x == 40 and w == 800, "nothing in the way: the whole row")
    local Ring = require("apps/kos/focusring")
    check(#Ring.slots({ x = 0, y = 0, w = 1400, h = 120 }, "right", nil, 120) >= 3, "on a low page the controls stand in a row")
    -- opened over a page they stand beside the keyboard, never on it
    local page = { x = 0, y = 0, w = 900, h = 2000 }
    local function clear(blocks, hand, x, what)
        local slots = Ring.beside(page, blocks, x, 2000, 160, 8, hand, 6)
        check(#slots >= 6, what .. ": " .. #slots .. " places")
        for _, s in ipairs(slots) do for _, b in ipairs(blocks) do
            check(s.x + 80 <= b.x or b.x + b.w <= s.x - 80 or s.y + 80 <= b.y or b.y + b.h <= s.y - 80, what .. ": beside the keys")
        end end
        return slots
    end
    check(clear({}, "right", 860, "no keyboard")[1].y > 1900, "without keys at the lower edge")
    check(clear({ { x = 0, y = 1200, w = 900, h = 800 } }, "right", 860, "docked")[1].y > 1100, "directly above the keys")
    check(clear({ { x = 0, y = 300, w = 900, h = 800 } }, "left", 40, "floating high")[1].y > 1900, "below a keyboard that floats above")
    clear({ { x = 0, y = 1500, w = 400, h = 500 }, { x = 500, y = 900, w = 400, h = 500 } }, "right", 860, "apart")
    check(#Ring.beside(page, { page }, 860, 2000, 160, 8, "right", 6) == 0, "no room at all")
    check(#Ring.rooms(page, { { x = 0, y = 1200, w = 400, h = 800 } }) == 2, "rooms: above and beside")
end
