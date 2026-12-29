--[[--
Choosing a file, several files, a folder or a name to save under: one more instance of Files with everything it can do,
plus a strip at the bottom with the name, the file types and the buttons.

    ChooseFile.choose(request, function(paths) … end)     paths: list of absolute paths, empty when nothing was chosen
    request = {
        mode = "open" | "save" | "folder" | "any",        any = a file or a folder; the default
        multiple = bool,                                  open and any: more than one file
        title = text, start = folder or file, name = suggested name (save),
        extensions = { "java", "kt" }, filter = fn(name) -> bool,   which files are shown; "All files" is one tap away
        hidden = bool,                                    show hidden files this time
        outside = fn(),                                   a button for files that are not on this device, e.g. in Drive
    }

Everything in UniOS that asks for a file uses it: ui/widget/pathchooser.lua becomes this window while the Windows look is
on. Other programs ask through files (ChooseFile.answer), IntelliJ for one:

    <data folder>/pick/<id>.request     the request as JSON, then UniOS is opened with "kos:pick/<id>"
    <data folder>/pick/<id>.answer      {"id": id, "paths": […]}, written when the window closes; the asker deletes both
    "kos:show/<percent-encoded path>"   opens Files where this file is, with the file marked

A tap on a file picks it, a second tap takes it. The top part is plain Lua, tested in tools/corridor/choosefile_test.lua.
]]

local ChooseFile = {}

---------------------------------------------------------------- pure

local MODES = { open = true, save = true, folder = true, any = true }

local function text(v) return type(v) == "string" and v ~= "" and v or nil end

