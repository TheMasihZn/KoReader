-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One more instance of Files, inside a window: the whole Explorer (address and command row, left pane, columns, menus,
search, selection, cut and paste) with a folder, a history and a selection of its own.

    local view = FilesView.new{ path = "/sdcard/Q", window = win }
    view:build(win, width, height)     the widget; again after each change of size
    view:close()

KOReader has one FileManager, at the bottom of its window stack. A view behaves like a second one: FileManager's own
methods work on it, since they only use self.file_chooser, self.title_bar and self.selected_files. What a view does not
have (plugins, menus) comes from the FileManager, or from the reader while a book is open. The clipboard is shared, so
a file cut in one window can be pasted in another.

All instances show the same: after a change in one of them the others read their folder again (FileChooser.on_browser_refresh),
and a change from outside (IntelliJ, another app) is found by the folder's time while a view is open, and on Resume.

What a tap on a file does can be replaced: view.on_file(path). apps/kos/choosefile.lua uses this.
]]

local FilesView = { open = {} }

-- a view's own fields: never those of the browser underneath, even while they are nil
local OWN = {
    selected_files = true, file_chooser = true, title_bar = true, plus_dialog = true, focused_file = true, dimen = true,
    show_parent = true, on_file = true, mark = true, file_filter = true, show_hidden = true, layout = true, name = true,
    _nav = true, _win_bar = true, _built = true, _mode = true, embedded = true, path = true, root_path = true,
    tearing_down = true, active_widgets = true, key_events = true, ges_events = true,
}
local SHARED = { clipboard = true, cutfile = true }
-- parts of the browser that act on the folder shown: each view has its own copy that points to the view
local PARTS = { filesearcher = true, history = true, collections = true, folder_shortcuts = true }

local function browser()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    return FileManager and FileManager.instance
end

local function host()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    return ReaderUI and ReaderUI.instance or browser()
end
FilesView.host = host

local Methods = {}

local meta = {
    __index = function(view, key)
        if Methods[key] then return Methods[key] end
        if OWN[key] or type(key) == "number" then return nil end
        if SHARED[key] then return (browser() or FilesView)[key] end
        local ui = host()
        local value = ui and ui[key]
        if PARTS[key] and value then
            local part = rawget(view, "_parts")[key]
            if not part or part.of ~= value then
                part = { of = value, copy = setmetatable({ ui = view }, { __index = value }) }
                rawget(view, "_parts")[key] = part
            end
            return part.copy
        end
        local class = require("apps/filemanager/filemanager")[key]
        if type(class) == "function" then return class end -- not the reader's method of the same name
        return value
    end,
    __newindex = function(view, key, value)
        if SHARED[key] then (browser() or FilesView)[key] = value else rawset(view, key, value) end
    end,
}

---------------------------------------------------------------- keeping all instances the same

local function mtime(path) return require("libs/libkoreader-lfs").attributes(path, "modification") end

