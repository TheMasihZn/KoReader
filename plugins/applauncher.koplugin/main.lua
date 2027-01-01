-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS home screen: a clock and a grid of apps.

Apps are found by apps/kos/appregistry (built-ins + any plugin with an `app` table).
Open it from the menu, from a gesture (Dispatcher action "Home screen"),
from the Home button of any AppWindow, or automatically at startup.
]]

local Quantum = require("apps/kos/ui/quantum")
local AppRegistry = require("apps/kos/appregistry")
local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local LineWidget = require("ui/widget/linewidget")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local datetime = require("datetime")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

-- One app icon + label. Tap opens it, hold shows what it is.
local AppTile = InputContainer:extend{
    app = nil,
    width = nil,
    icon_size = nil,
    callback = nil,
    hold_callback = nil,
}

function AppTile:init()
    local icon_box = FrameContainer:new{
        bordersize = Size.border.thick,
        radius = Size.radius.window * 2,
        padding = math.floor(self.icon_size / 4),
        margin = 0,
        require("apps/kos/appicons").widget(self.app.icon_file or self.app.icon_args.file, self.icon_size),
    }
    self.icon_box = icon_box
    -- Readable names: a proper size, up to two lines, centred, "…" only if longer.
    local face = Font:getFace("cfont", 17)
    local probe = TextWidget:new{ text = "Ag", face = face }
    local line_h = probe:getSize().h
    probe:free()
    local label = TextBoxWidget:new{
        text = self.app.title,
        face = face,
        width = self.width - 2 * Size.padding.small,
        alignment = "center",
        height = line_h * 2 + Size.padding.small,
        height_overflow_show_ellipsis = true,
    }
    local group = VerticalGroup:new{
        align = "center",
        icon_box,
        VerticalSpan:new{ width = Size.padding.default },
        label,
    }
    local h = group:getSize().h + 2 * Size.padding.default
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = h }
    self[1] = CenterContainer:new{ dimen = Geom:new{ w = self.width, h = h }, group }
    self.ges_events = {
        TapTile = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldTile = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function AppTile:onTapTile()
    if self.callback then self.callback(self.app) end
    return true
end

function AppTile:onHoldTile(_arg, ges)
    require("apps/kos/displayprofiles").rescaleOnHold()
    if ges and self.icon_box.dimen and ges.pos:intersectWith(self.icon_box.dimen) then -- the picture itself: change it
        local menu = self.hold_callback
        require("apps/kos/appicons").editApp(self.app, menu and function() menu(self.app) end)
        return true
    end
    if self.hold_callback then
        self.hold_callback(self.app)
        return true
    end
    UIManager:show(InfoMessage:new{
        text = self.app.description and T("%1\n\n%2", self.app.title, self.app.description) or self.app.title,
    })
    return true
end

-- Chat style Home: one app per line, plain text, no bubbles (name, then what it does).
local ChatRow = InputContainer:extend{ app = nil, width = nil, callback = nil, hold_callback = nil }

function ChatRow:init()
    local title_face = Font:getFace("cfont", 20)
    local sub_face = Font:getFace("smallinfofont")
    local pad = Size.padding.large
    local icon_size = Quantum.scale(36)
    local gap = select(2, require("apps/kos/winstyle").beside(title_face, true))
    local text_w = self.width - 2 * pad - icon_size - gap
    local first = (self.app.description or ""):match("^([^%.%\n]+)") or ""
    local group = VerticalGroup:new{
        align = "left",
        TextWidget:new{ text = self.app.title, face = title_face, bold = true, max_width = text_w },
    }
    if first ~= "" then
        table.insert(group, TextWidget:new{ text = first, face = sub_face, max_width = text_w, fgcolor = Blitbuffer.COLOR_DARK_GRAY })
    end
    self.app_icon = require("apps/kos/appicons").widget(self.app.icon_file, icon_size)
    local h = math.max(icon_size, group:getSize().h) + 2 * Size.padding.default
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = h + Size.line.thin }
    self[1] = VerticalGroup:new{
        align = "left",
        FrameContainer:new{ bordersize = 0, padding = Size.padding.default, padding_left = pad, padding_right = pad, margin = 0,
            HorizontalGroup:new{ align = "center", self.app_icon, HorizontalSpan:new{ width = gap }, group } },
        LineWidget:new{ dimen = Geom:new{ w = self.width, h = Size.line.thin }, background = Blitbuffer.COLOR_LIGHT_GRAY },
    }
    self.ges_events = {
        TapRow = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldRow = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function ChatRow:onTapRow()
    if self.callback then self.callback(self.app) end
    return true
end

function ChatRow:onHoldRow(_arg, ges)
    if ges and ges.pos.x < self.dimen.x + self.app_icon:getSize().w + 2 * Size.padding.large then -- the picture itself: change it
        local menu = self.hold_callback
        require("apps/kos/appicons").editApp(self.app, menu and function() menu(self.app) end)
        return true
    end
    if self.hold_callback then self.hold_callback(self.app) end
    return true
end

local AppLauncher = WidgetContainer:extend{
    name = "applauncher",
    page = 1,
}

local started_once = false
local booted = false -- the first page was seen, from now on the endless table is Home

--- The page of the operating system: the endless table. False when it does not open; then the simple page stays, so that nobody is locked out.
local function toTable(self)
    local ok, wall = pcall(function()
        local Wall = require("apps/kos/wall")
        return Wall.isHome() and Wall.home() or false
    end)
    if not ok then require("logger").err("The endless table did not open as Home:", wall) end
    if not ok or not wall then return false end
    booted = true
    if not wall.window._typing then
        wall.window._typing = true
        self:listenForTyping(wall.window)
    end
    return true
end

--- The simple page below the table: seen while UniOS starts; whenever it would be seen later, the table comes instead.
local function onlyWhileBooting(self, window)
    local draw, coming, failed = window.draw, false, false
    window.draw = function(w, p)
        if failed or not require("apps/kos/wall").isHome() then return draw(w, p) end
        if booted then p:rect(0, 0, w.width, w.height, p.c.card) else draw(w, p) end
        if coming then return end
        coming = true
        UIManager:scheduleIn(booted and 0 or 0.1, function()
            coming = false
            if self.window ~= window then return end
            local stack = UIManager._window_stack
            for i = #stack, 1, -1 do
                local top = stack[i].widget
                if top == window then
                    failed = not toTable(self)
                    if failed then UIManager:setDirty(window, "ui") end
                    return
                end
                if top.covers_fullscreen then return end
            end
        end)
    end
end

function AppLauncher:init()
    -- Keys press what you are looking at (unless a text field is being edited): apps/kos/keyjump.lua
    pcall(function() require("apps/kos/keyjump").install(UIManager) end)
    require("apps/kos/flatstyle").install()
    pcall(function() require("apps/kos/gestureforward").installMenus() end)
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    -- "Open with…" in the long-press menu of files that apps can open.
    local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
    if ok and not self.ui.document then
        FileHandlers:addFileDialogButton(self.ui)
    end
    -- Closing a book lands on Home (once; the reader's own onHome is wrapped for everyone).
    if not self.ui.document then
        pcall(function()
            local ReaderUI = require("apps/reader/readerui")
            if not ReaderUI._kos_home_wrapped then
                ReaderUI._kos_home_wrapped = true
                local orig = ReaderUI.onHome
                ReaderUI.onHome = function(reader, ...)
                    local ret = orig(reader, ...)
                    if G_reader_settings:nilOrTrue("kos_home_landing") then
                        UIManager:nextTick(function()
                            UIManager:broadcastEvent(require("ui/event"):new("ShowAppLauncher", { only_if_closed = true }))
                        end)
                    end
                    return ret
                end
            end
        end)
    end
    -- Debugger: layout bounds come back; was an app starting when KOReader last died?
    if not started_once then
        pcall(function()
            local Debugger = require("apps/kos/debugger")
            Debugger.restore()
            local id, times = Debugger.checkLastStart()
            if id then
                local InfoMessage = require("ui/widget/infomessage")
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:nextTick(function()
                    UIManager:show(ConfirmBox:new{
                        text = T(_("KOReader closed while \"%1\" was starting (%2 time(s)).\n\nSwitch that app off until you turn it on again?"), (require("apps/kos/appregistry").app(id) or {}).title or id, times),
                        ok_text = _("Switch off"), cancel_text = _("Keep it on"),
                        ok_callback = function() Debugger.setDisabled(id, true) end,
                    })
                end)
            end
        end)
    end
    if not started_once and G_reader_settings:nilOrTrue("applauncher_at_startup")
            and not self.ui.document then -- the file browser, not a book
        started_once = true
        UIManager:nextTick(function() self:onShowAppLauncher() end)
    end
end

function AppLauncher:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_app_launcher", {
        category = "none", event = "ShowAppLauncher", title = _("Home screen"), general = true,
    })
    Dispatcher:registerAction("show_search", {
        category = "none", event = "ShowSearch", title = _("Search apps and files"), general = true,
    })
    Dispatcher:registerAction("show_open_windows", {
        category = "none", event = "ShowOpenWindows", title = _("Open windows (switch app)"), general = true,
    })
    Dispatcher:registerAction("kos_minimize_all", {
        category = "none", event = "KosMinimizeAll", title = _("Minimize all windows"), general = true,
    })
    Dispatcher:registerAction("kos_full_view", {
        category = "none", event = "KosFullView", title = _("Full screen with zoom"), general = true,
    })
    Dispatcher:registerAction("kos_book_window", {
        category = "none", event = "KosBookWindow", title = _("Book in a window / on the whole screen"), reader = true,
    })