--- A request as it is meant: known fields only, defaults filled in. JSON's null and wrong types count as missing.
function ChooseFile.request(r)
    r = type(r) == "table" and r or {}
    local ext
    if type(r.extensions) == "table" then
        for _, e in ipairs(r.extensions) do
            e = text(e) and e:lower():gsub("^%*?%.", "")
            if e and e ~= "" and e ~= "*" then ext = ext or {} ext[#ext + 1] = e end
        end
    end
    local mode = MODES[r.mode] and r.mode or "any"
    return {
        mode = mode, multiple = r.multiple == true and (mode == "open" or mode == "any"), title = text(r.title),
        start = text(r.start), name = text(r.name), extensions = ext,
        filter = type(r.filter) == "function" and r.filter or nil, hidden = r.hidden == true,
        outside = type(r.outside) == "function" and r.outside or nil,
    }
end

--- Does a file name end in one of the endings? Without endings every name does.
function ChooseFile.matches(name, extensions)
    if not extensions then return true end
    name = name:lower()
    for _, e in ipairs(extensions) do
        if #name > #e + 1 and name:sub(-#e - 1) == "." .. e then return true end
    end
    return false
end

--- The name a file is saved under, or nil when it can't be one. Without an ending it gets the first one asked for.
function ChooseFile.saveName(name, extensions)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or name == "." or name == ".." or name:find("[/%z\1-\31]") then return nil end
    if extensions and not name:find("%.[^%.]+$") then name = name:gsub("%.$", "") .. "." .. extensions[1] end
    return name
end

local function join(folder, name) return (folder == "/" and "" or folder) .. "/" .. name end

--- What the main button gives now: a list of paths, or nil when it can't be pressed yet.
-- picked = the files picked, in order; folder = the folder shown; name = the name to save under.
function ChooseFile.result(request, folder, picked, name)
    if request.mode == "folder" then return { folder } end
    if request.mode == "save" then
        name = ChooseFile.saveName(name, request.extensions)
        return name and { join(folder, name) } or nil
    end
    if #picked > 0 then
        local out = {}
        for i, p in ipairs(picked) do out[i] = p end
        return out
    end
    return request.mode == "any" and { folder } or nil
end

--- A tap on a file. Returns the new list of picked files, and whether that tap takes it.
function ChooseFile.tap(request, picked, path)
    if request.mode == "folder" then return picked, false end
    local out, had = {}, false
    for _, p in ipairs(picked) do
        if p == path then had = true elseif request.multiple then out[#out + 1] = p end
    end
    if had and not request.multiple then return { path }, true end
    if not had then out[#out + 1] = path end
    return out, false
end

--- The path in "kos:show/<percent-encoded path>".
function ChooseFile.decode(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

---------------------------------------------------------------- on the device

local Style = require("apps/kos/winstyle")

local function ui() return require("ui/uimanager") end
local function exists(path) return require("libs/libkoreader-lfs").attributes(path, "mode") end

--- The nearest folder that exists, and the file in it that was meant.
local function startFolder(path)
    local last = G_reader_settings:readSetting("kos_choose_last")
    path = path or type(last) == "string" and last or require("apps/filemanager/filemanagerutil").getHomeFolder()
    local file = exists(path) == "file" and path or nil
    while path ~= "" and exists(path) ~= "directory" do path = path:match("^(.*)/[^/]*$") or "" end
    return path == "" and "/" or path, file
end

local function defaultTitle(r)
    local _ = require("gettext")
    if r.mode == "save" then return _("Save as") end
    if r.mode == "folder" then return _("Choose a folder") end
    if r.mode == "any" then return _("Choose a file or folder") end
    return r.multiple and _("Choose files") or _("Choose a file")
end

-- the tick in front of a picked file
local tick
local function tickIcon()
    if tick then return tick end
    tick = require("ui/widget/widget"):new{}
    function tick:getSize() return require("ui/geometry"):new{ w = Style.dp(24), h = Style.dp(24) } end
    function tick:paintTo(bb, x, y) Style.checkBox(bb, x + Style.dp(3), y + Style.dp(3), Style.dp(18), true, true) end
    return tick
end

local Strip
--- The strip below the list. In a narrow window it has two rows.
local function stripClass()
    if Strip then return Strip end
    Strip = Style.panel():extend{ takes_all = true }

    function Strip.heightFor(width) return width < Style.dp(520) and Style.dp(92) or Style.dp(50) end

    local function button(p, x, y, w, h, label, main, off, tap)
        local dp, c = Style.dp, p.c
        if main and not off then p:card(x, y, w, h, dp(4), c.accent, c.accent)
        else p:card(x, y, w, h, dp(4), c.button, c.stroke) end
        local white = Style.dark() and { 0, 0, 0 } or { 255, 255, 255 }
        p:text(label, x + dp(4), y, w - dp(8), main and not off and white or off and c.pill or c.text, { size = 14, middle = h, align = "center" })
        p:hit(x, y, w, h, not off and tap or function() end)
    end

    function Strip:draw(p)
        local _ = require("gettext")
        local dp, c, job = Style.dp, p.c, self.job
        local w, r = self.width, job.request
        p:rect(0, 0, w, self.height, c.card)
        p:rect(0, 0, w, math.max(1, dp(1)), c.stroke)
        local narrow = w < dp(520)
        local pad, h = dp(8), dp(40)
        local bw = narrow and math.floor((w - 3 * pad) / 2) or dp(118)
        local right = w - pad
        local by = narrow and self.height - pad - h or math.floor((self.height - h) / 2)
        local result = job:result()
        local label = r.mode == "save" and _("Save") or (r.mode == "folder" or r.mode == "any" and #job.picked == 0) and _("Choose this folder")
            or r.multiple and #job.picked > 1 and require("ffi/util").template(_("Choose (%1)"), #job.picked) or _("Choose")
        if not narrow then bw = math.max(bw, p:measure(label, { size = 14 }) + dp(24)) end
        button(p, right - bw, by, bw, h, label, true, not result, function() job:confirm() end)
        button(p, right - 2 * bw - pad, by, bw, h, _("Cancel"), false, false, function() job:finish({}) end)
        if not narrow then right = right - 2 * bw - 2 * pad end

        local y = narrow and pad or by
        if job:filtered() then
            local types = job.all and _("All files") or r.extensions and "*." .. table.concat(r.extensions, " *.") or _("Matching files")
            local tw = math.min(p:measure(types, { size = 13 }) + dp(34), math.floor(w * 0.34))
            p:card(right - tw, y, tw, h, dp(4), c.field, c.stroke)
            p:text(types, right - tw + dp(8), y, tw - dp(28), c.text, { size = 13, middle = h })
            p:icon("sort_down", right - dp(18), y + math.floor((h - Style.size(10)) / 2), Style.size(10))
            p:hit(right - tw, y, tw, h, function() job:toggleAll() end)
            right = right - tw - pad
        end
        local shown, left = job:label(), pad
        if r.outside then
            p:card(left, y, dp(42), h, dp(4), c.button, c.stroke)
            p:icon("phone", left + dp(12), y + math.floor((h - dp(18)) / 2), dp(18))
            p:hit(left, y, dp(42), h, function() job:outside() end)
            left = left + dp(42) + pad
        end
        p:card(left, y, right - left, h, dp(4), c.field, c.stroke)
        p:text(shown or r.mode == "save" and _("File name") or _("Name or path"), left + Style.size(10), y, right - left - dp(20), shown and c.text or c.text2, { size = 14, middle = h })
        p:hit(left, y, right - left, h, function() job:typeName() end)
    end
    return Strip
end

local Job = {}
Job.__index = Job

function Job:folder() return self.view.file_chooser.path end
function Job:result() return ChooseFile.result(self.request, self:folder(), self.picked, self.name) end
function Job:filtered() return self.request.extensions ~= nil or self.request.filter ~= nil end
function Job:redraw() ui():setDirty(self.window, "ui") end

--- What stands in the name field, or nil.
function Job:label()
    if self.request.mode == "save" then return self.name end
    if self.request.mode == "folder" or #self.picked == 0 then
        return self.request.mode ~= "open" and self:folder() or nil
    end
    local names = {}
    for i, p in ipairs(self.picked) do names[i] = p:match("([^/]+)$") end
    return table.concat(names, ", ")
end

function Job:shows(name)
    if self.all then return true end
    local r = self.request
    if r.filter and not r.filter(name) then return false end
    return ChooseFile.matches(name, r.extensions)
end

--- Called for each row: the picked ones get a tick; files are grey where only a folder can be chosen.
function Job:mark(item)
    if not item.is_file then return end
    if self.request.mode == "folder" then item.dim = true end
    for _, p in ipairs(self.picked) do
        if p == item.path then item.state = tickIcon() end
    end
end

function Job:tapped(path)
    local take
    if self.request.mode == "save" then
        self.name = path:match("([^/]+)$")
    else
        self.picked, take = ChooseFile.tap(self.request, self.picked, path)
        if take then return self:confirm() end
    end
    local chooser = self.view.file_chooser
    for _, item in ipairs(chooser.item_table) do
        if item.is_file then
            item.state = require("apps/kos/winexplorer").rowIcon((require("apps/kos/winexplorer").kind(item.path)))
            self:mark(item)
        end
    end
    chooser:updateItems(1, true)
    self:redraw()
end

function Job:toggleAll()
    self.all = not self.all
    self.view.file_chooser:refreshPath()
    self:redraw()
end

--- The name typed in: a name to save under, or a file or folder to go to.
function Job:typeName()
    local _ = require("gettext")
    local dialog
    local save = self.request.mode == "save"
    local function done()
        local typed = dialog:getInputText():gsub("^%s+", ""):gsub("%s+$", "")
        ui():close(dialog)
        if typed == "" then return end
        if save and not typed:find("/") then
            self.name = typed
            return self:redraw()
        end
        if typed:sub(1, 1) == "~" then typed = require("apps/filemanager/filemanagerutil").getHomeFolder() .. typed:sub(2) end
        local path = typed:sub(1, 1) == "/" and typed or join(self:folder(), typed)
        local dir, name = path:match("^(.*)/([^/]+)/*$")
        dir = dir == "" and "/" or dir
        local mode = exists(path)
        if mode == "directory" then return self.view.file_chooser:changeToPath(path) end
        if not (dir and exists(dir) == "directory") or not (mode == "file" or save) then
            return ui():show(require("ui/widget/infomessage"):new{ text = _("Not found:") .. "\n" .. path, icon = "notice-warning" })
        end
        self.view.file_chooser:changeToPath(dir, mode == "file" and path or nil)
        if save then self.name = name return self:redraw() end
        if self.request.mode ~= "folder" then
            self.picked = {}
            self:tapped(require("ffi/util").realpath(path) or path)
        end
    end
    dialog = require("ui/widget/inputdialog"):new{
        title = save and _("File name") or _("Name or path"),
        input = save and self.name or "",
        input_hint = not save and self:folder() or nil,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() ui():close(dialog) end },
            { text = _("OK"), is_enter_default = true, callback = done },
        }},
    }
    ui():show(dialog)
    dialog:onShowKeyboard()
end

function Job:confirm()
    local paths = self:result()
    if not paths then return end
    local mode = self.request.mode == "save" and exists(paths[1])
    if mode then
        local _ = require("gettext")
        local name = paths[1]:match("([^/]+)$")
        if mode ~= "file" then
            return ui():show(require("ui/widget/infomessage"):new{
                text = require("ffi/util").template(_("%1 is a folder. Choose another name."), name), icon = "notice-warning" })
        end
        return ui():show(require("ui/widget/confirmbox"):new{
            text = require("ffi/util").template(_("%1 already exists. Replace it?"), name),
            ok_text = _("Replace"),
            ok_callback = function() self:finish(paths) end,
        })
    end
    self:finish(paths)
end

--- On to the other way of choosing, which answers in place of this one.
function Job:outside()
    self.callback = self.request.outside
    self:finish({})
end

--- Closes the window and hands over the paths, once.
function Job:finish(paths)
    if self.done then return end
    self.done = true
    if #paths > 0 then G_reader_settings:saveSetting("kos_choose_last", self:folder()) end
    self.view:close()
    ui():close(self.window)
    if self.request.mode == "save" and paths[1] then require("apps/kos/filegate").chosen(paths[1]) end -- picking it is the permission
    self.callback(paths)
end

--- The window, not shown yet: for code that shows it itself.
function ChooseFile.window(request, callback)
    local r = ChooseFile.request(request)
    local folder, file = startFolder(r.start)
    local job = setmetatable({ request = r, callback = callback, picked = {}, name = r.name }, Job)
    if file and r.mode == "save" then job.name = job.name or file:match("([^/]+)$")
    elseif file and r.mode ~= "folder" then job.picked = { file } end
    local view = require("apps/kos/filesview").new{
        path = folder, show_hidden = r.hidden or nil,
        file_filter = function(name) return job:shows(name) end,
        on_file = function(path) job:tapped(path) end,
        on_path = function() if job.window then job:redraw() end end,
        mark = function(item) job:mark(item) end,
    }
    view.focused_file = file
    job.view = view
    local AppWindow = require("apps/kos/appwindow")
    job.window = require("apps/kos/subscreen").outside(AppWindow.new, AppWindow, {
        title = r.title or defaultTitle(r),
        in_switcher = false, home_button = false, choosing = job, edge = true,
        kos_app = Style.pick(Style.apps(), { "files" })[1],
        build = function(win, width, height)
            local class = stripClass()
            local h = class.heightFor(width)
            return require("ui/widget/verticalgroup"):new{ align = "left", allow_mirroring = false,
                view:build(win, width, height - h), class:new{ job = job, width = width, height = h } }
        end,
    })
    -- closed in any other way (Back, the close button, UIManager:close): nothing was chosen
    function job.window:onCloseWidget()
        AppWindow.onCloseWidget(self)
        ui():nextTick(function() job:finish({}) end)
    end
    return job.window
end

function ChooseFile.choose(request, callback)
    local window = ChooseFile.window(request, callback)
    require("apps/kos/subscreen").outside(ui().show, ui(), window)
    return window
end

--- KOReader's PathChooser with its options, as this window.
function ChooseFile.fromPathChooser(o)
    local files, folders = o.select_file ~= false, o.select_directory ~= false
    return ChooseFile.window({
        mode = files and folders and "any" or files and "open" or "folder",
        title = type(o.title) == "string" and o.title or nil,
        start = o.path,
        filter = o.show_files == false and function() return false end or o.file_filter,
    }, function(paths)
        if paths[1] and o.onConfirm then o.onConfirm(paths[1]) end
    end)
end

---------------------------------------------------------------- requests of other programs

local function pickFolder() return require("datastorage"):getDataDir() .. "/pick/" end

--- Answers <id>.request with <id>.answer. false = there is no such request.
function ChooseFile.answer(id)
    if not id:match("^[%w_%-]+$") then return false end
    local f = io.open(pickFolder() .. id .. ".request", "r")
    if not f then return false end
    local raw = f:read("*a")
    f:close()
    local JSON = require("json")
    local ok, request = pcall(JSON.decode, raw)
    if not ok or type(request) ~= "table" then return false end
    ChooseFile.choose(request, function(paths)
        local out = pickFolder() .. id .. ".answer"
        -- an empty Lua table would be written as {}
        local list = {}
        for i, p in ipairs(paths) do list[i] = JSON.encode(p) end
        local a = io.open(out .. ".part", "w")
        if not a then return end
        a:write('{"id": ' .. JSON.encode(id) .. ', "paths": [' .. table.concat(list, ", ") .. "]}\n")
        a:close()
        os.rename(out .. ".part", out)
    end)
    return true
end

--- Files where `path` is, with the file marked.
function ChooseFile.show(path)
    local mode = exists(path)
    if not mode then
        return ui():show(require("ui/widget/infomessage"):new{ text = require("gettext")("Not found:") .. "\n" .. path, icon = "notice-warning" })
    end
    local folder, file = startFolder(path)
    local fm = package.loaded["apps/filemanager/filemanager"]
    fm = fm and fm.instance
    if not fm or require("apps/kos/fileswindow").wanted(Style.pick(Style.apps(), { "files" })[1]) then
        return require("apps/kos/fileswindow").open(folder, file)
    end
    Style.open(Style.pick(Style.apps(), { "files" })[1])
    -- That goes to the home folder, a few turns later when the desktop has to close first: go on from there.
    ui():tickAfterNext(function()
        ui():tickAfterNext(function()
            if fm == package.loaded["apps/filemanager/filemanager"].instance then fm.file_chooser:changeToPath(folder, file) end
        end)
    end)
end

--- What Android opened UniOS with. true = it was one of ours.
function ChooseFile.intent(uri)
    local id = uri:match("^kos:pick/(.+)$")
    if id then ChooseFile.answer(id) return true end
    local path = uri:match("^kos:show/(.+)$")
    if path then ChooseFile.show(ChooseFile.decode(path)) return true end
    return false
end

return ChooseFile
