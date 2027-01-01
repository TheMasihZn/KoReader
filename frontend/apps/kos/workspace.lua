-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS workspace: several app windows on screen at once.

Windows (panes) are kept in a layout tree, so any number of them can be
arranged side by side and stacked, nested as deep as you like:

    split(row)               ┌─────────┬─────────┐
    ├── pane: Notes          │         │ Files   │
    └── split(column)        │ Notes   ├─────────┤
        ├── pane: Files      │         │ Hello   │
        └── pane: Hello      └─────────┴─────────┘

* New windows fill the screen automatically: each one splits the largest
  window along its longer side, so 2D space is used evenly.
* Drag a window by its title bar onto another window to rearrange:
  drop on an edge to put it on that side, in the middle to swap the two.
* "Tidy" lays every window out as an even grid.
* Drag a divider to resize the windows on each side of it.
  Tap it to cycle 1/3 · 1/2 · 2/3, long-press it for more options.
* Three fingers pulled together or apart resize a window (apps/kos/threefinger.lua).
* What lies behind the workspace (a book, the file browser, a full-screen app) gets the space the docks leave
  (`workArea`, apps/kos/subscreen.lua), so nothing continues under a docked window.
* There can be several desktops, each a workspace of its own (Workspace.switchTo).
* Each window has a menu (top left) to maximise, split, swap, rotate or close it.
* Windows also dock and float, as IntelliJ's tool windows do (geometry: docklayout.lua):
  - drag a title bar to the left, right or bottom edge of the screen to dock the window there;
    the top edge maximises it;
  - docked windows get a button on the stripe along that edge: tap to show or hide, hold for the menu.
    Several windows can share a side, one shows at a time;
  - floating windows lie above the rest: drag the title bar to move, an edge or lower corner to resize;
  - on a screen too narrow for a side dock and the centre, the dock goes under the centre.
* Each app remembers its place (setting kos_place_<app id>), as a share of the screen.
* With nothing in the centre the workspace is see-through: what lies below is visible and usable.
* Any app written with AppWindow runs in a pane unchanged: its `build(window,
  width, height)` is simply called with the pane's size.

Apps open here through AppRegistry:launch(app, { split = ... }), or
directly with Workspace:addPane(params, opts).
]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local DockLayout = require("apps/kos/docklayout")
local Fit = require("apps/kos/ui/fit")
local Event = require("ui/event")
local DragShape = require("apps/kos/dragshape")
local FrameContainer = require("ui/widget/container/framecontainer")
local Grid = require("apps/kos/ui/grid")
local Geom = require("ui/geometry")
local Motion = require("apps/kos/ui/motion")
local Own = require("apps/kos/ui/own")
local Resources = require("apps/kos/resources")
local SubScreen = require("apps/kos/subscreen")
local InputContainer = require("ui/widget/container/inputcontainer")
local Style = require("apps/kos/winstyle")
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local PRESETS = { 1/3, 1/2, 2/3 }


------------------------------------------------------------------------
-- Pane: one window. Same API as AppWindow (refresh, setTitle, close),
-- so app code can't tell the difference.
------------------------------------------------------------------------

local Pane = InputContainer:extend{
    title = "",
    subtitle = nil,
    build = nil,
    on_close = nil,
    confirm_close = nil,
    max_content_dp = nil,
    workspace = nil,
    rect = nil, -- Geom, absolute position on screen
    place = "tile", -- "tile" (centre) | "float" | "left" | "right" | "bottom" (docked)
    float_want = nil, -- where a floating window wants to be; `rect` is that, made to fit the screen
}

function Pane:setRect(rect)
    local old = self.rect
    self.rect = Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = rect.h }
    local maximized = self.workspace.maximized == self
    -- Another DPI or language asks for other contents at the same size, another neighbour for other buttons.
    local key = Resources.key() .. require("apps/kos/windows").barKey(self)
    if self[1] and old and old.w == rect.w and old.h == rect.h and self._laid_key == key
            and self._laid_place == self.place and self._laid_max == maximized then
        -- Only moved: the content stays as it is.
        self.dimen.x, self.dimen.y = rect.x, rect.y
        return
    end
    self._laid_place, self._laid_max, self._laid_key = self.place, maximized, key
    self:_layout()
end

--- The title bar: the same one full-screen windows have. It leaves out what doesn't fit in a narrow window
-- (everything is in the menu at the left).
function Pane:_titleBar(width)
    local ws = self.workspace
    local Windows = require("apps/kos/windows")
    return require("apps/kos/wintitlebar"):new(Windows.barOptions(self, {
        width = width,
        title = Windows.displayTitle(self),
        subtitle = self.subtitle,
        app = self.kos_app,
        menu_icon = "appbar.menu",
        on_menu = function() ws:showPaneMenu(self) end,
        on_minimize = function() ws:hidePane(self) end,
        on_maximize = function() ws:toggleMaximize(self) end,
        on_close = function() self:close() end,
        maximized = ws.maximized == self,
        show_parent = ws,
    }))
end