local refreshing
--- All instances but `source` read their folder again. only_changed = only where the folder's time is another one.
local function refreshOthers(source, only_changed)
    if refreshing then return end
    refreshing = true
    local choosers = {}
    for view in pairs(FilesView.open) do choosers[#choosers + 1] = view.file_chooser end
    local fm = browser()
    if fm then choosers[#choosers + 1] = fm.file_chooser end
    for _, chooser in ipairs(choosers) do
        if chooser ~= source and (not only_changed or chooser._seen_mtime ~= mtime(chooser.path)) then
            chooser:clearSortingCache() -- the order may be another one
            chooser:refreshPath()
        end
    end
    refreshing = false
end

local pending
local function onRefresh(chooser, other_folder)
    chooser._seen_mtime = mtime(chooser.path)
    if refreshing then return end
    if pending then -- several in a row become one
        if pending.source ~= chooser then pending.source = nil end
        pending.only_changed = pending.only_changed and other_folder
        return
    end
    pending = { source = chooser, only_changed = other_folder }
    require("ui/uimanager"):nextTick(function()
        local p = pending
        pending = nil
        refreshOthers(p.source, p.only_changed)
    end)
end

--- Looks for changes made by other programs, and for covers switched on or off.
function FilesView.check()
    refreshOthers(nil, true)
    local mode, changed = require("ui/widget/filechooser").display_mode_type, {}
    for view in pairs(FilesView.open) do
        if view.file_chooser and view._mode ~= mode then changed[#changed + 1] = view end
    end
    for _, view in ipairs(changed) do view:reinit() end
end

local WATCH_S = 3
local function watch()
    if next(FilesView.open) == nil then return end
    FilesView.check()
    require("ui/uimanager"):scheduleIn(WATCH_S, watch)
end

--- fm = the browser that is starting. It takes over what was cut or copied while a book was open.
function FilesView.install(fm)
    if fm then fm.clipboard, fm.cutfile = FilesView.clipboard, FilesView.cutfile end
    require("ui/widget/filechooser").on_browser_refresh = onRefresh
end

--- The browser closes, e.g. because a book opens.
function FilesView.leave(fm) FilesView.clipboard, FilesView.cutfile = fm.clipboard, fm.cutfile end

---------------------------------------------------------------- a view

function FilesView.new(o)
    FilesView.install()
    local view = setmetatable({ _parts = {}, _nav = { back = {}, fwd = {} }, embedded = true, on_file = o.on_file, mark = o.mark,
        file_filter = o.file_filter, show_hidden = o.show_hidden, on_path = o.on_path, root_path = o.path }, meta)
    local first = next(FilesView.open) == nil
    FilesView.open[view] = true
    if first then
        local UIManager = require("ui/uimanager")
        UIManager:unschedule(watch)
        UIManager:scheduleIn(WATCH_S, watch)
    end
    return view
end

function Methods:close()
    FilesView.open[self] = nil
    if self.file_chooser and self.file_chooser.items_update_action then -- covers still being loaded
        require("ui/uimanager"):unschedule(self.file_chooser.items_update_action)
    end
end

--- FileChooser reports a new folder this way.
function Methods:handleEvent(ev)
    if ev.handler == "onPathChanged" then
        self.title_bar:setPath(ev.args[1])
        if self.on_path then self.on_path(ev.args[1]) end
        return true
    end
    return false
end

function Methods:updateTitleBarPath() self.title_bar:setPath(self.file_chooser.path) end
function Methods:onRefresh() self.file_chooser:refreshPath() return true end
function Methods:reinit() self.show_parent:refresh() end

--- Called by filemanagerutil.openFile() for a file in the list, in a search, in History or in a collection.
function Methods:openFrom(path, before)
    if self.on_file then
        if before then before() end
        self.on_file(path)
        return true
    end
    return false
end

function Methods:build(win, width, height)
    local Explorer = require("apps/kos/winexplorer")
    local FileChooser = require("ui/widget/filechooser")
    local BookList = require("ui/widget/booklist")
    local Style = require("apps/kos/winstyle")
    local view, old = self, self.file_chooser
    self.show_parent = win
    self.dimen = require("ui/geometry"):new{ x = 0, y = 0, w = width, h = height }
    self.title_bar = Explorer.header(self)
    local focused = self.focused_file
    self.focused_file = nil

    local options = Explorer.listOptions(self, {
        name = "filemanager",
        path = old and old.path or self.root_path,
        focused_path = focused,
        show_parent = win,
        ui = self,
        file_filter = self.file_filter or function(name) return require("document/documentregistry"):hasProvider(name) end,
        return_arrow_propagation = true,
        is_enable_shortcut = false, -- keys go to the window in front, which may be another one
        search_callback = function(text) view.filesearcher:onShowFileSearch(text) end,
    })
    local Chooser = FileChooser:extend{}
    if self.file_filter then Chooser.show_unsupported = false end
    if self.show_hidden then Chooser.show_hidden = true end
    self._mode = FileChooser.display_mode_type
    if options.width < Style.dp(340) or options.height < Style.dp(300) then -- no room for covers: plain rows
        Chooser.display_mode_type = false
        Chooser._recalculateDimen = BookList._recalculateDimen
        Chooser._updateItemsBuildUI = BookList._updateItemsBuildUI
        Chooser.onCloseWidget = BookList.onCloseWidget
        function Chooser:updateItems(select_number, no_recalculate_dimen)
            BookList.updateItems(self, select_number, no_recalculate_dimen)
            self.path_items[self.path] = (self.page - 1) * self.perpage + (select_number or 1)
        end
    end
    function Chooser:refreshPath()
        FileChooser.refreshPath(self)
        require("ui/uimanager"):setDirty(win, "ui")
    end
    function Chooser:genItemTable(dirs, files, folder)
        local items = FileChooser.genItemTable(self, dirs, files, folder)
        if folder and view.mark then
            for _, item in ipairs(items) do view.mark(item) end
        end
        return items
    end
    -- Back and Home belong to the window, not to the list.
    function Chooser:onClose() return false end
    function Chooser:onBack() return false end

    local chooser = Chooser:new(options)
    self:addFileActions(chooser)
    self.file_chooser = chooser
    if old then -- built again for another size: stay near the same file
        if old.items_update_action then require("ui/uimanager"):unschedule(old.items_update_action) end
        for path, i in pairs(old.path_items) do chooser.path_items[path] = i end
        chooser:refreshPath()
    end
    self.title_bar:setPath(chooser.path)
    return Explorer.frame(self, chooser)
end

return FilesView
