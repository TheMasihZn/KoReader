-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The last picture of each program, so that it can be shown as what it looked like instead of a bare icon: enlarged to
fill its tile, with the program's icon in the middle (Masih, 2026-12-23). The desktop draws its tiles with it.

A picture is taken when a program leaves the screen: its window closes or is put away, or the desktop comes over it.
It is scaled down once and kept as a file, <data>/cache/lastframe/<app id>.png, in day colours. Programs with an
Android screen of their own are photographed by the launcher (ClosedActivity.kt): <app files>/lastPictures/<id>.webp.
The newer of the two is shown. Setting kos_win_pictures (default on).

    LastFrame.cover(sw, sh, w, h) -> scale, width, height   pure, tested in tools/corridor/lastframe_test.lua
    LastFrame.inset(r, i) -> pixels, share                  pure
    LastFrame.again(id)               opening: the last picture stands on the screen at once, while the program is still being built
    LastFrame.install()               watch windows close; called when the desktop is first opened
    LastFrame.keepTop()               the program in front now, before something covers it
    LastFrame.leaving(pane)           a window of the workspace, before it closes
    LastFrame.paint(p, app, x, y, w, h, r) -> true if there was a picture

A window with `private = true` is never photographed.
]]

local LastFrame = {
    WIDTH = 480, -- of the stored picture, in pixels; sharp enough for a tile on every screen
    CACHE_PX = 4000000,
}

---------------------------------------------------------------- pure

--- A picture of sw x sh made to cover w x h: its scale, and its size then. It never gets narrower or lower than the
-- tile; what sticks out at the right and at the bottom is cut, since the top left of a program says most about it.
function LastFrame.cover(sw, sh, w, h)
    local scale = math.max(w / sw, h / sh)
    return scale, math.max(w, math.floor(sw * scale + 0.5)), math.max(h, math.floor(sh * scale + 0.5))
end

--- Round corners: how many pixels row i (from 0, at the top) of a corner with radius r begins further in, and how
-- much of the pixel before that belongs to the picture (0 to 1).
function LastFrame.inset(r, i)
    if i >= r then return 0, 0 end
    local dy = r - i - 0.5
    local dx = r - math.sqrt(r * r - dy * dy)
    local whole = math.ceil(dx)
    return whole, whole - dx
end

---------------------------------------------------------------- taking pictures

function LastFrame.enabled() return G_reader_settings:nilOrTrue("kos_win_pictures") end

local function folder() return require("datastorage"):getDataDir() .. "/cache/lastframe" end
local function fileName(id) return (id:gsub("[^%w%.%-]", "-")) end
local function pathOf(id) return folder() .. "/" .. fileName(id) .. ".png" end

local function instanceOf(module)
    local M = package.loaded[module]
    return M and M.instance
end

--- The app a widget on the screen belongs to, or nil. Books, Explorer and History have no window of their own.
local function appOf(widget)
    if widget.private then return nil end
    if require("apps/kos/nativewindow").idOf(widget) then return nil end -- an Android screen: the launcher photographs it
    if widget.kos_app then return widget.kos_app.id end
    if widget == instanceOf("apps/reader/readerui") then return "continue" end
    local fm = instanceOf("apps/filemanager/filemanager")
    if widget == fm then return "files" end
    for _, ui in ipairs{ fm or false, instanceOf("apps/reader/readerui") or false } do
        if ui and ui.history and ui.history.booklist_menu == widget then return "history" end
        if ui and ui.collections and ui.collections.booklist_menu == widget then return "favorites" end
    end
end

local pending = {} -- id -> picture that still has to be written
local written = {} -- id -> the pixels of the file, as a short number: most programs close as they were opened

-- In full size and in memory, for opening it again: the newest few. masih, 2027-01-01: what Lua drew once is only shown again.
local recall, order = {}, {} -- [id] = { bb, x, y, sw, sh, night }; ids, the newest last