end

function AppLauncher:onKosBookWindow()
    local GuestWindow = require("apps/kos/guestwindow")
    if GuestWindow.book() then GuestWindow.placeBook("float") else GuestWindow.bookFullScreen() end
    return true
end

function AppLauncher:onKosFullView()
    require("apps/kos/windows").fullViewInFront()
    return true
end

function AppLauncher:onKosMinimizeAll()
    require("apps/kos/windows").minimizeAll()
    return true
end

function AppLauncher:addToMainMenu(menu_items)
    menu_items.app_launcher = {
        text = _("Home screen"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Open home screen"),
                callback = function() self:onShowAppLauncher() end,
            },
            {
                text = _("Home view"),
                sub_item_table = {
                    { text = _("Chat (plain lines, input at the bottom)"), radio = true,
                      checked_func = function() return (G_reader_settings:readSetting("kos_home_view") or "chat") == "chat" end,
                      callback = function() G_reader_settings:saveSetting("kos_home_view", "chat") end },
                    { text = _("Grid of icons"), radio = true,
                      checked_func = function() return G_reader_settings:readSetting("kos_home_view") == "grid" end,
                      callback = function() G_reader_settings:saveSetting("kos_home_view", "grid") end },
                },
            },
            require("apps/kos/usearch").settingsMenu(),
            {
                text = _("Open at startup"),
                checked_func = function() return G_reader_settings:nilOrTrue("applauncher_at_startup") end,
                callback = function() G_reader_settings:flipNilOrTrue("applauncher_at_startup") end,
            },
            {
                text = _("Home after closing a book or app"),
                help_text = _("Closing a book or the last app opens the Home screen instead of the file browser."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_home_landing") end,
                callback = function() G_reader_settings:flipNilOrTrue("kos_home_landing") end,
            },
            {
                text = _("Home layout"),
                sub_item_table = {
                    { text = _("Order: my order (hold an icon, then Move)"), radio = true,
                      checked_func = function() return AppRegistry.sortMode() == "custom" end,
                      callback = function() G_reader_settings:saveSetting("kos_home_sort", "custom") end },
                    { text = _("Order: A to Z (like One UI's app drawer)"), radio = true,
                      checked_func = function() return AppRegistry.sortMode() == "az" end,
                      callback = function() G_reader_settings:saveSetting("kos_home_sort", "az") end },
                    { text = _("Order: built-in"), radio = true,
                      checked_func = function() return AppRegistry.sortMode() == "default" end,
                      callback = function() G_reader_settings:saveSetting("kos_home_sort", "default") end },
                    { text = _("Forget my order"), keep_menu_open = true,
                      callback = function()
                          G_reader_settings:delSetting("kos_home_order")
                          G_reader_settings:saveSetting("kos_home_sort", "default")
                          UIManager:show(InfoMessage:new{ text = _("Home order reset."), timeout = 2 })
                      end },
                    { text = _("Columns"), sub_item_table = (function()
                        local items = {}
                        for _i, n in ipairs({ 0, 3, 4, 5, 6 }) do
                            items[#items + 1] = { text = n == 0 and _("Automatic") or tostring(n), radio = true,
                                checked_func = function() return (G_reader_settings:readSetting("kos_home_cols") or 0) == n end,
                                callback = function() G_reader_settings:saveSetting("kos_home_cols", n) end }
                        end
                        return items
                    end)() },
                    { text = _("Icon size"), sub_item_table = {
                        { text = _("Small"), radio = true, checked_func = function() return G_reader_settings:readSetting("kos_home_icon") == "small" end,
                          callback = function() G_reader_settings:saveSetting("kos_home_icon", "small") end },
                        { text = _("Medium"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_home_icon") or "medium") == "medium" end,
                          callback = function() G_reader_settings:saveSetting("kos_home_icon", "medium") end },
                        { text = _("Large"), radio = true, checked_func = function() return G_reader_settings:readSetting("kos_home_icon") == "large" end,
                          callback = function() G_reader_settings:saveSetting("kos_home_icon", "large") end },
                    } },
                },
                help_text = _("Hold an icon on Home and choose Move, then tap where it should go. Columns and icon size show next time Home opens."),
            },
            {
                text = _("Debug"),
                sub_item_table_func = function()
                    local Debugger = require("apps/kos/debugger")
                    local items = {
                        {
                            text = _("Show layout bounds"),
                            help_text = _("Draws a thin box around every container, like Android's Show layout bounds. Colours: red frames, blue vertical groups, green horizontal groups, orange centred."),
                            checked_func = function() return Debugger.boundsOn() end,
                            callback = function() Debugger.setBounds(not Debugger.boundsOn()) end,
                        },
                        {
                            text = _("Show debug trail"),
                            help_text = _("Which app started, and which one was starting when KOReader closed. Opens in Logcat."),
                            keep_menu_open = true,
                            callback = function()
                                UIManager:broadcastEvent(require("ui/event"):new("ShowLogcat", "debug"))
                            end,
                        },
                    }
                    for id in pairs(Debugger.disabledApps()) do
                        items[#items + 1] = {
                            text = T(_("Switch on again: %1"), id),
                            callback = function() Debugger.setDisabled(id, false) end,
                        }
                    end
                    return items
                end,
            },
            {
                text = _("Menu look"),
                sub_item_table = {
                    {
                        text = _("Line strength"),
                        sub_item_table = {
                            { text = _("Faint"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_lines") or 2) == 1 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_lines", 1) end },
                            { text = _("Soft"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_lines") or 2) == 2 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_lines", 2) end },
                            { text = _("Clear"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_lines") or 2) == 3 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_lines", 3) end },
                        },
                    },
                    {
                        text = _("Corners"),
                        sub_item_table = {
                            { text = _("Square"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_radius") or 1) == 0 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_radius", 0) end },
                            { text = _("Soft"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_radius") or 1) == 1 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_radius", 1) end },
                            { text = _("Round"), radio = true, checked_func = function() return (G_reader_settings:readSetting("kos_flat_radius") or 1) == 2 end,
                              callback = function() G_reader_settings:saveSetting("kos_flat_radius", 2) end },
                        },
                    },
                },
                help_text = _("How strong the outlines of menus and dialogs are, and how round their corners. Restart KOReader to see the change."),
            },
            {
                text = _("Flat design"),
                help_text = _("Softer outlines and tonal depth: the window in front is lightest, the ones behind it are darker. Restart to apply to dialogs. Turn off on black-and-white e-ink screens."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_flat_design") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kos_flat_design")
                    require("ui/uimanager"):askForRestart(_("Restart KOReader to apply the design change."))
                end,
            },
            {
                text = _("Paste and audio row on the keyboard"),
                help_text = _("A row on top of every keyboard: Paste, ▶ (read aloud, in apps that can) and ⟲ (repeat the last clip; hold for recent ones)."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_keyboard_toolbar") end,
                callback = function() G_reader_settings:flipNilOrTrue("kos_keyboard_toolbar") end,
            },
            {
                text = _("Windows look"),
                help_text = _("A Windows 11 style desktop, taskbar and Start menu instead of the plain Home screen and the Back and Home bar. Hold an app to pin it. Off brings the old Home back."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_win_look") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kos_win_look")
                    UIManager:broadcastEvent(require("ui/event"):new("ScreenResize", require("device").screen:getSize()))
                end,
            },
            {
                text = _("Navigation bar: Back and Home"),
                help_text = _("Old Android bar at the bottom of every app window: Back closes the window, Home goes Home (on Home: the first page), hold Home for open windows. No Recents button."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_navbar") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kos_navbar")
                    UIManager:broadcastEvent(require("ui/event"):new("ScreenResize", require("device").screen:getSize()))
                end,
            },
            {
                text = _("Light navigation bar"),
                help_text = _("Black icons on white instead of white on black. Black uses the least energy on OLED screens."),
                enabled_func = function() return G_reader_settings:nilOrTrue("kos_navbar") end,
                checked_func = function() return G_reader_settings:readSetting("kos_navbar_style") == "light" end,
                callback = function()
                    local light = G_reader_settings:readSetting("kos_navbar_style") == "light"
                    G_reader_settings:saveSetting("kos_navbar_style", light and "dark" or "light")
                end,
            },
            {
                text = _("Keys press what you see"),
                help_text = _("When no text field is being edited, a letter presses the button whose label starts with it."),
                checked_func = function() return G_reader_settings:nilOrTrue("kos_keyjump") end,
                callback = function() G_reader_settings:flipNilOrTrue("kos_keyjump") end,
            },
        },
    }
end

local function clockText()
    return datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
end

--- How far the Home clock sits below the title bar, in clock heights (setting kos_home_clock_offset).
-- Default 1: moved down by one clock height. 0 puts the clock back in the title bar.
local function clockOffset()
    local v = tonumber(G_reader_settings:readSetting("kos_home_clock_offset"))
    if v == nil then return 1 end
    return math.max(0, v)
end

local function dateText()
    -- If Focus has a task (or a timer running), show that: it's what matters now.
    local ok, PluginLoader = pcall(require, "pluginloader")
    local focus = ok and PluginLoader:getPluginInstance("focus")
    if focus and focus.getNowText then
        local ok2, now = pcall(focus.getNowText, focus)
        if ok2 and now then return now end
    end
    local text = os.date("%A, %d %B")
    if Device:hasBattery() then
        local powerd = Device:getPowerDevice()
        local ok_level, level = pcall(powerd.getCapacity, powerd)
        if ok_level and level then
            text = T(_("%1 · Battery %2%"), text, level)
        end
    end
    return text
end

-- @param args optional { split = { next_to = Pane, dir = "row"|"column" } }:
-- the app picked next opens beside that window.
function AppLauncher:onShowSearch()
    require("apps/kos/usearch").show()
    return true
end

function AppLauncher:onShowOpenWindows()
    require("apps/kos/windows").showSwitcher()
    return true
end

function AppLauncher:onShowAppLauncher(args)
    if args and args.only_if_closed and self.window then return true end
    self.split_target = args and args.split or nil
    if self.split_target and require("apps/kos/appdrawer").enabled() then -- the list over the windows, not a Home of its own
        local split = self.split_target
        self.split_target = nil
        require("apps/kos/appdrawer").show(split.next_to, split)
        return true
    end
    if booted and self.window and not self.split_target and toTable(self) then return true end
    if self.window then
        UIManager:close(self.window)
        self.window = nil
    end
    if not self.split_target and require("apps/kos/winstyle").enabled() then
        -- Windows look: the desktop is Home (it keeps its own clock, on the taskbar)
        self.window = require("apps/kos/windesktop").open(function() self.window = nil end)
        self:listenForTyping(self.window)
        onlyWhileBooting(self, self.window)
        return true
    end
    self.page = 1
    -- With an offset the clock is drawn in the page (buildHome), the bar keeps the date.
    self.clock_in_page = clockOffset() > 0 and not self.split_target
    self.clock_widget = nil
    self.window = AppWindow:open{
        title = self.clock_in_page and dateText() or clockText(),
        subtitle = self.split_target and _("Pick an app for the new window") or (not self.clock_in_page and dateText() or nil),
        home_button = false,
        in_switcher = false,
        -- Home on Home goes back to the first page, as on Android.
        on_nav_home = function(w) self.page = 1; w:refresh() end,
        build = function(window, width, height) return self:buildHome(window, width, height) end,
        on_close = function()
            UIManager:unschedule(self.tick)
            self.window = nil
        end,
    }
    self:listenForTyping(self.window)
    self:listenForSwipe(self.window)
    -- Keep the clock current while the home screen is open.
    self.tick = self.tick or function()
        if not self.window then return end
        self:updateClock()
        UIManager:scheduleIn(60 - tonumber(os.date("%S")), self.tick)
    end
    UIManager:unschedule(self.tick)
    UIManager:scheduleIn(60 - tonumber(os.date("%S")), self.tick)
    return true
end

--- Takes Home off the screen, so that what is underneath (file browser, a book) can be used.
function AppLauncher:onKosCloseHome()
    if self.window then self.window:close() end
end

--- Android sends Resume when the activity comes back, e.g. after its Home button: land on the desktop,
-- as Overview does when it is Home.
function AppLauncher:onResume()
    if not self.window and not self.ui.document and require("apps/kos/winstyle").enabled()
            and G_reader_settings:nilOrTrue("overview_as_home") then
        self:onShowAppLauncher()
    end
end

function AppLauncher:updateClock()
    if not self.window then return end
    if self.clock_in_page then
        self.window:setTitle(dateText())
        if self.clock_widget then
            self.clock_widget:setText(clockText())
            UIManager:setDirty(self.window, "ui")
        end
    else
        self.window:setTitle(clockText(), dateText())
    end
end

function AppLauncher:launch(app, split)
    split = split or self.split_target
    self.split_target = nil
    -- Home stays behind a window; what goes to Explorer or the book takes it away itself (AppRegistry:launch).
    if self.window and not app.card and not (self.window.name == "kos_desktop" and app.plugin and not app.action and not app.event) then
        self.window:close()
    end
    -- Let the window close first, so the app's events reach the file browser or reader.
    UIManager:nextTick(function()
        AppRegistry:launch(app, split and { split = split } or nil)
    end)
end

local function openCount(app)
    local n = 0
    for _, w in ipairs(require("apps/kos/windows").list) do
        if w.kos_app and w.kos_app.id == app.id then n = n + 1 end
    end
    return n
end

--- Tap on Home: opens the app, or, while moving one, drops the moved app before this one.
--- Event KosOpenApp (from REST calls, voice, pipelines): open an app by id or name.
function AppLauncher:onKosOpenApp(name)
    local want = tostring(name):lower()
    for _i, a in ipairs(AppRegistry:getApps()) do
        if not a.tap_only and (a.id == name or a.title:lower() == want) then
            self.moving = nil
            self:launch(a)
            return true
        end
    end
    return false
end

function AppLauncher:tapApp(app, window)
    local moving = self.moving
    if not moving then
        self:launch(app)
        return
    end
    self.moving = nil
    if moving ~= app.id then AppRegistry:moveApp(moving, app.id) end
    self:updateClock()
    window:refresh()
end

function AppLauncher:showAppMenu(app, window)
    local dialog
    local can_split = AppRegistry:canSplit(app)
    dialog = ButtonDialog:new{
        title = T("%1\n\n%2", app.title, (app.description and app.description .. "\n\n" or "") .. require("apps/kos/appicons").opens(app)),
        buttons = {
            {
                { text = _("Open"), callback = function()
                    UIManager:close(dialog)
                    self:launch(app)
                end },
                { text = T(_("Open windows (%1)"), openCount(app)), enabled = openCount(app) > 0, callback = function()
                    UIManager:close(dialog)
                    if self.window then self.window:close() end
                    UIManager:nextTick(function() require("apps/kos/windows").showSwitcher() end)
                end },
            },
            {
                { text = _("Move…"), callback = function()
                    UIManager:close(dialog)
                    self.moving = app.id
                    self.window:setTitle(self.clock_in_page and dateText() or clockText(), T(_("Moving %1: tap where it goes (tap it again to cancel)"), app.title))
                end },
                { text = _("To the start"), callback = function()
                    UIManager:close(dialog)
                    local first = AppRegistry:getApps()[1]
                    if first and first.id ~= app.id then AppRegistry:moveApp(app.id, first.id) end
                    if window then window:refresh() end
                end },
                { text = _("To the end"), callback = function()
                    UIManager:close(dialog)
                    AppRegistry:moveApp(app.id, nil)
                    if window then window:refresh() end
                end },
            },
            {
                { text = _("Window shape…"), callback = function()
                    UIManager:close(dialog)
                    require("apps/kos/windows").shapeMenu(app.id, nil)
                end },
                { text = _("Change icon"), callback = function()
                    UIManager:close(dialog)
                    require("apps/kos/appicons").editApp(app)
                end },
            },
            {
                { text = _("Open beside"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, self.split_target or { dir = "row" })
                end },
                { text = _("Open below"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, self.split_target or { dir = "column" })
                end },
                { text = _("Open floating"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, { place = "float" })
                end },
            },
            {
                { text = _("Dock left"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, { place = "left" })
                end },
                { text = _("Dock bottom"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, { place = "bottom" })
                end },
                { text = _("Dock right"), enabled = can_split, callback = function()
                    UIManager:close(dialog)
                    self:launch(app, { place = "right" })
                end },
            },
        },
    }
    UIManager:show(dialog)
end

--- Home view: "chat" (default) or "grid". If the chat view fails for any reason the grid is shown.
function AppLauncher:buildHome(window, width, height)
    if self.clock_in_page then
        -- The clock, moved down by kos_home_clock_offset clock heights (offset as if the font were doubled).
        self.clock_widget = TextWidget:new{ text = clockText(), face = Font:getFace("tfont", 44), bold = true }
        local clock_h = self.clock_widget:getSize().h
        local top_h = math.floor(clockOffset() * clock_h) + clock_h
        if top_h < height / 2 then
            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = top_h - clock_h },
                CenterContainer:new{ dimen = Geom:new{ w = width, h = clock_h }, self.clock_widget },
                self:buildHomeBody(window, width, height - top_h),
            }
        end
        self.clock_widget = nil
    end
    return self:buildHomeBody(window, width, height)
