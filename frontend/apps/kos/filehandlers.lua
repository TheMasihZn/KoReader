-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS "Open with": apps claim file types.

    local FileHandlers = require("apps/kos/filehandlers")
    FileHandlers:register{
        id = "sheets",                       -- unique
        title = _("Sheets"),                 -- shown in "Open with"
        extensions = { "csv", "tsv", "xlsx" },
        open = function(file) … end,        -- usually opens an AppWindow
    }

Registering a type:
* makes those files visible in the file browser (even if no reader supports them),
* opens them with the app when tapped (if several apps claim a type, you choose),
* adds "Open with…" to the long-press menu of those files.

Register from your plugin's init() (not at the top of main.lua), so it works
whatever order plugins load in. Registering the same id again replaces it.

Which app comes first for a type, and types that no app registers, are in the shared list (apps/kos/filetypes.lua).
A tap opens a listed type with the first way that works; a type nobody knows asks, and can remember the answer.
Running a program needs a tap on the file itself (FileHandlers.tap): "next file", QUI and the like get the question.
]]

local ButtonDialog = require("ui/widget/buttondialog")
local DocumentRegistry = require("document/documentregistry")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local FileTypes = require("apps/kos/filetypes")
local OpenFile = require("apps/kos/openfile")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

local FileHandlers = {
    handlers = {}, -- id -> handler
}

local function suffix(file)
    return type(file) == "string" and util.getFileNameSuffix(file):lower() or ""
end

--- Reads the first 512 bytes of a file for `.record` header / content type detection.
local function readHead(file)
    if type(file) ~= "string" then return nil end
    local f = io.open(file, "rb")
    if not f then return nil end
    local head = f:read(512)
    f:close()
    return head
end

--- Centralized file-type detection (uses RecordHeader: header `type:` -> signature -> extension).
function FileHandlers.detectType(file)
    local ok, RH = pcall(require, "apps/kos/recordheader")
    if not ok then return suffix(file) end
    local ext = suffix(file)
    -- Only peek file head for `.record` or unknown extensions (zero I/O overhead on normal books)
    local head = (ext == "record" or ext == "") and readHead(file) or nil
    return RH.detectType(file, head)
end

