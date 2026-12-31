-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Quick settings: Android notification-shade tiles for KOReader / kos features.

A grid of tiles (icon, label, state line), filled when on and outlined when off. Tap toggles, long-press
opens the feature's full settings (the main-menu item, its app or its dialog). Edit mode reorders tiles,
hides them and adds more (every plugin can be a tile).

The panel is an AppWindow: it takes its own space (or its own pane in the Workspace), nothing is drawn
over content, and the bottom bar has its own strip under the tiles. Sizes are Android dp, text sp
(apps/kos/scaling.lua). The tile model is apps/kos/quicktiles.lua (tested in tools/corridor/test.lua).

Opens from: the Home screen (it is an app), the top menu (its own tab), and the Dispatcher
(gesture action "Quick settings").
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local Motion = require("apps/kos/ui/motion")
local LeftContainer = require("ui/widget/container/leftcontainer")
local QuickTiles = require("apps/kos/quicktiles")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

-- dp / sp ------------------------------------------------------------------------------------------

local function pxPerDp()
    local ok, Scaling = pcall(require, "apps/kos/scaling")
    if ok and Scaling.installed then return Scaling.dpFactor(Screen) end
    return Screen:scaleBySize(1000) / 1000
end

-- Font:getFace scales its size by scaleBySize (and by Text size when kos scaling is installed): hand it
-- the size that comes out as `sp` Android sp.
local function face(name, sp, ppd)
    local per_unit = Screen:scaleBySize(1000) / 1000
    return Font:getFace(name, math.max(6, sp * ppd / per_unit))
end

-- One tile ---------------------------------------------------------------------------------------------

local Tile = InputContainer:extend{
    tile = nil,     -- descriptor from QuickTiles
    state = nil,    -- QuickTiles.state()
    width = nil,
    height = nil,
    ppd = 2,
    selected = false,
    on_tap = nil,
    on_hold = nil,
}

-- The strokes of an icon in one colour, with whatever is behind them left alone.
local Inked = Widget:extend{}
function Inked:getSize() return Geom:new{ w = self.size, h = self.size } end
function Inked:paintTo(bb, x, y)
    require("apps/kos/winstyle").paintIcon(bb, self.icon.file, x, y, self.size, self.color)
end
function Inked:free() self.icon:free() end

local function iconArgs(tile, size)
    if tile.icon_file then return { file = tile.icon_file, width = size, height = size, alpha = true } end
    return { icon = tile.icon or "kos.qs.plugin", width = size, height = size, alpha = true }
end

function Tile:init()
    local dp = function(v) return math.max(1, math.floor(v * self.ppd + 0.5)) end
    local D = QuickTiles.DP
    local active = self.state.active
    -- flat: no ground behind a tile; what is on has its icon in the primary colour (apps/kos/winstyle.lua)
    local Style = require("apps/kos/winstyle")
    local palette = Style.palette(Style.dark())
    local bg = Style.color(palette.off)
    local fg = Blitbuffer.COLOR_BLACK
    local sub_fg = active and fg or Style.color(palette.text2)
    local border = self.selected and dp(3) or 0
    local border_color = Blitbuffer.COLOR_BLACK
    local pad_x = Style.inset()
    local icon_size = Style.q(1) - 2 * Style.inset()
    local title_face = face("cfont", 14, self.ppd)
    local high, icon_gap = Style.beside(title_face, true)
    icon_size = math.max(icon_size, high)
    local text_w = math.max(1, self.width - 2 * border - 2 * pad_x - icon_size - icon_gap)

    local args = iconArgs(self.tile, icon_size)
    local ok_icon, icon = pcall(IconWidget.new, IconWidget, args)
    if not ok_icon then
        logger.warn("QuickToggles: icon", self.tile.icon, icon)
        args.icon, args.file = "kos.qs.plugin", nil
        icon = IconWidget:new(args)
    end
    icon = Inked:new{ icon = icon, color = active and palette.accent or nil, size = icon_size }

    local label = require("apps/kos/winstyle").fit{
        text = _(self.tile.title),
        face = title_face,
        bold = true,
        fgcolor = fg,
        bgcolor = bg,
        max_width = text_w,
    }
    local value_text = _(self.state.value or "")
    if self.selected then value_text = _("Selected") end
    local value = require("apps/kos/winstyle").fit{
        text = value_text,
        face = face("cfont", 12, self.ppd),
        fgcolor = sub_fg,
        bgcolor = bg,
        max_width = text_w,
    }

    local text_column = VerticalGroup:new{ align = "left", label, value }
    if self.state.fraction then
        -- slider tile: the value as a bar; tap along the tile to set it
        local ProgressWidget = require("ui/widget/progresswidget")
        text_column[#text_column + 1] = VerticalSpan:new{ width = dp(4) }
        text_column[#text_column + 1] = ProgressWidget:new{
            width = text_w,
            height = dp(5),
            percentage = self.state.fraction,
            margin_h = 0,
            margin_v = 0,
            radius = dp(2),
            bordersize = 0,
            bgcolor = Blitbuffer.Color8(0xA0),
            fillcolor = fg,
        }
    end

    local inner_h = self.height - 2 * border
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self[1] = FrameContainer:new{
        width = self.width,
        height = self.height,
        padding = 0,
        padding_left = pad_x,
        padding_right = pad_x,
        margin = 0,
        bordersize = border,
        color = border_color,
        background = bg,
        radius = dp(D.radius),
        LeftContainer:new{
            dimen = Geom:new{ w = self.width - 2 * border - 2 * pad_x, h = inner_h },
            HorizontalGroup:new{
                align = "center",
                icon,
                HorizontalSpan:new{ width = icon_gap },
                text_column,
            },
        },
    }
    self.ges_events = {
        TapTile = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldTile = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function Tile:onTapTile(_arg, ges)
    if self.tile.kind == "slider" and self.on_slide and ges and ges.pos and self.dimen.w > 0 then
        self.on_slide(self.tile, (ges.pos.x - self.dimen.x) / self.dimen.w)
        return true
    end
    if self.on_tap then self.on_tap(self.tile) end
    return true
end

function Tile:onHoldTile()
    if self.on_hold then self.on_hold(self.tile) end
    return true
end

-- The panel body: catches swipes to change page ----------------------------------------------------------

local Panel = InputContainer:extend{
    on_swipe = nil,
}

function Panel:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = {
        SwipePanel = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } },
    }