end

--- Page dots under the apps (● ○ ○), as on old Android launchers. Nothing when there is one page.
function AppLauncher:pageDots(pages)
    self.pages = pages
    if pages <= 1 then return HorizontalGroup:new{} end
    return TextWidget:new{ text = require("apps/kos/navbar").dots(self.page, pages), face = Font:getFace("smallinfofont") }
end

--- Swipe left: next page; swipe right: previous page.
function AppLauncher:listenForSwipe(window)
    window.ges_events = window.ges_events or {}
    window.ges_events.HomeSwipe = { GestureRange:new{ ges = "swipe", range = function() return window.dimen end } }
    window.onHomeSwipe = function(_w, _args, ges)
        local dir = ges and ges.direction
        local pages = self.pages or 1
        if dir == "west" and self.page < pages then self.page = self.page + 1
        elseif dir == "east" and self.page > 1 then self.page = self.page - 1
        else return false end
        window:refresh()
        return true
    end
end

function AppLauncher:buildHomeBody(window, width, height)
    if (G_reader_settings:readSetting("kos_home_view") or "chat") == "chat" then
        local ok, result = pcall(self.buildChat, self, window, width, height)
        if ok then return result end
        require("logger").err("Home chat view failed, showing the grid:", result)
    end
    return self:buildGrid(window, width, height)
