-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A DPI for each screen, for foldables (Galaxy Fold: cover screen vs unfolded).

Always on: the DPI you set (Screen DPI menu) is remembered for the screen
you're using, and applied automatically when the device switches screens
(folding / unfolding). A screen you never set a DPI for uses Auto.
Changes apply live, without a restart.

A screen is recognised by the shorter side of the physical display, which
doesn't change with rotation, notches or split-screen.
]]

local Quantum = require("apps/kos/ui/quantum")
local Event = require("ui/event")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local DisplayProfiles = {}


--- Key for a physical display size, e.g. "w900" (cover) or "w1810" (unfolded).
function DisplayProfiles.key(display_w, display_h)
    local short = math.min(display_w, display_h)
    return "w" .. math.floor(short / 10 + 0.5) * 10
end

--- A friendly name for a key, for menus.
function DisplayProfiles.label(display_w, display_h)
    local long, short = math.max(display_w, display_h), math.min(display_w, display_h)
    local kind = (long / short >= 1.8) and _("narrow screen") or _("wide screen")
    return T(_("%1 (%2 px)"), kind, short)
end

local function profiles()
    return G_reader_settings:readSetting("dpi_profiles") or {}
end

--- DPI stored for a key: a number, "auto", or nil if never set.
function DisplayProfiles.get(key)
    return profiles()[key]
end

function DisplayProfiles.set(key, dpi)
    local p = profiles()
    p[key] = dpi or "auto"
    G_reader_settings:saveSetting("dpi_profiles", p)
end

--- Recomputes ui/size (paddings, borders…) in place for the current DPI / window scale,
-- and updates module-load cached metrics on already-loaded core widget classes.
-- Widgets keep a reference to the same table, so they pick up the new values.
-- Returns true if a size was different from what the interface used until now.
function DisplayProfiles.refreshSizes()
    local Size = package.loaded["ui/size"]
    if not Size then return end
    local path = package.searchpath("ui/size", package.path)
    local chunk = path and loadfile(path)
    if not chunk then return end
    local ok, fresh = pcall(chunk)
    if not ok or type(fresh) ~= "table" then return end
    local changed = false
    for group, values in pairs(fresh) do
        local target = rawget(Size, group)
        if type(values) == "table" and type(target) == "table" then
            for k, v in pairs(values) do
                -- the flat design sets the window corners itself, below
                if rawget(target, k) ~= v and not (group == "radius" and k == "window") then changed = true end
                rawset(target, k, v)
            end
        end
    end
    -- Re-apply flat corner radius override if Flat design is active
    local ok_dev, Device = pcall(require, "device")
    local Screen = ok_dev and Device and Device.screen
    local Flat = package.loaded["apps/kos/flatstyle"]
    if Flat and Flat.enabled and Flat.enabled() and Screen then
        rawset(Size.radius, "window", Quantum.scale(Flat.RADIUS_DP[Flat.radius()] or 10))
    end
    -- Refresh class-level cached defaults that KOReader widgets evaluated once at require() time
    local Font = package.loaded["ui/font"]
    local icon_dp = G_defaults and G_defaults:readSetting("DGENERIC_ICON_SIZE") or 40
    local TitleBar = package.loaded["ui/widget/titlebar"]
    if TitleBar and Screen then
        TitleBar.title_h_padding = Size.padding.large
        TitleBar.title_subtitle_v_padding = Quantum.scale(4)
        TitleBar.button_padding = Quantum.scale(11)
        if Font then
            TitleBar.title_face_fullscreen = Font:getFace("smalltfont", 17)
            TitleBar.title_face_not_fullscreen = Font:getFace("x_smalltfont", 17)
            TitleBar.subtitle_face = Font:getFace("xx_smallinfofont")
            TitleBar.info_text_face = Font:getFace("x_smallinfofont")
        end
    end
    local InputText = package.loaded["ui/widget/inputtext"]
    if InputText then
        InputText.padding = Size.padding.default
        InputText.margin = Size.margin.default
        InputText.bordersize = Size.border.inputtext
        if Font then InputText.face = Font:getFace("smallinfofont") end
    end
    local TextWidget = package.loaded["ui/widget/textwidget"]
    if TextWidget then
        TextWidget.padding = Quantum.scale(2)
    end
    local Button = package.loaded["ui/widget/button"]
    if Button and Screen then
        Button.bordersize = Size.border.button
        Button.padding = Size.padding.button
        Button.icon_width = Quantum.scale(icon_dp)
        Button.icon_height = Quantum.scale(icon_dp)
    end
    local ButtonTable = package.loaded["ui/widget/buttontable"]
    if ButtonTable and Screen then
        ButtonTable.sep_width = Size.line.medium
        ButtonTable.shrink_min_width = Screen:scaleBySize(100)
    end
    local FrameContainer = package.loaded["ui/widget/container/framecontainer"]
    if FrameContainer then
        FrameContainer.bordersize = Size.border.window
        FrameContainer.padding = Size.padding.default
        FrameContainer.focus_border_size = Size.border.window * 2
    end
    local IconWidget = package.loaded["ui/widget/iconwidget"]
    if IconWidget and Screen then
        IconWidget.width = Quantum.scale(icon_dp)
        IconWidget.height = Quantum.scale(icon_dp)
    end
    return changed
