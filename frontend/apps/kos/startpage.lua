-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
StartPage: one unmistakable Home-return arrow that always brings you back to the
start page (Overview when overview_as_home is on, otherwise AppLauncher) from
anywhere in UniOS — FileManager, books, apps, menus, dialogs, or search.

Pure geometry helpers (StartPage.buttonRect, StartPage.hitTest, StartPage.arrowRects,
StartPage.targetEvent) have no KOReader UI dependencies and are unit-tested directly
under desktop Lua (tools/corridor/kos_ui_test.lua).

Zero overlap (ARCHITECTURE.md principle 6): the arrow lives in the empty left slot
of the bottom reserved strip (Dock.setReserve), strictly to the left of the centered
voice wave pills, never over content or keyboard.
]]

local StartPage = {}

---------------------------------------------------------------- pure helpers

--- Target broadcast event for the user's configured start page.
-- @param settings optional settings table with :nilOrTrue(key) (defaults to G_reader_settings)
function StartPage.targetEvent(settings)
    local s = settings or G_reader_settings
    -- With the Windows look the start page is the desktop, which the launcher shows (apps/kos/windesktop.lua).
    if s and type(s.nilOrTrue) == "function" and s:nilOrTrue("kos_win_look") then return "ShowAppLauncher" end
    if not s or (type(s.nilOrTrue) == "function" and s:nilOrTrue("overview_as_home")) then
        return "ShowOverview"
    end
    return "ShowAppLauncher"
end

--- Whether the always-visible bottom Home-return arrow is enabled (default true).
function StartPage.arrowEnabled(settings)
    local s = settings or G_reader_settings
    if not s or type(s.nilOrTrue) ~= "function" then return true end
    return s:nilOrTrue("kos_home_arrow")
end

--- Dedicated left-edge button rectangle inside the bottom reserved strip.
-- Guaranteed to sit strictly inside `strip_rect` and strictly to the left of
-- the four centered voice-wave pills (zero overlap).
function StartPage.buttonRect(strip_rect)
    if not strip_rect or not strip_rect.w or not strip_rect.h
            or strip_rect.w <= 0 or strip_rect.h <= 0 then
        return nil
    end
    local x0 = strip_rect.x or 0
    local y0 = strip_rect.y or 0
    local w = strip_rect.w
    local h = strip_rect.h

    -- Mirror Wave.layout geometry so we never touch the centered 4 voice pills
    local pill_w = math.max(6, math.floor(h * 0.2))
    local gap = math.max(4, math.floor(pill_w * 0.7))
    local pills_total = 4 * pill_w + 3 * gap
    local pills_left = math.floor((w - pills_total) / 2)
    local max_left_w = math.max(1, pills_left - gap)

    local preferred = math.min(math.floor(w * 0.22), math.max(h, math.floor(h * 1.35)))
    local btn_w = math.max(1, math.min(preferred, max_left_w))
    return { x = x0, y = y0, w = btn_w, h = h }
end

--- Pure hit test: does full-screen point (px, py) land on the Home-return arrow button?
function StartPage.hitTest(strip_rect, px, py)
    if type(px) ~= "number" or type(py) ~= "number" then return false end
    local btn = StartPage.buttonRect(strip_rect)
    if not btn then return false end
    return px >= btn.x and px < (btn.x + btn.w)
        and py >= btn.y and py < (btn.y + btn.h)
end