end

function AppLauncher:buildChat(window, width, height)
    local apps = AppRegistry:getApps()
    local ok_s, Scaling = pcall(require, "apps/kos/scaling")
    local dp = function(n)
        if ok_s and Scaling.dpToPx then return Scaling.dpToPx(n, Screen) end
        return Quantum.scale(n)
    end
    local margin = math.min(Size.padding.fullscreen, math.max(0, math.floor(math.min(width, height) * 0.04)))
    local inner_w = math.max(1, width - 2 * margin)
    local inner_h = math.max(1, height - 2 * margin)

    -- 1. Measure the compact Search pill FIRST from its real content & central Theme,
    --    using real Android dp (not inflated kos_dp_calibration) so width/height always fit.
    local ok_t, Theme = pcall(require, "apps/kos/theme")
    local theme = ok_t and Theme.default() or {}
    local bw = math.max(1, dp(math.min(theme.lineWidth or 1, 2)))
    local pad_x = dp(12)
    local pad_y = dp(6)
    local gap = dp(theme.spacing or 8)
    local icon_px = math.max(12, dp(18))
    local max_bar_w = math.min(inner_w, dp(400))
    local text_max_w = math.max(1, max_bar_w - 2 * bw - 2 * pad_x - icon_px - gap)
    local placeholder = TextWidget:new{
        text = _("Search apps, files, formulas…"),
        face = Font:getFace("cfont", math.min(theme.fontSize or 15, 15)),
        padding = 0,
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        max_width = text_max_w,
    }
    local row_w = HorizontalGroup:new{
        align = "center",
        IconWidget:new{ icon = "appbar.search", width = icon_px, height = icon_px, alpha = true },
        HorizontalSpan:new{ width = gap },
        placeholder,
    }
    local row_size = row_w:getSize()
    local max_pill_h = math.max(1, math.min(inner_h, math.floor(inner_h * 0.45)))
    local pill_m
    if ok_s and Scaling.measureSearchBar then
        pill_m = Scaling.measureSearchBar(inner_w, max_pill_h, row_size.h, {
            max_w = max_bar_w,
            min_h = dp(40),
            border = bw,
            pad_x = pad_x,
            pad_y = pad_y,
            radius = dp(math.max(theme.cornerRadius or 6, 18)),
        })
    else
        local bar_h = math.min(max_pill_h, math.max(dp(40), row_size.h + 2 * pad_y + 2 * bw))
        local inner_bar_h = math.max(1, bar_h - 2 * bw - 2 * pad_y)
        local inner_bar_w = math.max(1, max_bar_w - 2 * bw - 2 * pad_x)
        pill_m = {
            bar_w = max_bar_w, bar_h = bar_h,
            inner_w = inner_bar_w, inner_h = inner_bar_h,
            pad_x = pad_x, pad_y = pad_y, border = bw,
            radius = math.max(0, math.min(dp(18), math.floor(bar_h / 2) - bw)),
        }
    end
    local pill = FrameContainer:new{
        width = pill_m.bar_w,
        height = pill_m.bar_h,
        padding_left = pill_m.pad_x,
        padding_right = pill_m.pad_x,
        padding_top = pill_m.pad_y,
        padding_bottom = pill_m.pad_y,
        margin = 0,
        bordersize = pill_m.border,
        radius = pill_m.radius,
        color = Blitbuffer.Color8(0xB8),
        background = Blitbuffer.Color8(0xF2),
        require("ui/widget/container/leftcontainer"):new{
            dimen = Geom:new{ w = pill_m.inner_w, h = pill_m.inner_h },
            row_w,
        },
    }
    local tap_bar = InputContainer:new{
        dimen = Geom:new{ w = pill_m.bar_w, h = pill_m.bar_h },
        pill,
    }
    tap_bar.ges_events = {
        TapSearchPill = { GestureRange:new{ ges = "tap", range = function() return tap_bar.dimen end } },
    }
    tap_bar.onTapSearchPill = function() self:openInput(""); return true end

    local input_slot_h = math.min(inner_h, pill_m.bar_h + dp(6))
    local input = CenterContainer:new{
        dimen = Geom:new{ w = inner_w, h = input_slot_h },
        tap_bar,
    }

    -- 2. Allocate remaining height cleanly to app list + page dots so nothing ever overlaps the search bar.
    local nav_h = math.min(math.max(0, inner_h - input_slot_h), dp(24))
    local avail = math.max(0, inner_h - nav_h - input_slot_h)
    local probe = ChatRow:new{ app = apps[1] or { title = "Ag", description = "Ag" }, width = inner_w }
    local row_h = math.max(1, probe:getSize().h)
    probe:free()
    local per_page = math.floor(avail / row_h)
    local pages = per_page >= 1 and math.max(1, math.ceil(#apps / per_page)) or 1
    if self.page > pages then self.page = pages end

    local list
    if per_page >= 1 then
        list = VerticalGroup:new{ align = "left" }
        for i = (self.page - 1) * per_page + 1, math.min(#apps, self.page * per_page) do
            table.insert(list, ChatRow:new{
                app = apps[i], width = inner_w,
                callback = function(a) self:tapApp(a, window) end,
                hold_callback = function(a) self:showAppMenu(a, window) end,
            })
        end
    else
        -- Tight docked/pop-up space: leave list blank instead of spilling over the search bar
        list = VerticalSpan:new{ width = avail }
    end

    -- Old Android launcher: page dots, swipe left or right to change page (no arrow buttons).
    local nav = self:pageDots(pages)
    local rows = VerticalGroup:new{ align = "left" }
    if avail > 0 then
        table.insert(rows, CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = avail }, list })
    end
    if nav_h > 0 then
        table.insert(rows, CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = nav_h }, nav })
    end
    table.insert(rows, input)

    return FrameContainer:new{
        padding = margin, margin = 0, bordersize = 0,
        rows,
    }