end

--- Sets DPI now. dpi = number, or nil for auto. Returns true if it changed.
function DisplayProfiles.applyDPI(Device, dpi)
    local Screen = Device.screen
    -- dpi_override is only a flag; the overriding value is Screen.dpi.
    local current = Screen.dpi_override and Screen.dpi or nil
    if current == dpi then return false end
    G_reader_settings:saveSetting("screen_dpi", dpi) -- also used at the next start
    Device:setScreenDPI(dpi)
    DisplayProfiles.refreshSizes()
    logger.info("DisplayProfiles: DPI now", dpi or "auto")
    return true
end

--- Called when the screen changes: applies the stored DPI for the new screen.
-- Returns true if the DPI changed (the caller then relayouts everything).
function DisplayProfiles.onDisplayChanged(Device, display_w, display_h)
    local want = DisplayProfiles.get(DisplayProfiles.key(display_w, display_h)) or "auto"
    return DisplayProfiles.applyDPI(Device, want ~= "auto" and want or nil)
end

--- At startup: the DPI for the screen in use. A screen seen for the first time
-- keeps the DPI already chosen (so updating doesn't change anything).
-- Returns the DPI to use (number or nil for auto).
function DisplayProfiles.startupDPI(display_w, display_h)
    local key = DisplayProfiles.key(display_w, display_h)
    local want = DisplayProfiles.get(key)
    if want == nil then
        local current = G_reader_settings:readSetting("screen_dpi")
        DisplayProfiles.set(key, current)
        return current
    end
    return want ~= "auto" and want or nil
end

--- The Screen DPI menu: set the DPI for the screen in use, live.
function DisplayProfiles.setForCurrentScreen(Device, display_w, display_h, dpi)
    DisplayProfiles.set(DisplayProfiles.key(display_w, display_h), dpi)
    if DisplayProfiles.applyDPI(Device, dpi) then
        DisplayProfiles.relayout(Device)
    end
end

--- After a DPI change: rebuild the UI, and resize book text (it's in pixels).
function DisplayProfiles.relayout(Device)
    local UIManager = require("ui/uimanager")
    local Dock = require("ui/dock")
    Dock.once()
    local function tell(...)
        for _i, window in ipairs({ unpack(UIManager._window_stack) }) do
            if not Dock.isDocked(window.widget) then window.widget:handleEvent(Event:new(...)) end
        end
    end
    local new_size = Device.screen:getSize()
    tell("SetDimensions", new_size)
    tell("ScreenResize", new_size)
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local reader = ReaderUI and ReaderUI.instance
    if reader and reader.font and reader.document and reader.font.configurable then
        pcall(function()
            reader.document:setFontSize(Device.screen:scaleBySize(reader.font.configurable.font_size))
            reader:handleEvent(Event:new("UpdatePos"))
        end)
    end
    tell("RedrawCurrentPage")
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    if FileManager and FileManager.instance then
        FileManager.instance:reinit(FileManager.instance.path, FileManager.instance.focused_file)
    end
    UIManager:setDirty("all", "full")
end

--- Fits the interface to the window as it is now: the size of the window and the density are read again, and if
-- anything was laid out for another size, everything is laid out again. Cheap when nothing changed.
-- Runs with every long press on the desktop (setting kos_rescale_on_hold, default on), so a missed resize never
-- needs a restart. Returns true if something changed.
function DisplayProfiles.rescale(Device, UIManager)
    Device = Device or require("device")
    UIManager = UIManager or require("ui/uimanager")
    local changed = Device._checkWindowSize and Device:_checkWindowSize() or false
    if DisplayProfiles.refreshSizes() then
        DisplayProfiles.relayout(Device)
        changed = true
    end
    UIManager:broadcastEvent(Event:new("FitWindow")) -- the bar at the bottom checks its height
    logger.info("DisplayProfiles: rescale", changed and "changed the layout" or "found everything as it should be")
    return changed
end

--- The same, for a long press on the desktop.
function DisplayProfiles.rescaleOnHold()
    if G_reader_settings:nilOrTrue("kos_rescale_on_hold") then return DisplayProfiles.rescale() end
end

return DisplayProfiles
