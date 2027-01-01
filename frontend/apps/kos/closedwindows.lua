-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What the Close button of a window does: the program leaves the screen and UniOS's window list, but it isn't ended.
It waits in Android's recents as an entry of its own, with its name, icon and last picture, and opens again
just as it was, from there, from Home or from UniOS's window list.

* Closed.putAway(win): the Close button. A window without a program of its own really closes.
* Closed.bring(app_id): the closed window of that program back on the screen, or nil.
* Closed.drop(entry): ends the program for good. Swiping its entry out of Android's recents does this too.

At most Closed.KEEP programs wait with everything they hold in memory. The oldest one beyond that is ended; its entry
stays and starts it again. One with unsaved work (window.confirm_close) is never ended this way.
A book or a file in the Text editor closes as before (it saves itself or asks); a book's entry opens the file again.

Android part: ClosedActivity.kt through the launcher's methods recentsAdd(json) and recentsRemove(id), and the
events "recents <tab> open|gone <tab> id" of NativeWindows. Without a launcher the list lives in UniOS alone.
]]

local logger = require("logger")

local Closed = {
    list = {}, -- the newest last: { id, app, title, win = window or nil when it was ended, file = a book's path }
    KEEP = 5,
}

local call -- function(method, text) of the launcher; nil: no recents here

function Closed.attach(caller)
    local has = caller("recentsState") == "1"
    call = has and function(...)
        local Corridor = package.loaded["apps/kos/corridor"]
        if Corridor and Corridor.current() then return end -- what is closed in a corridor waits there; Android has the corridor
        return caller(...)
    end or nil
end

local function windows() return require("apps/kos/windows") end

---------------------------------------------------------------- the pure part

--- The name of an entry; the same program gets the same one, so it has one entry in recents.
function Closed.idOf(app_id, instance, file)
    if file then return "book:" .. file end
    return app_id .. ((instance or 1) > 1 and "#" .. instance or "")
end

--- What a name says: program, file. Works for entries of an earlier start of UniOS too.
function Closed.parseId(id)
    local file = id:match("^book:(.+)$")
    if file then return "book", file end
    return id:match("^(.-)#%d+$") or id
end

--- The entries that have to end so that at most `keep` windows wait, the oldest first.
function Closed.tooMany(list, keep)
    local waiting, out = 0, {}
    for i = #list, 1, -1 do
        local e = list[i]
        if e.win then
            waiting = waiting + 1
            if waiting > keep and not e.win.confirm_close then table.insert(out, 1, e) end
        end
    end
    return out
end

---------------------------------------------------------------- entries

local function forget(match)
    for i = #Closed.list, 1, -1 do
        if match(Closed.list[i]) then return table.remove(Closed.list, i) end
    end
end

--- The entry of a window that was put away, or nil.
function Closed.entryOf(win)
    for _, e in ipairs(Closed.list) do if e.win == win then return e end end
end

local function iconFile(app)
    local ok, path = pcall(function()
        local AppIcons = require("apps/kos/appicons")
        local dir = require("datastorage"):getDataDir() .. "/cache"
        require("util").makePath(dir)
        local file = dir .. "/recents-" .. app.id:gsub("[^%w%.%-]", "-") .. ".png"
        local Blitbuffer = require("ffi/blitbuffer")
        local size = 144
        local bb = Blitbuffer.new(size, size, Blitbuffer.TYPE_BBRGB32)
        bb:fill(Blitbuffer.COLOR_WHITE)
        AppIcons.widget(AppIcons.app(app), size):paintTo(bb, 0, 0)
        bb:writePNG(file)
        bb:free()
        return file
    end)
    if ok then return path end
    logger.warn("ClosedWindows: no icon for", app.id, path)
    return ""
end

local function add(e, rect, native)
    forget(function(o) return o.id == e.id end)
    table.insert(Closed.list, e)
    if call then -- while the window is still on the screen: the launcher takes its picture
        require("device").own_page_at = os.time() -- the pause that comes now is ours
        call("recentsAdd", require("apps/kos/qstate").encode{ id = e.id, title = e.title, icon = iconFile(e.app),
            native = native or "", x = rect.x, y = rect.y, w = rect.w, h = rect.h,
            private = e.win and e.win.private and true or nil }) -- private: no picture is taken
    end
end

-- Ends a window that is on no screen any more.
local function finish(win)
    if win.on_close then
        local ok, err = pcall(win.on_close, win)
        if not ok then logger.err("ClosedWindows:", err) end
        win.on_close = nil
    end
    if win.free then win:free() end
end

--- After the last window was closed: the desktop, not the file browser (setting kos_home_landing).
function Closed.homeIfEmpty()
    local UIManager = require("ui/uimanager")
    if not (G_reader_settings and G_reader_settings:nilOrTrue("kos_home_landing")) then return end
    UIManager:nextTick(function()
        if #windows().list == 0 then
            UIManager:broadcastEvent(require("ui/event"):new("ShowAppLauncher", { only_if_closed = true }))
        end
    end)
end

function Closed.putAway(win)
    win = win.moved_to or win
    local app = win.kos_app
    if not (app and app.id) or win.in_switcher == false then win:close() return end
    if app.id == "wall" and require("apps/kos/wall").isHome() then win:close() return end -- it is Home and stays
    local Screen = require("device").screen
    local rect = win.workspace and win.rect or { x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if win.guest then -- a book or the Text editor: they save or ask themselves
        local file = app.id == "book" and win.guest.document and win.guest.document.file
        if file then add({ id = Closed.idOf(app.id, 1, file), app = app, title = win.title, file = file }, rect) end
        win:close()
        return
    end
    local Windows = windows()
    add({ id = Closed.idOf(app.id, win.kos_instance), app = app, title = Windows.displayTitle(win), win = win }, rect,
        require("apps/kos/nativewindow").idOf(win))
    if win.workspace then
        win.workspace:closePane(win, true)
    else
        Windows.closeKeyboardOf(win)
        Windows.rememberPlace(win, "full")
        win._minimized, win._keep_in_list = true, true
        require("ui/uimanager"):close(win)
        Windows.remove(win)
    end
    Closed.homeIfEmpty()
    for _, e in ipairs(Closed.tooMany(Closed.list, Closed.KEEP)) do
        local old = e.win
        e.win = nil
        finish(old)
    end
end

--- The window an app was closed with, on the screen again. `target`: where, as for Workspace:addPane.
function Closed.bring(app_id, target)
    local e
    for i = #Closed.list, 1, -1 do
        if Closed.list[i].app.id == app_id and Closed.list[i].win then e = Closed.list[i] break end
    end
    if not e then return end
    return Closed.bringEntry(e, target)
end

function Closed.bringEntry(e, target)
    forget(function(o) return o == e end)
    if call then call("recentsRemove", e.id) end
    local Windows, win = windows(), e.win
    if not win then
        if e.file then require("apps/reader/readerui"):showReader(e.file) return end
        require("apps/kos/appregistry"):launch(e.app)
        return
    end
    target = target or Windows.targetFor(e.app)
    Windows.restore(win, target)
    return win.moved_to or win
end

function Closed.drop(e)
    forget(function(o) return o == e end)
    if call then call("recentsRemove", e.id) end
    if e.win then finish(e.win) e.win = nil end
end

--- From Android's recents: the entry was tapped ("open") or swiped away ("gone").
function Closed.event(name, id)
    local entry
    for _, e in ipairs(Closed.list) do if e.id == id then entry = e end end
    if name == "gone" then
        -- unsaved work isn't thrown away with an entry in a list; the program is still in UniOS's
        if entry and not (entry.win and entry.win.confirm_close) then Closed.drop(entry) end
    elseif name == "open" then
        if not entry then -- UniOS was started anew since
            local app_id, file = Closed.parseId(id)
            if file then entry = { id = id, file = file, app = { id = "book" } }
            else
                for _, app in ipairs(require("apps/kos/appregistry"):getApps()) do
                    if app.id == app_id then entry = { id = id, app = app } end
                end
                local program = not entry and require("apps/kos/nativewindow").program(app_id)
                if program then entry = { id = id, app = program } end
            end
            if not entry then
                for _, w in ipairs(windows().list) do if w.kos_app and w.kos_app.id == app_id then windows().raise(w) return end end
                return
            end
        end
        Closed.bringEntry(entry)
    end
end

return Closed