end

--- The text goes through a pipeline (apps/kos/pipeline.lua): a first word that names a pipeline picks it
-- ("bot hello"), otherwise it is a search.
function AppLauncher:runInput(text)
    local InputHistory = require("apps/kos/inputhistory")
    local is_when, about = InputHistory.isWhen(text)
    if is_when then
        self:showWhen(about)
        return
    end
    local hist = G_reader_settings:readSetting("kos_input_history") or {}
    InputHistory.add(hist, text)
    G_reader_settings:saveSetting("kos_input_history", hist)
    local Pipeline = require("apps/kos/pipeline")
    local Search = require("apps/kos/usearch")
    local pipelines = Pipeline.load()
    local p, rest = Pipeline.dispatch(text, pipelines)
    local steps = p and p.steps or { "trim", "search" }
    local ctx = {
        search = function(t) Search.show(t) end,
        findApp = function(t)
            local items = {}
            for _i, a in ipairs(AppRegistry:getApps()) do
                items[#items + 1] = { name = a.title, lname = a.title:lower(), app = a }
            end
            local hit = Search.match(items, t, 1)[1]
            return hit and hit.app
        end,
        openApp = function(a) self:tapApp(a, self.window) end,
    }
    local out, trace, err = Pipeline.run(rest, steps, ctx)
    for _i, line in ipairs(trace) do require("logger").dbg("pipeline:", line) end
    if out == nil then
        UIManager:show(InfoMessage:new{ text = tostring(err), icon = "notice-warning", timeout = 5 })
    elseif p and p.name == "bot" then
        UIManager:show(InfoMessage:new{ text = _("Sent."), timeout = 2 })
    end
end

--- "when" (or "کی"): look back. What was typed here, newest first, the newest snapshot, and values still
-- waiting for a label in Frames. "when gemma" keeps only the lines with "gemma".
function AppLauncher:showWhen(about)
    local InputHistory = require("apps/kos/inputhistory")
    local lines = {}
    local recent = InputHistory.recent(G_reader_settings:readSetting("kos_input_history") or {}, 30, about)
    lines[#lines + 1] = about ~= "" and T(_("Typed here, newest first, with “%1”:"), about) or _("Typed here, newest first:")
    if #recent == 0 then lines[#lines + 1] = _("(nothing yet)") end
    for _i, e in ipairs(recent) do lines[#lines + 1] = os.date("%d %b %H:%M", e.t) .. "  " .. e.text end
    local ok_home, Home = pcall(require, "apps/kos/home")
    local lfs = require("libs/libkoreader-lfs")
    if ok_home then
        local dir = Home.get() .. "/kosSnapshots"
        local newest
        if lfs.attributes(dir, "mode") == "directory" then
            for f in lfs.dir(dir) do
                if f:match("%.snapshot%.md$") and (not newest or f > newest) then newest = f end
            end
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = newest and T(_("Newest snapshot: %1"), newest) or _("No snapshot yet.")
        local ok_f, Frames = pcall(require, "apps/kos/lazyframes")
        local f = io.open(Home.get() .. "/kosFrames/frames.record", "r")
        if ok_f and f then
            local frames = Frames.parseRecord(f:read("*a"))
            f:close()
            local waiting = 0
            for _i, fr in ipairs(frames) do waiting = waiting + Frames.unlabelled(fr) end
            lines[#lines + 1] = T(_("Values still without a label in Frames: %1"), waiting)
        end
    end
    UIManager:show(require("ui/widget/textviewer"):new{ title = _("When"), text = table.concat(lines, "\n") })
end

function AppLauncher:openInput(prefill)
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{
        title = _("Type"),
        condensed = true,
        input = prefill or "",
        input_hint = _("words to search, “open gemma”, “bot hello”, “when”"),
        buttons = {{
            { text = _("Cancel"), callback = function() UIManager:close(d) end },
            { text = _("Go"), is_enter_default = true, callback = function()
                local text = d:getInputText()
                UIManager:close(d)
                if text ~= "" then self:runInput(text) end
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- A connected hardware keyboard: the first letter pressed on Home opens the input line with it typed.
function AppLauncher:listenForTyping(window)
    if not window or not Device.input or not Device.input.group or not Device.input.group.Alphabet then return end
    window.key_events = window.key_events or {}
    window.key_events.StartTyping = { { Device.input.group.Alphabet }, event = "StartTyping" }
    window.onStartTyping = function(_w, _args, ev)
        local name = ev and ev.key and ev.key.key
        if type(name) ~= "string" or #name ~= 1 then return false end
        self:openInput(name:lower())
        return true
    end
end

function AppLauncher:buildGrid(window, width, height)
    local apps = AppRegistry:getApps()
    local margin = Size.padding.fullscreen
    local inner_w = width - 2 * margin
    local min_tile_w = Quantum.scale(112) -- room for names
    local cols = G_reader_settings:readSetting("kos_home_cols")
    if not cols or cols < 2 then cols = math.max(3, math.floor(inner_w / min_tile_w)) end
    local tile_w = math.floor(inner_w / cols)
    local size_dp = ({ small = 28, medium = 36, large = 48 })[G_reader_settings:readSetting("kos_home_icon") or "medium"] or 36
    local icon_size = math.min(Quantum.scale(size_dp), math.floor(tile_w / 2))

    local make_tile = function(app)
        return AppTile:new{
            app = app,
            width = tile_w,
            icon_size = icon_size,
            callback = function(a) self:tapApp(a, window) end,
            hold_callback = function(a) self:showAppMenu(a, window) end,
        }
    end

    -- Measure one tile to know how many rows fit.
    local nav_h = Quantum.scale(28)
    local probe = make_tile(apps[1] or { title = "", icon_args = { file = "resources/icons/mdlight/appbar.tools.svg" } })
    local tile_h = probe:getSize().h
    probe:free()
    local rows = math.max(1, math.floor((height - 2 * margin - nav_h) / tile_h))
    local per_page = rows * cols
    local pages = math.max(1, math.ceil(#apps / per_page))
    if self.page > pages then self.page = pages end

    local grid = VerticalGroup:new{ align = "left" }
    local first = (self.page - 1) * per_page + 1
    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{}
        local any = false
        for c = 1, cols do
            local app = apps[first + r * cols + c - 1]
            if app then
                table.insert(row, make_tile(app))
                any = true
            else
                table.insert(row, HorizontalSpan:new{ width = tile_w })
            end
        end
        if not any then break end
        table.insert(grid, row)
    end

    local nav = self:pageDots(pages)

    local grid_h = height - 2 * margin - nav_h
    return FrameContainer:new{
        padding = margin,
        margin = 0,
        bordersize = 0,
        VerticalGroup:new{
            align = "center",
            CenterContainer:new{
                dimen = Geom:new{ w = inner_w, h = grid_h },
                grid,
            },
            CenterContainer:new{
                dimen = Geom:new{ w = inner_w, h = nav_h },
                nav,
            },
        },
    }
end

return AppLauncher