--- Lists all custom extensions and type ids registered in this centralized APK.
function FileHandlers:listTypes()
    local out = {}
    for id, h in pairs(self.handlers) do
        out[#out + 1] = { id = id, title = h.title, extensions = h.extensions }
    end
    table.sort(out, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return out
end

function FileHandlers:register(handler)
    assert(handler.id and handler.open and handler.extensions, "FileHandlers: id, extensions and open are required")
    local exts = {}
    for _, e in ipairs(handler.extensions) do exts[e:lower()] = true end
    handler._exts = exts
    self.handlers[handler.id] = handler
end

function FileHandlers:unregister(id)
    self.handlers[id] = nil
end

--- Handlers for a file, sorted by title. Also resolves `.record` files declaring `type: <ext>`.
function FileHandlers:forFile(file)
    local ext = suffix(file)
    local detected = (ext == "record") and FileHandlers.detectType(file) or nil
    local list = {}
    for _, h in pairs(self.handlers) do
        if h._exts[ext] or (detected and (h._exts[detected] or h.id == detected)) then
            table.insert(list, h)
        end
    end
    table.sort(list, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return list
end

function FileHandlers:openWith(handler, file)
    local ok, err = pcall(handler.open, file)
    if not ok then
        logger.err("FileHandlers:", handler.id, "failed to open", file, err)
        local InfoMessage = require("ui/widget/infomessage")
        UIManager:show(InfoMessage:new{
            text = _("Could not open the file:") .. "\n" .. tostring(err),
            icon = "notice-warning",
        })
    end
end

--- Every way to open a file, best first: { { id, title, open = function() end, runs = bool } }.
-- `document` opens it in the reader (nil when the reader can't). `all` adds the ways that work for any file.
-- Second result: how many of them belong to this type.
-- `ui`: the Files it is opened from.
function FileHandlers:choices(file, document, all, ui)
    local entry = FileTypes.find(file)
    local list, seen = {}, {}
    local function add(id, choice)
        if choice and not seen[id] then
            seen[id] = true
            choice.id = id
            list[#list + 1] = choice
        end
    end
    local function app(h) return { title = h.title, open = function() self:openWith(h, file) end } end
    for _, action in ipairs(entry and entry.open or {}) do
        local h = self.handlers[action:match("^app:(.+)$") or ""]
        if h then add(action, app(h))
        elseif action == "document" then
            add(action, document and { title = _("Open as a document"), open = document })
        else add(action, OpenFile.choice(action, file, ui)) end
    end
    for _, h in ipairs(self:forFile(file)) do add("app:" .. h.id, app(h)) end
    if document then add("document", { title = _("Open as a document"), open = document }) end
    local own = #list
    if all then
        for _, action in ipairs(OpenFile.ANY) do add(action, OpenFile.choice(action, file, ui)) end
    end
    return list, own
end

--- Asks what to open a file with. "Always" writes the answer into the user's list of types.
function FileHandlers:ask(file, document, ui)
    local CheckButton = require("ui/widget/checkbutton")
    local list, own = self:choices(file, document, true, ui)
    local _entry, ext = FileTypes.find(file)
    if not _entry then ext = suffix(file) end
    if ext == "" then ext = nil end
    local dialog, always
    local function choose(c)
        UIManager:close(dialog)
        if always and always.checked and not FileTypes.setDefault(ext, c.id) then
            local InfoMessage = require("ui/widget/infomessage")
            UIManager:show(InfoMessage:new{ text = _("Your choice could not be saved in:") .. "\n" .. FileTypes.userFile(), icon = "notice-warning" })
        end
        c.open()
    end
    local buttons = {}
    for _i, c in ipairs(list) do
        buttons[#buttons + 1] = {{ text = c.title, callback = function() choose(c) end }}
    end
    local programs = OpenFile.programs(file)
    if #programs > 0 then
        buttons[#buttons + 1] = {{ text = _("One of my programs…"), callback = function()
            local sub, rows = nil, {}
            for _i, c in ipairs(programs) do
                rows[#rows + 1] = {{ text = c.title, callback = function() UIManager:close(sub); choose(c) end }}
            end
            sub = ButtonDialog:new{ title = _("Open with…"), buttons = rows, rows_per_page = 8 }
            UIManager:show(sub)
        end }}
    end
    local name = file:match("([^/]+)$") or file
    dialog = ButtonDialog:new{
        title = (own > 0 and _("Open with…") or _("UniOS does not know this type yet. Open with…")) .. "\n" .. name,
        buttons = buttons,
    }
    if ext then
        always = CheckButton:new{ text = _("Always for files that end in ") .. "." .. ext, checked = false, parent = dialog }
        dialog:addWidget(always)
    end
    UIManager:show(dialog)
end

--- Opens a file with the first way that works, or asks. Returns false when only the reader is left.
function FileHandlers:open(file, document, ui)
    local list, own = self:choices(file, document, nil, ui)
    if own == 0 then return false end
    local first = list[1]
    if own == 1 and first.id == "document" then return false end
    -- Without a line in the list the apps are equals: ask, as before.
    local known = FileTypes.find(file)
    if first.runs and not self.tapped or not known and own > 1 then
        self:ask(file, document, ui)
    else
        first.open()
    end
    return true
end

--- A file another Android app hands over. Returns false when it is one for the reader.
function FileHandlers:openShared(file)
    local readable = DocumentRegistry:getProviders(file) ~= nil
    local document = readable and function() require("apps/reader/readerui"):doShowReader(file) end or nil
    if self:open(file, document) then return true end
    if readable then return false end
    self:ask(file)
    return true
end

--- filemanagerutil.openFile for a tap on the file itself: only this may start a program.
function FileHandlers.tap(ui, file, ...)
    FileHandlers.tapped = true
    local ok, err = pcall(filemanagerutil.openFile, ui, file, ...)
    FileHandlers.tapped = nil
    if not ok then error(err, 0) end
end

-- Hook into KOReader once.
if not FileHandlers._installed then
    FileHandlers._installed = true

    -- Show claimed and listed file types in the file browser.
    local orig_hasProvider = DocumentRegistry.hasProvider
    DocumentRegistry.hasProvider = function(registry, file, mimetype, include_aux)
        if orig_hasProvider(registry, file, mimetype, include_aux) then return true end
        return file ~= nil and (FileTypes.find(file) ~= nil or #FileHandlers:forFile(file) > 0)
    end

    local orig_openFile = filemanagerutil.openFile
    if type(orig_openFile) == "function" then
    filemanagerutil.openFile = function(ui, file, ...)
        if ui and ui.on_file then return orig_openFile(ui, file, ...) end -- a window that chooses a file: a tap picks it
        local args = { n = select("#", ...), ... }
        local document
        if orig_hasProvider(DocumentRegistry, file) then
            document = function() orig_openFile(ui, file, unpack(args, 1, args.n)) end
        end
        if FileHandlers:open(file, document, ui) then return end
        if not document and not orig_hasProvider(DocumentRegistry, file, nil, true) then return FileHandlers:ask(file, nil, ui) end
        return orig_openFile(ui, file, ...)
    end
    end
end

--- Adds "Open with…" to the long-press menu of a FileManager.
function FileHandlers:addFileDialogButton(fm)
    if not (fm and fm.addFileDialogButtons) then return end
    fm:addFileDialogButtons("kos_open_with", function(file, is_file)
        -- A program can also be a folder. Books have KOReader's own "Open with…".
        local known = FileTypes.find(file) or is_file and #FileHandlers:forFile(file) > 0
        if not known and (not is_file or DocumentRegistry:hasProvider(file)) then return end
        return {{
            text = _("Open with…"),
            callback = function()
                local fc = fm.file_chooser
                if fc and fc.file_dialog then UIManager:close(fc.file_dialog) end
                local document
                if is_file and DocumentRegistry:getProviders(file) then
                    document = function() require("apps/reader/readerui"):showReader(file) end
                end
                self:ask(file, document)
            end,
        }}
    end)
end

return FileHandlers
