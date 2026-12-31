-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Long-press on a corner always shows an answer of ALM, whatever is open and whatever the gesture settings say.

One answer, drawn at random, on a small card that goes away by itself (apps/kos/almglance.lua); no dialog opens.

The Gestures plugin can only see a corner when nothing on the screen takes the touch first: a file row, the
taskbar, a window or a dialog did. So UIManager asks here before it gives a long-press to the windows. Search
windows and dialogs, with or without a keyboard, are no exception.
Left alone: the keys of an open keyboard (holding one has its own meaning), the lock screen, and touch input that
is switched off.
Setting kos_alm_corners (default on). Off: each corner does what Gestures says.
]]
local AlmCorner = {
    ZONES = { "DTAP_ZONE_TOP_LEFT", "DTAP_ZONE_TOP_RIGHT", "DTAP_ZONE_BOTTOM_LEFT", "DTAP_ZONE_BOTTOM_RIGHT" },
}

function AlmCorner.enabled()
    return G_reader_settings ~= nil and G_reader_settings:nilOrTrue("kos_alm_corners")
end

--- zones: list of { x, y, w, h } as parts of the screen.
function AlmCorner.inCorner(pos, sw, sh, zones)
    for _, z in ipairs(zones) do
        if pos.x >= z.x * sw and pos.x <= (z.x + z.w) * sw and pos.y >= z.y * sh and pos.y <= (z.y + z.h) * sh then
            return true
        end
    end
    return false
end

--- Is this place in a corner of the screen, with the setting on?
function AlmCorner.at(pos)
    if not AlmCorner.enabled() then return false end
    local Screen = require("device").screen
    local zones = {}
    for i, key in ipairs(AlmCorner.ZONES) do zones[i] = G_defaults:readSetting(key) end
    return AlmCorner.inCorner(pos, Screen:getWidth(), Screen:getHeight(), zones)
end

--- Does what is on top keep this touch for itself? The lock screen does everywhere, a keyboard on its keys.
function AlmCorner.isTaken(widget, pos)
    if not widget then return true end
    if (widget.name or ""):match("^ScreenSaver") then return true end
    if not widget.is_keyboard then return false end
    local halves = widget.halves_rect -- a split keyboard; its dimen is the whole screen once it was painted
    for _, d in pairs(halves or { widget.placement_rect or widget.dimen }) do
        if pos.x >= d.x and pos.x < d.x + d.w and pos.y >= d.y and pos.y < d.y + d.h then return true end
    end
    return false
end

local function currentUI()
    for _, m in ipairs({ "apps/reader/readerui", "apps/filemanager/filemanager" }) do
        local ui = package.loaded[m]
        if ui and ui.instance then return ui.instance end
    end
end

--- Called for every gesture; returns true when it was a corner long-press and ALM took it.
function AlmCorner.handle(ges, top_widget)
    if not (ges and ges.ges == "hold" and ges.pos and AlmCorner.at(ges.pos)) then return false end
    local InputContainer = require("ui/widget/container/inputcontainer")
    if InputContainer._onGesture then return false end -- touch input is switched off
    if AlmCorner.isTaken(top_widget, ges.pos) then return false end
    local Own = package.loaded["apps/kos/corridorown"]
    if Own and Own.inFront(ges.pos) then return false end -- it has corners and an ALM of its own
    local ui = currentUI()
    if not ui then return false end
    local Corridor = package.loaded["apps/kos/corridor"]
    local inner = Corridor and Corridor.at(ges.pos)
    if inner then -- a corridor lies there: its ALM answers, and says so
        inner:run(function() ui:handleEvent(require("ui/event"):new("AlmGlance")) end)
        return true
    end
    if not ui:handleEvent(require("ui/event"):new("AlmGlance")) then
        local _ = require("gettext")
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
            text = _("ALM is switched off. Turn it on in the plugin manager."),
        })
    end
    return true
end

return AlmCorner
