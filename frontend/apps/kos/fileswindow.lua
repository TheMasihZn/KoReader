--[[--
Files in an ordinary app window, so it docks, floats and tiles like the others.

The full-screen file browser (FileManager) is the bottom of KOReader's window stack and can't leave it.
This window has its own list and folder, and hands the work to the browser or the reader:
tap opens a file, hold shows the browser's own file menu (cut, copy, paste, rename, delete, select, …).

    FilesWindow.open(path)     path: optional, default the folder of the file browser
    FilesWindow.wanted(app)    should launching Files give a window rather than the full screen?

AppRegistry:launch() uses both. The window follows the browser: after a rename, a paste or a new sort order
both lists are read again (FileChooser.on_browser_refresh).
]]

local FilesWindow = { open_windows = {} }

local function host()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    return ReaderUI and ReaderUI.instance or FileManager and FileManager.instance
end

--- A place asked for or remembered, or a layout in front that the window would join.
function FilesWindow.wanted(app, split)
    return split ~= nil or require("apps/kos/guestwindow").bookPane() ~= nil -- the browser would close the book
        or require("apps/kos/windows").targetFor(app) ~= nil
end

local function refreshAll()
    for state in pairs(FilesWindow.open_windows) do
        if state.chooser and host() then state.chooser:refreshPath() end
    end
end

--- Several refreshes in a row become one.
local function refreshSoon()
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(refreshAll)
    UIManager:nextTick(refreshAll)
end

--- What the path button shows: the folder's own name. Pure.
function FilesWindow.folderName(path, home)
    if path == home then return require("gettext")("Home") end
    return path:match("([^/]+)/*$") or "/"
end

local function newChooser(state, win, width, height)
    local FileChooser = require("ui/widget/filechooser")
    local DocumentRegistry = require("document/documentregistry")
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    local Chooser = FileChooser:extend{}
    local narrow = width < require("device").screen:scaleBySize(260)

    -- Always the plain list: CoverBrowser's covers, which it puts into the FileChooser class, need a big window.
    local BookList = require("ui/widget/booklist")
    Chooser._recalculateDimen = BookList._recalculateDimen
    Chooser._updateItemsBuildUI = BookList._updateItemsBuildUI
    Chooser.onCloseWidget = BookList.onCloseWidget
    Chooser.display_mode_type = false
    function Chooser:updateItems(select_number, no_recalculate_dimen)
        BookList.updateItems(self, select_number, no_recalculate_dimen)
        self.path_items[self.path] = (self.page - 1) * self.perpage + (select_number or 1)
    end

    function Chooser:refreshPath()
        self.ui = host() or self.ui -- a book was opened or closed since
        FileChooser.refreshPath(self)
        state.path = self.path
        if state.path_button then
            state.path_button:setText(FilesWindow.folderName(self.path, filemanagerutil.getHomeFolder()), state.path_button.width)
            require("ui/uimanager"):setDirty(win, "ui")
        end
    end

    function Chooser:genItemTable(dirs, files, folder)
        local items = FileChooser.genItemTable(self, dirs, files, folder)
        if items[1] and items[1].is_go_up then table.remove(items, 1) end -- the window has an Up button
        if narrow then -- the names need all the room
            for _, item in ipairs(items) do item.mandatory, item.mandatory_widget = nil, nil end
        end
        return items
    end

    function Chooser:onFileSelect(item)
        local ui = host()
        if not ui then return true end
        if ui.file_chooser then return ui.file_chooser.onFileSelect(self, item) end -- also does selecting
        require("apps/kos/filehandlers").tap(ui, item.path)
        return true
    end

    function Chooser:onFileHold(item)
        local browser = host() and host().file_chooser
        if not browser then return true end -- its menu needs the file browser, which is closed while reading
        self.showFileDialog = browser.showFileDialog
        browser.onFileHold(self, item)
        return true
    end

    -- Back and Home belong to the window, not to the list.
    function Chooser:onClose() return false end

    return Chooser:new{
        ui = host(),
        path = state.path,
        width = width, height = height,
        no_title = true, show_path = false, is_borderless = true, is_popout = false,
        show_parent = win,
        is_enable_shortcut = false, -- keys go to the window in front, which may be another one
        file_filter = function(name) return DocumentRegistry:hasProvider(name) end,
    }
end

local function header(state, win, width)
    local Button = require("ui/widget/button")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local Screen = require("device").screen
    local icon = Screen:scaleBySize(24)
    local cell = Screen:scaleBySize(44)
    local function button(o)
        o.bordersize, o.radius, o.margin, o.show_parent = 0, 0, 0, win
        return Button:new(o)
    end
    state.path_button = button{
        text = " ", align = "left", text_font_bold = false, width = math.max(cell, width - 2 * cell),
        callback = function() FilesWindow.goTo(state) end,
    }
    local function iconButton(name, callback)
        return button{ icon = name, icon_width = icon, icon_height = icon, width = cell, callback = callback }
    end
    return HorizontalGroup:new{
        align = "center",
        iconButton("chevron.up", function() state.chooser:onFolderUp() end),
        iconButton("home", function() state.chooser:goHome() end),
        state.path_button,
    }
end

--- The folders above this one, to jump to.
function FilesWindow.goTo(state)
    local UIManager = require("ui/uimanager")
    local dialog
    local rows, path = {}, state.path
    while true do
        local target = path
        rows[#rows + 1] = {{
            text = target, align = "left", enabled = target ~= state.path,
            callback = function()
                UIManager:close(dialog)
                state.chooser:changeToPath(target)
            end,
        }}
        if path == "/" or path == "" then break end
        path = path:match("^(.+)/[^/]+$") or "/"
    end
    dialog = require("ui/widget/buttondialog"):new{ buttons = rows }
    UIManager:show(dialog)
end

function FilesWindow.open(path)
    local ui = host()
    local state = { path = path or ui and ui.file_chooser and ui.file_chooser.path
        or require("apps/filemanager/filemanagerutil").getHomeFolder() }
    require("ui/widget/filechooser").on_browser_refresh = refreshSoon
    FilesWindow.open_windows[state] = true
    return require("apps/kos/appwindow"):open{
        title = require("gettext")("Files"),
        on_close = function() FilesWindow.open_windows[state] = nil end,
        build = function(win, width, height)
            local top = header(state, win, width)
            local path_items = state.chooser and state.chooser.path_items
            state.chooser = newChooser(state, win, width, height - top:getSize().h)
            if path_items then -- built again for another size: stay near the same file
                state.chooser.path_items = path_items
            end
            state.chooser:refreshPath()
            return require("ui/widget/verticalgroup"):new{ align = "left", top, state.chooser }
        end,
    }
end

return FilesWindow
