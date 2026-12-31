-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The 1/3 slot (`apps/kos/assistslot.lua`): the assistant panel, Azar-Nava, takes a third of the screen and the app
you are using the other two thirds. Side by side when the screen is wide enough (landscape, or the Fold opened
flat), stacked when it is tall (a phone held upright); it flips with the screen.

When the assistant is not open, the slot is free for any app: `AssistSlot.openApp(app)` puts it there.

It is the split view's own layout (apps/kos/workspace.lua, `addPane` with `share`), so dividers, drag and drop,
maximise and close all work as usual; nothing here duplicates it.
]]

local AssistSlot = {
    SHARE = 1 / 3,
    WIDE = 0.75, -- width/height from which the slot sits beside the app (the Fold 5 opened flat is ~0.83)
}

--- "row" (side by side) or "column" (stacked) for a w x h screen.
function AssistSlot.dirFor(w, h)
    if not (w and h) or h <= 0 then return "row" end
    return (w / h >= AssistSlot.WIDE) and "row" or "column"
end

--- Which side the slot goes: setting kos_assist_side = "start" (left / top) or "end" (right / bottom, default).
function AssistSlot.slotFirst(settings)
    return settings and settings:readSetting("kos_assist_side") == "start" or false
end

--- addPane options for the 1/3 slot next to `anchor` on a w x h screen.
function AssistSlot.splitOpts(anchor, w, h, settings)
    return {
        next_to = anchor,
        dir = AssistSlot.dirFor(w, h),
        share = AssistSlot.SHARE,
        slot_first = AssistSlot.slotFirst(settings),
        follow_orientation = true,
    }
end

--- Re-points every sized slot in a layout tree for a w x h screen (Workspace:onScreenResize).
function AssistSlot.followOrientation(node, w, h)
    if not node or node.pane then return end
    if node.follow_orientation then node.dir = AssistSlot.dirFor(w, h) end
    for _, child in ipairs(node.children or {}) do AssistSlot.followOrientation(child, w, h) end
end

--- The pane in a layout tree that holds the slot (or nil).
function AssistSlot.slotPane(node)
    if not node or node.pane then return nil end
    if node.slot and node.children[node.slot] and node.children[node.slot].pane then
        return node.children[node.slot].pane
    end
    for _, child in ipairs(node.children or {}) do
        local p = AssistSlot.slotPane(child)
        if p then return p end
    end
end

-- On device ------------------------------------------------------------------------------------------

local function screen()
    local Device = require("device")
    return Device.screen:getWidth(), Device.screen:getHeight()
end

--- The window the 2/3 goes to: the focused pane, or a full-screen app window moved into the split view.
local function mainPane(ws)
    if ws.focused and ws.focused.place == "tile" then return ws.focused end
    local panes = ws:getPanes()
    if #panes > 0 then return ws:largestPane() end
    local Windows = require("apps/kos/windows")
    for i = #Windows.list, 1, -1 do
        local w = Windows.list[i]
        if not w.workspace and not w.moved_to then return Windows.toSplit(w) end
    end
    return nil
end

local function isAssistant(pane) return pane and pane.kos_assistant end

--- Opens Azar-Nava in the 1/3 slot (or brings it forward if it is open).
function AssistSlot.openAssistant()
    local Workspace = require("apps/kos/workspace")
    local ws = Workspace:getInstance()
    for _, p in ipairs(ws:allPanes()) do -- in the slot, docked, floating or hidden
        if isAssistant(p) then ws:showPane(p); return p end
    end
    local anchor = mainPane(ws)
    local w, h = screen()
    local params = require("apps/kos/azarnava").paneParams()
    local pane = ws:addPane(params, anchor and AssistSlot.splitOpts(anchor, w, h, G_reader_settings) or {})
    pane.kos_assistant = true
    return pane
end

--- Puts any app in the 1/3 slot (when the assistant is not there).
function AssistSlot.openApp(app)
    local Workspace = require("apps/kos/workspace")
    local ws = Workspace:getInstance()
    local slot = AssistSlot.slotPane(ws.root)
    if slot and isAssistant(slot) then
        local InfoMessage = require("ui/widget/infomessage")
        require("ui/uimanager"):show(InfoMessage:new{ text = "The assistant is in the 1/3 slot. Close it first.", timeout = 3 })
        return nil
    end
    local anchor = mainPane(ws)
    local w, h = screen()
    local AppRegistry = require("apps/kos/appregistry")
    return AppRegistry:launch(app, { split = anchor and AssistSlot.splitOpts(anchor, w, h, G_reader_settings) or {} })
end

return AssistSlot
