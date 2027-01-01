-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A full-screen window for UniOS apps.

It gives every app the same frame: a title bar with Home and Close buttons,
the Back key closes it, and it rebuilds itself when the screen size changes
(rotation, split-screen, freeform windows, unfolding a foldable).

You only provide a `build` function that returns your content for a given
size. It is called again on every resize, so never cache sizes yourself.

@usage
    local AppWindow = require("apps/kos/appwindow")
    local TextWidget = require("ui/widget/textwidget")
    local Font = require("ui/font")

    AppWindow:open{
        title = "Hello",
        build = function(window, width, height)
            return TextWidget:new{ text = "Hello world", face = Font:getFace("cfont") }
        end,
    }

Call `window:refresh()` after changing your own state to rebuild the content,
and `window:close()` to close it.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen

-- The screen on another system that this runs in, or nil (apps/kos/hostscreen.lua): its frame, title and ✕ are over there.
local function hosted()
    local HostScreen = package.loaded["apps/kos/hostscreen"]
    local s = HostScreen and HostScreen.current
    return s and not s.corridor and s or nil -- a corridor has windows like any other
end

--- Is this the first window of a program that has a sheet of the endless table for itself? Then it reaches the four corners: name, star and
-- close are on the sheet's own line. A second window has its bar, else nobody could close it.
local function alone()
    if require("apps/kos/wintaskbar").hosted ~= "alone" then return false end
    local Corridor = package.loaded["apps/kos/corridor"]
    local here = Corridor and Corridor.current()
    for _i, w in ipairs(require("apps/kos/windows").list) do if w.corridor == here then return false end end
    return true
end

local AppWindow = InputContainer:extend{
    title = "",
    subtitle = nil,
    --- function(window, width, height) -> widget; called on open and on every resize
    build = nil,
    --- function(window); called once the window is closed
    on_close = nil,
    --- function(window, do_close): optional; called instead of closing, so an app
    -- can ask "Save changes?" first. Call do_close() to really close.
    confirm_close = nil,
    --- show the Home button (goes back to the app launcher)
    home_button = true,
    --- no title bar, always on the whole screen: its content has what it needs itself (apps/kos/wall.lua)
    no_bar = nil,
    --- optional: widest the content gets, in dp; wider windows centre it
    max_content_dp = nil,
    paints_alone = true, -- what lies over it stays as it is (apps/kos/ui/own.lua)
    covers_fullscreen = true, -- UIManager optimisation: nothing below needs repainting
}

-- Dragging the title bar pulls the window off the full screen: it floats under the finger
-- (apps/kos/workspace.lua takes the rest of the drag, so it can be dropped on an edge to dock).
function AppWindow:_pullOff(ges)
    if hosted() or ges.ges ~= "pan" or self.in_switcher == false or not (ges.start_pos and ges.pos and self.title_bar) then return false end
    local bar = self.bar_rect
    if (self.ratio and self.ratio > 0) or ges.start_pos.y < bar.y or ges.start_pos.y > bar.y + bar.h
        or ges.start_pos.x < bar.x or ges.start_pos.x > bar.x + bar.w then return false end
    if math.abs(ges.pos.x - ges.start_pos.x) + math.abs(ges.pos.y - ges.start_pos.y) < Screen:scaleBySize(32) then
        return true -- not far enough yet
    end
    local area = require("apps/kos/workspace"):getInstance():area()
    local r = require("apps/kos/docklayout").cascade(area, 0, 1)
    local pos = ges.pos
    -- The finger keeps its relative place on the title bar.
    r.x = math.floor(pos.x - r.w * ((ges.start_pos.x - bar.x) / bar.w))
    r.y = pos.y - math.floor(bar.h / 2)
    if self.bar_low then r.y = r.y + bar.h - r.h end
    local pane = require("apps/kos/windows").place(self, "float", { want = r })
    pane.workspace:beginMove(pane, pos)
    return true
end

-- Your Gestures keep working while an app is open (apps/kos/gestureforward.lua).
function AppWindow:handleEvent(event)
    local ges = event.handler == "onGesture" and event.args and event.args[1]
    if ges and self:_pullOff(ges) then return true end
    -- The bars lie above the content, so they get their touches first.
    local bar = self.nav_bar
    if ges and ges.pos and bar and bar.dimen and bar.dimen:contains(ges.pos) and bar:handleEvent(event) then return true end
    if ges and ges.pos and self.bar_low and self.bar_rect:contains(ges.pos) and self.title_bar:handleEvent(event) then return true end
    return require("apps/kos/gestureforward").handle(self, event, InputContainer.handleEvent)
