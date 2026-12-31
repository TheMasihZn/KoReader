-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Files dressed as the Windows 11 File Explorer, while the Windows look is on (setting kos_win_look).

    caption        folder name, split, float, and close (shows the desktop)
    address row    back, forward, up, refresh, the path as buttons, search
    command row    New folder, Paste, Select, Sort, View, …(all actions), menu
    left pane      Home, recent, favourites, folder shortcuts, folders of the device (wide screens only)
    list           type icons; date, type and size columns on wide screens; tap a heading to sort
    taskbar        as in every app window

The list itself stays KOReader's FileChooser, so covers, selection, collections and plugins work as before.
FileManager:setupLayout() puts the parts together:

    self.title_bar = Explorer.header(self)      has the TitleBar methods other code calls
    FileChooser:new(Explorer.listOptions(self, {…}))
    Explorer.frame(self, file_chooser)          the whole screen
    Explorer.decorate(file_chooser, items)      called by FileChooser for each folder it lists

The top part is plain Lua, tested in tools/corridor/winexplorer_test.lua.
]]

local Explorer = {}

---------------------------------------------------------------- pure

--- History of visited folders. nav = { cur = path, back = {…}, fwd = {…} }
function Explorer.visit(nav, path)
    if path == nav.cur then return end
    if nav.cur then nav.back[#nav.back + 1] = nav.cur end
    if #nav.back > 50 then table.remove(nav.back, 1) end
    nav.cur, nav.fwd = path, {}
end

--- One step in the history: from = "back" | "fwd". Returns the folder to show, or nil.
function Explorer.step(nav, from)
    local list = nav[from]
    local path = table.remove(list)
    if not path then return nil end
    local other = from == "back" and nav.fwd or nav.back
    other[#other + 1] = nav.cur
    nav.cur = path
    return path
end

--- Which kind of file an ending means. IntelliJ's file views use the same table.
local KINDS = {
    pdf = "pdf", djvu = "pdf", xps = "pdf",
    epub = "book", epub3 = "book", fb2 = "book", mobi = "book", azw = "book", azw3 = "book", prc = "book", chm = "book", cbz = "book", cbr = "book", cbt = "book", pdb = "book",
    png = "image", jpg = "image", jpeg = "image", gif = "image", svg = "image", webp = "image", bmp = "image", tif = "image", tiff = "image",
    txt = "text", md = "text", log = "text", rtf = "text", doc = "text", docx = "text", tex = "text",
    lua = "code", py = "code", js = "code", json = "code", html = "code", htm = "code", xhtml = "code", xml = "code", css = "code", sh = "code", kt = "code", java = "code", csv = "code", tsv = "code", yml = "code", yaml = "code",
    mp3 = "audio", m4a = "audio", ogg = "audio", opus = "audio", wav = "audio", flac = "audio",
    mp4 = "video", mkv = "video", webm = "video", avi = "video", mov = "video",
    zip = "archive", ["7z"] = "archive", rar = "archive", tar = "archive", gz = "archive", apk = "archive",
}

Explorer.KINDS = KINDS

--- Kind (icon) and extension of a file name.
function Explorer.kind(name)
    local ext = name:match("[^/]%.([%w]+)$")
    local kind = ext and KINDS[ext:lower()]
    if not kind and ext then -- a type from the shared list looks like the one it is like
        local ok, entry = pcall(function() return require("apps/kos/filetypes").find(name:match("[^/]*$")) end)
        kind = ok and entry and (KINDS[entry.like] or (" " .. table.concat(entry.open, " ") .. " "):find(" inside ", 1, true) and "archive")
    end
    return kind or "other", ext and ext:upper() or ""
end

--- In a window this low (a docked window and the keyboard take the rest) the list needs the space: one row
-- under the caption instead of two, no column headings, no left pane.
function Explorer.isShort(h_dp) return h_dp < 340 end

--- Is there room for the left pane? Sizes in dp; a folded phone is tall and narrow, an unfolded one isn't.
function Explorer.paneWidth(w_dp, h_dp)
    if w_dp < 540 or w_dp / h_dp < 0.6 or Explorer.isShort(h_dp) then return 0 end
    return math.max(150, math.min(230, math.floor(w_dp * 0.26)))
end

--- Widths in dp of the date and type columns for a list this wide (0 = column not shown).
function Explorer.columns(w_dp)
    if w_dp >= 540 then return { date = 120, type = 80, size = 80 } end -- whole cells of the grid
    if w_dp >= 380 then return { date = 120, type = 0, size = 80 } end
    return { date = 0, type = 0, size = w_dp >= 220 and 80 or 0 } -- a tiny window is for the names
end

--- Which path segments fit: drops the first ones. widths = width of each, more = width of the "…" button.
-- Returns the index of the first one shown.
function Explorer.firstSegment(widths, room, more)
    local total = 0
    for _, w in ipairs(widths) do total = total + w end
    local first = 1
    while first < #widths and total + (first > 1 and more or 0) > room do
        total = total - widths[first]
        first = first + 1
    end
    return first
end

---------------------------------------------------------------- on the device

local Grid = require("apps/kos/ui/grid")
local Style = require("apps/kos/winstyle")

--- Where the columns of a list `w` pixels wide begin, all on lines of the grid, and where the last one ends.
function Explorer.columnsAt(w, cols)
    local right = Grid.down(w)
    local size = right - Style.dp(cols.size)
    local kind = size - Style.dp(cols.type)
    return { size = size, type = kind, date = kind - Style.dp(cols.date), right = right }
end

local function ui() return require("ui/uimanager") end
local function event(...) ui():broadcastEvent(require("ui/event"):new(...)) end
local function redraw(fm) ui():setDirty(fm.show_parent or fm, "ui") end

local function Packages() return require("apps/kos/packages") end
local function widthDp(px) return math.floor(px / Style.dp(100) * 100) end

function Explorer.enabled() return Style.enabled() end

-- Heights in dp. The pane and the list lie between header and taskbar.
local CAPTION, ADDRESS, COMMANDS, HEADINGS = 40, 40, 40, 40 -- a row of the grid each

local function sizes(fm)
    local dp = Style.dp
    if fm.embedded then -- inside a window, which has its own bar (apps/kos/filesview.lua)
        local w, h = fm.dimen.w, fm.dimen.h
        local short = Explorer.isShort(widthDp(h))
        local head = dp(ADDRESS) + (short and 0 or dp(COMMANDS))
        local pane_dp = Explorer.paneWidth(widthDp(w), widthDp(h))
        local pane = pane_dp > 0 and Grid.down(dp(pane_dp)) or 0
        return { w = w, h = h, head = head, bar = 0, pane = pane, list_w = w - pane, body_h = h - head, bottom = true,
            headings = short and 0 or dp(HEADINGS), short = short, x = 0, y = 0, screen_w = w }
    end
    local w, h = fm.dimen and fm.dimen.w, fm.dimen and fm.dimen.h
    if not w then
        local s = require("device").screen:getSize()
        w, h = s.w, s.h
    end
    local area = Style.workArea(w, h)
    local bar = require("apps/kos/navbar").enabled() and require("apps/kos/wintaskbar").height() or 0
    local screen_w = w
    w, h = area.w, area.h
    local short = Explorer.isShort(widthDp(h))
    local bottom = require("apps/kos/wintitlebar").atBottom() -- the window's buttons and name, in thumb reach
    local lone = require("apps/kos/wintaskbar").hosted == "alone" and not (fm and fm.embedded) -- it has a sheet of the endless table for itself
    local foot = bottom and not lone and require("apps/kos/wintitlebar").heightFor() or 0
    local head = (bottom and 0 or dp(CAPTION)) + dp(ADDRESS) + (short and 0 or dp(COMMANDS))
    local pane_dp = Explorer.paneWidth(widthDp(w), widthDp(h))
    local pane = pane_dp > 0 and Grid.down(dp(pane_dp)) or 0
    return { w = w, h = h, head = head, bar = bar, pane = pane, list_w = w - pane, body_h = h - head - foot, bottom = bottom, lone = lone,
        headings = short and 0 or dp(HEADINGS), short = short, x = area.x, y = area.y, screen_w = screen_w }
end

--- The name of a folder as a window title.
function Explorer.folderName(path)
    if path and path == require("apps/filemanager/filemanagerutil").getHomeFolder() then return require("gettext")("Home") end
    return path == "/" and "/" or (path or ""):match("([^/]+)/*$") or ""
end

local function choice(title, rows)
    local dialog
    local buttons = {}
    for _, r in ipairs(rows) do
        buttons[#buttons + 1] = {{
            text = r.text, align = "left", checked_func = r.checked and function() return r.checked() end or nil,
            callback = function()
                ui():close(dialog)
                r.tap()
            end,
        }}
    end
    dialog = require("ui/widget/buttondialog"):new{ title = title, width_factor = 0.7, buttons = buttons }
    ui():show(dialog)
end

function Explorer.sortMenu(fm)
    local _ = require("gettext")
    local rows = {}
    for id, collate in pairs(fm.file_chooser.collates) do
        rows[#rows + 1] = {
            text = collate.text, order = collate.menu_order or 1000,
            checked = function() return select(2, fm.file_chooser:getCollate()) == id end,
            tap = function() fm:onSetSortBy(id); redraw(fm) end,
        }
    end
    table.sort(rows, function(a, b) return a.order < b.order end)
    rows[#rows + 1] = {
        text = _("Reverse sorting"),
        checked = function() return G_reader_settings:isTrue("reverse_collate") end,
        tap = function() fm:onSetReverseSorting(not G_reader_settings:isTrue("reverse_collate")); redraw(fm) end,
    }
    choice(_("Sort"), rows)
end

function Explorer.viewMenu(fm)
    local _ = require("gettext")
    local rows = {}
    local cover = fm.coverbrowser
    if cover and cover.modes then
        local now = require("ui/widget/filechooser").display_mode_type
        for _i, m in ipairs(cover.modes) do
            rows[#rows + 1] = {
                text = m[2] and m[1] or _("Details"),
                checked = not m[2] and function() return now == nil end or nil,
                tap = function()
                    cover:setDisplayMode(m[2])
                    require("apps/kos/filesview").check() -- the other instances too
                    redraw(fm)
                end,
            }
        end
    end
    rows[#rows + 1] = {
        text = _("Show hidden files"),
        checked = function() return require("ui/widget/filechooser").show_hidden and true or false end,
        tap = function() require("ui/widget/filechooser"):toggleShowFilesMode("show_hidden"); redraw(fm) end,
    }
    choice(_("View"), rows)
end

--- Shares what is selected, in the order of the names, and ends the selection.
function Explorer.shareSelected(fm)
    local paths = {}
    for path in pairs(fm.selected_files or {}) do paths[#paths + 1] = path end
    if #paths == 0 then return end
    table.sort(paths)
    fm:onToggleSelectMode(true)
    require("apps/kos/qshare").run(fm, paths)
end

---------------------------------------------------------------- header

local Header
local function headerClass()
    if Header then return Header end
    Header = Style.panel():extend{ fm = nil, title = "", select_mode = false }

    -- the TitleBar methods FileManager, search and collections call
    function Header:getHeight() return self.height end
    function Header:setTitle() end
    function Header:setSubTitle() self:setPath(self.fm.file_chooser and self.fm.file_chooser.path) end
    function Header:setSubTitleSegments() self:setSubTitle() end
    function Header:setLeftIcon() end
    function Header:setRightIcon(icon)
        self.select_mode = icon == "check"
        redraw(self.fm)
    end
    function Header:generateHorizontalLayout() return {} end
    function Header:generateVerticalLayout() return {} end

    function Header:setPath(path)
        if not path then return end
        Explorer.visit(self.fm._nav, path)
        self.path = path
        if self.fm._win_bar then self.fm._win_bar:setTitle(Explorer.folderName(path), true) end
        redraw(self.fm)
    end

    function Header:go(from)
        local path = Explorer.step(self.fm._nav, from)
        if path then self.fm.file_chooser:changeToPath(path) end
    end

    --- An icon button. o: icon, x, y, w, h, tap, hold, off (greyed), label
    function Header:button(p, o)
        local dp = Style.dp
        if o.label then
            p:labelled(o.icon, o.label, o.x + Style.inset(), o.y, o.w - Style.inset(), o.h, p.c.text, { size = 14 })
        else
            local ic = Style.size(24)
            p:icon(o.icon, o.x + math.floor((o.w - ic) / 2), o.y + math.floor((o.h - ic) / 2), ic)
        end
        if o.off then -- a veil in the colour of the row
            local r, g, b = unpack(Style.trueRGB(p.c.card))
            p.bb:blendRectRGB32(p.x + o.x, p.y + o.y, o.w, o.h, require("ffi/blitbuffer").ColorRGB32(r, g, b, 166))
        end
        p:hit(o.x, o.y, o.w, o.h, not o.off and o.tap or function() end, o.hold)
    end

    function Header:address(p, x, y, w, h)
        local dp, c, fm = Style.dp, p.c, self.fm
        p:card(x, y, w, h, dp(4), c.field, c.stroke)
        local anchor = require("ui/geometry"):new{ x = p.x + x, y = p.y + y, w = w, h = h }
        self.left_button = { image = { dimen = anchor } } -- FileManager hangs its folder menu here
        local top, tall = y - math.floor((dp(ADDRESS) - h) / 2), dp(ADDRESS) -- the finger may use the whole row
        p:hit(x, top, w, tall, function() fm:showGoToPathDialog() end)
        local ic, gap = p:beside{ size = 14 }
        local sep = Style.inset() -- the arrow before a folder ends where the cell of its name begins
        p:icon("file.folder", x + Style.inset(), y + math.floor((h - ic) / 2), ic, true)
        local segments = Packages().segments(self.path or "/", function(path) return fm:getPathSegments(path) end)
        local widths = {}
        for i, s in ipairs(segments) do
            widths[i] = Grid.up(math.min(p:measure(s.text, { size = 14 }), math.floor(w * 0.6)) + 2 * sep)
        end
        local px, more = x + Style.inset() + ic + gap - Style.inset(), Style.q(1)
        local first = Explorer.firstSegment(widths, x + w - px, more)
        if first > 1 then
            p:text("…", px, y, more, c.text, { size = 14, align = "center", middle = h })
            p:hit(px, top, more, tall, function() fm:onShowFolderMenu() end)
            px = px + more
        end
        for i = first, #segments do
            local s, sw = segments[i], widths[i]
            p:icon("right", px - math.floor(Style.size(12) / 2), y + math.floor((h - Style.size(12)) / 2), Style.size(12))
            p:text(s.text, px + sep, y, math.min(sw - sep, x + w - px - sep), s.path and c.text or c.text2, { size = 14, middle = h })
            if s.path and i < #segments then
                p:hit(px, top, sw, tall, function() fm:onBreadcrumbTap(s.path) end, function() fm:showGoToPathDialog() end)
            end
            px = px + sw
        end
    end

    function Header:draw(p)
        local _ = require("gettext")
        local dp, c, fm = Style.dp, p.c, self.fm
        local w = self.width
        self.path = self.path or fm.file_chooser.path -- built again for another screen size: no folder change was reported
        local function desktop() event("ShowAppLauncher") end

        -- caption, unless it stands at the bottom
        local h = self.bottom and 0 or dp(CAPTION)
        local full = w
        w = Grid.down(w)
        if not self.bottom then
        local bw = Style.q(1)
        p:rect(0, 0, full, h, c.bar)
        local app = Style.pick(Style.apps(), { "files" })[1]
        p:labelled(function(ix, iy, ic) if app then p:app(app, ix, iy, ic) end end, Explorer.folderName(self.path),
            Style.inset(), 0, w - (w >= dp(400) and 4 or 3) * bw - 2 * Style.inset(), h, c.text, { size = 15 })
        local programs = Explorer.appsButton(fm)
        if programs then
            self:button(p, { icon = "view", x = w - (w >= dp(400) and 4 or 3) * bw, y = 0, w = bw, h = h, tap = programs })
        end
        if w >= dp(400) then
            self:button(p, { icon = "split", x = w - 3 * bw, y = 0, w = bw, h = h, tap = function() Explorer.asWindow(fm, "tile") end })
        end
        self:button(p, { icon = "float", x = w - 2 * bw, y = 0, w = bw, h = h, tap = function() Explorer.asWindow(fm, "float") end })
        self:button(p, { icon = "close", x = w - bw, y = 0, w = bw, h = h, tap = desktop })
        -- the free part of the caption opens KOReader's menu, as the top of the screen always did
        end

        local y = h
        if self.short and self.select_mode then return self:commands(p, y, dp(ADDRESS)) end

        -- address row; in a low window it is the only one, and a button at its end has the commands
        h = dp(ADDRESS)
        if self.short then
            w = w - Style.q(1)
            p:rect(w, y, full - w, h, c.card)
            self:button(p, { icon = "more", x = w, y = y, w = Style.q(1), h = h, tap = function() fm:onShowPlusMenu() end })
        end
        p:rect(0, y, w, h, c.card)
        local x, cell = 0, Style.q(1)
        local wide = w >= dp(520)
        local list = fm.file_chooser
        self:button(p, { icon = "back", x = x, y = y, w = cell, h = h, off = #fm._nav.back == 0, tap = function() self:go("back") end })
        x = x + cell
        if wide then
            self:button(p, { icon = "forward", x = x, y = y, w = cell, h = h, off = #fm._nav.fwd == 0, tap = function() self:go("fwd") end })
            x = x + cell
        end
        self:button(p, { icon = "up", x = x, y = y, w = cell, h = h, off = self.path == "/", tap = function() list:onFolderUp() end })
        x = x + cell
        if wide then
            self:button(p, { icon = "refresh", x = x, y = y, w = cell, h = h, tap = function() list:refreshPath() end })
            x = x + cell
        end
        local bh = dp(32)
        local by = y + math.floor((h - bh) / 2)
        local function search() fm.filesearcher:onShowFileSearch() end
        local sw = wide and 3 * cell or cell
        -- a tiny window keeps back, up and the three dots
        self.left_button = { image = { dimen = require("ui/geometry"):new{ x = p.x, y = p.y + y, w = w, h = h } } }
        local aw = w - x - sw
        if aw >= dp(64) then self:address(p, x, by, aw, bh) end
        if wide then
            p:card(w - sw, by, sw, bh, dp(4), c.field, c.stroke)
            p:labelled("search", _("Search"), w - sw + Style.inset(), by, sw - 2 * Style.inset(), bh, c.text2, { size = 14, align = "right" })
            p:hit(w - sw, y, sw, h, search)
        elseif w - sw >= x then
            self:button(p, { icon = "search", x = w - sw, y = y, w = sw, h = h, tap = search })
        end

        if not self.short then self:commands(p, y + h, dp(COMMANDS)) end
    end

    --- The command row at height `y`, `h` high.
    function Header:commands(p, y, h)
        local _ = require("gettext")
        local dp, c, fm, w = Style.dp, p.c, self.fm, Grid.down(self.width)
        local function menu() if fm.menu then fm.menu:onShowMenu() end end
        p:rect(0, y, self.width, h, c.card)
        p:rect(0, y + h - math.max(1, dp(1)), self.width, math.max(1, dp(1)), c.stroke)
        local function all() fm:onShowPlusMenu() end
        local inside = Packages().origin(self.path) ~= nil
        local left
        if self.select_mode then
            local n = fm.selected_files and require("util").tableSize(fm.selected_files) or 0
            left = {
                { icon = "select", label = require("ffi/util").template(_("Selected: %1"), n), tap = all },
                { icon = "more", label = _("Actions"), tap = all },
                fm.q and { icon = "share", label = _("Share"), tap = function() Explorer.shareSelected(fm) end } or nil,
                { icon = "close", label = _("Cancel"), tap = function() fm:onToggleSelectMode(true) end },
            }
        else
            left = {
                { icon = "new", label = _("New folder"), off = inside, tap = function() fm:createFolder() end },
                { icon = "paste", label = _("Paste"), off = inside or not fm.clipboard, tap = function() fm:pasteFileFromClipboard() end },
                { icon = "select", label = _("Select"), tap = function() fm:onToggleSelectMode() end },
                { icon = "sort", label = _("Sort"), tap = function() Explorer.sortMenu(fm) end },
                { icon = "view", label = _("View"), tap = function() Explorer.viewMenu(fm) end },
            }
        end
        local icon_w = Style.q(1)
        local x, room, need = 0, w - 2 * icon_w, 0
        for _i, b in ipairs(left) do
            local size, gap = p:beside{ size = 14 }
            b.w = Grid.up(p:measure(b.label, { size = 14 }) + size + gap + Style.inset() * 1.5)
            need = need + b.w
        end
        for _i, b in ipairs(left) do
            if need > room and not self.select_mode then b.label, b.w = nil, math.min(icon_w, Style.whole(room / #left)) end
            b.x, b.y, b.h = x, y, h
            self:button(p, b)
            x = x + b.w
        end
        self:button(p, { icon = "more", x = w - 2 * icon_w, y = y, w = icon_w, h = h, tap = all })
        self:button(p, { icon = "settings", x = w - icon_w, y = y, w = icon_w, h = h, tap = menu })
    end
    return Header
end

function Explorer.header(fm)
    local s = sizes(fm)
    fm._nav = fm._nav or { back = {}, fwd = {} }
    return headerClass():new{ fm = fm, width = s.w, height = s.head, short = s.short, bottom = s.bottom, select_mode = fm.selected_files ~= nil }
end

---------------------------------------------------------------- list

--- The first time, every file is shown, as in Explorer: also types nobody knows yet, because a tap on one asks what to
-- open it with. "Show unsupported files" in the menu hides them again.
local function everyFileOnce()
    if G_reader_settings:isTrue("kos_win_all_files") then return end
    G_reader_settings:makeTrue("kos_win_all_files")
    G_reader_settings:makeTrue("show_unsupported")
    require("ui/widget/filechooser").show_unsupported = true
end

--- Adds what the list needs to the options of FileChooser: its size, and no title bar of its own.
function Explorer.listOptions(fm, options)
    everyFileOnce()
    local s = sizes(fm)
    local none = require("ui/widget/widget"):new{}
    none.dimen = require("ui/geometry"):new{ x = 0, y = 0, w = s.list_w, h = 0 }
    function none:getSize() return self.dimen end
    function none:getHeight() return 0 end
    function none:paintTo() end
    function none:setTitle() end
    function none:setSubTitle() end
    function none:generateVerticalLayout() return {} end
    options.custom_title_bar = none
    options.width = s.list_w
    options.height = s.body_h - s.headings
    options.line_color = require("ffi/blitbuffer").COLOR_WHITE
    return options
end

local function painterFor(bb, x, y)
    return Style.painter(bb, x, y, { hits = {} })
end

local row_icons = {}
--- The icon in front of a row; one widget per kind and size, shared by all rows. The list asks for its size: ofSize(size).
local function rowIcon(kind, size)
    size = size or Style.dp(24)
    local key = kind .. size
    if row_icons[key] then return row_icons[key] end
    local Widget = require("ui/widget/widget")
    local icon = Widget:new{}
    function icon.ofSize(other) return rowIcon(kind, other) end
    function icon:getSize()
        return require("ui/geometry"):new{ w = size, h = size }
    end
    function icon:paintTo(bb, x, y)
        painterFor(bb, x, y):icon("file." .. kind, 0, 0, size, true)
    end
    row_icons[key] = icon
    return icon
end
Explorer.rowIcon = rowIcon

--- The date, type and size columns of one row, in place of the single text at its right end.
local function details(item, cols, last, list_w)
    local widget = require("ui/widget/widget"):new{}
    local dp = Style.dp
    local h, x = dp(20), Explorer.columnsAt(list_w, cols)
    local over = math.max(0, list_w - x.right) -- beyond the last whole cell
    local w = list_w - Style.inset() - x[cols.date > 0 and "date" or cols.type > 0 and "type" or "size"] - Style.inset() - over
    if cols.date + cols.type == 0 then -- the only column, at the right edge: the name gets what its own text leaves
        w = math.min(w, painterFor(nil, 0, 0):measure(last or "", { size = 13 }) + dp(2))
    end
    function widget:getWidth() return w end
    function widget:getSize() return require("ui/geometry"):new{ w = w, h = h } end
    function widget:paintTo(bb, x, y)
        local p = painterFor(bb, x, y)
        local o = { size = 13, middle = h }
        local at = 0
        if cols.date > 0 then
            local time = item.attr and item.attr.modification
            if time then p:text(os.date("%d/%m/%Y %H:%M", time), 0, 0, dp(cols.date) - dp(6), p.c.text2, o) end
            at = dp(cols.date)
        end
        if cols.type > 0 then
            if item.is_file then p:text(select(2, Explorer.kind(item.path)), at, 0, dp(cols.type) - dp(4), p.c.text2, o) end
            at = at + dp(cols.type)
        end
        if cols.size > 0 then p:text(last or "", at, 0, w - at, p.c.text2, { size = 13, middle = h, align = "right" }) end
    end
    return widget
end

--- Called for each folder FileChooser lists: icons, plain folder names, columns.
function Explorer.decorate(chooser, items)
    local BD = require("ui/bidi")
    local Device = require("device")
    local dp = Style.dp
    chooser.icon_rows = true
    local cols = chooser.is_fm and Explorer.columns(widthDp(chooser.width or Device.screen:getWidth()))
    local _collate, collate_id = chooser:getCollate()
    if chooser.is_fm and items[1] and items[1].is_go_up and Device:isTouchDevice() and not Device:hasDPad() then
        table.remove(items, 1) -- the address row has an Up button
    end
    -- unread books in bold only for those who chose that
    local plain = G_reader_settings:hasNot("show_file_in_bold")
    for _, item in ipairs(items) do
        if item.is_file then
            item.state = rowIcon((Explorer.kind(item.path)))
            if plain then item.bold = nil end
        elseif item.is_go_up or item.attr then
            item.state = rowIcon("folder")
            if item.attr then
                item.bidi_wrap_func = function(text) return BD.directory((text:gsub("/$", ""))) end
            end
        end
        if cols and item.attr then
            local last = item.mandatory
            if item.is_file and collate_id == "date" then last = require("util").getFriendlySize(item.attr.size or 0) end
            item.mandatory_widget = function() return details(item, cols, last, chooser.width or Device.screen:getWidth()) end
        end
    end
end

---------------------------------------------------------------- headings of the list

local Headings
local function headingsClass()
    if Headings then return Headings end
    Headings = Style.panel():extend{ fm = nil }
    function Headings:draw(p)
        local _ = require("gettext")
        local dp, c, fm = Style.dp, p.c, self.fm
        local w, h = self.width, self.height
        p:rect(0, 0, w, h, c.field)
        local list = fm.file_chooser
        if list.display_mode_type then return end -- covers have no columns
        local inset = Style.inset()
        local pad = inset
        local cols = Explorer.columns(widthDp(w))
        local collate, id = list:getCollate()
        local reverse = G_reader_settings:isTrue("reverse_collate")
        local function sortBy(key)
            if id == key then fm:onSetReverseSorting(not reverse) else fm:onSetSortBy(key) end
            redraw(fm)
        end
        local function heading(text, x, cw, key, align)
            if cw <= 0 then return end
            p:text(text, x + inset, 0, cw - 2 * inset, c.text2, { size = 12, middle = h, align = align })
            if id == key then p:icon(reverse and "sort_down" or "sort_up", x + math.floor((cw - Style.size(10)) / 2), 0, Style.size(10)) end
            p:rect(x, dp(6), math.max(1, dp(1)), h - dp(12), c.stroke)
            p:hit(x, 0, cw, h, function() sortBy(key) end)
        end
        local at = Explorer.columnsAt(w, cols)
        local size_x, type_x, date_x = at.size, at.type, at.date
        local name_x = pad + (list.iconRoom and list:iconRoom() or dp(34))
        p:text(_("Name"), name_x, 0, dp(100), c.text2, { size = 12, middle = h })
        if id == "strcoll" or id == "natural" then
            p:icon(reverse and "sort_down" or "sort_up", name_x - inset + Style.q(1) - math.floor(Style.size(10) / 2), 0, Style.size(10))
        end
        p:hit(0, 0, date_x, h, function() sortBy(id == "natural" and "natural" or "strcoll") end)
        heading(_("Date modified"), date_x, dp(cols.date), "date")
        heading(_("Type"), type_x, dp(cols.type), "type")
        local own = collate.mandatory_func and id ~= "date"
        heading(own and collate.text or _("Size"), size_x, dp(cols.size), own and id or "size", "right")
        p:rect(0, h - math.max(1, dp(1)), w, math.max(1, dp(1)), c.stroke)
    end
    return Headings
end

---------------------------------------------------------------- left pane

--- What the pane lists: { { text, icon, path | tap }, { line = true }, … }
function Explorer.places(fm)
    local _ = require("gettext")
    local lfs = require("libs/libkoreader-lfs")
    local Device = require("device")
    local home = require("apps/filemanager/filemanagerutil").getHomeFolder()
    local out = {
        { text = _("Home"), icon = "home", path = home },
        { text = _("Recent"), icon = "history", tap = function() fm.history:onShowHist() end },
        { text = _("Favorites"), icon = "star", tap = function() fm.collections:onShowColl() end },
    }
    local seen = { [home] = true }
    local function folder(path, text)
        if seen[path] or lfs.attributes(path, "mode") ~= "directory" then return end
        seen[path] = true
        out[#out + 1] = { text = text or path:match("([^/]+)$") or path, icon = "file.folder", colour = true, path = path }
    end
    if fm.q and fm.q.root then -- what is in here is on every device
        folder(fm.q.root, "Q")
        folder(fm.q.root .. "/" .. require("apps/kos/qshare").FOLDER, _("Shared"))
    end
    -- folder shortcuts of the user
    local pins = {}
    for path, s in pairs(G_reader_settings:readSetting("folder_shortcuts") or {}) do
        if s.text then pins[#pins + 1] = { path = path, text = s.text, time = s.time or 0 } end
    end
    table.sort(pins, function(a, b) return a.time < b.time end)
    if #pins > 0 then out[#out + 1] = { line = true } end
    for _i, s in ipairs(pins) do folder(s.path, s.text) end
    -- the device; not when the reader is kept inside the home folder
    if not G_reader_settings:isTrue("lock_home_folder") then
        out[#out + 1] = { line = true }
        local base = Device.home_dir
        if base and base ~= "" and lfs.attributes(base, "mode") == "directory" then
            out[#out + 1] = { text = _("This device"), icon = "phone", path = base }
            seen[base] = true
            for _i, name in ipairs({ "Documents", "Download", "Downloads", "Books", "Pictures", "DCIM", "Music" }) do
                folder(base .. "/" .. name)
            end
        end
        local ok, has, sd = pcall(function() return Device:hasExternalSD() end)
        if ok and has and sd then out[#out + 1] = { text = _("SD card"), icon = "storage", path = sd } end
        out[#out + 1] = { text = _("All files"), icon = "storage", path = "/" }
    end
    if out[#out].line then table.remove(out) end
    return out
end

local Pane
local function paneClass()
    if Pane then return Pane end
    Pane = Style.panel():extend{ fm = nil, takes_all = false }
    function Pane:draw(p)
        local dp, c, fm = Style.dp, p.c, self.fm
        local w, h = self.width, self.height
        p:rect(0, 0, w, h, c.card)
        p:rect(w - math.max(1, dp(1)), 0, math.max(1, dp(1)), h, c.stroke)
        local y, row = 0, Style.q(1)
        for _, place in ipairs(Explorer.places(fm)) do
            if y + row > h then break end
            if place.line then
                p:rect(dp(12), y, w - dp(24), math.max(1, dp(1)), c.stroke)
            else
                if place.path and place.path == fm.file_chooser.path then
                    p:round(dp(5), y + dp(2), w - dp(10), row - dp(4), Style.size(4), c.pressed)
                    p:round(dp(5), y + dp(10), dp(3), row - dp(20), dp(1), c.accent)
                end
                p:labelled(place.icon, place.text, Style.inset(), y, w - 2 * Style.inset(), row, c.text, { size = 14 }, place.colour)
                p:hit(0, y, w, row, place.tap or function() fm.file_chooser:changeToPath(place.path) end)
                y = y + row
            end
        end
    end
    return Pane
end

---------------------------------------------------------------- the whole screen

--- The first time, the list is switched to plain rows with columns, as in Explorer. Covers are one tap away in View.
local function detailsOnce(fm)
    if G_reader_settings:isTrue("kos_win_details") and G_reader_settings:isTrue("kos_win_details_lists") then return end
    ui():nextTick(function() -- plugins are loaded after the layout
        if not fm.coverbrowser then return end
        if not G_reader_settings:isTrue("kos_win_details") then
            G_reader_settings:makeTrue("kos_win_details")
            fm.coverbrowser:setDisplayMode(nil)
        end
        if not G_reader_settings:isTrue("kos_win_details_lists") then -- History, Favorites and collections
            G_reader_settings:makeTrue("kos_win_details_lists")
            fm.coverbrowser.setupWidgetDisplayMode("history", nil)
            fm.coverbrowser.setupWidgetDisplayMode("collections", nil)
        end
    end)
end

--- Files leaves the full screen: a window with the same folder (apps/kos/fileswindow.lua), floating or beside others.
function Explorer.asWindow(fm, place, opts)
    return require("apps/kos/windows").place(require("apps/kos/fileswindow").open(fm.file_chooser.path), place, opts)
end

--- The button for UniOS's programs: Files makes room for the one that is chosen. nil: switched off.
function Explorer.appsButton(fm)
    local Drawer = require("apps/kos/appdrawer")
    return Drawer.enabled() and function()
        Drawer.pick(function(app) Drawer.open(app, Explorer.asWindow(fm, "tile")) end)
    end or nil
end

--- The bar at the bottom of Files, like that of the other windows. Held and moved, it pulls Files off the full screen.
function Explorer.windowBar(fm, width)
    local Geom = require("ui/geometry")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local function desktop() event("ShowAppLauncher") end
    local bar = require("apps/kos/wintitlebar"):new{
        width = width,
        title = Explorer.folderName(fm.path or fm.root_path or fm.file_chooser and fm.file_chooser.path),
        app = Style.pick(Style.apps(), { "files" })[1],
        show_parent = fm,
        maximized = true,
        on_apps = Explorer.appsButton(fm),
        on_split = function() Explorer.asWindow(fm, "tile") end,
        on_float = function() Explorer.asWindow(fm, "float") end,
        on_close = desktop,
    }
    local holder = InputContainer:new{ bar }
    holder.dimen = Geom:new{ x = 0, y = 0, w = width, h = bar:getHeight() }
    function holder:getSize() return self.dimen end
    function holder:setTitle(...) bar:setTitle(...) end
    --- Explorer.frame asks this before the list, which would take the finger as soon as it left the bar.
    function holder:takesPan(ev)
        local ges = ev.handler == "onGesture" and ev.args and ev.args[1]
        return ges and ges.ges == "pan" and ges.start_pos and self.dimen:contains(ges.start_pos) and self:pullOff(ges)
    end
    function holder:pullOff(ges)
        local from, pos = ges.start_pos, ges.pos
        if math.abs(pos.x - from.x) + math.abs(pos.y - from.y) < Style.dp(32) then return true end
        local ws = require("apps/kos/workspace"):getInstance()
        local r = require("apps/kos/docklayout").cascade(ws:area(), 0, 1)
        r.x = math.floor(pos.x - r.w * (from.x - self.dimen.x) / self.dimen.w)
        r.y = math.floor(pos.y - r.h + bar:getHeight() / 2)
        local pane = Explorer.asWindow(fm, "float", { want = r })
        pane.workspace:beginMove(pane, pos)
        return true
    end
    return holder
end

--- One more instance of Files that gives back what is chosen in it (apps/kos/choosefile.lua).
function Explorer.choose(request, callback) return require("apps/kos/choosefile").choose(request, callback) end

function Explorer.frame(fm, file_chooser)
    detailsOnce(fm)
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local s = sizes(fm)
    local list = VerticalGroup:new{
        align = "left",
        s.headings > 0 and headingsClass():new{ fm = fm, width = s.list_w, height = s.headings } or file_chooser,
        s.headings > 0 and file_chooser or nil,
    }
    local body = list
    if s.pane > 0 then
        body = HorizontalGroup:new{ align = "top", paneClass():new{ fm = fm, width = s.pane, height = s.body_h }, list }
    end
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local VerticalSpan = require("ui/widget/verticalspan")
    -- beside a bar at the left the whole window moves over; the taskbar keeps the width of the screen
    local window = VerticalGroup:new{ align = "left", allow_mirroring = false, fm.title_bar, body }
    fm._win_bar = nil
    if s.bottom and not s.lone and not fm.embedded then
        fm._win_bar = Explorer.windowBar(fm, s.w)
        table.insert(window, fm._win_bar)
    end
    if s.x > 0 then window = HorizontalGroup:new{ align = "top", allow_mirroring = false, HorizontalSpan:new{ width = s.x }, window } end
    local page = VerticalGroup:new{ align = "left", allow_mirroring = false }
    function page:handleEvent(ev)
        return fm._win_bar and fm._win_bar:takesPan(ev) or VerticalGroup.handleEvent(self, ev)
    end
    if s.y > 0 then table.insert(page, VerticalSpan:new{ width = s.y }) end
    table.insert(page, window)
    if s.bar > 0 then
        local rest = fm.dimen and fm.dimen.h or require("device").screen:getHeight()
        rest = rest - s.bar - s.y - s.h -- what a window docked at the bottom covers
        if rest > 0 then table.insert(page, VerticalSpan:new{ width = rest }) end
        table.insert(page, require("apps/kos/wintaskbar"):new{ width = s.screen_w })
    end
    return page
end

return Explorer
