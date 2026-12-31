-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Files in an ordinary app window, so it docks, floats and tiles like the others.

The full-screen file browser (FileManager) is the bottom of KOReader's window stack and can't leave it.
This window holds one more instance of it (apps/kos/filesview.lua), which can do the same.

    FilesWindow.open(path, file)     both optional: the folder (default that of the file browser), a file in it to mark
    FilesWindow.wanted(app)    should launching Files give a window rather than the full screen?

AppRegistry:launch() uses both.
]]

local FilesView = require("apps/kos/filesview")

local FilesWindow = {}

--- A place asked for or remembered, or a layout in front that the window would join.
function FilesWindow.wanted(app, split)
    return split ~= nil or require("apps/kos/guestwindow").bookPane() ~= nil -- the browser would close the book
        or require("apps/kos/windows").targetFor(app) ~= nil
end

function FilesWindow.open(path, file)
    local ui = FilesView.host()
    local Explorer = require("apps/kos/winexplorer")
    local window
    local function name(folder)
        if window and window.title_bar then window:setTitle(Explorer.folderName(folder)) end
    end
    path = path or ui and ui.file_chooser and ui.file_chooser.path or require("apps/filemanager/filemanagerutil").getHomeFolder()
    local view = FilesView.new{ path = path, on_path = name }
    view.focused_file = file
    local Windows = require("apps/kos/windows")
    local before = Windows.launching_app
    Windows.launching_app = before or require("apps/kos/winstyle").pick(require("apps/kos/winstyle").apps(), { "files" })[1] -- its icon
    window = require("apps/kos/appwindow"):open{
        title = Explorer.folderName(path),
        files_view = view,
        on_close = function() view:close() end,
        build = function(win, width, height) return view:build(win, width, height) end,
    }
    Windows.launching_app = before
    return window
end

return FilesWindow