--- As high as its content (apps/kos/ui/fit.lua). Builds it in the whole space first; content that fills that keeps
-- the size the window has. Returns the content, the title bar and the content's height, or nil.
function Pane:_fitContent(border)
    local WindowContent = require("apps/kos/windowcontent")
    local area = self.workspace:area()
    local fresh = self.fit_fresh
    local widths = fresh and Fit.widths({ w = Grid.down(area.w) }, 0, Quantum.scale(520)) or { math.min(self.rect.w, area.w) }
    local function build(w)
        local bar = self:_titleBar(w - 2 * border)
        local room = area.h - 2 * border - bar:getHeight()
        self.natural_width = nil
        local content = WindowContent.build(self, w - 2 * border, room)
        local natural = WindowContent.natural(self, content, room)
        return content, bar, natural and natural + bar:getHeight() + 2 * border
    end
    for i, w in ipairs(widths) do
        local content, bar, h = build(w)
        local wanted = h and fresh and self.natural_width and math.max(self.natural_width + 2 * border, Quantum.scale(360))
        if wanted and wanted < widths[#widths] and wanted ~= w then
            content:free()
            w = math.min(widths[#widths], Grid.up(wanted))
            content, bar, h = build(w)
        end
        for _ = 1, 7 do -- wide enough for its name too (a wider bar may get one more button)
            local wider = h and fresh and bar.missing > 0 and math.min(widths[#widths], Grid.up(w + bar.missing))
            if not wider or wider <= w then break end
            content:free()
            w = wider
            content, bar, h = build(w)
        end
        if h and fresh and Fit.fits(area, h) or i == #widths and (not fresh or self.fit == "sure") then
            h = h and Grid.up(h)
            if fresh then
                h = math.min(h or area.h, area.h)
                self.float_want = self.rescaled and self.float_want and Fit.again(area, self.float_want, { w = w, h = h })
                    or Fit.place(area, { w = w, h = h }, { gap = 0, any = true, n = self.newcomer and 0 or fresh - 1, step = Quantum.rows(1) })
            else
                self.float_want = Fit.again(area, self.float_want, { w = w, h = h or area.h })
            end
            self.fit_fresh, self.rescaled = nil, nil
            self.filled = (h or area.h) > area.h * Fit.SHARE and { h = area.h, want = self.float_want } or nil
            if not self.settled then self.rect = Geom:new(Grid.rect(DockLayout.fitFloat(area, self.float_want, 1), area.w, area.h)) end -- its place was given (_settle)
            local room = self.rect.h - 2 * border - bar:getHeight()
            if self.placed and self.placed.needs then -- its last rows stand at the bottom: once more, in the height it got
                content:free()
                local _, below = WindowContent.margin(self, self.content_width)
                content = WindowContent.build(self, self.rect.w - 2 * border, room - below)
            end
            return content, bar, room
        end
        if content then content:free() end
    end
    self.fit, self.fit_fresh = nil, nil -- it fills any space: an ordinary floating window
    self.filled = { h = area.h, want = self.float_want } -- in more space it may not (Workspace:relayout)
end

function Pane:_layout()
    if self[1] then
        self[1]:free()
        self[1] = nil
    end
    local board = self.workspace.maximized == self and self.blueprint
    if self.cropping_widget and self.cropping_widget == self.blueprint_view then self.cropping_widget = nil end
    self.blueprint_view = nil
    -- Same border width for every pane, so focusing one never changes its size:
    -- only the border colour shows which pane has focus (see paintTo).
    local win = require("apps/kos/winstyle").enabled() -- Windows 11: a hairline, the grab zone around it stays wide
    local border = win and 0 or Size.border.thick * 2 -- (the hairline is painted over the content: what is in the window begins on the grid)
    local WindowContent = require("apps/kos/windowcontent")
    self.bar_low = require("apps/kos/windows").barAtBottom()
    local content, bar, content_h
    if self.fit and not self.squeezed and self.place == "float" and self.workspace.maximized ~= self then
        content, bar, content_h = self:_fitContent(border)
    end
    local rect = self.rect
    if bar then
        self.title_bar = bar
    else
        local inner_w = rect.w - 2 * border
        self.title_bar = self:_titleBar(inner_w)
        content_h = rect.h - 2 * border - self.title_bar:getHeight()
        content = WindowContent.build(self, inner_w, content_h)
    end
    if board and content and not board.native then
        content = require("apps/kos/blueprint").view(self, content, rect.w - 2 * border, content_h)
        self.blueprint_view = content
    end
    self[1] = FrameContainer:new{
        width = rect.w,
        height = rect.h,
        padding = 0,
        margin = 0,
        bordersize = border,
        background = Blitbuffer.COLOR_WHITE,
        WindowContent.withBar(self.title_bar, content, content_h, self.bar_low, not bar and self or nil),
    }
    self.dimen = Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = rect.h }
end

function Pane:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local focused = self.workspace and self.workspace.focused == self
    local Flat = require("apps/kos/flatstyle")
    if Flat.enabled() then
        -- Flat, tonal depth: the window in front is lightest, the others sit
        -- darker and further back; outlines stay soft instead of black.
        local solo = self.workspace and self.place == "tile" and #self.workspace:getPanes() == 1
        self[1].background = (focused or solo) and Flat.surface or Flat.surface_back
        self[1].color = (focused or solo) and Flat.line_front or Flat.line_back
    else
        self[1].color = focused and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_LIGHT_GRAY
    end
    local screen_w, screen_h = bb:getWidth(), bb:getHeight()
    -- Some apps draw more than fits a small window: cut it off at the window's edge. Widgets keep their
    -- real screen position (touch needs it), so draw on a spare screen and copy only the window's rectangle.
    local spare = self.workspace:spareBuffer(screen_w, screen_h, bb:getType())
    spare:setInverse(bb:getInverse()) -- of the same kind: copying is much faster
    self[1]:paintTo(spare, x, y)
    local w, h, border = self.rect.w, self.rect.h, math.max(self[1].bordersize, Size.line.thin)
    local Style = require("apps/kos/winstyle")
    -- A floating window can let what is behind it show through.
    local opacity = self.place == "float" and self.workspace.maximized ~= self and self.opacity or 1
    local function put(px, py, pw, ph)
        if opacity < 1 then bb:addblitFrom(spare, px, py, px, py, pw, ph, opacity)
        else bb:blitFrom(spare, px, py, px, py, pw, ph) end
    end
    if not Style.enabled() then
        put(x, y, w, h)
        bb:paintBorder(x, y, w, h, border, self[1].color) -- over content that is too long
        return
    end
    -- Floating windows have a hairline and round corners, the others are square. Flat: no shadow.
    local r = self.place == "float" and self.workspace.maximized ~= self and Quantum.scale(8) or 0
    local line = Blitbuffer.Color8(focused and 0xA8 or 0xD0)
    if r == 0 then
        put(x, y, w, h)
        bb:paintBorder(x, y, w, h, border, line)
        return
    end
    for row = 0, r - 1 do -- the rows of the round corners are shorter
        local dy = r - row - 0.5
        local inset = math.ceil(r - math.sqrt(r * r - dy * dy))
        put(x + inset, y + row, w - 2 * inset, 1)
        put(x + inset, y + h - 1 - row, w - 2 * inset, 1)
    end
    put(x, y + r, w, h - 2 * r)
    bb:paintBorder(x, y, w, h, border, line, r)
end

function Pane:refresh()
    if not self.rect then return end -- hidden since it was opened: laid out when shown
    local was, wanted = self.rect, self.float_want
    self.settled = require("apps/kos/windows").makesRoom() -- it stays where it is unless it needs another size: then the others make room
    self:_layout()
    self.settled = nil
    if not self.workspace:isVisible(self) then return end
    if self.place == "float" and self.fit and not self.squeezed and wanted and (wanted.w ~= self.float_want.w or wanted.h ~= self.float_want.h) then return self.workspace:relayout() end
    local now = self.rect
    local same = was.x == now.x and was.y == now.y and was.w == now.w and was.h == now.h
    if same then UIManager:setDirty(self, "ui", self.dimen) -- in its place: what lies below stays as it is (_installDirty)
    else self.workspace:dirty("ui") end
end

function Pane:setTitle(title, subtitle)
    self.title = title
    if subtitle ~= nil then self.subtitle = subtitle end
    self:refresh()
end

function Pane:close(force)
    if self.confirm_close and not force then
        self.confirm_close(self, function() self:close(true) end)
        return
    end
    self.workspace:closePane(self)
end

-- So apps can call window:goHome() as with AppWindow.
function Pane:goHome()
    local ok_sp, StartPage = pcall(require, "apps/kos/startpage")
    if ok_sp and StartPage and StartPage.go then
        StartPage.go()
    else
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end
end

------------------------------------------------------------------------
-- Workspace
------------------------------------------------------------------------

-- Fields of a full-screen window that belong to its frame, not to the app.
local NOT_MOVED = {
    dimen = true, title_bar = true, key_events = true, ges_events = true, content_width = true, content_height = true,
    ratio = true, moved_to = true, covers_fullscreen = true, _minimized = true, _keep_in_list = true, _drag = true,
    blueprint = true, blueprint_view = true, fit = true, fit_fresh = true, natural_width = true, content = true, content_room = true, place_state = true, placed = true,
    config = true, cropping_widget = true, _scroller = true, _place = true, desk = true,
    refresh = true, setTitle = true, close = true, goHome = true, no_navbar = true, bar_low = true, bar_rect = true,
}

local Workspace = InputContainer:extend{
    covers_fullscreen = true,
    root = nil,      -- layout tree; leaf = { pane = Pane }, split = { dir = "row"|"column", children = {}, sizes = {} }
    focused = nil,   -- Pane
    maximized = nil, -- Pane shown alone, or nil
    docks = nil,     -- { left = { panes = {}, active = Pane, open = bool }, right = …, bottom = … }
    floats = nil,    -- floating panes, bottom to top
}

--- The current desktop's workspace, or nil.
Workspace.instance = nil
Workspace.desktops = {}      -- number → Workspace; a desktop without windows has none
Workspace.current = 1
Workspace.desktop_count = 1

function Workspace:getInstance()
    if not Workspace.instance then
        Workspace.instance = Workspace.onDesktop(Workspace.current)
    end
    return Workspace.instance
end

--- The workspace of desktop n, made when there is none.
function Workspace.onDesktop(n)
    if not Workspace.desktops[n] then
        Workspace.desktops[n] = Workspace:new{ desk = n }
    end
    return Workspace.desktops[n]
end

-- Its last window went.
function Workspace:_forget()
    if Workspace.instance == self then Workspace.instance = nil end
    if Workspace.desktops[self.desk] == self then Workspace.desktops[self.desk] = nil end
end

function Workspace:init()
    self.divider_w = Quantum.scale(10)  -- visible gap between windows
    self.touch_w = Quantum.scale(24)    -- touch zone around a divider (narrow: taps near a window edge stay in the window)
    self.min_size = Quantum.scale(140)  -- no window gets smaller than this
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.dividers = {}
    self.floats = {}
    self.hidden = {} -- centre windows taken off the screen (docked and floating ones keep their slot)
    self.docks = {}
    for _, side in ipairs(DockLayout.SIDES) do self.docks[side] = { panes = {}, open = false } end
    self.stripe_w = Quantum.rows(1)
    self.stripe_buttons = {}
    self:_installDirty()
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
end

-- Default direction for a new split: side by side when wide, stacked when tall.
function Workspace:defaultDir(rect)
    rect = rect or self.dimen
    return rect.w >= rect.h and "row" or "column"
end

local function leafOf(node, pane, parent, index)
    if node.pane then
        if node.pane == pane then return node, parent, index end
        return nil
    end
    for i, child in ipairs(node.children) do
        local found, p, idx = leafOf(child, pane, node, i)
        if found then return found, p, idx end
    end
end

local function eachPane(node, fn)
    if not node then return end
    if node.pane then
        fn(node.pane)
    else
        for _, child in ipairs(node.children) do eachPane(child, fn) end
    end
end

--- The windows in the centre.
function Workspace:getPanes()
    local panes = {}
    eachPane(self.root, function(p) table.insert(panes, p) end)
    return panes
end

--- Every window: centre, docked, floating and hidden.
function Workspace:allPanes()
    local panes = self:getPanes()
    for _, side in ipairs(DockLayout.SIDES) do
        for _, p in ipairs(self.docks[side].panes) do table.insert(panes, p) end
    end
    for _, p in ipairs(self.floats) do table.insert(panes, p) end
    for _, p in ipairs(self.hidden) do table.insert(panes, p) end
    return panes
end

--- Is this window drawn right now?
function Workspace:isVisible(pane)
    if not self.shown then return false end
    for _, p in ipairs(self) do if p == pane then return true end end
    return false
end

--- One spare screen, shared by all windows whose content must be cut off at their edge.
function Workspace:spareBuffer(w, h, bb_type)
    local s = self.spare
    if s and (s:getWidth() ~= w or s:getHeight() ~= h or s:getType() ~= bb_type) then
        s:free()
        s = nil
    end
    self.spare = s or Blitbuffer.new(w, h, bb_type)
    return self.spare
end

--- Repaints. With an empty centre the windows below show through, so they repaint too.
function Workspace:dirty(mode, region)
    UIManager:setDirty(self.covers_fullscreen and self or "all", mode, region)
end

--- Apps call UIManager:setDirty(window, …), but UIManager only knows whole-screen widgets: a pane was
-- refreshed without being repainted. Hand those calls to the pane's workspace.
function Workspace:_installDirty()
    if UIManager._kos_pane_dirty then return end
    UIManager._kos_pane_dirty = true
    local setDirty = UIManager.setDirty
    UIManager.setDirty = function(um, widget, ...)
        if type(widget) == "table" then
            local pane = widget.moved_to or widget
            local ws = rawget(pane, "workspace")
            if ws and ws.dirty then
                if not ws:isVisible(pane) then return end
                local board = pane.blueprint_view
                if board then board.stale = true end -- its picture has to be made anew
                -- what is refreshed on a sheet lies elsewhere on the screen
                local rect = board and not board:plain() and board.dimen or SubScreen.rectOf(widget)
                -- What lies below stays as it is: a window covers its own place. Only a blueprint board can be seen through. (Painting
                -- all of it made every letter paint Home too, behind the windows above the keyboard.)
                if Own.able(pane) then -- and what lies beside and over it too
                    um._dirty[pane] = true
                    widget = nil
                else
                    widget = (ws.covers_fullscreen or not board) and ws or "all"
                end
                local function send(...) if widget then return setDirty(...) end return Own.quietly(setDirty, ...) end
                if rect then -- a guest measures from its own corner: refresh its whole part
                    local mode, _region, dither = ...
                    if type(mode) == "function" then
                        local ask = mode
                        mode = function()
                            local m, r, d = ask()
                            return m, r and rect:copy(), d
                        end
                        return send(um, widget, mode, nil, dither)
                    end
                    return send(um, widget, mode, rect:copy(), dither)
                end
                return send(um, widget, ...)
            end
        end
        return setDirty(um, widget, ...)
    end
end

--- Opens an app in a new pane.
-- @param params same as AppWindow:open (title, subtitle, build, on_close)
-- @param opts { dir = "row"|"column"|nil, next_to = Pane|nil,
--   place = "tile"|"float"|"left"|"right"|"bottom"|nil, shares = {x,y,w,h}|nil (floating: shares of the screen) }
-- @return the Pane
function Workspace:addPane(params, opts)
    opts = opts or {}
    if opts.auto and opts.room == nil and not self.batch then opts.room = require("apps/kos/windows").makesRoom() end -- nobody chose a place over others
    if opts.room and (opts.place == "tile" or opts.place == "float") then require("apps/kos/windows").joinLayout() end
    local pane = opts.pane -- one that was closed before (Windows.restore)
    if pane then pane.workspace, pane.rect, pane.was_full = self, nil, nil end
    pane = pane or Pane:new{
        title = params.title,
        subtitle = params.subtitle,
        build = params.build,
        on_close = params.on_close,
        confirm_close = params.confirm_close,
        max_content_dp = params.max_content_dp,
        edge = params.edge,
        workspace = self,
    }
    for k, v in pairs(opts.window or opts.like or {}) do
        if type(k) == "string" and pane[k] == nil and not NOT_MOVED[k] then pane[k] = v end
    end
    if opts.window then -- a full-screen window moving in: it keeps its entry in the window list
        pane.origin = opts.window
        pane.float_from = "max"
        require("apps/kos/windows").replace(opts.window, pane)
    elseif not opts.pane then
        require("apps/kos/windows").add(pane)
    end
    pane.desk = self.desk
    pane.opacity = opts.opacity
    local place = opts.place or "tile"
    if opts.room then place, opts = self:_makeRoom(pane, place, opts) end
    if place == "tile" and not self:_roomForTile(opts) then place = "float" end
    if place == "float" and opts.shares then
        pane.float_want = DockLayout.fromShares(self:area(), opts.shares)
    end
    -- where nobody chose a size, it is as large as its content
    pane.fit = place == "float" and (opts.fit or not opts.shares) and not opts.window and Fit.enabled() or nil
    if pane.fit and opts.like then pane.fit = "sure" end -- measured already (appwindow.lua)
    pane.fit_fresh = pane.fit and not opts.shares and #self.floats + 1 or nil
    self.maximized = opts.max and pane or nil
    self:_attach(pane, place, opts)
    pane.newcomer = opts.room and place == "float" or nil -- it takes a free place first, if there is one (_settle)
    pane.focus_before, self.focused = self.focused, pane
    self:_first(pane)
    self:_moving(pane)
    self:show()
    -- "Dock left" on Home is a choice for next time as well.
    if opts.place and opts.place ~= "tile" and not opts.auto and not opts.window then self:_remember(pane) end
    return pane
end

--- Chooses the place of a new window so that it hides nothing: beside the windows of the centre, sharing it with them
-- (a full-screen window or book joins the centre first), or floating where there is none.
function Workspace:_makeRoom(pane, place, opts)
    local Windows = require("apps/kos/windows")
    if place ~= "tile" and place ~= "float" then return place, opts end -- docks leave the rest visible
    local area = self:area()
    local w, h = Windows.smallest(pane.kos_app)
    if opts.shares then
        local r = DockLayout.fromShares(area, opts.shares)
        w, h = r.w, r.h
    end
    w, h = math.min(w, area.w), math.min(h, area.h)
    if #self:getPanes() > 0 then
        self.maximized = nil
        if not self:_roomForTile({}) then return "float", opts end
        local big = self:largestPane()
        local r = big.rect or area
        local o = {}
        for k, v in pairs(opts) do o[k] = v end
        o.max = nil
        o.dir = self:defaultDir(r)
        o.next_to = big
        -- as large as it was, but the others keep at least half
        o.share = math.max(0.2, math.min(0.5, o.dir == "row" and w / r.w or h / r.h))
        return "tile", o
    end
    if place == "tile" and not (opts.shares and (opts.shares.w < 0.97 or opts.shares.h < 0.97)) then return place, opts end
    -- never open before: at the lower right, where the thumb is
    pane.float_want = opts.shares and DockLayout.fromShares(area, opts.shares)
        or { x = area.x + area.w - w, y = area.y + area.h - h, w = w, h = h }
    return "float", opts
end

--- Is the workspace the front window (dialogs and the keyboard above it don't count)?
function Workspace:isInFront()
    if not self.shown then return false end
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == self then return true end
        if w.covers_fullscreen then return false end
    end
    return false
end

--- Are any windows docked or floating?
function Workspace:hasSideWindows()
    for _, p in ipairs(self.floats) do if not p.fit then return true end end -- a small one of its own size is no layout
    for _, side in ipairs(DockLayout.SIDES) do if #self.docks[side].panes > 0 then return true end end
    return false
end

--- Would one more centre window still leave every window usable?
function Workspace:_roomForTile(opts)
    if not self.root or opts.next_to or opts.dir then return true end -- the user said where
    local big = self:largestPane()
    if not big or not big.rect then return true end
    return math.max(big.rect.w, big.rect.h) >= 2 * self.min_size + self.divider_w
end

--- Puts a detached pane into the centre tree.
function Workspace:_attachTile(pane, opts)
    local leaf = { pane = pane }
    -- "Beside/below this one" uses the focused window; otherwise split the
    -- largest window, so the screen fills up evenly in both directions.
    local function tile(p) return p and self.root and leafOf(self.root, p) and p or nil end
    local anchor = tile(opts.next_to) or (opts.dir and tile(self.focused)) or self:largestPane()
    local anchor_leaf, parent, index
    if anchor and self.root then
        anchor_leaf, parent, index = leafOf(self.root, anchor)
    end
    if not self.root then
        self.root = leaf
    elseif not anchor_leaf then
        -- No anchor: add at the end of the top level.
        local dir = opts.dir or self:defaultDir()
        if self.root.pane or self.root.dir ~= dir then
            self.root = { dir = dir, children = { self.root }, sizes = { 1 } }
        end
        self:_insertChild(self.root, #self.root.children, leaf)
    else
        local dir = opts.dir or self:defaultDir(anchor.rect)
        if opts.share then
            -- a sized slot (apps/kos/assistslot.lua: 1/3 beside 2/3): always its own split of the anchor
            local share = opts.share
            local split = {
                dir = dir,
                children = opts.slot_first and { leaf, anchor_leaf } or { anchor_leaf, leaf },
                sizes = opts.slot_first and { share, 1 - share } or { 1 - share, share },
                follow_orientation = opts.follow_orientation,
                slot = opts.slot_first and 1 or 2,
            }
            if parent then parent.children[index] = split else self.root = split end
        elseif parent and parent.dir == dir then
            -- Same direction as the parent: become a sibling, sharing the anchor's space.
            self:_insertChild(parent, index, leaf)
        else
            -- Split the anchor in two.
            local split = { dir = dir, children = { anchor_leaf, leaf }, sizes = { 0.5, 0.5 } }
            if parent then
                parent.children[index] = split
            else
                self.root = split
            end
        end
    end
end

function Workspace:largestPane()
    local best, best_area
    for _, p in ipairs(self:getPanes()) do
        local area = p.rect and p.rect.w * p.rect.h or 0
        if not best_area or area > best_area then
            best, best_area = p, area
        end
    end
    return best
end

-- Inserts `leaf` after position `after` in a split, halving that child's share.
function Workspace:_insertChild(split, after, leaf)
    local share = split.sizes[after] or 0
    if after >= 1 and share > 0 then
        split.sizes[after] = share / 2
        table.insert(split.children, after + 1, leaf)
        table.insert(split.sizes, after + 1, share / 2)
    else
        -- Give the newcomer an equal share.
        local n = #split.children + 1
        for i = 1, #split.sizes do split.sizes[i] = split.sizes[i] * (n - 1) / n end
        table.insert(split.children, leaf)
        table.insert(split.sizes, 1 / n)
    end
end

--- Removes a pane's leaf from the tree without closing the pane. Returns the leaf.
function Workspace:_detach(pane)
    if not self.root then return end
    local leaf, parent, index = leafOf(self.root, pane)
    if not leaf then return end
    if not parent then
        self.root = nil
    else
        table.remove(parent.children, index)
        local freed = table.remove(parent.sizes, index)
        -- Give the freed space to the neighbour that touched it.
        local heir = math.min(index, #parent.sizes)
        if heir >= 1 then parent.sizes[heir] = parent.sizes[heir] + freed end
        if #parent.children == 1 then
            -- Collapse a split with a single child into that child.
            local only = parent.children[1]
            self:_replaceNode(parent, only)
        end
    end
    return leaf
end

local function removeFrom(list, item)
    for i = #list, 1, -1 do
        if list[i] == item then table.remove(list, i) return true end
    end
    return false
end

--- Takes a pane out of wherever it is. Returns true if it was somewhere.
function Workspace:_release(pane)
    if self:_detach(pane) then return true end
    if removeFrom(self.floats, pane) or removeFrom(self.hidden, pane) then return true end
    for _, side in ipairs(DockLayout.SIDES) do
        local dock = self.docks[side]
        if removeFrom(dock.panes, pane) then
            if dock.active == pane then
                dock.active = dock.panes[#dock.panes]
                if not dock.active then dock.open = false end
            end
            return true
        end
    end
    return false
end

--- Puts a released pane somewhere.
function Workspace:_attach(pane, place, opts)
    pane.place = place
    pane.off = nil
    if place == "tile" then
        self:_attachTile(pane, opts or {})
    elseif place == "float" then
        if not pane.float_want then
            pane.float_want = DockLayout.cascade(self:area(), #self.floats, Quantum.scale(36),
                require("apps/kos/windows").barAtBottom())
        end
        table.insert(self.floats, pane)
    else
        local dock = self.docks[place]
        table.insert(dock.panes, pane)
        self:_openDock(place, pane)
    end
end

--- Shows `pane` in its dock. Where docks are drawers, opening one side closes the other.
function Workspace:_openDock(side, pane)
    local dock = self.docks[side]
    dock.active, dock.open = pane, true
    local other = side == "left" and "right" or side == "right" and "left"
    if other and self.docks[other].open then
        local solved = self:_solve()
        local d = solved.docks
        if (d[side] and d[side].overlay) or (d[other] and d[other].overlay) then self.docks[other].open = false end
    end
end

--- Moves a window to another place and remembers it for its app.
-- @param place "tile" | "float" | "left" | "right" | "bottom"
function Workspace:placePane(pane, place, opts)
    if not self:_release(pane) then return end
    if not self.batch then pane.was_full = nil end -- the user decides now
    if place == "float" and pane.place ~= "float" then -- one tap on the float button brings it back there
        pane.float_from = self.maximized == pane and "max" or pane.place
    end
    if self.maximized == pane then self.maximized = nil end
    if place == "float" and opts and opts.want then pane.float_want = opts.want end
    self:_attach(pane, place, opts)
    self.focused = pane
    self:_first(pane)
    self:show()
    self:_remember(pane)
end

function Workspace:_remember(pane)
    if self.batch then return end -- all windows at once is not a choice for each app
    local shares
    if pane.place == "float" and pane.float_want then
        shares = DockLayout.toShares(self:area(), pane.float_want)
    elseif pane.place == "tile" and pane.rect and not pane.was_full then
        shares = DockLayout.toShares(self:area(), pane.rect)
    end
    require("apps/kos/windows").rememberPlace(pane, pane.place, shares)
end

--- Takes a window off the screen; it stays open, in the window list and on its stripe.
function Workspace:hidePane(pane)
    require("apps/kos/windows").closeKeyboardOf(pane)
    if self.shown and pane.rect then -- it goes down, to where its button on the taskbar is
        local Screen = Device.screen
        local w = Style.dp(48)
        Motion.shut(pane.rect, { x = math.floor((Screen:getWidth() - w) / 2), y = Screen:getHeight() - 1, w = w, h = 1 })
    end
    if self.maximized == pane then self.maximized = nil end
    if pane.place == "tile" then
        if not self:_detach(pane) then return end
        table.insert(self.hidden, pane)
    elseif pane.place == "float" then
        pane.off = true
    else
        local dock = self.docks[pane.place]
        if dock.active == pane then dock.open = false end
    end
    if self.focused == pane then self:_focusNext() end
    self:_showOrHide()
end

--- Brings a window back (or to the front) and focuses it.
function Workspace:showPane(pane)
    local was = self.shown and self:isVisible(pane)
    if self.maximized and self.maximized ~= pane then self.maximized = nil end
    if pane.place == "tile" then
        if removeFrom(self.hidden, pane) then self:_attachTile(pane, {}) end
    elseif pane.place == "float" then
        pane.off = nil
        if removeFrom(self.floats, pane) then table.insert(self.floats, pane) end
    else
        self:_openDock(pane.place, pane)
    end
    if not was then self:_moving(pane) self:_first(pane) end
    self.focused = pane
    self:show()
end

function Workspace:toggleMaximize(pane)
    if pane.kos_app and pane.kos_app.id == "book" then -- a book has the whole screen without a window
        require("apps/kos/guestwindow").bookFullScreen()
        return
    end
    if self.maximized == pane then self.maximized = nil else self.maximized = pane end
    self.focused = pane
    self:_moving(pane, pane.rect)
    require("apps/kos/windows").rememberMax(pane, self.maximized == pane)
    self:relayout()
end

--- The whole screen for this program, whose content can be zoomed and moved there (apps/kos/blueprint.lua), or back
-- to where the window was. Not remembered: a program doesn't open like this.
function Workspace:toggleBlueprint(pane)
    if self.maximized == pane and pane.blueprint then
        self.maximized = pane.blueprint.was_max and pane or nil
        pane.blueprint = nil
        if pane.was_full and pane.kos_app and pane.kos_app.id == "book" and #self:allPanes() == 1 then
            require("apps/kos/guestwindow").bookFullScreen()
            return
        end
    else
        local NativeWindow = require("apps/kos/nativewindow")
        local was_max = self.maximized == pane
        pane.blueprint = require("apps/kos/blueprint").new(NativeWindow.idOf(pane))
        pane.blueprint.was_max = was_max
        pane.blueprint.fixed = pane.blueprint.native and not NativeWindow.zooms() or nil -- a launcher that can't yet
        if pane.place == "tile" and removeFrom(self.hidden, pane) then self:_attachTile(pane, {}) end
        pane.off = nil
        self.maximized = pane
    end
    self.focused = pane
    self:_moving(pane, pane.rect)
    self:show()
end

--- The sheet of a blueprint was moved. `done`: the fingers are up, or it was a button.
function Workspace:blueprintMoved(pane, done)
    if not self:isVisible(pane) then return end
    if done then
        self:blueprintZoomed(pane)
        self:dirty("ui", pane.rect:copy())
    else
        self:dirty("fast", pane.blueprint_view.dimen:copy())
    end
end

--- The bar says how large the content is now.
function Workspace:blueprintZoomed(pane)
    local Blueprint = require("apps/kos/blueprint")
    local text = Blueprint.percent(Blueprint.zoomOf(pane.blueprint))
    if pane.title_bar.subtitle ~= text then pane.title_bar:setSubTitle(text, true) end
end

--- Focus the topmost window that is still on the screen.
function Workspace:_focusNext()
    self.focused = nil
    for i = #self.floats, 1, -1 do
        if not self.floats[i].off then self.focused = self.floats[i] return end
    end
    self.focused = self:getPanes()[1]
    if self.focused then return end
    for _, side in ipairs(DockLayout.SIDES) do
        if self.docks[side].open then self.focused = self.docks[side].active return end
    end
end

--- Is any window, or a stripe that can bring one back, left to draw?
function Workspace:_hasContent()
    if self.root then return true end
    for _, p in ipairs(self.floats) do if not p.off then return true end end
    for _, side in ipairs(DockLayout.SIDES) do if #self.docks[side].panes > 0 then return true end end
    return false
end

function Workspace:_showOrHide()
    if self:_hasContent() then self:relayout() else self:hideWorkspace() end
end

--- Takes the whole workspace off the screen but keeps every window (Home does this).
function Workspace:hideWorkspace()
    if not self.shown then return end
    self._keep = true
    UIManager:close(self, "ui")
    self:_markHidden()
end

--- Closes a window. `keep`: only takes it out of here, its program goes on (apps/kos/closedwindows.lua).
function Workspace:closePane(pane, keep)
    if self.shown and pane.rect and self:isVisible(pane) then require("apps/kos/lastframe").leaving(pane) end
    if pane.was_full then require("apps/kos/windows").rememberPlace(pane, "full")
    elseif self.maximized ~= pane then self:_remember(pane) end -- it opens again as it is now
    if self.shown and pane.rect and self:isVisible(pane) then Motion.shut(pane.rect) end
    if self.maximized == pane then self.maximized = nil end
    if not self:_release(pane) then return end
    require("apps/kos/windows").closeKeyboardOf(pane)
    require("apps/kos/windows").remove(pane)
    if not keep then
        if pane.on_close then
            pcall(pane.on_close, pane)
            pane.on_close = nil
        end
        pane:free()
    end
    if self.focused == pane then
        self:_focusNext()
        local before = pane.focus_before
        if before and before.workspace == self and self:isVisible(before) then self.focused = before end
    end
    if #self:allPanes() == 0 then
        if self.shown then UIManager:close(self, "ui") end
        self:_forget()
        if not keep and not pane.book_stays then require("apps/kos/closedwindows").homeIfEmpty() end
        return
    end
    if self.shown then self:_showOrHide() end
    -- A book that made room gets the whole screen back once it is alone.
    local rest = self:allPanes()
    if #rest == 1 and rest[1].was_full and rest[1].kos_app and rest[1].kos_app.id == "book" then
        UIManager:nextTick(function()
            if self:allPanes()[1] == rest[1] and not self:allPanes()[2] then require("apps/kos/guestwindow").bookFullScreen() end
        end)
    end
end

function Workspace:_replaceNode(old, new)
    if self.root == old then
        self.root = new
        return
    end
    local function walk(node)
        if node.pane then return false end
        for i, child in ipairs(node.children) do
            if child == old then
                node.children[i] = new
                return true
            end
            if walk(child) then return true end
        end
    end
    walk(self.root)
end

------------------------------------------------------------------------
-- The buttons of the window bar (apps/kos/wintitlebar.lua)
------------------------------------------------------------------------

--- Floats a window, or puts a floating one back where it was.
function Workspace:toggleFloat(pane)
    if pane.place ~= "float" then
        self:placePane(pane, "float")
    elseif self.maximized == pane then
        self:toggleMaximize(pane)
    elseif pane.float_from and pane.float_from ~= "max" then
        self:placePane(pane, pane.float_from)
    else
        self:toggleMaximize(pane)
    end
end

--- The button of the window bar: a floating window docks, where it was docked last or at the nearer side;
-- any other window floats.
function Workspace:floatOrDock(pane)
    if self.maximized == pane then self.maximized = nil end
    if pane.place ~= "float" then
        local from = pane.place
        self:placePane(pane, "float")
        pane.float_from = from
        return
    end
    local from, area, r = pane.float_from, self:area(), pane.rect
    if not from or from == "max" then
        from = r.x + r.w / 2 < area.x + area.w / 2 and "left" or "right"
    end
    self:placePane(pane, from)
end

--- Is this window one of several in the centre, on the screen now?
function Workspace:isSplit(pane)
    if self.maximized or not self.root or not self.root.children then return false end
    return leafOf(self.root, pane) ~= nil
end

--- Shares the centre with other windows; in a split already: this window alone.
function Workspace:toggleSplit(pane)
    if self:isSplit(pane) then self:toggleMaximize(pane) return end
    if self.maximized == pane and pane.place == "tile" then self:toggleMaximize(pane)
    elseif pane.place ~= "tile" or not (self.root and leafOf(self.root, pane)) then self:placePane(pane, "tile") end
    if not self:isSplit(pane) then -- alone there: choose the app for the other half
        UIManager:broadcastEvent(Event:new("ShowAppLauncher", { split = { next_to = pane } }))
    end
end

--- The windows this one shares its split with, nearest first. Also returns the split and the positions of both.
function Workspace:neighbour(pane)
    if not self:isSplit(pane) then return end
    local _leaf, split, i = leafOf(self.root, pane)
    local j = i < #split.children and i + 1 or i - 1
    local other = split.children[j]
    while not other.pane do other = other.children[1] end
    return other.pane, split, i, j
end

--- Swaps a window with the one beside it; each half of the screen keeps its size.
function Workspace:swapNeighbour(pane)
    local _other, split, i, j = self:neighbour(pane)
    if not split then return end
    split.children[i], split.children[j] = split.children[j], split.children[i]
    self:relayout()
end

--- Side by side ↔ one above the other.
function Workspace:rotateSplit(pane)
    local _other, split = self:neighbour(pane)
    if not split then return end
    split.dir = split.dir == "row" and "column" or "row"
    split.follow_orientation = nil -- the user chose
    self:relayout()
end

local OPACITY = { [1] = 0.75, [0.75] = 0.5 }

function Workspace:cycleOpacity(pane)
    pane.opacity = OPACITY[pane.opacity or 1] -- after 50% it is solid again
    self:_remember(pane)
    pane:refresh()
end

--- Two windows alone in the centre; the others there stay in the window list, hidden.
function Workspace:showPair(a, b, dir, share)
    self:_release(a)
    self:_release(b)
    for _, p in ipairs(self:getPanes()) do
        require("apps/kos/windows").closeKeyboardOf(p)
        table.insert(self.hidden, p)
    end
    a.place, b.place, a.off, b.off = "tile", "tile", nil, nil
    self.root = { dir = dir, children = { { pane = a }, { pane = b } }, sizes = { share, 1 - share } }
    self.maximized, self.focused = nil, a
    self:show()
end

------------------------------------------------------------------------
-- Layout
------------------------------------------------------------------------

function Workspace:_layoutNode(node, rect)
    if node.pane then
        node.pane:setRect(rect)
        table.insert(self, node.pane)
        return
    end
    local n = #node.children
    local horizontal = node.dir == "row"
    local total = (horizontal and rect.w or rect.h) - (n - 1) * self.divider_w
    local pos = horizontal and rect.x or rect.y
    for i, child in ipairs(node.children) do
        local len = (i == n) and ((horizontal and rect.x + rect.w or rect.y + rect.h) - pos)
            or math.floor(total * node.sizes[i] + 0.5)
        if i < n then
            -- the next window begins on a line of the grid
            len = math.max(1, Grid.near(pos + len + self.divider_w) - self.divider_w - pos)
        end
        local child_rect = horizontal
            and Geom:new{ x = pos, y = rect.y, w = len, h = rect.h }
            or Geom:new{ x = rect.x, y = pos, w = rect.w, h = len }
        self:_layoutNode(child, child_rect)
        pos = pos + len
        if i < n then
            -- Divider i sits between child i and child i+1.
            table.insert(self.dividers, {
                node = node,
                index = i,
                horizontal = horizontal,
                parent_rect = rect,
                total = total,
                rect = horizontal
                    and Geom:new{ x = pos, y = rect.y, w = self.divider_w, h = rect.h }
                    or Geom:new{ x = rect.x, y = pos, w = rect.w, h = self.divider_w },
            })
            pos = pos + self.divider_w
        end
    end
end

--- The space the windows may use: the screen without the bar at the bottom (navigation bar or taskbar).
function Workspace:area()
    local w, h = Screen:getWidth(), Screen:getHeight()
    local NavBar = require("apps/kos/navbar")
    local bar_h = NavBar.enabled() and not (self.maximized and self.maximized.blueprint) and NavBar.height() or 0
    return Geom:new{ x = 0, y = 0, w = w, h = math.min(h - bar_h, self:_keyboardTop() or h) }
end

--- Does the free room of a split keyboard show what the keyboard covers (apps/kos/lensview.lua), or is it seen blurred behind
-- the keys (apps/kos/keyblur.lua)? Then no
-- window has to move for it. Only while one types into a dialog of its own over the windows: the window one
-- types into, and one that makes room by itself, still end above the keyboard.
function Workspace:_seenInGap(info)
    if info.mode ~= "split" and info.mode ~= "apart" or info.see_through then return false end
    if not require("apps/kos/lensview").enabled() and not require("apps/kos/keyblur").on() then return false end
    if self.focused and self.focused.flows_around then return false end
    local keyboard = require("apps/kos/kbdplace").keyboard
    local dialog = keyboard and keyboard.inputbox and keyboard.inputbox.parent
    if not dialog or dialog.moved_to then return false end
    for _, p in ipairs(self:allPanes()) do if p == dialog then return false end end
    for _, w in ipairs(UIManager._window_stack) do if w.widget == dialog then return true end end
    return false
end

--- The top of a keyboard that lies over the bottom of the screen, so windows can end above it. nil when
-- there is none, when it floats or has a slot, when its gap shows what it covers, or when ui/dock.lua
-- already made the screen smaller for it.
function Workspace:_keyboardTop()
    local KbdPlace = package.loaded["apps/kos/kbdplace"]
    local info = KbdPlace and KbdPlace.get()
    if not (info and info.visible and info.rect) or info.mode == "floating" or info.mode == "slot" then return nil end
    if self.keyboardSlot() or self:_seenInGap(info) then return nil end
    local ok, Dock = pcall(require, "ui/dock")
    if ok and Dock.isDocked(KbdPlace.keyboard) then return nil end
    local top = info.rect.y
    -- (room for the shadow of a window, which a keyboard would cut)
    return top >= Screen:getHeight() * 0.25 and top - Size.padding.default or nil
end

function Workspace:_bottomBar()
    local NavBar = require("apps/kos/navbar")
    if not NavBar.enabled() or self.maximized and self.maximized.blueprint then return nil end
    local width, height = Screen:getWidth(), NavBar.height() -- the height follows the scale, which a low window changes
    if self.bar and self.bar_width == width and self.bar_height == height then return self.bar end
    local ok, bar = pcall(NavBar.new, NavBar, {
        width = width,
        on_back = function() self:onClose() end,
        on_home = function() Pane.goHome(self.focused) end,
        on_home_hold = function() require("apps/kos/windows").showSwitcher() end,
    })
    if not ok then logger.err("Workspace: navigation bar failed:", bar) return nil end
    self.bar, self.bar_width, self.bar_height = bar, width, height
    return bar
end

local function savedSizes()
    return G_reader_settings and G_reader_settings:readSetting("kos_dock_sizes") or {}
end

-- The docks' shares of the space: what the user dragged them to, otherwise what suits this screen.
local SIDE_SHARE = { { 0.42, width = "compact" }, { 0.34, width = "medium" }, { 0.28, width = "expanded" } }
local LOW_SHARE = { { 0.35 }, { 0.45, height = "compact" } }

local function dockSizes(area)
    local config = Resources.config(area.w, area.h)
    local side, low = Resources.pick(SIDE_SHARE, config), Resources.pick(LOW_SHARE, config)
    local sizes = { left = side, right = side, bottom = low }
    for k, v in pairs(savedSizes()) do sizes[k] = v end
    return sizes
end

-- The keyboard's own module (apps/kos/kbdplace.lua), where there is one.
local function kbdPlace()
    local ok, K = pcall(require, "apps/kos/kbdplace")
    if ok and type(K) == "table" and K.dockInto and K.get then return K end
end

--- The side the on-screen keyboard docks on in this layout, or nil (the keyboard places itself).
function Workspace.keyboardSlot()
    return G_reader_settings and G_reader_settings:readSetting("kos_keyboard_slot") or nil
end

function Workspace:setKeyboardSlot(side)
    if side then G_reader_settings:saveSetting("kos_keyboard_slot", side)
    else G_reader_settings:delSetting("kos_keyboard_slot") end
    self:relayout()
end

function Workspace:_solve()
    local docks, sizes = self.docks, dockSizes(self:area())
    local side = self.keyboardSlot()
    local K = side and kbdPlace()
    local info = K and K.get()
    return DockLayout.solve(self:area(), {
        stripe = self.stripe_w, divider = self.divider_w, min = self.min_size, sizes = sizes, q = Quantum.rows(1),
        stripes = { left = #docks.left.panes + #docks.bottom.panes > 0, right = #docks.right.panes > 0 },
        open = { left = docks.left.open, right = docks.right.open, bottom = docks.bottom.open },
        keyboard = info and info.visible and { side = side, h = self._kbd_h } or nil,
    })
end

-- Unfolding the phone, or another window size, keeps a floating window's share of the screen, not its pixels.
-- (The whole buffer is measured: the keyboard makes the screen smaller too, and must not change any window.)
function Workspace:_followScreen()
    local bb = Screen.full_bb or Screen.bb
    local now = { x = 0, y = 0, w = bb:getWidth(), h = bb:getHeight() }
    local was = self._screen_was
    self._screen_was = now
    if not was or (was.w == now.w and was.h == now.h) then return end
    self:_cancelDrag()
    for _, p in ipairs(self:allPanes()) do
        if p.float_want then p.float_want = DockLayout.fromShares(now, DockLayout.toShares(was, p.float_want)) end
    end
end

--- The space the stripes and the open docks leave (drawers and floating windows take none).
function Workspace:workArea()
    return Geom:new(self.solved and self.solved.center or self:area())
end

function Workspace:_announceArea()
    UIManager:nextTick(function() require("apps/kos/windows").announceWorkArea() end)
end

-- The full-screen widget right behind the workspace.
function Workspace:_widgetBelow()
    local stack = UIManager._window_stack
    local seen
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if seen and w.covers_fullscreen and not w._hosted then return w end
        if w == self then seen = true end
    end
end

--- A book or the classic file browser behind the workspace gets the space the docks leave. App windows, Files in the
-- Windows look and the desktop do it themselves (event WorkAreaChanged).
function Workspace:_fitBelow()
    local below
    if self.shown and not self.covers_fullscreen then
        below = self:_widgetBelow()
        if below and not (below.name == "ReaderUI" or (below.file_chooser and not below.windows_look)) then below = nil end
    end
    if self.fitted and self.fitted ~= below then
        local open = false -- a book that is being closed must not be laid out again
        for _, entry in ipairs(UIManager._window_stack) do open = open or entry.widget == self.fitted end
        SubScreen.release(self.fitted, not open or (self.fitted.name == "ReaderUI" and not self.fitted.document))
    end
    self.fitted = below
    if below then SubScreen.place(below, self:workArea()) end
    -- An app window there may be newer than the last change of the area.
    local app = self.shown and self:_widgetBelow() or self.app_below
    if self.app_below and self.app_below ~= app then self.app_below:onWorkAreaChanged(self:workArea()) end
    self.app_below = app and app.onWorkAreaChanged and app.toggleMaximize and app or nil
    if self.app_below then self.app_below:onWorkAreaChanged(self:workArea()) end
end

--- A book opened from (or the file browser shown behind) docked windows goes beside them, not over them.
function SubScreen.before_show(widget)
    if not SubScreen.isMain(widget) then return end
    require("apps/kos/guestwindow").beforeShow(widget)
    local ws = Workspace.instance
    if not (ws and ws.shown and not ws.root and not ws.maximized and #ws > 0 and ws:isInFront()) then return end
    UIManager:nextTick(function()
        if ws.shown and not ws.root then
            require("apps/kos/windows").toFront(ws)
            ws:relayout()
        end
    end)
end

function Workspace:relayout()
    if self.batch then return end
    for _, p in ipairs(self:allPanes()) do if p ~= self.maximized then p.blueprint = nil end end
    self:_followScreen()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    -- Children are rebuilt from the tree on every layout.
    for i = #self, 1, -1 do self[i] = nil end
    self.dividers = {}
    self.stripe_buttons = {}
    local solved = self:_solve()
    self.solved = solved
    self:_unmix()
    local area = self:area()
    self._kbd_top = self:_keyboardTop()
    if self.maximized then
        local max = area
        if solved.keyboard then -- maximised still leaves the docked keyboard its place
            solved.keyboard = DockLayout.solve(area, { keyboard = { side = "bottom", h = solved.keyboard.h } }).keyboard
            max = Geom:new{ x = area.x, y = area.y, w = area.w, h = area.h - solved.keyboard.h }
        end
        self.maximized:setRect(max)
        table.insert(self, self.maximized)
    else
        if self.root then self:_layoutNode(self.root, solved.center) end
        for _, over in ipairs{ false, true } do -- drawers last: they lie over the centre
            for _, side in ipairs(DockLayout.SIDES) do
                local d = solved.docks[side]
                if d and (d.overlay or false) == over then
                    self.docks[side].active:setRect(d.rect)
                    table.insert(self, self.docks[side].active)
                end
            end
        end
        for _, d in ipairs(solved.dividers) do
            table.insert(self.dividers, { dock = d.side, key = d.key, edge = d.edge, inner = d.inner,
                horizontal = d.along == "x", rect = Geom:new(d.rect), parent_rect = area })
        end
        self:_layoutStripes()
        local makes_room = require("apps/kos/windows").makesRoom()
        for _, p in ipairs(self.floats) do
            if not p.off then
                local f = p.filled -- opened in little space, as above the keyboard, and nobody gave it a size since: measured anew
                if f and area.h > f.h and p.float_want == f.want then p.filled, p.fit, p.fit_fresh, p._laid_key = nil, true, 1, nil end
                if not makes_room or p.fit_fresh then p.squeezed = nil p:setRect(Geom:new(Grid.rect(DockLayout.fitFloat(area, p.float_want, p.fit and 1 or self.min_size), area.w, area.h))) end
                table.insert(self, p)
            end
        end
        if makes_room then self:_settle(Geom:new(solved.center)) end
    end
    self.covers_fullscreen = self.maximized ~= nil or self.root ~= nil
    self:_passEvents()
    self.bar_widget = self:_bottomBar()
    -- For the window switcher and the taskbar.
    for _, p in ipairs(self:allPanes()) do p._minimized = nil end
    if not self.maximized then self:_markHidden() end
    local K = self.keyboardSlot() and kbdPlace()
    if K and self.shown then
        self._kbd_docked = solved.keyboard ~= nil
        K.dockInto(solved.keyboard)
    elseif self._kbd_docked then
        self:_releaseKeyboard()
    end
    self:_fitBelow()
    self:_announceArea()
    self:_tableAround()
    self:dirty("ui")
end

--- This window was put somewhere last: it keeps its place, the others make room.
function Workspace:_first(pane)
    self.turn = (self.turn or 0) + 1
    pane.turn = self.turn
end

--- Floating windows lie beside each other, never over each other (DockLayout.settle); what has no room leaves the screen until there is some.
function Workspace:_settle(room)
    local order, wants = {}, {}
    for _, p in ipairs(self.floats) do if not p.off then order[#order + 1] = p end end
    table.sort(order, function(a, b) return (a.turn or 0) > (b.turn or 0) end)
    for i, p in ipairs(order) do
        local w = p.float_want
        wants[i] = { x = w.x, y = w.y, w = w.w, h = w.h, min = p.fit and 1 or nil }
    end
    local area = self:area()
    local function line(r) return DockLayout.fitFloat(room, Grid.rect(r, area.w, area.h), 1) end
    -- before one has to leave the screen all get as narrow as three buttons (masih, 2027-01-01 17:52); pane.least: a window that needs more
    local least = Quantum.rows(3) - 3 * Size.line.thick
    for _, p in ipairs(order) do least = math.max(least, p.least or 0) end
    local function settle(list) return DockLayout.settle(room, list, Size.line.thick, self.min_size, line, least) end
    local new = order[1]
    if new and new.newcomer then -- where nobody has to move for it, nobody does
        local taken = settle{ unpack(wants, 2) }
        for i = #taken, 1, -1 do if not taken[i] then table.remove(taken, i) end end
        local spot = #taken > 0 and DockLayout.freeSpot(room, taken, line(DockLayout.fitFloat(room, wants[1], wants[1].min or self.min_size)), 0)
        if spot then
            new.float_want = spot
            wants[1] = { x = spot.x, y = spot.y, w = spot.w, h = spot.h, min = wants[1].min }
        end
        new.newcomer = nil
    end
    local places
    for _ = 1, 3 do -- in another width a window may need another height
        places = settle(wants)
        local same = true
        for i, p in ipairs(order) do
            local r, w = places[i], wants[i]
            if r then
                local full = Grid.rect(DockLayout.fitFloat(room, w, w.min or self.min_size), area.w, area.h)
                p.squeezed = (r.w < full.w or r.h < full.h) or nil
                p.settled = true
                p:setRect(Geom:new(r))
                p.settled = nil
                local now = p.float_want
                if p.fit and not p.squeezed and (now.w ~= w.w or now.h ~= w.h) then wants[i], same = { x = now.x, y = now.y, w = now.w, h = now.h, min = 1 }, false end
            end
        end
        if same then break end
    end
    for i, p in ipairs(order) do if not places[i] then removeFrom(self, p) end end
    for i, p in ipairs(order) do if p.squeezed and p.fit and places[i] then -- what it lost in width it may have in height, where that is free
        local r, want = places[i], p.float_want
        local need = want.h
        if r.w < want.w then
            p.squeezed, p.settled, p._laid_key = nil, true, nil
            p:setRect(Geom:new(r))
            need, p.float_want, p.squeezed, p.settled = p.float_want.h, want, true, nil
        end
        local top, low = room.y, room.y + room.h
        for j, o in ipairs(places) do if o and j ~= i and o.x < r.x + r.w - 0.5 and r.x < o.x + o.w - 0.5 then
            if o.y + o.h <= r.y + 0.5 then top = math.max(top, o.y + o.h) elseif o.y >= r.y + r.h - 0.5 then low = math.min(low, o.y) end
        end end
        if need > r.h then
            local y = math.max(top, r.y + r.h - need)
            places[i] = { x = r.x, y = y, w = r.w, h = math.min(low, y + need) - y }
        end
        p._laid_key = nil
        p:setRect(Geom:new(places[i]))
    end end
end

--- In the centre and floating at the same time one would lie over the other: all become what the last one is.
function Workspace:_unmix()
    if self.maximized or not self.root or not require("apps/kos/windows").makesRoom() then return end
    local floats, last = {}, nil
    for _, p in ipairs(self.floats) do if not p.off then floats[#floats + 1] = p end end
    if #floats == 0 then return end
    local tiles = self:getPanes()
    for _, list in ipairs{ tiles, floats } do for _, p in ipairs(list) do if not last or (p.turn or 0) > (last.turn or 0) then last = p end end end
    if last.place == "float" then
        for _, p in ipairs(tiles) do
            local r = p.rect or self.solved.center
            self:_release(p)
            p.float_want, p.float_from, p.fit = { x = r.x, y = r.y, w = r.w, h = r.h }, "tile", nil
            self:_attach(p, "float")
        end
    else
        for _, p in ipairs(floats) do
            self:_release(p)
            if self:_roomForTile({}) then p.float_from = nil self:_attach(p, "tile", {}) else p.place = "tile" table.insert(self.hidden, p) end
        end
    end
end

--- The endless table goes around the windows that lie before it (apps/kos/wall.lua).
function Workspace:_tableAround()
    local Wall = package.loaded["apps/kos/wall"]
    if Wall and Wall.current then Wall.current:around() end
end

function Workspace:_releaseKeyboard()
    local K = self._kbd_docked and kbdPlace()
    self._kbd_docked = nil
    if K then K.dockInto(nil) end
end

--- The keyboard opened, closed or changed its height (apps/kos/kbdplace.lua sends this).
function Workspace:onKeyboardPlacementChanged(info)
    if not (self.shown and info) then return end
    if not self.keyboardSlot() then
        UIManager:nextTick(function()
            if self.shown and self:_keyboardTop() ~= self._kbd_top then self:relayout() end
        end)
        return
    end
    local visible = info.visible and true or false
    local h = visible and info.mode == "slot" and info.rect and info.rect.h or nil
    -- The slot is exactly as tall as the keyboard; the next opening starts from its natural height again.
    local fit = h and h > 0 and self._kbd_docked and self.solved.keyboard and h < self.solved.keyboard.h
    if fit then self._kbd_h = h end
    if not visible then self._kbd_h = nil end
    if fit or visible ~= (self._kbd_docked or false) then
        UIManager:nextTick(function() if self.shown then self:relayout() end end)
    end
end

function Workspace:_markHidden()
    for _, p in ipairs(self:allPanes()) do p._minimized = not self:isVisible(p) or nil end
end

--- The next picture shows this window in a new place: it grows out of `from`, or of what was touched.
function Workspace:_moving(pane, from)
    Motion.open(function() return self.shown and self:isVisible(pane) and pane.rect or nil end, from)
end

function Workspace:show()
    if self.batch then return end
    if not self.shown then
        self.shown = true
        UIManager:show(self)
    end
    self:relayout()
end

function Workspace:onCloseWidget()
    self.shown = false
    self:_cancelDrag()
    self:_fitBelow()
    self:_announceArea()
    self:_tableAround()
    self:_releaseKeyboard()
    if self.spare then self.spare:free() self.spare = nil end
    if self._keep then -- hidden, not closed
        self._keep = nil
        -- Closing freed the widgets' bitmaps, so every window is built again when it comes back.
        for _, p in ipairs(self:allPanes()) do p.rect = nil end
        return
    end
    for _, p in ipairs(self:allPanes()) do require("apps/kos/windows").remove(p) end
    self:_forget()
end

------------------------------------------------------------------------
-- Stripes: one button per docked window
------------------------------------------------------------------------

function Workspace:_layoutStripes()
    local size = self.stripe_w
    local function buttons(side, stripe, from_end)
        for i, pane in ipairs(self.docks[side].panes) do
            local y = from_end and stripe.y + stripe.h - (#self.docks[side].panes - i + 1) * size
                or stripe.y + (i - 1) * size
            table.insert(self.stripe_buttons, { side = side, pane = pane,
                rect = Geom:new{ x = stripe.x, y = y, w = size, h = size } })
        end
    end
    local s = self.solved.stripes
    if s.left then
        buttons("left", s.left)
        buttons("bottom", s.left, true) -- as in IntelliJ: the bottom docks' buttons sit low on the left
    end
    if s.right then buttons("right", s.right) end
end

-- The app's icon, or the first letters of its title.
function Workspace:_stripeIcon(pane)
    if pane._stripe_icon then return pane._stripe_icon end
    local size = math.floor(self.stripe_w * 0.55)
    local args = pane.kos_app and pane.kos_app.icon_args
    if type(args) == "table" and (args.icon or args.file) then
        local ok, widget = pcall(function()
            local o = { width = size, height = size, alpha = true }
            for k, v in pairs(args) do o[k] = v end
            local icon = require("ui/widget/iconwidget"):new(o)
            icon:getSize()
            return icon
        end)
        if ok then pane._stripe_icon = widget return widget end
    end
    local title = pane.title ~= "" and pane.title or "?"
    pane._stripe_icon = require("ui/widget/textwidget"):new{
        text = title, max_width = math.floor(self.stripe_w * 0.8), bold = true,
        face = require("ui/font"):getFace("xx_smallinfofont"),
    }
    return pane._stripe_icon
end

function Workspace:_paintStripes(bb, x, y)
    local Flat = require("apps/kos/flatstyle")
    for side, s in pairs(self.solved.stripes) do
        bb:paintRect(x + s.x, y + s.y, s.w, s.h, Flat.surface_back)
        bb:paintRect(x + (side == "left" and s.x + s.w - Size.line.medium or s.x), y + s.y, Size.line.medium, s.h, Flat.line_back)
    end
    for _, b in ipairs(self.stripe_buttons) do
        local r, dock = b.rect, self.docks[b.side]
        if dock.open and dock.active == b.pane then
            local pad = Quantum.scale(4)
            bb:paintRoundedRect(x + r.x + pad, y + r.y + pad, r.w - 2 * pad, r.h - 2 * pad, Flat.line_back, Size.radius.default)
        end
        local icon = self:_stripeIcon(b.pane)
        local sz = icon:getSize()
        icon:paintTo(bb, x + r.x + math.floor((r.w - sz.w) / 2), y + r.y + math.floor((r.h - sz.h) / 2))
    end
end

function Workspace:_stripeAt(pos)
    if not pos then return end
    local over = self:_paneAt(pos)
    if over and over.place == "float" then return end -- a floating window lies on the stripe
    for _, b in ipairs(self.stripe_buttons) do
        if b.rect:contains(pos) then return b end
    end
end

function Workspace:_handleStripeGesture(ges)
    if self.maximized then return false end
    local b = self:_stripeAt(ges.pos)
    if not b then
        -- the empty part of a stripe swallows taps, so they don't reach what is behind
        for _, s in pairs(self.solved and self.solved.stripes or {}) do
            if ges.ges == "tap" and Geom:new(s):contains(ges.pos) then return true end
        end
        return false
    end
    if ges.ges == "tap" then
        local dock = self.docks[b.side]
        if dock.open and dock.active == b.pane then self:hidePane(b.pane) else self:showPane(b.pane) end
        return true
    elseif ges.ges == "hold" then
        self:showPaneMenu(b.pane)
        return true
    end
    return false
end

function Workspace:onScreenResize()
    -- sized slots follow the screen: side by side when it is wide enough, stacked when tall
    local ok, AssistSlot = pcall(require, "apps/kos/assistslot")
    if ok then AssistSlot.followOrientation(self.root, Screen:getWidth(), Screen:getHeight()) end
    self:relayout()
end

function Workspace:onClose()
    -- Back key: close the focused window; a docked one goes back to its stripe, as in IntelliJ.
    if self.maximized and self.maximized.blueprint then
        self:toggleBlueprint(self.maximized)
    elseif self.focused and self.docks[self.focused.place] then
        self:hidePane(self.focused)
    elseif self.focused then
        self.focused:close()
    elseif self:_hasContent() then
        self:hideWorkspace()
    else
        UIManager:close(self)
    end
    return true
end

-- The rectangle a drop would fill, for the preview.
local function dropRect(r, zone)
    if zone == "left" then return r.x, r.y, math.floor(r.w / 2), r.h end
    if zone == "right" then return r.x + math.floor(r.w / 2), r.y, r.w - math.floor(r.w / 2), r.h end
    if zone == "top" then return r.x, r.y, r.w, math.floor(r.h / 2) end
    if zone == "bottom" then return r.x, r.y + math.floor(r.h / 2), r.w, r.h - math.floor(r.h / 2) end
    return r.x, r.y, r.w, r.h
end

function Workspace:paintTo(bb, x, y)
    if self.covers_fullscreen then
        local used = self:area().h -- below it is the keyboard, which lies on the page itself
        bb:paintRect(x, y, self.dimen.w, used, Blitbuffer.COLOR_GRAY_E)
        bb:paintRect(x, y + used, self.dimen.w, self.dimen.h - used, Blitbuffer.COLOR_WHITE)
    end
    if not self.maximized then
        for _, d in ipairs(self.dividers) do
            if d.dock then bb:paintRect(x + d.rect.x, y + d.rect.y, d.rect.w, d.rect.h, Blitbuffer.COLOR_GRAY_E) end
            self:_paintDivider(bb, x, y, d)
        end
        self:_paintStripes(bb, x, y)
    end
    local lifted = self.move and self.move.lifted -- the drag shape shows this window
    for _, pane in ipairs(self) do
        if pane ~= lifted then
            pane:paintTo(bb, x + pane.rect.x, y + pane.rect.y)
            if pane.place == "float" and pane ~= self.maximized then self:_paintGrip(bb, x, y, pane.rect, pane.bar_low) end
        elseif self.move.gave then -- its place when the finger lifts now
            for _, e in ipairs(DragShape.edges(pane.rect, Size.line.thick)) do bb:paintRect(x + e.x, y + e.y, e.w, e.h, Blitbuffer.COLOR_DARK_GRAY) end
        end
    end
    if self.bar_widget then
        self.bar_widget:paintTo(bb, x, y + self.dimen.h - self.bar_widget:getSize().h)
    end
end

-- Three short strokes in the right corner away from the title bar: the window can be resized there.
function Workspace:_paintGrip(bb, x, y, r, low)
    local step, t = Quantum.scale(4), Size.line.medium
    local bx, by = x + r.x + r.w - Size.border.thick * 2 - step, y + r.y + r.h - Size.border.thick * 2 - step
    -- not over what stands there already: the corner can be dragged without them too
    local function at(px, py) return px >= 0 and py >= 0 and px < bb:getWidth() and py < bb:getHeight() and bb:getPixel(px, py):getColorRGB32() end
    local ground = at(bx + 1, low and 2 * (y + r.y) + r.h - by or by)
    for dy = 0, 3 * step + t do for dx = 0, 3 * step do
        local c = at(bx - dx, low and 2 * (y + r.y) + r.h - by + dy or by - dy)
        if c and ground and (c.r ~= ground.r or c.g ~= ground.g or c.b ~= ground.b) then return end
    end end
    for i = 1, 3 do
        for k = 0, i * step do
            local py = by - i * step + k
            if low then py = 2 * (y + r.y) + r.h - py end
            bb:paintRect(bx - k, py, t, t, Blitbuffer.COLOR_DARK_GRAY)
        end
    end
end

--- The rectangle a window dropped on a screen edge would get.
function Workspace:_edgePreview(edge)
    local area = self:area()
    if edge == "top" then return area end
    local open = { left = self.docks.left.open, right = self.docks.right.open, bottom = self.docks.bottom.open }
    open[edge] = true
    local solved = DockLayout.solve(area, { stripe = self.stripe_w, divider = self.divider_w, min = self.min_size,
        sizes = dockSizes(area), open = open, stripes = { left = edge ~= "right", right = edge == "right" } })
    return solved.docks[edge].rect
end

function Workspace:_paintDivider(bb, x, y, d)
    -- A small grip in the middle of the gap, so it's clear it can be dragged.
    local r = d.rect
    local grip_long, grip_short = Quantum.scale(36), Quantum.scale(4)
    if d.horizontal then
        bb:paintRect(x + r.x + math.floor((r.w - grip_short) / 2), y + r.y + math.floor((r.h - grip_long) / 2),
            grip_short, grip_long, Blitbuffer.COLOR_DARK_GRAY)
    else
        bb:paintRect(x + r.x + math.floor((r.w - grip_long) / 2), y + r.y + math.floor((r.h - grip_short) / 2),
            grip_long, grip_short, Blitbuffer.COLOR_DARK_GRAY)
    end
end

------------------------------------------------------------------------
-- Rearranging windows
------------------------------------------------------------------------

--- Moves `pane` next to `target`. side: "left" | "right" | "top" | "bottom" | "swap".
-- `released`: the pane comes from a dock or floated, so it is in no tree yet.
function Workspace:movePane(pane, target, side, released)
    if pane == target or not self.root then return end
    if side == "swap" and released then
        local r = target.rect
        side = r.w >= r.h and "right" or "bottom" -- nothing to swap with: share the space
    end
    if side == "swap" then
        local a = leafOf(self.root, pane)
        local b = leafOf(self.root, target)
        if a and b then a.pane, b.pane = b.pane, a.pane end
        self:relayout()
        return
    end
    local leaf = released and { pane = pane } or self:_detach(pane)
    if not leaf then return end
    if self.maximized then self.maximized = nil end
    local dir = (side == "left" or side == "right") and "row" or "column"
    local before = side == "left" or side == "top"
    if not self.root then
        self.root = leaf
    else
        local t_leaf, parent, index = leafOf(self.root, target)
        if not t_leaf then
            -- Shouldn't happen; put it back at the top level.
            self.root = { dir = dir, children = { self.root, leaf }, sizes = { 0.5, 0.5 } }
        elseif parent and parent.dir == dir then
            -- Sibling in the same row/column: take an equal share from everyone,
            -- so no single window gets squeezed.
            local n = #parent.children + 1
            for k = 1, #parent.sizes do parent.sizes[k] = parent.sizes[k] * (n - 1) / n end
            local at = before and index or index + 1
            table.insert(parent.children, at, leaf)
            table.insert(parent.sizes, at, 1 / n)
        else
            local children = before and { leaf, t_leaf } or { t_leaf, leaf }
            local split = { dir = dir, children = children, sizes = { 0.5, 0.5 } }
            if parent then
                parent.children[index] = split
            else
                self.root = split
            end
        end
    end
    self.focused = pane
    self:relayout()
end

--- Lays every window out as an even grid, using the screen's shape.
function Workspace:tidy()
    local panes = self:getPanes()
    local n = #panes
    if n == 0 then return end
    local cols, rows = DockLayout.grid(n, self.dimen.w, self.dimen.h)
    local root = { dir = "row", children = {}, sizes = {} }
    local i = 1
    for c = 1, cols do
        -- Spread the remainder over the first columns.
        local in_col = math.floor(n / cols) + ((c <= n % cols) and 1 or 0)
        if n % cols == 0 then in_col = rows end
        local col = { dir = "column", children = {}, sizes = {} }
        for _ = 1, in_col do
            if panes[i] then
                table.insert(col.children, { pane = panes[i] })
                i = i + 1
            end
        end
        for k = 1, #col.children do col.sizes[k] = 1 / #col.children end
        if #col.children == 1 then
            table.insert(root.children, col.children[1])
        elseif #col.children > 1 then
            table.insert(root.children, col)
        end
    end
    for k = 1, #root.children do root.sizes[k] = 1 / #root.children end
    self.root = #root.children == 1 and root.children[1] or root
    self.maximized = nil
    self:relayout()
end

-- The topmost window under a point (`except`: not this one, e.g. the drawer being dragged).
function Workspace:_paneAt(pos, except)
    for i = #self, 1, -1 do
        local pane = self[i]
        if pane ~= except and pane.dimen and pane.dimen:contains(pos) then return pane end
    end
end

--- Edge gestures work on each pane's own edges (apps/kos/gestureset.lua via gestureforward).
function Workspace:gestureSurface(pos)
    local pane = pos and self:_paneAt(pos)
    if not pane then return nil end
    return pane.dimen, pane.kos_app and pane.kos_app.id or pane.title or "pane"
end

-- Which part of `target` a point is over: an edge, or the middle (swap).
function Workspace:_dropZone(target, pos)
    local r = target.dimen
    local fx = (pos.x - r.x) / r.w
    local fy = (pos.y - r.y) / r.h
    if fx > 0.3 and fx < 0.7 and fy > 0.3 and fy < 0.7 then return "swap" end
    -- Nearest edge.
    local d = { left = fx, right = 1 - fx, top = fy, bottom = 1 - fy }
    local side, best = "left", 2
    for k, v in pairs(d) do
        if v < best then side, best = k, v end
    end
    return side
end


function Workspace:_titleBarAt(pos)
    if not pos then return end
    local pane = self:_paneAt(pos)
    local tb_h = pane and pane.title_bar and pane.title_bar:getHeight() or 0
    if not pane then return end
    if pane.bar_low then
        if pos.y >= pane.dimen.y + pane.dimen.h - tb_h - Size.border.thick * 2 then return pane end
    elseif pos.y <= pane.dimen.y + tb_h + Size.border.thick * 2 then
        return pane
    end
end

--- Can the finger at `pos` drag something here: a bar, a stripe button, a divider or the edge of a floating window?
function Workspace:isGrip(pos)
    if self:_dragSource(pos) or self:_dividerAt(pos) then return true end
    if self.maximized then return false end
    for i = #self, 1, -1 do
        local p = self[i]
        if p.place == "float" and DockLayout.gripAt(p.rect, pos, Quantum.scale(12), Quantum.scale(28), p.bar_low) then
            return true
        end
        if p.dimen:contains(pos) then return false end
    end
    return false
end

-- What a finger that went down at `pos` drags: a title bar or a stripe button.
function Workspace:_dragSource(pos)
    if not pos then return end
    local b = not self.maximized and self:_stripeAt(pos)
    return b and b.pane or self:_titleBarAt(pos)
end

--- Starts moving a window with the finger at `pos` (also called when a full-screen window is pulled off).
function Workspace:beginMove(pane, pos)
    local d = pane.dimen or pane.rect
    self.move = { pane = pane, dx = pos.x - d.x, dy = pos.y - d.y, w = d.w, h = d.h, turn = pane.turn }
    -- A bar at the bottom of the screen is taken hold of right where windows are dropped to dock at the bottom:
    -- that counts only once the finger has been somewhere else.
    local edge = pane.bar_low and self:_edgeAt(pane, pos)
    if edge == "bottom" and pane.place ~= "bottom" then self.move.from_edge = edge end
end

function Workspace:_edgeAt(pane, pos)
    return DockLayout.edgeAt(self:area(), pos, Quantum.scale(24), pane.bar_low)
end

-- Follows the finger: which edge or window would take the drop. Nothing is laid out or painted here:
-- what the finger drags is the shape (_showDrag).
function Workspace:_updateMove(pos)
    local m = self.move
    m.pos = pos
    m.edge = self:_edgeAt(m.pane, pos)
    if m.from_edge then
        if m.edge == m.from_edge then m.edge = nil else m.from_edge = nil end
    end
    m.target, m.zone = nil, nil
    if m.pane.place == "float" and self.maximized ~= m.pane then
        m.pane.float_want = { x = pos.x - m.dx, y = pos.y - m.dy, w = m.pane.float_want.w, h = m.pane.float_want.h }
    elseif not m.edge then
        local docked = self.solved.docks[m.pane.place]
        local target = self:_paneAt(pos, docked and docked.overlay and m.pane or nil)
        if target and target ~= m.pane and target.place ~= "float" then
            m.target = target
            m.zone = target.place == "tile" and self:_dropZone(target, pos) or "swap"
        end
    end
end

--- While a window is carried the others, and the table with its icons, move aside at once, as on Android's home screen: one sees where it fits best
-- before letting go (masih, 2027-01-01 18:16). Only when it came to another cell of the grid, and never faster than it can be laid out.
function Workspace:_makeWay()
    local m = self.move
    if not m.lifted or m.edge or not require("apps/kos/windows").makesRoom() then return end
    local want = m.pane.float_want
    local cell = Grid.near(want.x) .. " " .. Grid.near(want.y)
    if cell == m.cell then return end
    m.cell = cell
    if m.waits then return end
    m.waits = true
    UIManager:scheduleIn(math.max(0.05, m.took or 0), function()
        if self.move ~= m or not self.shown then return end
        m.waits = nil
        if m.edge then m.cell = nil return end
        local time = require("ui/time")
        local t = time.now()
        m.gave = true
        self:_first(m.pane)
        self:relayout()
        m.took = time.to_s(time.now() - t)
    end)
end

-- Where a window that leaves its dock or the whole screen would float.
function Workspace:_floatUnder(pane, pos)
    local want = pane.float_want or DockLayout.cascade(self:area(), 0, 1)
    -- the finger stays on the bar
    local dy = pane.bar_low and want.h - (pane.dimen.h - self.move.dy) or self.move.dy
    return { x = pos.x - math.floor(want.w / 2), y = pos.y - dy, w = want.w, h = want.h }
end

--- What the drag shape has to be now: the place that would take the window, else the window under the finger.
-- Returns its rectangle and style (apps/kos/dragshape.lua).
function Workspace:dragPlace()
    if self.sizing then return self.sizing.outline, "outline" end
    if self.drag then
        local d, p = self.drag.divider, self.drag.pos - math.floor(self.divider_w / 2)
        if d.horizontal then return { x = p, y = d.rect.y, w = d.rect.w, h = d.rect.h }, "bar" end
        return { x = d.rect.x, y = p, w = d.rect.w, h = d.rect.h }, "bar"
    end
    local m = self.move
    if not (m and m.pos) then return end
    if m.edge then return self:_edgePreview(m.edge), "place" end
    if m.target and m.target.dimen then
        local x, y, w, h = dropRect(m.target.dimen, m.zone)
        return { x = x, y = y, w = w, h = h }, "place"
    end
    local pane = m.pane
    if self.maximized == pane or self.docks[pane.place] then return self:_floatUnder(pane, m.pos), "outline" end
    local r = pane.place == "float" and m or pane.dimen
    return { x = m.pos.x - m.dx, y = m.pos.y - m.dy, w = r.w, h = r.h }, pane.place == "float" and "window" or "outline"
end

-- Moves the shape. The only repaint of a drag is the one that leaves the lifted window out.
function Workspace:_showDrag()
    if not DragShape.active() or not self.shape_on then
        self.shape_on = true
        local pane = self.move and self.move.pane
        DragShape.grab(pane and pane.place == "float" and self.maximized ~= pane and pane.rect or nil)
    end
    DragShape.to(self:dragPlace())
    local m = self.move
    if m and not m.lifted and m.pane.place == "float" and self.maximized ~= m.pane and DragShape.ready() then
        m.lifted = m.pane
        self:dirty("fast", m.pane.rect:copy())
    end
    if m then self:_makeWay() end
end

function Workspace:_endShape()
    self.shape_on = nil
    DragShape.finish()
end

--- The finger lifted at `pos`: put the window where the shape showed it.
function Workspace:_drop(pos)
    local m = self.move
    local before = m.before -- a float dropped on an edge remembers where it floated
    self:_updateMove(pos)
    local pane = m.pane
    local under = (self.maximized == pane or self.docks[pane.place]) and self:_floatUnder(pane, pos)
    self.move = nil
    self:_endShape()
    if m.edge == "top" then
        if before then pane.float_want = before end
        self.maximized, self.focused = pane, pane
        self:relayout()
    elseif m.edge then
        if before then pane.float_want = before end
        self:placePane(pane, m.edge)
    elseif m.target then
        if m.target.place ~= "tile" then
            self:placePane(pane, m.target.place)
        elseif pane.place == "tile" and self.maximized ~= pane then
            self:movePane(pane, m.target, m.zone)
        else
            self:_release(pane)
            pane.place = "tile"
            self:movePane(pane, m.target, m.zone, true)
            self:_remember(pane)
        end
    elseif pane.place == "float" and self.maximized ~= pane then
        pane.float_want = DockLayout.fitFloat(self:area(), pane.float_want, pane.fit and 1 or self.min_size)
        self:_first(pane)
        self:_remember(pane)
        self:relayout()
    elseif self.maximized == pane or self.docks[pane.place] then
        -- pulled out of a dock or off the whole screen, onto nothing: it floats under the finger
        self:placePane(pane, "float", { want = under })
    else
        self:dirty("ui")
    end
end

function Workspace:_handleMoveGesture(ges)
    local kind = ges.ges
    if kind == "pan" then
        if not self.move then
            local src = self:_dragSource(ges.start_pos)
            if not src then return false end
            self:beginMove(src, ges.start_pos)
            self.move.before = src.float_want
            if src.place == "float" and self.floats[#self.floats] ~= src then
                removeFrom(self.floats, src)
                table.insert(self.floats, src)
                self.focused = src
                self:relayout()
            end
        end
        self:_updateMove(ges.pos)
        self:_showDrag()
        return true
    elseif kind == "pan_release" then
        if not self.move then return false end
        self:_drop(ges.pos)
        return true
    elseif kind == "swipe" then
        -- A quick drag of a title bar.
        local src = self:_dragSource(ges.pos)
        if not src or not ges.end_pos then self.move = nil return false end
        self:beginMove(src, ges.pos)
        self.move.before = src.float_want
        self:_drop(ges.end_pos)
        return true
    end
    return false
end

------------------------------------------------------------------------
-- Resizing floating windows
------------------------------------------------------------------------

function Workspace:_handleResizeGesture(ges)
    local kind = ges.ges
    if kind ~= "pan" and kind ~= "pan_release" and kind ~= "swipe" then return false end
    local start = kind == "swipe" and ges.pos or ges.start_pos
    if not self.sizing then
        if kind == "pan_release" or not start or self.maximized then return false end
        local edge, corner = Quantum.scale(12), Quantum.scale(28)
        for i = #self, 1, -1 do
            local p = self[i]
            local grip = p.place == "float" and DockLayout.gripAt(p.rect, start, edge, corner, p.bar_low)
            if grip then self.sizing = { pane = p, grip = grip, from = p.rect, start = start } break end
            if p.dimen:contains(start) then return false end -- another window lies on top
        end
        if not self.sizing then return false end
    end
    local z = self.sizing
    local pos = kind == "swipe" and ges.end_pos or ges.pos
    if not pos then self.sizing = nil return false end
    z.outline = DockLayout.resize(z.from, z.grip, pos.x - z.start.x, pos.y - z.start.y, self.min_size)
    if kind == "pan" then
        self:_showDrag()
        return true
    end
    self.sizing = nil
    self:_endShape()
    local area = self:area()
    z.pane.float_want = Grid.rect(DockLayout.fitFloat(area, z.outline, self.min_size), area.w, area.h, true)
    z.pane.fit = nil -- a size of one's own
    self.focused = z.pane
    self:_first(z.pane)
    self:relayout()
    self:_remember(z.pane)
    return true
end

------------------------------------------------------------------------
-- Dividers: drag, tap, long-press
------------------------------------------------------------------------

function Workspace:_dividerAt(pos)
    if not pos or self.maximized then return end
    local over = self:_paneAt(pos)
    if over and (over.place == "float" or (over.place ~= "tile" and self.solved.docks[over.place].overlay)) then return end
    local half = math.floor(self.touch_w / 2)
    for _, d in ipairs(self.dividers) do
        local r = d.rect
        local zone = d.horizontal
            and Geom:new{ x = r.x + math.floor(r.w / 2) - half, y = r.y, w = self.touch_w, h = r.h }
            or Geom:new{ x = r.x, y = r.y + math.floor(r.h / 2) - half, w = r.w, h = self.touch_w }
        if zone:contains(pos) then return d end
    end
end

-- Moves divider `d` so that its centre is at screen coordinate `p`.
function Workspace:_moveDivider(d, p)
    if d.dock then
        local sizes = savedSizes()
        sizes[d.key] = DockLayout.sizeAt(d.edge, d.inner, p)
        G_reader_settings:saveSetting("kos_dock_sizes", sizes)
        return
    end
    local node, i = d.node, d.index
    local start = d.horizontal and d.parent_rect.x or d.parent_rect.y
    -- Space before child i (children 1..i-1 plus their dividers).
    local before = 0
    for k = 1, i - 1 do before = before + node.sizes[k] end
    local first_px = start + math.floor(before * d.total + 0.5) + (i - 1) * self.divider_w
    local pair = node.sizes[i] + node.sizes[i + 1]
    local pair_px = pair * d.total
    local len_i = p - math.floor(self.divider_w / 2) - first_px
    len_i = math.max(self.min_size, math.min(pair_px - self.min_size, len_i))
    if pair_px < 2 * self.min_size then return end -- too small to resize
    node.sizes[i] = pair * len_i / pair_px
    node.sizes[i + 1] = pair - node.sizes[i]
end

function Workspace:_cyclePreset(d)
    if d.dock then return end -- a tap beside a dock is no resize
    local node, i = d.node, d.index
    local pair = node.sizes[i] + node.sizes[i + 1]
    local current = node.sizes[i] / pair
    local next_ratio = PRESETS[1]
    for _, r in ipairs(PRESETS) do
        if r > current + 0.02 then
            next_ratio = r
            break
        end
    end
    node.sizes[i] = pair * next_ratio
    node.sizes[i + 1] = pair - node.sizes[i]
    self:relayout()
end

function Workspace:showDividerMenu(d)
    local node = d.node
    local dialog
    local function act(fn)
        return function()
            UIManager:close(dialog)
            fn()
            self:relayout()
        end
    end
    dialog = ButtonDialog:new{
        title = _("Windows"),
        buttons = {
            {
                { text = "1/3 · 2/3", callback = act(function() node.sizes[d.index], node.sizes[d.index + 1] = (node.sizes[d.index] + node.sizes[d.index + 1]) / 3, (node.sizes[d.index] + node.sizes[d.index + 1]) * 2 / 3 end) },
                { text = "1/2 · 1/2", callback = act(function() local s = (node.sizes[d.index] + node.sizes[d.index + 1]) / 2; node.sizes[d.index], node.sizes[d.index + 1] = s, s end) },
                { text = "2/3 · 1/3", callback = act(function() node.sizes[d.index], node.sizes[d.index + 1] = (node.sizes[d.index] + node.sizes[d.index + 1]) * 2 / 3, (node.sizes[d.index] + node.sizes[d.index + 1]) / 3 end) },
            },
            {
                { text = _("Tidy all"), callback = function()
                    UIManager:close(dialog)
                    self:tidy()
                end },
                { text = _("All equal"), callback = act(function()
                    for k = 1, #node.sizes do node.sizes[k] = 1 / #node.sizes end
                end) },
                { text = _("Swap"), callback = act(function()
                    local i = d.index
                    node.children[i], node.children[i + 1] = node.children[i + 1], node.children[i]
                    node.sizes[i], node.sizes[i + 1] = node.sizes[i + 1], node.sizes[i]
                end) },
                { text = node.dir == "row" and _("Stack") or _("Side by side"), callback = act(function()
                    node.dir = node.dir == "row" and "column" or "row"
                end) },
            },
        },
    }
    UIManager:show(dialog)
end

-- Your Gestures keep working in split view too (apps/kos/gestureforward.lua).
function Workspace:handleEvent(event)
    return require("apps/kos/gestureforward").handle(self, event, Workspace._handleEvent)
end

function Workspace:_handleEvent(event)
    if event.handler == "onGesture" then
        local ges = event.args and event.args[1]
        if ges and ges.pos then return self:_routeGesture(ges, event) end
    elseif event.handler == "onKeyPress" or event.handler == "onKeyRepeat" then
        -- Keys go to the focused window, then to the workspace itself (Back).
        if self.focused and self:isVisible(self.focused) and self.focused:handleEvent(event) then return true end
        return self[event.handler] and self[event.handler](self, unpack(event.args, 1, event.args.n)) or false
    end
    return InputContainer.handleEvent(self, event)
end

function Workspace:_dragging()
    return self.move or self.drag or self.sizing
end

--- Drops an unfinished drag: windows stay as they are, and its marks leave the screen.
function Workspace:_cancelDrag()
    if not self:_dragging() then return end
    local pane = self.move and self.move.pane
    local m = self.move
    if pane and pane.place == "float" and pane.rect then pane.float_want = m.before or pane.rect:copy() end
    self.move, self.drag, self.sizing, self._drag_from = nil, nil, nil, nil
    self:_endShape()
    if m and m.gave then pane.turn = m.turn self:relayout() end -- the others go back
    if self.shown then self:dirty("ui") end
end

--- Three fingers on a window (apps/kos/threefinger.lua): resizes and moves it. A docked window's dock is resized.
function Workspace:threeFinger(phase, x, y, scale)
    if phase == "start" then
        self:_cancelDrag()
        local pane = self:_paneAt(Geom:new{ x = x, y = y, w = 0, h = 0 })
        if not pane then return false end
        self.sizing = { pane = pane, from = pane.rect:copy(), x = x, y = y, three = true }
        self:_focus(pane)
        return true
    end
    local z = self.sizing
    if not (z and z.three) then return false end
    local docked = self.docks[z.pane.place] and self.maximized ~= z.pane
    z.outline = DockLayout.fitFloat(self:area(),
        DockLayout.scale(z.from, scale, docked and 0 or x - z.x, docked and 0 or y - z.y, self.min_size), self.min_size)
    if phase == "move" then self:_showDrag() return true end
    self.sizing = nil
    self:_endShape()
    local moved = math.abs(x - z.x) + math.abs(y - z.y) > Quantum.scale(40)
    if docked then
        for _, d in ipairs(self.dividers) do
            if d.dock == z.pane.place then
                local now = d.horizontal and z.from.w / d.inner.w or z.from.h / d.inner.h
                local sizes = savedSizes()
                sizes[d.key] = math.max(0.1, math.min(0.8, now * scale))
                G_reader_settings:saveSetting("kos_dock_sizes", sizes)
            end
        end
        self:relayout()
    elseif z.pane.place == "float" and self.maximized ~= z.pane then
        z.pane.float_want, z.pane.fit = Grid.rect(z.outline, self:area().w, self:area().h, true), nil
        self:_first(z.pane)
        self:relayout()
        self:_remember(z.pane)
    elseif scale < 0.92 or moved then -- a window that filled its place becomes a floating one
        self:placePane(z.pane, "float", { want = z.outline })
    else
        self:dirty("ui")
    end
    return true
end

--- A touch belongs to the topmost window under it, never to one behind it.
function Workspace:_routeGesture(ges, event)
    -- A finger that rested on a bar before it moved drags the window as well.
    if ges.ges == "hold_pan" and (self:_dragging() or self:_dragSource(ges.start_pos)) then
        ges = setmetatable({ ges = "pan" }, { __index = ges })
    elseif self:_dragging() and (ges.ges == "hold_release" or ges.ges == "hold_pan_release") then
        ges = setmetatable({ ges = "pan_release" }, { __index = ges })
    end
    -- A drag ends with its own finger. When the lift got lost (a second finger, a dialog on top), another gesture or
    -- another finger must not go on with it.
    local from = ges.ges == "pan" and ges.start_pos and ges.start_pos.x .. "," .. ges.start_pos.y
    if self:_dragging() and (ges.ges ~= "pan" and ges.ges ~= "pan_release" or (from and self._drag_from and from ~= self._drag_from)) then
        self:_cancelDrag()
    end
    if ges.ges == "pan" then self._drag_from = from end
    if self:_dragging() then
        -- Only the drag that is going on: its start may by now lie on another window's edge.
        if self.sizing then return self:_handleResizeGesture(ges) end
        if self.drag then return self:_handleDividerGesture(ges) end
        return self:_handleMoveGesture(ges)
    end
    local at = ges.ges == "pan" and ges.start_pos or ges.pos
    if self.bar_widget and at.y >= self.dimen.h - self.bar_widget:getSize().h then
        return self.bar_widget:handleEvent(event)
    end
    if self:_handleResizeGesture(ges) or self:_handleDividerGesture(ges)
            or self:_handleStripeGesture(ges) or self:_handleMoveGesture(ges) then
        return true
    end
    local pane = self:_paneAt(at)
    -- A tap beside an open drawer puts the drawer away.
    if ges.ges == "tap" and not self.maximized and not (pane and pane.place ~= "tile") then
        local closed = false
        for side, d in pairs(self.solved.docks) do
            if d.overlay and self.docks[side].open then self.docks[side].open = false closed = true end
        end
        if closed then
            self:_focusNext()
            self:relayout()
            return true
        end
    end
    if pane then
        -- Touching a window focuses it (the touch still reaches the window).
        if ges.ges == "tap" and self.focused ~= pane then self:_focus(pane) end
        if pane.bar_low and self:_titleBarAt(at) == pane and pane.title_bar:handleEvent(event) then return true end
        return pane:handleEvent(event)
    end
    -- An empty centre: the touch goes to what shows through.
    if not self.covers_fullscreen then return self:_passBelow(event) end
    return false
end

-- Actions sent to the front window (turn the page, show the contents…) go on to a book in the focused window.
function Workspace:_passEvents()
    local guest = self.focused and self.focused.guest
    self.active_widgets = guest and guest.name == "ReaderUI" and { guest } or nil
end

function Workspace:_focus(pane)
    self.focused = pane
    self:_passEvents()
    if pane.place == "float" and self.floats[#self.floats] ~= pane then
        removeFrom(self.floats, pane)
        table.insert(self.floats, pane)
        -- same rectangles, new order: nothing is built again
        removeFrom(self, pane)
        table.insert(self, pane)
    end
    self:dirty("ui")
end

function Workspace:_passBelow(event)
    local stack = UIManager._window_stack
    local seen
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if seen and not w.toast and not w._hosted then return w:handleEvent(event) end
        if w == self then seen = true end
    end
    return false
end

function Workspace:_handleDividerGesture(ges)
    local kind = ges.ges
    if kind == "pan" then
        local d = self.drag and self.drag.divider or self:_dividerAt(ges.start_pos)
        if not d then return false end
        local p = d.horizontal and ges.pos.x or ges.pos.y
        self.drag = { divider = d, pos = p }
        self:_showDrag()
        return true
    elseif kind == "pan_release" then
        if not self.drag then return false end
        local d = self.drag.divider
        self.drag = nil
        self:_endShape()
        self:_moveDivider(d, d.horizontal and ges.pos.x or ges.pos.y)
        self:relayout()
        return true
    elseif kind == "swipe" then
        -- A quick drag is reported as a swipe: start and end points are all we need.
        local d = self:_dividerAt(ges.pos)
        if not d or not ges.end_pos then return false end
        self:_moveDivider(d, d.horizontal and ges.end_pos.x or ges.end_pos.y)
        self:relayout()
        return true
    elseif kind == "tap" then
        local d = self:_dividerAt(ges.pos)
        if not d then return false end
        self:_cyclePreset(d)
        return true
    elseif kind == "hold" then
        local d = self:_dividerAt(ges.pos)
        if not d or d.dock then return false end
        self:showDividerMenu(d)
        return true
    end
    return false
end

------------------------------------------------------------------------
-- All windows at once, and desktops
------------------------------------------------------------------------

--- Does something to many windows and lays them out once.
function Workspace:inBatch(fn)
    self.batch = true
    local ok, err = pcall(fn)
    self.batch = nil
    if not ok then logger.err("Workspace:", err) end
    self:show()
end

--- Every window into one screen, side by side. Those that would get too small stay in the window list, hidden.
function Workspace:gather()
    self.maximized = nil
    local area, g, m = self:area(), self.divider_w, self.min_size
    local room = math.max(1, math.floor((area.w + g) / (m + g)) * math.floor((area.h + g) / (m + g)))
    local all = self:allPanes()
    if self.focused and removeFrom(all, self.focused) then table.insert(all, 1, self.focused) end
    for i, p in ipairs(all) do
        self:_release(p)
        p.place, p.off = "tile", nil
        if i <= room then self:_attachTile(p, {}) else table.insert(self.hidden, p) end
    end
    self:tidy()
end

--- Every window on its own: floating, side by side while there is room.
function Workspace:spread()
    self.maximized = nil
    local all = self:allPanes()
    local places = DockLayout.spread(self:area(), #all, self.divider_w, self.min_size * 1.3, Quantum.scale(36),
        require("apps/kos/windows").barAtBottom())
    for i, p in ipairs(all) do
        self:_release(p)
        p.float_want, p.fit = Grid.rect(places[i], self:area().w, self:area().h, true), nil
        self:_attach(p, "float")
    end
end

--- Hands a window to another desktop's workspace. Its app goes on with the same window.
function Workspace:handOver(pane, other)
    if self.maximized == pane then self.maximized = nil end
    if not self:_release(pane) then return end
    if self.focused == pane then self:_focusNext() end
    require("apps/kos/windows").closeKeyboardOf(pane)
    pane.workspace, pane.desk, pane.rect = other, other.desk, nil
    other:_attach(pane, pane.place, {})
    other.focused = pane
    if other.shown then other:relayout() else other:_markHidden() end
    if #self:allPanes() == 0 then
        if self.shown then UIManager:close(self, "ui") end
        self:_forget()
    elseif self.shown then
        self:_showOrHide()
    end
end

------------------------------------------------------------------------
-- Pane menu
------------------------------------------------------------------------

function Workspace:showPaneMenu(pane)
    local dialog
    local function act(fn)
        return function()
            UIManager:close(dialog)
            fn()
        end
    end
    local function openNext(dir)
        -- Pick an app on the home screen; it opens next to this pane.
        UIManager:broadcastEvent(Event:new("ShowAppLauncher", { split = { next_to = pane, dir = dir } }))
    end
    local function placeButton(text, place)
        local here = pane.place == place and self.maximized ~= pane
        return { text = here and "✓ " .. text or text, enabled = not here,
            callback = act(function() self:placePane(pane, place) end) }
    end
    dialog = ButtonDialog:new{
        title = pane.title,
        buttons = {
            { placeButton(_("Dock left"), "left"), placeButton(_("Dock bottom"), "bottom"), placeButton(_("Dock right"), "right") },
            { placeButton(_("Float"), "float"), placeButton(_("In the centre"), "tile") },
            {
                { text = self.maximized == pane and _("Restore") or _("Maximize"),
                  callback = act(function() self:show() self:toggleMaximize(pane) end) },
                { text = _("Full screen with zoom"), callback = act(function() self:toggleBlueprint(pane) end) },
                { text = _("Hide"), callback = act(function() self:hidePane(pane) end) },
                { text = _("Close"), callback = act(function() pane:close() end) },
            },
            { -- what a narrow window bar leaves out
                { text = _("Swap"), enabled = self:isSplit(pane), callback = act(function() self:swapNeighbour(pane) end) },
                { text = _("Rotate"), enabled = self:isSplit(pane), callback = act(function() self:rotateSplit(pane) end) },
                { text = T(_("Opacity %1%"), math.floor((pane.opacity or 1) * 100)), enabled = pane.place == "float" and self.maximized ~= pane,
                  callback = act(function() self:cycleOpacity(pane) end) },
                { text = _("App pair…"), enabled = pane.kos_app ~= nil,
                  callback = act(function() require("apps/kos/windows").pair(pane) end) },
            },
            {
                { text = _("Add window beside"), enabled = pane.place == "tile", callback = act(function() openNext("row") end) },
                { text = _("Add window below"), enabled = pane.place == "tile", callback = act(function() openNext("column") end) },
            },
            {
                { text = _("New window of this app"), enabled = pane.kos_app ~= nil,
                  callback = act(function() require("apps/kos/windows").newInstance(pane) end) },
                { text = _("All windows…"), callback = act(function() require("apps/kos/windows").showSwitcher() end) },
            },
            {
                { text = _("Move to another desktop…"), callback = act(function() require("apps/kos/windows").desktopMenu(pane) end) },
            },
            {
                { text = _("Keyboard place…"), enabled = kbdPlace() ~= nil, callback = act(function() self:showKeyboardMenu() end) },
                { text = _("Tidy all windows"), callback = act(function() self:tidy() end) },
                { text = _("Close all windows"), callback = act(function()
                    for _, p in ipairs(self:allPanes()) do p:close() end
                end) },
            },
        },
    }
    UIManager:show(dialog)
end

function Workspace:showKeyboardMenu()
    local dialog
    local now = self.keyboardSlot()
    local function button(text, side)
        return { text = now == side and "✓ " .. text or text, callback = function()
            UIManager:close(dialog)
            self:setKeyboardSlot(side)
        end }
    end
    dialog = ButtonDialog:new{
        title = _("Where the keyboard docks beside the windows"),
        buttons = {
            { button(_("Left"), "left"), button(_("Bottom"), "bottom"), button(_("Right"), "right") },
            { button(_("Let the keyboard decide (docked, floating, split)"), nil) },
        },
    }
    UIManager:show(dialog)
end

return Workspace