end

function Panel:onSwipePanel(_arg, ges)
    if self.on_swipe and (ges.direction == "west" or ges.direction == "east") then
        self.on_swipe(ges.direction == "west" and 1 or -1)
        return true
    end
end

-- Plugin ------------------------------------------------------------------------------------------------

local QuickToggles = WidgetContainer:extend{
    name = "quicktoggles",
    is_doc_only = false,
}

function QuickToggles:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function QuickToggles:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_quick_toggles", {
        category = "none",
        event = "ShowQuickToggles",
        title = _("Quick settings"),
        general = true,
    })
end

function QuickToggles:addToMainMenu(menu_items)
    -- its own tab in the top menu: one tap opens the tiles
    menu_items.quick_toggles = {
        icon = "kos.quicktiles",
        remember = false,
        callback = function()
            self:closeTopMenu()
            UIManager:nextTick(function() self:launchApp() end)
        end,
    }
    menu_items.kos_quick_toggles = {
        text = _("Quick settings"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function QuickToggles:closeTopMenu()
    local menu = self.ui and self.ui.menu
    if not menu then return end
    if menu.onCloseFileManagerMenu then menu:onCloseFileManagerMenu()
    elseif menu.onCloseReaderMenu then menu:onCloseReaderMenu() end
end

function QuickToggles:onShowQuickToggles()
    self:launchApp()
    return true
end

--- Every plugin, enabled or not: { name, fullname, description, icon, icon_file, has_app }.
function QuickToggles:pluginList()
    local ok, PluginLoader = pcall(require, "pluginloader")
    if not ok then return {} end
    local enabled, disabled = PluginLoader:loadPlugins()
    local out = {}
    local function add(p)
        if type(p) ~= "table" or not p.name then return end
        local app = type(p.app) == "table" and p.app or nil
        local icon, icon_file = app and app.icon, nil
        if icon and (icon:find("/", 1, true) or icon:match("%.%a+$")) then
            icon_file = (p.path or "") .. "/" .. icon
            icon = nil
        end
        out[#out + 1] = {
            name = p.name, fullname = p.fullname or p.name, description = p.description,
            icon = icon, icon_file = icon_file, has_app = app ~= nil,
        }
    end
    for _, p in ipairs(enabled or {}) do add(p) end
    for _, p in ipairs(disabled or {}) do add(p) end
    return out
end

function QuickToggles:context()
    local ok_dbg, Debugger = pcall(require, "apps/kos/debugger")
    local PluginLoader = require("pluginloader")
    local function disabledSet() return G_reader_settings:readSetting("plugins_disabled") or {} end
    return {
        isTrue = function(k) return G_reader_settings:isTrue(k) end,
        nilOrTrue = function(k) return G_reader_settings:nilOrTrue(k) end,
        read = function(k)
            if k == "voice_tts_rate" then -- the Android side may have changed it (notification Slower/Faster)
                local ok_sp, Speech = pcall(require, "apps/kos/speech")
                if ok_sp then return Speech.rate() end
            end
            return G_reader_settings:readSetting(k)
        end,
        save = function(k, v) G_reader_settings:saveSetting(k, v) end,
        del = function(k) G_reader_settings:delSetting(k) end,
        broadcast = function(name) UIManager:broadcastEvent(Event:new(name)) end,
        has = function(need)
            if need == "frontlight" then return Device:hasFrontlight() end
            if need == "gsensor" then return Device:hasGSensor() end
            if need == "android" then return Device:isAndroid() end
            local plugin = need:match("^plugin:(.+)$")
            if plugin then return PluginLoader:isPluginLoaded(plugin) end
            return true
        end,
        wifiOn = function()
            local ok_n, NetworkMgr = pcall(require, "ui/network/manager")
            if not ok_n then return false end
            local ok, on = pcall(NetworkMgr.isWifiOn, NetworkMgr)
            return ok and on or false
        end,
        frontlight = function()
            local powerd = Device:getPowerDevice()
            if not powerd or not powerd.frontlightIntensity then return nil end
            local ok, i = pcall(powerd.frontlightIntensity, powerd)
            if not ok or not i then return nil end
            local lo, hi = powerd.fl_min or 0, powerd.fl_max or 100
            if hi <= lo then return nil end
            return math.floor(100 * (i - lo) / (hi - lo) + 0.5)
        end,
        boundsOn = function() return ok_dbg and Debugger.boundsOn() or false end,
        toggleBounds = function() if ok_dbg then Debugger.setBounds(not Debugger.boundsOn()) end end,
        pluginEnabled = function(name) return not disabledSet()[name] end,
        pluginLoaded = function(name) return PluginLoader:isPluginLoaded(name) end,
        setPluginEnabled = function(name, on)
            local set = disabledSet()
            set[name] = (not on) or nil
            G_reader_settings:saveSetting("plugins_disabled", set)
            if not on then PluginLoader:stopPluginInstanceByName(name) end
            for _, p in ipairs(PluginLoader.all_plugins or {}) do
                if p.name == name then p.enable = on end -- the plugin manager menu shows the same
            end
        end,
        applyScaling = function()
            local ok_s, Scaling = pcall(require, "apps/kos/scaling")
            if ok_s then Scaling.apply(Device) end
        end,
        publishTheme = function() require("apps/kos/theme").publish() end,
        -- slider tiles that act at once
        apply = function(name, v)
            if name == "speech" then
                local ok_sp, Speech = pcall(require, "apps/kos/speech")
                if ok_sp then return Speech.setRate(v) end
            end
            if name == "hold" then
                v = math.floor(v + 0.5)
                require("device/gesturedetector").ges_hold_interval = require("ui/time").ms(v)
                require("apps/kos/hostscreen").HOLD = v / 1000
                G_reader_settings:saveSetting("kos_hold_chosen", true) -- Android's own value no longer changes it (apps/kos/executor.lua)
            end
            return v
        end,
    }
end

function QuickToggles:savedLayout()
    return G_reader_settings:readSetting(QuickTiles.SETTINGS_KEY)
end

--- Long-press: the main-menu item `text`, found the way menu search finds it, opened in place.
function QuickToggles:openMenuAt(text)
    local menu = self.ui and self.ui.menu
    if not menu or not menu.onShowMenu then return end
    menu:onShowMenu(nil, true) -- built, not shown yet
    local tm = menu.menu_container and menu.menu_container[1]
    if not tm or not tm.search then
        if menu.menu_container then UIManager:show(menu.menu_container) end
        return
    end
    local want = _(text):lower()
    local hits = tm:search(want)
    local best
    for _, h in ipairs(hits) do
        if tostring(h[1]):lower():find(want, 1, true) == 1 then best = h break end
    end
    best = best or hits[1]
    if best then
        tm:openMenu(best[3], true)
    else
        UIManager:show(menu.menu_container)
    end
end

function QuickToggles:openSettings(tile, win)
    local target = QuickTiles.settingsTarget(tile)
    if target.info then
        UIManager:show(InfoMessage:new{ text = _(tile.title) .. "\n\n" .. _(target.info) })
        return
    end
    if win then win:close() end
    UIManager:nextTick(function()
        if target.menu then
            self:openMenuAt(target.menu)
        elseif target.app then
            UIManager:broadcastEvent(Event:new("KosOpenApp", target.app))
        elseif target.event then
            UIManager:broadcastEvent(Event:new(target.event))
        end
    end)
end

--- Switched from elsewhere (Home, a gesture): the open panel gets the new colours too.
function QuickToggles:onToggleNightMode()
    UIManager:nextTick(function()
        for _i, w in ipairs(require("apps/kos/windows").list) do if w == self.panel then w:refresh() end end
    end)
end
QuickToggles.onSetNightMode = QuickToggles.onToggleNightMode

--- The same switches for Home (apps/kos/windesktop.lua): the tiles in the user's order, a tap and a long press.
function QuickToggles:switches()
    local ctx = self:context()
    ctx.openMenu = function(text) self:openSettings({ title = text, settings = { menu = text } }) end
    ctx.openApp = function(id) self:openSettings({ title = id, settings = { app = id } }) end
    return {
        ctx = ctx,
        tiles = QuickTiles.layout(QuickTiles.catalog(ctx, self:pluginList()), self:savedLayout()).shown,
        tap = function(tile, changed)
            local _state, effect = QuickTiles.toggle(tile, ctx)
            if effect ~= "opened" then UIManager:nextTick(changed) end -- some finish on the next tick
        end,
        hold = function(tile) self:openSettings(tile) end,
    }
end

function QuickToggles:launchApp()
    local state = {
        page = 1,
        edit = false,      -- edit mode
        pool_view = false, -- edit mode: showing the tiles to add
        selected = nil,    -- edit mode: id of the picked tile
        restart = false,   -- a plugin tile changed: KOReader needs a restart
    }
    local ctx = self:context()
    local catalog = QuickTiles.catalog(ctx, self:pluginList())
    local lay = QuickTiles.layout(catalog, self:savedLayout())
    local win
    ctx.openMenu = function(text) self:openSettings({ title = text, settings = { menu = text } }, win) end
    ctx.openApp = function(id) self:openSettings({ title = id, settings = { app = id } }, win) end

    local function save()
        G_reader_settings:saveSetting(QuickTiles.SETTINGS_KEY, QuickTiles.serialize(lay, self:savedLayout()))
    end
    local shown = {} -- the tiles on the screen, by id
    local function refresh()
        if win then win:refresh() end
    end
    -- A tile was switched: its old and new face cross over, then it glows once (apps/kos/ui/motion.lua).
    local function refreshTile(tile)
        Motion.swap(shown[tile.id] and shown[tile.id].dimen)
        refresh()
        Motion.pulse(function() return shown[tile.id] and shown[tile.id].dimen end)
    end
    local function indexIn(list, id)
        for i, t in ipairs(list) do if t.id == id then return i end end
    end

    local function onTap(tile)
        if not state.edit then
            local _st, effect = QuickTiles.toggle(tile, ctx)
            if effect == "restart" then state.restart = true end
            if effect ~= "opened" then
                -- night mode, scaling and Wi-Fi finish on the next tick: redraw after them
                UIManager:nextTick(refreshTile, tile)
            end
            return
        end
        if state.pool_view then
            QuickTiles.add(lay, tile.id)
            state.selected = tile.id
            save()
            refresh()
            return
        end
        if not state.selected or state.selected == tile.id then
            state.selected = (state.selected ~= tile.id) and tile.id or nil
        else
            QuickTiles.move(lay, state.selected, indexIn(lay.shown, tile.id))
            save()
        end
        refresh()
    end

    local function onHold(tile)
        if state.edit then
            UIManager:show(InfoMessage:new{ text = _(tile.title) .. "\n\n" .. _(tile.help or "") })
            return
        end
        self:openSettings(tile, win)
    end

    local function build(w, width, height)
        win = w
        self.panel = w
        local ppd = pxPerDp()
        local dp = function(v) return math.floor(v * ppd + 0.5) end
        local D = QuickTiles.DP
        local cell = require("apps/kos/ui/quantum").rows(1)
        width = require("apps/kos/ui/grid").down(width)
        local pad = 0
        local inner_w = width
        local list = (state.edit and state.pool_view) and lay.pool or lay.shown

        -- Edit mode explains itself in its own line above the tiles.
        local header
        if state.edit then
            local text
            if state.pool_view then
                text = #lay.pool > 0 and _("Tap a tile to add it.") or _("Every tile is already shown.")
            elseif state.selected then
                text = _("Tap where it goes, or Hide it. Tap it again to let go.")
            else
                text = _("Tap a tile to pick it. Hold a tile to read what it does.")
            end
            header = TextBoxWidget:new{
                text = text,
                face = face("cfont", 13, ppd),
                width = inner_w,
            }
        end
        local header_h = header and (header:getSize().h + dp(D.gap)) or 0

        -- The bottom bar, built first so its real height is known.
        local g0 = QuickTiles.grid(width, height - header_h, ppd, #list, nil, cell)
        local pages = g0.pages
        state.page = math.max(1, math.min(state.page, pages))
        local function go(delta)
            local p = state.page + delta
            if p >= 1 and p <= pages then state.page = p refresh()
            else Motion.nudge(w.dimen, delta > 0 and -Motion.give() or Motion.give(), 0) end
        end
        local row = {}
        local function btn(b) row[#row + 1] = b end
        if not state.edit then
            btn{ text = _("Edit"), callback = function()
                state.edit, state.pool_view, state.selected, state.page = true, false, nil, 1
                refresh()
            end }
        elseif state.pool_view then
            btn{ text = _("Back to tiles"), callback = function()
                state.pool_view, state.page = false, 1
                refresh()
            end }
        else
            btn{ text = _("Hide"), enabled = state.selected ~= nil, callback = function()
                QuickTiles.hide(lay, state.selected)
                state.selected = nil
                save()
                refresh()
            end }
            btn{ text = T(_("Add (%1)"), #lay.pool), enabled = #lay.pool > 0, callback = function()
                state.pool_view, state.page = true, 1
                refresh()
            end }
            btn{ text = _("Reset"), callback = function()
                G_reader_settings:delSetting(QuickTiles.SETTINGS_KEY)
                lay = QuickTiles.layout(catalog, nil)
                state.selected, state.page = nil, 1
                refresh()
            end }
        end
        if state.edit then
            btn{ text = _("Done"), callback = function()
                state.edit, state.pool_view, state.selected, state.page = false, false, nil, 1
                save()
                refresh()
            end }
        elseif state.restart then
            btn{ text = _("Restart"), callback = function() UIManager:restartKOReader() end }
        else
            btn{ text = _("All settings"), callback = function()
                w:close()
                UIManager:nextTick(function()
                    local menu = self.ui and self.ui.menu
                    if menu and menu.onShowMenu then menu:onShowMenu() end
                end)
            end }
        end
        local Style = require("apps/kos/winstyle")
        local bar = ButtonTable:new{ width = inner_w - 2 * Style.inset(), show_parent = w, buttons = { row } }
        -- where we are when the tiles fill more than one page; its room is kept, so that nothing jumps in edit mode
        local place = require("apps/kos/ui/seekbar"):new{ width = inner_w, height = require("apps/kos/ui/quantum").rows(1), show_parent = w,
            get = function() return state.page, pages end, go = function(page) go(page - state.page) end }
        local bar_h = bar:getSize().h + place.height

        local g = QuickTiles.grid(width, height - header_h, ppd, #list, bar_h, cell)
        -- in a very low window a row of tiles comes first, then the buttons, then the place; a swipe still turns the page
        local room = height - 2 * pad - header_h - g.tile_h
        if bar_h > room then
            place = nil
            if bar:getSize().h > room then bar = nil end
            bar_h = bar and bar:getSize().h or 0
            g = QuickTiles.grid(width, height - header_h, ppd, #list, bar_h, cell)
        end
        pages = g.pages
        state.page = math.max(1, math.min(state.page, pages))
        local on_page = QuickTiles.page(list, g, state.page)

        local grid = VerticalGroup:new{ align = "left" }
        local rows = math.ceil(#on_page / g.cols)
        for r = 1, rows do
            local hg = HorizontalGroup:new{ align = "top" }
            for c = 1, g.cols do
                local t = on_page[(r - 1) * g.cols + c]
                if t then
                    if c > 1 and g.gap > 0 then hg[#hg + 1] = HorizontalSpan:new{ width = g.gap } end
                    shown[t.id] = Tile:new{
                        tile = t,
                        state = QuickTiles.state(t, ctx),
                        width = g.tile_w,
                        height = g.tile_h,
                        ppd = ppd,
                        selected = state.edit and state.selected == t.id,
                        on_tap = onTap,
                        on_slide = not state.edit and function(tile, frac)
                            QuickTiles.slide(tile, ctx, frac)
                            UIManager:nextTick(refreshTile, tile)
                        end or nil,
                        on_hold = onHold,
                    }
                    hg[#hg + 1] = shown[t.id]
                end
            end
            grid[#grid + 1] = hg
            if r < rows and g.gap > 0 then grid[#grid + 1] = VerticalSpan:new{ width = g.gap } end
        end

        -- tiles, then empty room, then the bar in its own strip at the bottom
        local used = header_h + (rows > 0 and (rows * g.tile_h + (rows - 1) * g.gap) or 0)
        local filler = math.max(0, height - 2 * pad - used - bar_h)
        local body = VerticalGroup:new{ align = "left" }
        if header then
            body[#body + 1] = header
            body[#body + 1] = VerticalSpan:new{ width = dp(D.gap) }
        end
        body[#body + 1] = grid
        body[#body + 1] = VerticalSpan:new{ width = filler }
        if place then body[#body + 1] = place end
        local side = Style.inset() -- the words of the buttons begin where every word begins
        if bar then body[#body + 1] = HorizontalGroup:new{ HorizontalSpan:new{ width = side }, bar } end

        return Panel:new{
            width = width,
            height = height,
            on_swipe = go,
            FrameContainer:new{
                padding = pad,
                margin = 0,
                bordersize = 0,
                body,
            },
        }
    end

    win = AppWindow:open{
        title = _("Quick settings"),
        subtitle = _("Tap to switch · Hold for settings"),
        edge = true, -- its tiles stand on the grid by themselves
        build = build,
        on_close = function()
            if state.edit then save() end
        end,
    }
    return win
end

--- Wireless debugging tile. Uses WRITE_SECURE_SETTINGS directly when already granted, or self-grants
-- and toggles via UniOS Shell Bridge (`apps/kos/privshell.lua` -> `:privbridge` uid 2000 daemon).
function QuickToggles:onKosWirelessDebugChanged()
    local Services = require("apps/kos/services")
    local ok_ps, PrivShell = pcall(require, "apps/kos/privshell")
    local on = Services.enabled("wireless_debug")
    local target = on and "1" or "0"
    if not Device:isAndroid() then return true end

    local cmd = ("settings put global adb_wifi_enabled %d 2>&1"):format(on and 1 or 0)
    local p = io.popen(cmd)
    local out = p and p:read("*a") or ""
    if p then p:close() end

    local function readNow()
        local check = io.popen("settings get global adb_wifi_enabled 2>/dev/null")
        local v = check and check:read("*l") or ""
        if check then check:close() end
        if (v == "0" or v == "1") then return v end
        if ok_ps and PrivShell.isBridgeAvailable() then
            local r = PrivShell.exec("settings get global adb_wifi_enabled")
            if r.ok then
                local line = (r.output or ""):match("([01])")
                if line then return line end
            end
        end
        return v
    end

    local now = readNow()
    if now ~= target and ok_ps and PrivShell.isBridgeAvailable() then
        -- Self-grant WRITE_SECURE_SETTINGS and execute via uid-2000 Shell Bridge!
        PrivShell.grantSelf()
        local r = PrivShell.exec(cmd)
        if r.output and r.output ~= "" then out = r.output end
        now = readNow()
    end

    if now ~= target then
        G_reader_settings:saveSetting(Services.key("wireless_debug"), now == "1")
        local pkg = (ok_ps and PrivShell.packageName()) or "zn.masih.intellijcommunityandroid"
        local msg = T(_("Android did not let kos switch wireless debugging yet.\n\nPair once in UniOS Shell Bridge (Menu > Tools > Shell bridge), or grant from USB:\nadb shell sh /sdcard/Q/apps/unios/privd-start.sh\n(or: adb shell pm grant %1 android.permission.WRITE_SECURE_SETTINGS)\n\n%2"),
            pkg, out)
        local ok_inbox, ErrorInbox = pcall(require, "apps/kos/errorinbox")
        if ok_inbox then ErrorInbox.add{ source = "quicktoggles:wireless_debug", text = msg } end
        local ok_cb, ConfirmBox = pcall(require, "ui/widget/confirmbox")
        if ok_cb and ok_ps and PrivShell.isBridgeAvailable() then
            UIManager:show(ConfirmBox:new{
                text = msg,
                ok_text = _("Open Shell Bridge"),
                ok_callback = function() PrivShell.openBridge() end,
            })
        else
            UIManager:show(InfoMessage:new{ text = msg })
        end
    end
    return true
end

return QuickToggles
