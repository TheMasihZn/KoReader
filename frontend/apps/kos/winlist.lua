-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Windows look for KOReader's full-screen lists of books and files: History, Favorites, the collections and the
results of a file search. The list itself stays KOReader's Menu; this gives it

    the window bar of an app window, at the bottom in thumb reach or at the top (setting kos_win_controls)
    a file type icon in front of each row, as in Files; no lines between rows; the text at the right end in grey

ui/widget/menu.lua calls it:  WinList.wants(menu), WinList.bar(menu), WinList.row(menu, item)
The top part is plain Lua, tested in tools/corridor/winlook_test.lua.
]]

local WinList = {}

--- Pure: which icon a row gets: "folder", a kind from Explorer.kind, or nil (no file).
-- item = a row of History (file), of a collection (file), of a search (path, is_file) or of the list of collections (name).
function WinList.kind(item)
    local path = item.file or item.path
    if type(path) == "string" then
        if item.is_file == false or path:sub(-1) == "/" or item.attr and item.attr.mode == "directory" then return "folder" end
        return (require("apps/kos/winexplorer").kind(path))
    end
    return item.name and "folder" or nil
end

--- Pure: the app a list belongs to, whose icon stands on the bar.
function WinList.appId(name, path)
    if name == "history" then return "history" end
    if name == "filesearcher" then return "search" end
    return name == "collections" and path == "favorites" and "favorites" or "collections"
end

--- Pure: how the date of a row is written on a narrow screen, so that room is left for the name:
-- "time" for today, else "date".
function WinList.dateForm(time, now)
    return os.date("%Y%m%d", time) == os.date("%Y%m%d", now) and "time" or "date"
end

---------------------------------------------------------------- on the device

local Style = require("apps/kos/winstyle")

--- Is this one of those lists? (Files has a bar of its own, and small lists are dialogs.)
function WinList.wants(menu)
    return Style.enabled() and menu.title_bar_fm_style and menu.covers_fullscreen and menu.is_borderless
        and not (menu.is_popout or menu.custom_title_bar or menu.no_title or menu.width or menu.height) or false
end

function WinList.bar(menu)
    local Drawer = require("apps/kos/appdrawer")
    local bar = require("apps/kos/wintitlebar"):new{
        width = menu.dimen.w,
        title = menu.title,
        subtitle = menu.subtitle,
        app = Style.pick(Style.apps(), { WinList.appId(menu.name, menu.path) })[1],
        show_parent = menu.show_parent or menu,
        fixed = true,
        menu_icon = menu.title_bar_left_icon,
        on_menu = menu.title_bar_left_icon and function() menu:onLeftButtonTap() end,
        on_menu_hold = function() menu:onLeftButtonHold() end,
        on_apps = Drawer.enabled() and function() Drawer.show() end or nil,
        on_close = function() menu:onClose() end,
    }
    function bar:setLeftIcon(icon) -- e.g. a tick while files are being selected
        self.menu_icon = icon
        self:_build()
        require("ui/uimanager"):setDirty(self.show_parent, "ui")
    end
    function bar:generateVerticalLayout()
        local rows = {}
        for _, b in ipairs(self.buttons) do rows[#rows + 1] = { b } end
        return rows
    end
    return bar
end

-- The text at the right end. In History that is the date and time of day, too long for the folded phone.
local function rightText(menu, item)
    local text = item.mandatory_func and item.mandatory_func() or item.mandatory or ""
    if not item.time or menu.name ~= "history" or menu.dimen.w >= Style.dp(480) then return text end
    local datetime = require("datetime")
    local star = tostring(text):match("^☆ ") or ""
    if WinList.dateForm(item.time, os.time()) == "time" then
        return star .. datetime.secondsToHour(item.time, G_reader_settings:isTrue("twelve_hour_clock"))
    end
    return star .. datetime.secondsToDate(item.time)
end

--- Dresses one row before it is built.
function WinList.row(menu, item)
    local kind = not item.state and WinList.kind(item)
    if kind then item.state = require("apps/kos/winexplorer").rowIcon(kind) end
    if G_reader_settings:hasNot("show_file_in_bold") then item.bold = nil end
    if item.mandatory_widget then return end
    item.mandatory_widget = function()
        return require("ui/widget/textwidget"):new{
            text = rightText(menu, item),
            face = require("ui/font"):getFace("cfont", math.max(11, menu.font_size - 5)),
            fgcolor = Style.color(Style.palette(Style.dark()).text2),
        }
    end
end

return WinList
