--[[--
Long-press on a corner always asks ALM, whatever screen is open and whatever the gesture settings say.

The Gestures plugin can only see a corner when nothing on the screen takes the touch first: a file row, the
taskbar, or a window did. So UIManager asks here before it gives a long-press to the windows.
Left alone: small dialogs, anything while a keyboard is on top (its keys sit in the corners), the lock screen,
and touch input that is switched off.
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

--- Does the window on top fill the screen, so its corners are the screen's corners?
function AlmCorner.isScreen(widget)
    if not widget or widget.modal or (widget.name or ""):match("^ScreenSaver") then return false end
    if widget.covers_fullscreen then return true end
    -- floating and docked windows share one screen-sized layer that lets the screen below show through
    local Workspace = package.loaded["apps/kos/workspace"]
    return Workspace ~= nil and widget == Workspace.instance
end

local function currentUI()
    for _, m in ipairs({ "apps/reader/readerui", "apps/filemanager/filemanager" }) do
        local ui = package.loaded[m]
        if ui and ui.instance then return ui.instance end
    end
end

--- Called for every gesture; returns true when it was a corner long-press and ALM took it.
function AlmCorner.handle(ges, top_widget)
    if not (ges and ges.ges == "hold" and ges.pos and AlmCorner.enabled()) then return false end
    local InputContainer = require("ui/widget/container/inputcontainer")
    if InputContainer._onGesture then return false end -- touch input is switched off
    if not AlmCorner.isScreen(top_widget) then return false end
    local Screen = require("device").screen
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local zones = {}
    for i, key in ipairs(AlmCorner.ZONES) do zones[i] = G_defaults:readSetting(key) end
    if not AlmCorner.inCorner(ges.pos, sw, sh, zones) then return false end
    local ui = currentUI()
    if not ui then return false end
    if not ui:handleEvent(require("ui/event"):new("AlmAsk")) then
        local _ = require("gettext")
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
            text = _("ALM is switched off. Turn it on in the plugin manager."),
        })
    end
    return true
end

return AlmCorner
