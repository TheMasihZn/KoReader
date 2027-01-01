-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Widgets of Android's apps as sheets of the endless table (masih, 2026-12-31: also what other programs have as widgets must be
loadable beside whole programs). Android draws them and answers their touches (system/WidgetSheets.kt in the launcher); here
they are a picture that is new whenever the widget changes, so the table can bend it like every sheet.

Android itself asks before it gives a widget to UniOS, for each one.

    WallWidget.available()           a base that can do it (nativeState says "widgets")
    WallWidget.choose(done)          the list of all widgets; done(p) with { kind, widget, name, w, h } once Android agreed
    WallWidget.open(p, s)            fills the sheet p, whose screen is s
    WallWidget.close(p, forever)     not shown any more; forever: Android may forget it
    WallWidget.follow(p, seen)       a page (apps/kos/wallpages.lua) that nobody sees stands still, and goes on where it was
    WallWidget.event(name, text)     what the launcher tells (apps/kos/nativewindow.lua)
    WallWidget.colours(from, n, turn)   pure: RGBA in place; turn = night mode: the screen will turn all colours round
]]

local ffi = require("ffi")

local WallWidget = {}

local shown = {}  -- number of the widget -> { p, s, view, bb }
local waiting     -- { done, name }: one Android is asking about

local function call(...) return require("apps/kos/nativewindow").call(...) end

function WallWidget.available() return require("apps/kos/nativewindow").has("widgets") end