--- Pure vector geometry: a crisp return-to-start arrow (↩) inside a size x size box,
-- returned as integer rectangles { {x, y, w, h}, ... } all clamped within [0, size].
-- Upper-left pointing arrowhead + top shaft + right turn + bottom return tail.
function StartPage.arrowRects(size, thick)
    size = math.max(12, math.floor(size or 32))
    thick = math.max(2, math.floor(thick or math.max(2, math.floor(size * 0.12))))
    if thick * 4 > size then
        thick = math.max(1, math.floor(size / 4))
    end
    local rects = {}
    local function add(x, y, w, h)
        local x1 = math.max(0, math.floor(x))
        local y1 = math.max(0, math.floor(y))
        local x2 = math.min(size, math.floor(x + w))
        local y2 = math.min(size, math.floor(y + h))
        if x2 > x1 and y2 > y1 then
            rects[#rects + 1] = { x1, y1, x2 - x1, y2 - y1 }
        end
    end

    local half_t = math.floor(thick / 2)
    local y_top = math.max(thick + 2, math.floor(size * 0.30))
    local y_bot = math.min(size - thick, math.floor(size * 0.78))
    if y_bot <= y_top + thick then
        y_bot = math.min(size - thick, y_top + thick * 2)
    end
    local x_right = size - thick
    local head = math.max(thick * 2, math.floor(size * 0.28))
    head = math.min(head, y_top, math.floor((size - thick) * 0.5))

    -- Left-pointing arrowhead wings (<) centered on (0, y_top)
    for d = 0, head do
        add(d, y_top - d - half_t, thick, thick)
        add(d, y_top + d - half_t, thick, thick)
    end

    -- Top horizontal shaft from arrowhead tip to right return corner
    add(half_t, y_top - half_t, x_right - half_t + thick, thick)

    -- Right vertical turn connecting top shaft to bottom return leg
    add(x_right, y_top - half_t, thick, (y_bot - y_top) + thick)

    -- Bottom horizontal return tail pointing back toward the start
    local x_tail = math.floor(size * 0.28)
    add(x_tail, y_bot - half_t, (x_right + thick) - x_tail, thick)

    return rects
end

---------------------------------------------------------------- runtime (KOReader)

local function isVirtualKeyboard(widget)
    local VirtualKeyboard = package.loaded["ui/widget/virtualkeyboard"]
    if not VirtualKeyboard or not widget then return false end
    local mt = getmetatable(widget)
    while mt do
        if mt == VirtualKeyboard then return true end
        mt = getmetatable(mt)
    end
    return false
end

local function raiseBelowToasts(UIManager, target)
    local stack = UIManager._window_stack
    if type(stack) ~= "table" then return false end
    local idx
    for i, entry in ipairs(stack) do
        if entry.widget == target then idx = i; break end
    end
    if not idx then return false end
    table.remove(stack, idx)
    local insert_at = #stack + 1
    for i = #stack, 1, -1 do
        if stack[i].widget and stack[i].widget.toast then
            insert_at = i
        else
            break
        end
    end
    table.insert(stack, insert_at, { widget = target })
    UIManager:setDirty(target, "full")
    return true
end

local function getOverviewScreen()
    local Overview = package.loaded["overview"]
        or package.loaded["plugins/overview.koplugin/main"]
    if type(Overview) == "table" and rawget(Overview, "shared_screen") then
        return rawget(Overview, "shared_screen")
    end
    -- Overview plugin may be loaded under its package path by PluginLoader.
    -- Use rawget: package.loaded may hold LuaJIT FFI namespaces whose __index errors on unknown symbols.
    for _k, mod in pairs(package.loaded) do
        if type(mod) == "table" and rawget(mod, "name") == "overview" and rawget(mod, "shared_screen") then
            return rawget(mod, "shared_screen")
        end
    end
    return nil
end

local function showConfiguredStartPage(UIManager, Event)
    local target = StartPage.targetEvent()
    if target == "ShowOverview" then
        local ov_screen = getOverviewScreen()
        if ov_screen then
            if ov_screen.onClearOrStay then
                pcall(ov_screen.onClearOrStay, ov_screen)
            end
            raiseBelowToasts(UIManager, ov_screen)
            return true
        end
        UIManager:broadcastEvent(Event:new("ShowOverview"))
        if not getOverviewScreen() then
            -- Fallback if Overview plugin is disabled/unavailable
            UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
        end
        return true
    end
    UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    return true
end

--- Return to the start page from anywhere (book, FileManager, AppWindow, dialog, menu, search).
-- Preserves open AppWindows (minimized, lossless) and saves book progress via ReaderUI:onHome().
function StartPage.go()
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    local logger = require("logger")

    local stack = UIManager._window_stack or {}
    local ov_screen = getOverviewScreen()

    -- Already on the clean top Overview start page: clear search / close keyboard
    local top_non_toast
    for i = #stack, 1, -1 do
        local w = stack[i] and stack[i].widget
        if w and not w.toast then
            top_non_toast = w
            break
        end
    end
    if ov_screen and top_non_toast == ov_screen and StartPage.targetEvent() == "ShowOverview" then
        if ov_screen.onClearOrStay then
            pcall(ov_screen.onClearOrStay, ov_screen)
        end
        UIManager:setDirty(ov_screen, "ui")
        return true
    end

    -- 1. Close any visible VirtualKeyboard first so Dock releases cleanly
    for i = #stack, 1, -1 do
        local w = stack[i] and stack[i].widget
        if w and isVirtualKeyboard(w) and not w.resting then
            pcall(UIManager.close, UIManager, w)
        end
    end

    StartPage.last = nil
    for _i, w in ipairs(package.loaded["apps/kos/windows"] and require("apps/kos/windows").list or {}) do
        if require("apps/kos/windows").isActive(w) then StartPage.last = w end
    end

    -- 2. Minimize any open full-screen AppWindows (lossless: keeps them in switcher)
    local ok_win, Windows = pcall(require, "apps/kos/windows")
    if ok_win and Windows and type(Windows.list) == "table" then
        for i = #Windows.list, 1, -1 do
            local w = Windows.list[i]
            if w and not w.workspace and not w._minimized then
                w._minimized = true
                w._keep_in_list = true
                pcall(UIManager.close, UIManager, w)
            end
        end
    end

    -- 3. Close overlays/menus/dialogs/workspace above base FileManager / ReaderUI / Overview.
    -- NEVER close index 1 (the root app window) or FileManager / ReaderUI / toasts!
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local fm_inst = FileManager and FileManager.instance
    local rdr_inst = ReaderUI and ReaderUI.instance
    ov_screen = getOverviewScreen()

    local Wall = package.loaded["apps/kos/wall"]
    local wall = Wall and Wall.isHome() and Wall.current
    local table_home = wall and wall.window and (wall.window.moved_to or wall.window)
    local to_close = {}
    for i = #stack, 2, -1 do
        local w = stack[i] and stack[i].widget
        local is_root = (w and w == table_home) or (w == fm_inst) or (w == rdr_inst) or (w == ov_screen)
            or (w and (w.name == "filemanager" or w.file_chooser ~= nil or w.document ~= nil))
        if w and not w.toast and not is_root then
            to_close[#to_close + 1] = w
        end
    end
    for _i, w in ipairs(to_close) do
        -- The workspace (docked, floating and split windows) hides and keeps its windows, like the others.
        if w.hideWorkspace then pcall(w.hideWorkspace, w)
        else pcall(UIManager.close, UIManager, w) end
    end

    -- 4. If a book is open, save reading state & close reader cleanly first, then show start page
    local Corridor = package.loaded["apps/kos/corridor"]
    if rdr_inst and type(rdr_inst.onHome) == "function" and not (Corridor and Corridor.current()) then
        logger.info("StartPage: closing active book and returning to start page")
        local closed, err = xpcall(rdr_inst.onHome, debug.traceback, rdr_inst)
        if not closed then logger.err("StartPage: the book did not close:", err) end
        UIManager:nextTick(function()
            showConfiguredStartPage(UIManager, Event)
        end)
        return true
    end

    -- 5. Show or raise the start page
    logger.info("StartPage: returning to", StartPage.targetEvent())
    showConfiguredStartPage(UIManager, Event)
    return true
end

--- Is Home itself in front?
function StartPage.inFront()
    local Wall = package.loaded["apps/kos/wall"]
    local wall = Wall and Wall.isHome() and Wall.inFront()
    if wall then return not wall.full end
    local stack = require("ui/uimanager")._window_stack or {}
    for i = #stack, 1, -1 do
        if not stack[i].widget.toast then return stack[i].widget.name == "kos_desktop" end
    end
    return false
end

--- The Home button: to Home, and from there back to the window that was in front (or the newest one).
function StartPage.toggle()
    if not StartPage.inFront() then return StartPage.go() end
    local Wall = package.loaded["apps/kos/wall"]
    local wall = Wall and Wall.isHome() and Wall.inFront()
    if wall then -- what was open came along onto the table
        local p = wall.last and wall:sheet(wall.last)
        if p and (p.app or p.page) then wall:snap(p) end
        return
    end
    local Windows = require("apps/kos/windows")
    local back = Windows.list[#Windows.list]
    for _i, w in ipairs(Windows.list) do if w == StartPage.last then back = w end end
    if back then Windows.raise(back) end
end

--- One step back, exactly as Android's own Back button: it closes the keyboard, menu, dialog or window in front;
-- from Explorer or a book with nothing left to go back to, it goes to the desktop (StartPage.go).
function StartPage.back()
    if not require("apps/kos/inputlayer").key("Back", "bar") then return StartPage.go() end
end

--- Does Back end on the desktop, instead of asking whether to leave UniOS? Yes with the Windows look, unless Back was
-- set to always exit or to do nothing ("prompt" and "leave" are what KOReader saves by itself on the first start).
function StartPage.backEndsHere()
    local choice = G_reader_settings:readSetting("back_to_exit")
    return choice ~= "always" and choice ~= "disable" and require("apps/kos/winstyle").enabled()
end

return StartPage
