-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS's own list of programs wherever a place on the screen is empty (functions/appDrawer.function).

masih, 2026-12-28: "every empty page has to be filled with the menu page, or wherever there is an empty place there is
a button, like an app drawer, and wherever several windows can be we must be able to bring in another program by it."
It is the list inside UniOS, not the phone's.

    AppDrawer.plan(w, h, dp, empty)     pure: "grid", "button", "icon" or nil for a free place of w x h
    AppDrawer.part(w, h, win, empty)    the widget for such a place, or nil when not even the button fits
    AppDrawer.show(win, split)          the list over everything (the Start menu); the program chosen goes beside `win`
    AppDrawer.open(app, win, split)     opens or brings a program without hiding `win`
    AppDrawer.under(group, w, y, h, win, empty)     puts the part into an OverlapGroup, in place of the last one

A place that is empty as a whole gets the list itself (apps/kos/programgrid.lua, the same as on Home). Where only a part is free there is the button, at its lower end.
Used by: window contents (windowcontent.lua, appwindow.lua), lists (widget/menu.lua, widget/keyvaluepage.lua),
the button "apps" on every window bar (windows.lua), "Add window beside" (applauncher.koplugin).
Setting kos_app_drawer = false: empty places stay empty. Tested in tools/windowTests/drawer.lua.
]]

local AppDrawer = {}

local GRID_W, GRID_H = 252, 210        -- dp: three programs beside each other, two rows and the page dots
local BUTTON_W, BUTTON_H = 150, 44     -- dp
local ROOM = 8                         -- dp around the button

--- Pure: what fits. `empty`: the whole place is empty, not only what is left of it.
function AppDrawer.plan(w, h, dp, empty)
    if empty and w >= dp(GRID_W) and h >= dp(GRID_H) then return "grid" end
    if h < dp(BUTTON_H + 2 * ROOM) then return nil end
    if w >= dp(BUTTON_W + 2 * ROOM) then return "button" end
    if w >= dp(BUTTON_H + 2 * ROOM) then return "icon" end
end

function AppDrawer.enabled()
    return G_reader_settings:nilOrTrue("kos_app_drawer") and require("apps/kos/winstyle").enabled()
end

local function now(win) return win and (win.moved_to or win) end

--- The window a part belongs to: a list on its own is a window of no program.
local function program(win)
    win = now(win)
    return win and win.in_switcher ~= false and (win.workspace or win.toggleMaximize) and win or nil
end

--- Where a program goes that is brought in from `win`: next to it, or where it was last, making room.
function AppDrawer.target(app, win)
    if win.workspace and win.place == "tile" and win.workspace.maximized ~= win then
        return { place = "tile", next_to = win, auto = true }
    end
    return require("apps/kos/windows").targetFor(app) or { place = "tile", auto = true, room = true }
end

function AppDrawer.open(app, win, split)
    local AppRegistry = require("apps/kos/appregistry")
    win = program(win)
    if not (win or split) or app.tap_only or not AppRegistry:canSplit(app) then
        return require("apps/kos/winstyle").open(app)
    end
    split = split or AppDrawer.target(app, win)
    local Windows = require("apps/kos/windows")
    local desk = Windows.desktops().current
    for i = #Windows.list, 1, -1 do -- open already: that window comes
        local w = Windows.list[i]
        if w ~= win and w.kos_app and w.kos_app.id == app.id and w.desk == desk then
            if w.workspace and w.workspace:isVisible(w) then Windows.raise(w)
            elseif split.next_to then Windows.place(w, "tile", split)
            else Windows.raise(w) end
            return
        end
    end
    AppRegistry:launch(app, { split = split })
end

function AppDrawer.show(win, split)
    require("apps/kos/winstart").open(function(app) AppDrawer.open(app, win, split) end)
end

--- The same list for a screen that becomes a window only when a program comes beside it (Files): `beside(app)` does both.
function AppDrawer.pick(beside)
    require("apps/kos/winstart").open(function(app)
        if not app.tap_only and require("apps/kos/appregistry"):canSplit(app) then beside(app)
        else require("apps/kos/winstyle").open(app) end
    end)
end

local Part
local function partClass()
    if Part then return Part end
    local Style = require("apps/kos/winstyle")
    local UIManager = require("ui/uimanager")
    Part = Style.panel():extend{ kind = "button", win = nil, page = 1 }

    function Part:init()
        if self.kind == "grid" then
            self.apps = Style.apps()
            self.onPanelSwipe = function(_, _arg, ges)
                if not self.pages or self.pages < 2 or ges.direction ~= "west" and ges.direction ~= "east" then return false end
                if require("apps/kos/programgrid").turn(self, ges.direction == "west" and 1 or -1) then self:refresh() end
                return true
            end
        end
        Style.panel().init(self)
    end

    function Part:refresh() UIManager:setDirty(self.show_parent, "ui", self.dimen) end

    function Part:draw(p)
        local dp, c = Style.dp, p.c
        if self.kind == "grid" then
            local pad = 0 -- its cells are those of the grid
            require("apps/kos/programgrid").paint(p, pad, pad, self.width - 2 * pad, self.height - 2 * pad, self, {
                open = function(app) AppDrawer.open(app, self.win) end, hold = Style.appMenu,
                refresh = function() self:refresh() end })
            return
        end
        local Grid = require("apps/kos/ui/grid")
        local h = Style.q(1)
        local w = self.kind == "icon" and h or math.min(Grid.down(self.width), Grid.up(dp(BUTTON_W)))
        local x, y, ic = Grid.near(p.x + (self.width - w) / 2) - p.x, Grid.down(self.height - h), Style.size(24)
        p:card(x, y, w, h, math.floor(h / 2), c.field, c.stroke)
        if self.kind == "icon" then
            p:icon("view", x + math.floor((w - ic) / 2), y + math.floor((h - ic) / 2), ic)
        else
            p:labelled("view", require("gettext")("Programs"), x + Style.inset(), y, w - 2 * Style.inset(), h, c.text, { size = 14 })
        end
        p:hit(x, y, w, h, function() AppDrawer.show(self.win) end)
    end
    return Part
end

function AppDrawer.part(w, h, win, empty)
    if not AppDrawer.enabled() then return nil end
    local kind = AppDrawer.plan(w, h, require("apps/kos/winstyle").dp, empty)
    if not kind then return nil end
    return partClass():new{ width = w, height = h, kind = kind, win = win, show_parent = now(win) and now(win).workspace or win }
end

function AppDrawer.under(group, w, y, h, win, empty)
    for i = #group, 1, -1 do
        if group[i].drawer_part then table.remove(group, i):free() end
    end
    local part = AppDrawer.part(w, h, win, empty)
    if not part then return end
    part.drawer_part = true
    part.overlap_offset = { 0, y }
    table.insert(group, part)
end

return AppDrawer