end

--- Set by AppRegistry:launch() when the user chose "Open beside":
-- the next window opened goes into the Workspace instead of full screen.
AppWindow.pending_target = nil

--- Creates and shows a window. Returns it.
-- (Inside a split view this returns a Workspace pane, which has the same methods.)
function AppWindow:open(params)
    return require("apps/kos/subscreen").outside(AppWindow._open, self, params)
end

function AppWindow:_open(params)
    require("apps/kos/threefinger").install()
    require("apps/kos/windows").installClose()
    if hosted() and params.in_switcher ~= false then
        AppWindow.pending_target = nil
        return package.loaded["apps/kos/hostscreen"].open(self, params)
    end
    if params.in_switcher ~= false and alone() then params.no_bar = true AppWindow.pending_target = nil end
    local target = AppWindow.pending_target
    AppWindow.pending_target = nil
    if not target and params.in_switcher ~= false and not params.no_bar then
        target = require("apps/kos/windows").targetFor(require("apps/kos/windows").launching_app)
    end
    if target then
        local Workspace = require("apps/kos/workspace")
        return Workspace:getInstance():addPane(params, target)
    end
    local Fit = require("apps/kos/ui/fit")
    local launching = require("apps/kos/windows").launching_app
    if params.in_switcher ~= false and not params.ratio and not params.no_bar and Fit.enabled() and not AppWindow.ratioFor(launching and launching.id) then
        params.fit = true
    end
    local window = self:new(params)
    if window.fit then
        window.fit = nil
        local natural = require("apps/kos/windowcontent").natural(window, window.content, window.content_room)
        if natural and Fit.fits(Fit.area(), natural + window.title_bar:getHeight()) then
            -- it would be mostly empty: a window of its own size instead
            local pane = require("apps/kos/workspace"):getInstance():addPane(window, { place = "float", auto = true, fit = true, like = window })
            window:free()
            return pane
        end
        if window.natural_width or natural or not window.content then window:_layout() end
    end
    require("apps/kos/windows").add(window)
    local saved = window.kos_app and AppWindow.ratioFor(window.kos_app.id)
    if saved and not window.ratio and not window.no_bar then window.ratio = saved window:_layout() end
    UIManager:show(window)
    return window
end

function AppWindow:init()
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:_layout()
end

--- Saved window shape of an app: width / height as a number, or nil (fill the screen).
function AppWindow.ratioFor(app_id)
    if not app_id or not G_reader_settings then return nil end
    return G_reader_settings:readSetting("kos_ratio_" .. app_id)
end

