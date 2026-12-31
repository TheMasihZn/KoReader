-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The ways to open a file that are not an app of UniOS: run it in a sandbox, IntelliJ, the text editor, a look inside, a
program of the user, another Android app. Their names are the words in the `open` column of the shared list
(apps/kos/filetypes.lua); apps/kos/filehandlers.lua decides which one a tap uses.

What needs Android goes to the screen zn.masih.apps.OpenFileActivity of the same APK, with the file and the way.
]]
local Programs = require("apps/kos/claudeprograms")
local _ = require("gettext")

local OpenFile = {}

local SCREEN = "zn.masih.apps.OpenFileActivity"

--- Ways that are offered for any file, also when its type is unknown.
OpenFile.ANY = { "text", "inside", "ide", "run", "android" }

local function say(text)
    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = text, icon = "notice-warning" })
end

--- A path as text that every JNI version can carry.
function OpenFile.encode(path)
    return (path:gsub("[^%w%-%._~/]", function(c) return ("%%%02X"):format(c:byte()) end))
end

local function onAndroid() return require("device"):isAndroid() end

local function android(how, file, program)
    return function()
        local full = require("ffi/util").realpath(file) or file
        local extras = { ["zn.masih.apps.FILE"] = OpenFile.encode(full), ["zn.masih.apps.HOW"] = how }
        if program then extras["zn.masih.apps.PROGRAM"] = program end
        if not Programs.screen(SCREEN, extras) then say(_("This file could not be opened that way. Update UniOS and try again.")) end
    end
end

local function isZip(file)
    local f = io.open(file, "rb")
    local sig = f and f:read(4)
    if f then f:close() end
    return sig == "PK\3\4"
end

local function editor()
    local FM, Reader = package.loaded["apps/filemanager/filemanager"], package.loaded["apps/reader/readerui"]
    local ui = Reader and Reader.instance or FM and FM.instance
    return ui and ui.texteditor
end

--- What is in a ZIP too big to go into; a tap takes one file out and opens it like any other.
local function listed(file)
    if not isZip(file) then return say(_("This file cannot be opened from the inside.")) end
    local Archiver = require("ffi/archiver")
    local util = require("util")
    local name = file:match("[^/]*$")
    local arc = Archiver.Reader:new()
    if not arc:open(file) then return say(_("This file cannot be read as an archive.")) end
    local entries = {}
    for e in arc:iterate() do
        if e.mode == "file" then entries[#entries + 1] = { path = e.path, size = e.size } end
    end
    arc:close()
    table.sort(entries, function(a, b) return a.path < b.path end)
    local dir = require("datastorage"):getDataDir() .. "/cache/taken"
    local function take(path)
        local out = dir .. "/" .. path:match("[^/\\]*$"):gsub("^%.+", "")
        require("ffi/util").purgeDir(dir)
        util.makePath(dir)
        local again = Archiver.Reader:new()
        local ok = again:open(file) and again:extractToPath(path, out)
        again:close()
        if not ok then return say(_("This file could not be taken out of the archive.")) end
        local FM, Reader = package.loaded["apps/filemanager/filemanager"], package.loaded["apps/reader/readerui"]
        local ui = Reader and Reader.instance or FM and FM.instance
        if ui then require("apps/filemanager/filemanagerutil").openFile(ui, out) end
    end
    require("apps/kos/listwindow").list{
        title = name,
        subtitle = #entries .. " " .. _("files"),
        items = function()
            local items = {}
            for i, e in ipairs(entries) do
                items[i] = { text = e.path, mandatory = e.size and util.getFriendlySize(e.size) or nil, callback = function() take(e.path) end }
            end
            return items
        end,
    }
end

--- One way to open `file`, or nil when it can't work here: { title, open, runs }.
-- `runs`: it starts a program, so it needs a tap on the file or on this choice.
-- `ui`: the Files it is opened from, for a way that stays in it.
function OpenFile.choice(action, file, ui)
    if action == "text" then
        if isZip(file) or not editor() then return nil end
        return { title = _("Text editor"), open = function() editor():openFile(file) end }
    elseif action == "inside" then
        local Packages = require("apps/kos/packages")
        return Packages.can(file) and { title = _("Look inside"), open = function() Packages.enter(file, ui, function() listed(file) end) end } or nil
    elseif not onAndroid() then
        return nil
    elseif action == "run" then
        return { title = _("Run in a sandbox"), open = android("run", file), runs = true }
    elseif action == "ide" then
        return { title = _("IntelliJ"), open = android("ide", file) }
    elseif action == "vlc" then
        return { title = "VLC", open = android("vlc", file) }
    elseif action == "android" then
        return { title = file:lower():match("%.apk$") and _("Install") or _("Another Android app"), open = android("android", file) }
    elseif action == "apkproject" then
        return { title = _("Take apart as an IntelliJ project"), open = android("apkproject", file) }
    end
    local name = action:match("^program:([a-z0-9][a-z0-9%-]*)$")
    for _i, p in ipairs(name and Programs.list() or {}) do
        if p.name == name then return { title = p.label, open = android("program", file, p.project), runs = true } end
    end
end

--- The user's own programs as ways to open `file`.
function OpenFile.programs(file)
    local out = {}
    if not onAndroid() then return out end
    for _i, p in ipairs(Programs.list()) do
        local c = OpenFile.choice("program:" .. p.name, file)
        c.id = "program:" .. p.name
        out[#out + 1] = c
    end
    return out
end

return OpenFile
