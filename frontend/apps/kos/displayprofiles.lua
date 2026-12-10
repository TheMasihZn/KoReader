--[[--
A DPI for each screen, for foldables (Galaxy Fold: cover screen vs unfolded).

Always on: the DPI you set (Screen DPI menu) is remembered for the screen
you're using, and applied automatically when the device switches screens
(folding / unfolding). A screen you never set a DPI for uses Auto.
Changes apply live, without a restart.

A screen is recognised by the shorter side of the physical display, which
doesn't change with rotation, notches or split-screen.
]]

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
function DisplayProfiles.refreshSizes()
    local Size = package.loaded["ui/size"]
    if not Size then return end
    local path = package.searchpath("ui/size", package.path)
    local chunk = path and loadfile(path)
    if not chunk then return end
    local ok, fresh = pcall(chunk)
    if not ok or type(fresh) ~= "table" then return end
    for group, values in pairs(fresh) do
        local target = rawget(Size, group)
        if type(values) == "table" and type(target) == "table" then
            for k, v in pairs(values) do rawset(target, k, v) end
        end
    end
    -- Re-apply flat corner radius override if Flat design is active
    local ok_dev, Device = pcall(require, "device")
    local Screen = ok_dev and Device and Device.screen
    local Flat = package.loaded["apps/kos/flatstyle"]
    if Flat and Flat.enabled and Flat.enabled() and Screen then
        rawset(Size.radius, "window", Screen:scaleBySize(Flat.RADIUS_DP[Flat.radius()] or 10))
    end
    -- Refresh class-level cached defaults that KOReader widgets evaluated once at require() time
    local Font = package.loaded["ui/font"]
    local icon_dp = G_defaults and G_defaults:readSetting("DGENERIC_ICON_SIZE") or 40
    local TitleBar = package.loaded["ui/widget/titlebar"]
    if TitleBar and Screen then
        TitleBar.title_h_padding = Size.padding.large
        TitleBar.title_subtitle_v_padding = Screen:scaleBySize(3)
        TitleBar.button_padding = Screen:scaleBySize(11)
        if Font then
            TitleBar.title_face_fullscreen = Font:getFace("smalltfont")
            TitleBar.title_face_not_fullscreen = Font:getFace("x_smalltfont")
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
        TextWidget.padding = Size.padding.small
    end
    local Button = package.loaded["ui/widget/button"]
    if Button and Screen then
        Button.bordersize = Size.border.button
        Button.padding = Size.padding.button
        Button.icon_width = Screen:scaleBySize(icon_dp)
        Button.icon_height = Screen:scaleBySize(icon_dp)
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
        IconWidget.width = Screen:scaleBySize(icon_dp)
        IconWidget.height = Screen:scaleBySize(icon_dp)
    end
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
    local new_size = Device.screen:getSize()
    UIManager:broadcastEvent(Event:new("SetDimensions", new_size))
    UIManager:broadcastEvent(Event:new("ScreenResize", new_size))
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local reader = ReaderUI and ReaderUI.instance
    if reader and reader.font and reader.document and reader.font.configurable then
        pcall(function()
            reader.document:setFontSize(Device.screen:scaleBySize(reader.font.configurable.font_size))
            reader:handleEvent(Event:new("UpdatePos"))
        end)
    end
    UIManager:broadcastEvent(Event:new("RedrawCurrentPage"))
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    if FileManager and FileManager.instance then
        FileManager.instance:reinit(FileManager.instance.path, FileManager.instance.focused_file)
    end
    UIManager:setDirty("all", "full")
end

return DisplayProfiles