function AppWindow:_layout()
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    -- Behind docked windows it gets the space beside them; the bar at the bottom is the workspace's then.
    local place = require("apps/kos/windows").isBehindWorkspace(self) and require("apps/kos/windows").workArea() or nil
    self._place = place
    local avail_w, avail_h = place and place.w or screen_w, place and place.h or screen_h
    local width, height = avail_w, avail_h
    -- Any aspect ratio: the window keeps its shape and sits centred on a quiet backdrop.
    local ratio = self.ratio
    if ratio and ratio > 0 then
        if avail_w / avail_h > ratio then
            width = math.floor(avail_h * ratio)
        else
            height = math.floor(avail_w / ratio)
        end
    end
    self.dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    if self[1] then
        self[1]:free()
        self[1] = nil
    end
    local Windows = require("apps/kos/windows")
    -- Old Android navigation bar at the bottom (Back, Home; no Recents). With it, the title bar has no Home.
    local NavBar = require("apps/kos/navbar")
    local nav
    if NavBar.enabled() and not self.no_navbar and not place then
        local ok, bar = pcall(NavBar.new, NavBar, {
            width = width,
            on_back = function() self:close() end,
            on_home = function()
                if self.on_nav_home then self.on_nav_home(self) else self:goHome() end
            end,
            on_home_hold = function() Windows.showSwitcher() end,
        })
        if ok then nav = bar else logger.err("AppWindow: navigation bar failed:", bar) end
    end
    local show_home = self.home_button and not nav
    local use_win11 = true
    if G_reader_settings and G_reader_settings:readSetting("kos_win11_titlebar") == false then use_win11 = false end
    local host = hosted()
    if host or self.no_bar then
        self.title_bar = require("ui/widget/verticalspan"):new{ width = 0 }
        self.title_bar.width = width
        self.title_bar.getHeight = function() return 0 end
        self.title_bar.getSize = function() return Geom:new{ w = width, h = 0 } end
        self.title_bar.setTitle = function(_bar, text) if host then host:setTitle(text) end end
        self.title_bar.setSubTitle = function() end
        self.bar_low = false
        if host then host:setTitle(Windows.displayTitle(self)) end
    elseif use_win11 then
        local ok, bar = pcall(function()
            return require("apps/kos/wintitlebar"):new(Windows.barOptions(self, {
                width = width,
                title = Windows.displayTitle(self),
                subtitle = self.subtitle,
                home = show_home and true or false,
                on_home = function() self:goHome() end,
                on_home_hold = function() Windows.windowMenu(self) end,
                app = self.kos_app,
                menu_icon = "appbar.menu",
                on_menu = self.in_switcher ~= false and function() Windows.windowMenu(self) end or nil,
                on_minimize = function() Windows.minimize(self) end,
                on_maximize = function() self:toggleMaximize() end,
                on_close = function() self:close() end,
                maximized = not (self.ratio and self.ratio > 0),
                show_parent = self,
            }))
        end)
        if ok then
            self.title_bar = bar
            self.bar_low = Windows.barAtBottom()
        else
            logger.err("AppWindow: Windows 11 title bar failed, using the classic one:", bar)
        end
    end
    if not self.title_bar then
        self.title_bar = TitleBar:new{
            width = width,
            fullscreen = true,
            with_bottom_line = true,
            title = Windows.displayTitle(self),
            subtitle = self.subtitle,
            left_icon = show_home and "home" or nil,
            -- long-press Home: this window's menu (split view, new window, all windows)
            left_icon_hold_callback = function() Windows.windowMenu(self) end,
            left_icon_tap_callback = show_home and function() self:goHome() end or nil,
            close_callback = function() if self.in_switcher == false then self:close() else Windows.putAway(self) end end,
            show_parent = self,
        }
    end
    local bar_h = self.title_bar:getHeight()
    local content_height = height - bar_h - (nav and nav:getSize().h or 0)
    -- Where the title bar is on the screen: dragging it pulls the window off.
    self.bar_rect = Geom:new{ x = place and place.x or 0, y = (place and place.y or 0) + (self.bar_low and content_height or 0),
        w = width, h = bar_h }
    local WindowContent = require("apps/kos/windowcontent")
    local content = WindowContent.build(self, width, content_height)
    self.content, self.content_room = content, content_height
    local frame = FrameContainer:new{
        width = width,
        height = height,
        padding = 0,
        margin = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        WindowContent.withBar(self.title_bar, content, content_height, self.bar_low, not self.fit and not host and not self.no_bar and self or nil),
    }
    self.nav_bar = nav
    if nav then
        -- The bar is pinned to the bottom edge: content taller than its space can't push it off the screen.
        frame = require("ui/widget/overlapgroup"):new{
            dimen = Geom:new{ w = width, h = height },
            allow_mirroring = false,
            frame,
            require("ui/widget/container/bottomcontainer"):new{ dimen = Geom:new{ w = width, h = height }, nav },
        }
    end
    if width < avail_w or height < avail_h then
        local CenterContainer = require("ui/widget/container/centercontainer")
        local back = Blitbuffer.COLOR_WHITE
        pcall(function() back = require("apps/kos/flatstyle").surface_back end)
        self[1] = FrameContainer:new{
            width = avail_w, height = avail_h, padding = 0, margin = 0, bordersize = 0,
            background = back,
            CenterContainer:new{ dimen = Geom:new{ w = avail_w, h = avail_h }, frame },
        }
        -- the backdrop beside or below a window that keeps its shape
        local side_w, side_h = math.floor((avail_w - width) / 2), math.floor((avail_h - height) / 2)
        local part = self.in_switcher ~= false and require("apps/kos/appdrawer").part(
            side_w > 0 and side_w or avail_w, side_w > 0 and avail_h or side_h, self)
        if part then
            part.overlap_offset = { side_w > 0 and avail_w - side_w or 0, side_w > 0 and 0 or avail_h - side_h }
            self[1] = require("ui/widget/overlapgroup"):new{
                dimen = Geom:new{ w = avail_w, h = avail_h }, allow_mirroring = false, self[1], part }
        end
    else
        self[1] = frame
    end
    if place then
        self[1].overlap_offset = { place.x, place.y }
        self[1] = require("ui/widget/overlapgroup"):new{
            dimen = Geom:new{ w = screen_w, h = screen_h }, allow_mirroring = false, self[1],
        }
    end