local function remember(id, full, x, y, Screen)
    for _i, e in ipairs(require("ui/uimanager")._window_stack) do -- a pointer or a mark on the screen is no part of the program
        if e.widget.keeps and e.widget.keeps() then return full:free() end
    end
    for i = #order, 1, -1 do if order[i] == id then table.remove(order, i) end end
    order[#order + 1] = id
    if recall[id] then recall[id].bb:free() end
    recall[id] = { bb = full, x = x, y = y, sw = Screen.bb:getWidth(), sh = Screen.bb:getHeight(), night = Screen.night_mode == true }
    local most = require("apps/kos/ui/kept").most(full:getWidth() * full:getHeight() * 4)
    while #order > most do
        local old = table.remove(order, 1)
        recall[old].bb:free()
        recall[old] = nil
    end
end

--- The program is about to open alone: true when its last picture is on the screen now.
function LastFrame.again(id)
    local r = recall[id]
    local Screen = require("device").screen
    local bb = Screen.bb
    if not (r and LastFrame.enabled()) or Screen.night_mode == true ~= r.night or r.sw ~= bb:getWidth() or r.sh ~= bb:getHeight() or bb:getRotation() ~= 0 then return false end
    if #require("apps/kos/windows").list > 0 then return false end -- it is open, or comes to stand beside others: where, is not known yet
    local UIManager = require("ui/uimanager")
    local stack, front = UIManager._window_stack, nil
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w.covers_fullscreen then front = w break end
        if not w.toast and not w.invisible then return false end -- a question or a menu is still there
    end
    Screen:beforePaint()
    bb:blitFrom(r.bb, r.x, r.y, 0, 0, r.bb:getWidth(), r.bb:getHeight())
    if front then UIManager._dirty[front] = UIManager._dirty[front] or "uncovered" end -- in case no window comes
    Screen:refreshUI(r.x, r.y, r.bb:getWidth(), r.bb:getHeight())
    return true
end

local function sum(bb)
    local ffi, bit = require("ffi"), require("bit")
    local data, h = ffi.cast("const uint32_t *", bb.data), 5381
    for i = 0, tonumber(bb.stride) * bb:getHeight() / 4 - 1 do h = bit.bxor(bit.rol(h, 5), data[i]) * 1664525 % 4294967296 end
    return bb:getWidth() .. "x" .. bb:getHeight() .. ":" .. h
end
local function store()
    if next(pending) then require("util").makePath(folder()) end
    for id, bb in pairs(pending) do
        local now = sum(bb)
        local ok, err = true, nil
        if written[id] ~= now or not require("libs/libkoreader-lfs").touch(pathOf(id)) then ok, err = pcall(bb.writePNG, bb, pathOf(id)) written[id] = ok and now or nil end
        if not ok then require("logger").warn("LastFrame: not written", id, err) end
        bb:free()
        pending[id] = nil
    end
end

--- Takes the rectangle x, y, w, h of what is on the screen now as the picture of app `id`.
function LastFrame.keep(id, x, y, w, h)
    local Screen = require("device").screen
    local from = Screen.bb
    x, y = math.max(0, x), math.max(0, y)
    w, h = math.min(w, from:getWidth() - x), math.min(h, from:getHeight() - y)
    if w < 60 or h < 60 then return end
    local ok, err = pcall(function()
        local Blitbuffer = require("ffi/blitbuffer")
        local full = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
        full:blitFrom(from, 0, 0, x, y, w, h)
        local width = math.min(w, LastFrame.WIDTH)
        local small = full
        if width < w then
            small = require("ui/renderimage"):scaleBlitBuffer(full, width, math.max(1, math.floor(h * width / w)), false) -- `full` is kept
        end
        remember(id, small ~= full and full or full:copy(), x, y, Screen)
        if Screen.night_mode then small:invertRect(0, 0, small:getWidth(), small:getHeight()) end
        if pending[id] then pending[id]:free() end
        pending[id] = small
    end)
    if not ok then require("logger").warn("LastFrame:", id, err) return end
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(store)
    UIManager:scheduleIn(0.5, store) -- writing takes a moment; first the screen changes
end

local function overlap(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

--- The windows inside the workspace: each one that no floating window covers. `covered`: only those without a picture.
local function keepPanes(workspace, covered)
    local Windows = require("apps/kos/windows")
    local shown = {}
    for _, pane in ipairs(workspace:allPanes()) do
        if pane.rect and workspace:isVisible(pane) then shown[#shown + 1] = pane end
    end
    for _, pane in ipairs(shown) do
        local clear = Windows.isActive(pane)
        if not clear then
            clear = true
            for _, float in ipairs(workspace.floats) do
                if float ~= pane and float.rect and overlap(float.rect, pane.rect) then clear = false end
            end
        end
        local id = clear and appOf(pane)
        if id and not (covered and LastFrame.has(id)) then LastFrame.keep(id, pane.rect.x, pane.rect.y, pane.rect.w, pane.rect.h) end
    end
end

local function isKeyboard(widget)
    local Keyboard = package.loaded["ui/widget/virtualkeyboard"]
    local class = getmetatable(widget)
    return Keyboard ~= nil and class ~= nil and class.__index == Keyboard
end

--- The program in front now. Under a dialog or a menu nothing is taken when there is an earlier picture.
function LastFrame.keepTop()
    if not LastFrame.enabled() then return end
    local UIManager = require("ui/uimanager")
    local stack = UIManager._window_stack
    local Screen = require("device").screen
    local covered, bottom = false, Screen:getHeight()
    for i = #stack, 1, -1 do
        local widget = stack[i].widget
        local workspace = widget == instanceOf("apps/kos/workspace")
        local id = appOf(widget)
        if workspace or id then
            if UIManager._dirty[widget] then
                -- The screen still shows what was here before: a menu of this window, or the desktop.
                if not (workspace or widget.kos_app) then return end
                UIManager:forceRePaint()
            end
            if workspace then
                keepPanes(widget, covered)
            elseif not covered or not LastFrame.has(id) then
                LastFrame.keep(id, 0, 0, Screen:getWidth(), bottom)
            end
            return
        end
        if widget.covers_fullscreen then return end
        local d = widget.dimen
        if isKeyboard(widget) and d and d.x == 0 and d.w == Screen:getWidth() then -- the program is above it
            if d.y > 0 then bottom = math.min(bottom, d.y) end
        elseif not widget.toast and not widget.invisible then
            covered = true
        end
    end
end

--- A window of the workspace is about to close (Workspace:closePane): its picture, if nothing lies over it.
function LastFrame.leaving(pane)
    if not LastFrame.enabled() then return end
    local ok, err = pcall(function()
        local id = appOf(pane)
        if not (id and pane.rect and require("apps/kos/windows").isActive(pane)) then return end
        if require("ui/uimanager"):getTopmostVisibleWidget() ~= pane.workspace then return end -- under a dialog
        LastFrame.keep(id, pane.rect.x, pane.rect.y, pane.rect.w, pane.rect.h)
    end)
    if not ok then require("logger").warn("LastFrame:", err) end
end

local installed
--- Takes a picture of each program that leaves the screen, whichever way it is closed.
function LastFrame.install()
    if installed then return end
    installed = true
    local UIManager = require("ui/uimanager")
    local close = UIManager.close
    UIManager.close = function(self, widget, ...)
        if widget and LastFrame.enabled() then
            local ok, err = pcall(function()
                local stack = self._window_stack
                local top
                for i = #stack, 1, -1 do
                    if not stack[i].widget.toast then top = stack[i].widget break end
                end
                if top == widget and (widget == instanceOf("apps/kos/workspace") or appOf(widget)) then
                    LastFrame.keepTop()
                end
            end)
            if not ok then require("logger").warn("LastFrame:", err) end
        end
        return close(self, widget, ...)
    end
    local ok, Closed = pcall(require, "apps/kos/closedwindows")
    if ok and Closed.putAway then -- a window inside the workspace closes without the workspace
        local putAway = Closed.putAway
        Closed.putAway = function(win)
            local w = win.moved_to or win
            if w.workspace and LastFrame.enabled() then LastFrame.keepTop() end
            return putAway(win)
        end
    end
end

---------------------------------------------------------------- showing them

local cache, cache_px = {}, 0

local function newest(id)
    local lfs = require("libs/libkoreader-lfs")
    local path = pathOf(id)
    local time = lfs.attributes(path, "modification")
    local has_android, android = pcall(require, "android")
    if has_android and android.dir then
        local other = android.dir .. "/lastPictures/" .. fileName(id) .. ".webp"
        local t = lfs.attributes(other, "modification")
        if t and (not time or t > time) then path, time = other, t end
    end
    return time and path, time
end

function LastFrame.has(id)
    return LastFrame.enabled() and (pending[id] ~= nil or newest(id) ~= nil)
end

--- The picture of app `id` for a tile of w x h, in the colours the screen needs now; nil without one.
function LastFrame.tile(id, w, h)
    if pending[id] then store() end
    local path, time = newest(id)
    if not path then return end
    local dark = require("device").screen.night_mode == true
    local key = table.concat({ path, time, w, h, tostring(dark) }, "|")
    if cache[key] then return cache[key] end
    local RenderImage = require("ui/renderimage")
    local ok, img = pcall(RenderImage.renderImageFile, RenderImage, path)
    if not ok or not img then return end
    local _, tw, th = LastFrame.cover(img:getWidth(), img:getHeight(), w, h)
    img = RenderImage:scaleBlitBuffer(img, tw, th, true)
    local Blitbuffer = require("ffi/blitbuffer")
    local tile = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
    tile:blitFrom(img, 0, 0, 0, 0, w, h)
    img:free()
    if dark then tile:invertRect(0, 0, w, h) end
    if cache_px > LastFrame.CACHE_PX then
        for _, bb in pairs(cache) do bb:free() end
        cache, cache_px = {}, 0
    end
    cache[key], cache_px = tile, cache_px + w * h
    return tile
end

--- Draws the last picture of an app with round corners. p = a painter of apps/kos/winstyle.lua.
function LastFrame.paint(p, app, x, y, w, h, r)
    if not LastFrame.enabled() then return false end
    local tile = LastFrame.tile(app.id, w, h)
    if not tile then return false end
    local bb, X, Y = p.bb, p.x + x, p.y + y
    local Blitbuffer = require("ffi/blitbuffer")
    local function blend(px, py, tx, ty, share)
        if px < 0 or py < 0 or px >= bb:getWidth() or py >= bb:getHeight() then return end
        local a, b = bb:getPixel(px, py):getColorRGB32(), tile:getPixel(tx, ty):getColorRGB32()
        local function mix(from, to) return math.floor(from + (to - from) * share + 0.5) end
        bb:setPixel(px, py, Blitbuffer.ColorRGB32(mix(a.r, b.r), mix(a.g, b.g), mix(a.b, b.b), 0xFF))
    end
    require("apps/kos/winstyle").pixels(bb, function()
        for i = 0, r - 1 do
            local inset, share = LastFrame.inset(r, i)
            for _, row in ipairs{ i, h - 1 - i } do
                bb:blitFrom(tile, X + inset, Y + row, inset, row, w - 2 * inset, 1)
                if inset > 0 and share > 0 then
                    blend(X + inset - 1, Y + row, inset - 1, row, share)
                    blend(X + w - inset, Y + row, w - inset, row, share)
                end
            end
        end
    end)
    bb:blitFrom(tile, X, Y + r, 0, r, w, h - 2 * r)
    return true
end

return LastFrame