function WallWidget.parse(list)
    local out = {}
    for line in (list or ""):gmatch("[^\n]+") do
        local provider, user, name = line:match("^([^\t]+)\t([^\t]+)\t(.+)$")
        if provider then out[#out + 1] = { provider = provider, user = user, name = name } end
    end
    return out
end

function WallWidget.colours(p, n, turn)
    p = ffi.cast("uint8_t*", p)
    if not turn then return end
    for i = 0, n * 4 - 4, 4 do -- multiplied by alpha: turned round within it
        local a = p[i + 3]
        p[i], p[i + 1], p[i + 2] = math.max(0, a - p[i]), math.max(0, a - p[i + 1]), math.max(0, a - p[i + 2])
    end
end

function WallWidget.choose(done)
    local UIManager, Screen, _ = require("ui/uimanager"), require("device").screen, require("gettext")
    local list, menu = {}, nil
    for _i, w in ipairs(WallWidget.parse(call("widgetList"))) do
        list[#list + 1] = { text = w.name, callback = function()
            UIManager:close(menu)
            waiting = { done = done, name = w.name }
            call("widgetAdd", w.provider .. "\t" .. w.user)
        end }
    end
    if #list == 0 then list[1] = { text = _("No app here has a widget"), callback = function() UIManager:close(menu) end } end
    menu = require("ui/widget/menu"):new{ title = _("Widget"), item_table = list, width = Screen:getWidth(), height = Screen:getHeight(), covers_fullscreen = true,
        close_callback = function() UIManager:close(menu) end }
    UIManager:show(menu)
end

local function tell(w, kind, pos)
    call("widgetTouch", ("%d\t%s\t%d\t%d"):format(w.p.widget, kind, pos.x, pos.y))
end

local MOVES = { pan = true, hold_pan = true }
local ENDS = { tap = true, pan_release = true, swipe = true, hold_release = true, double_tap = true, multiswipe = true }

local function newView(w)
    local Geom, Style = require("ui/geometry"), require("apps/kos/winstyle")
    local View = require("ui/widget/widget"):extend{ covers_fullscreen = true }
    function View:getSize() return self.dimen end
    function View:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y, self.dimen.w, self.dimen.h = x, y, w.s.w, w.s.h
        local p = Style.painter(bb, x, y)
        p:rect(0, 0, self.dimen.w, self.dimen.h, p.c.card)
        if w.bb then bb:pmulalphablitFrom(w.bb, x, y, 0, 0, math.min(self.dimen.w, w.bb:getWidth()), math.min(self.dimen.h, w.bb:getHeight()))
        elseif w.gone then p:text(w.p.name, 0, 0, self.dimen.w, p.c.text2, { size = 13, align = "center", middle = self.dimen.h }) end
        if w.dark ~= nil and w.dark ~= Style.dark() or w.asked ~= w.s.w .. " " .. w.s.h then require("ui/uimanager"):nextTick(function() WallWidget.open(w.p, w.s) end) end -- other colours or another size: a new picture
    end
    function View:handleEvent(event)
        if event.handler ~= "onGesture" then return false end
        local ges = event.args[1]
        local kind = ges.ges
        if kind == "touch" then w.down = true tell(w, "down", ges.pos)
        elseif MOVES[kind] then
            if not w.down then w.down = true tell(w, "down", ges.start_pos or ges.pos) end
            tell(w, "move", ges.pos)
        elseif ENDS[kind] then
            if not w.down then tell(w, "down", ges.start_pos or ges.pos) end
            if kind == "swipe" and ges.end_pos then tell(w, "move", ges.end_pos) end
            tell(w, "up", ges.end_pos or ges.pos)
            w.down = nil
        elseif kind ~= "hold" and w.down then -- held: Android sees that by itself
            w.down = nil
            tell(w, "cancel", ges.pos)
        end
        return true
    end
    return View:new{ dimen = Geom:new{ x = 0, y = 0, w = w.s.w, h = w.s.h } }
end

function WallWidget.open(p, s)
    if p.page then p.widget = -p.id end -- Android's own numbers are above 0
    if s.ended then return end
    local w = shown[p.widget]
    if not w or w.s ~= s then
        w = { p = p, s = s }
        shown[p.widget] = w
        s:run(function()
            w.view = newView(w)
            require("ui/uimanager"):show(w.view)
        end)
    end
    w.dark, w.asked = nil, s.w .. " " .. s.h
    if WallWidget.available() then call("widgetOpen", ("%d\t%d\t%d"):format(p.widget, s.w, s.h) .. (p.page and "\t" .. p.page or "")) else WallWidget.event("gone", tostring(p.widget)) end
end

function WallWidget.follow(p, seen)
    local w = shown[p.widget or 0]
    if not w or not p.page or (w.rests or false) == not seen then return end
    w.rests = not seen
    call("widgetRest", p.widget .. "\t" .. (seen and 0 or 1))
end

function WallWidget.close(p, forever)
    if not p.widget then return end -- a page that nobody touched yet
    local w = shown[p.widget]
    shown[p.widget] = nil
    if w and w.bb then w.bb:free() w.bb = nil end
    if WallWidget.available() then call(forever and "widgetDelete" or "widgetClose", tostring(p.widget)) end
end

local function again(w)
    if not w.s.ended then w.s:run(function() require("ui/uimanager"):setDirty(w.view, "ui") end) end
end

local function picture(text)
    local id, wide, high, path = text:match("^(-?%d+),(%d+),(%d+),(.+)$")
    local w = shown[tonumber(id)]
    if not w then return end
    wide, high = tonumber(wide), tonumber(high)
    local f = io.open(path, "rb")
    local data = f and f:read("*a")
    if f then f:close() end
    if not data or #data ~= wide * high * 4 then return end -- the next one is being written already, and will be told
    local BB = require("ffi/blitbuffer")
    if w.bb and (w.bb:getWidth() ~= wide or w.bb:getHeight() ~= high) then w.bb:free() w.bb = nil end
    w.bb = w.bb or BB.new(wide, high, BB.TYPE_BBRGB32)
    ffi.copy(w.bb.data, data, #data)
    w.dark = require("apps/kos/winstyle").dark()
    WallWidget.colours(w.bb.data, wide * high, w.dark)
    w.gone = nil
    again(w)
    if w.p.page then -- also told while something runs inside a sheet: what is in front is asked outside
        WallWidget.follow(w.p, require("apps/kos/corridor").outside(require("apps/kos/wall").sees, w.p))
    end
end

function WallWidget.event(name, text)
    if name == "picture" then picture(text)
    elseif name == "added" and waiting then
        local id, w, h = text:match("^(%d+),(%d+),(%d+)$")
        local done, title = waiting.done, waiting.name
        waiting = nil
        done{ kind = "widget", widget = tonumber(id), name = title, w = tonumber(w), h = tonumber(h) }
    elseif name == "failed" then
        waiting = nil
        if text ~= "" then require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = text }) end
    elseif name == "gone" or name == "blank" then
        local w = shown[tonumber(text)]
        if w and not w.bb then w.gone = true again(w) end
    end
end

return WallWidget