end

--- Sets this window's shape (width / height, or nil for the whole screen) and redraws it.
function AppWindow:setRatio(ratio)
    self.ratio = ratio
    self:refresh()
    UIManager:setDirty(nil, "full")
end

--- Rebuild the content (call after changing your app's state).
function AppWindow:refresh()
    self:_layout()
    UIManager:setDirty(self, "ui")
end

function AppWindow:setTitle(title, subtitle)
    self.title = title
    self.title_bar:setTitle(require("apps/kos/windows").displayTitle(self), true)
    if subtitle ~= nil then
        self.subtitle = subtitle
        self.title_bar:setSubTitle(subtitle, true)
    end
    UIManager:setDirty(self, "ui", self.title_bar.dimen)
end

--- Docks opened, closed or changed their size (apps/kos/windows.lua).
function AppWindow:onWorkAreaChanged(area)
    local behind = require("apps/kos/windows").isBehindWorkspace(self)
    local old = self._place
    if behind and old and old.x == area.x and old.y == area.y and old.w == area.w and old.h == area.h then return end
    if behind or old then
        self:_layout()
        UIManager:setDirty(self, "ui")
    end
end

function AppWindow:onScreenResize()
    self:_layout()
    UIManager:setDirty(self, "full")
end

function AppWindow:close(force)
    if self.confirm_close and not force then
        self.confirm_close(self, function() self:close(true) end)
        return
    end
    UIManager:close(self)
    if self.in_switcher ~= false then require("apps/kos/windows").rememberPlace(self, "full") end
    require("apps/kos/windows").remove(self)
    if self.on_close then
        self.on_close(self)
        self.on_close = nil
    end
    -- Closing the last app lands on Home, not on the file browser (setting kos_home_landing).
    if self.in_switcher ~= false and not self._leaving_for_home
            and G_reader_settings and G_reader_settings:nilOrTrue("kos_home_landing") then
        UIManager:nextTick(function()
            if #require("apps/kos/windows").list == 0 then
                UIManager:broadcastEvent(Event:new("ShowAppLauncher", { only_if_closed = true }))
            end
        end)
    end
end

-- However the window goes away (also UIManager:close), it leaves the window list.
function AppWindow:onCloseWidget()
    if self._keep_in_list then -- minimized: off the screen, still in the window list
        self._keep_in_list = nil
        return
    end
    require("apps/kos/windows").remove(self)
end

--- Maximize or restore. A shaped window (see Window shape…) goes full screen and remembers its shape;
-- a full-screen window goes back to the remembered shape, or floats when there is none.
function AppWindow:toggleMaximize()
    if self.ratio and self.ratio > 0 then
        self._restore_ratio = self.ratio
        self:setRatio(nil)
    elseif self._restore_ratio then
        local r = self._restore_ratio
        self._restore_ratio = nil
        self:setRatio(r)
    else
        local Windows = require("apps/kos/windows")
        if self.in_switcher == false then -- Home itself stays where it is
            Windows.shapeMenu(self.kos_app and self.kos_app.id, self)
        else
            Windows.place(self, "float")
        end
    end
end

function AppWindow:onClose()
    self:close()
    return true
end

--- Close this window and return to the start page (Overview or AppLauncher).
function AppWindow:goHome()
    self._leaving_for_home = true
    local function finishHome()
        local ok_sp, StartPage = pcall(require, "apps/kos/startpage")
        if ok_sp and StartPage and StartPage.go then
            StartPage.go()
        else
            UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
        end
    end
    if self.confirm_close then
        -- Don't lose unsaved work: ask first, go home only once closed.
        self.confirm_close(self, function()
            self:close(true)
            UIManager:nextTick(finishHome)
        end)
        return
    end
    self:close()
    UIManager:nextTick(finishHome)
end

return AppWindow
