-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The documentation of UniOS: one .md page for every part, with its source code in it (functions/docPages.function).

The pages are made by tools/docs.py and come as frontend/apps/kos/docs.zip. They are put into <Q>/docs, where IntelliJ, Files and every
other device of the person find them. Any menu, button or program leads to its own page: a function knows the source file it was written in,
and where.tsv says which page that file belongs to. A file without a page gets one at that moment, from its own text.

    Docs.folder()             <Q>/docs
    Docs.install(done)        puts the pages there, a few at a time; done() when they are (at once when they are already)
    Docs.open(page)           opens a page: "animator.md", a path, or nil for the main one, UniOS.md
    Docs.openFor(callback)    the page of whatever wrote this function
    Docs.hold(callback)       what a long press on something without one of its own does, or nil
    Docs.openApp(app)         the page of a program
    Docs.pageOf(where, file)  pure: the page of a source file, or nil
    Docs.sourceOf(fn)         the source file of a function, and its line
]]
local Docs = { MAIN = "UniOS.md", PAGES = { "frontend/apps/kos/docs.zip", "frontend/apps/kos/docsOwn.zip" } }

--- Files that only pass on what others gave them: the function inside is the one that is meant.
local PASSES = {}
for name in ("contextmenu winstyle listwindow programgrid appicons appdrawer winstart"):gmatch("%S+") do PASSES["frontend/apps/kos/" .. name .. ".lua"] = true end

--- Programs of KOReader's own and of Android: where their work is done.
local PROGRAMS = {
    files = "frontend/apps/kos/winexplorer.lua", history = "frontend/apps/filemanager/filemanagerhistory.lua", favorites = "frontend/apps/filemanager/filemanagercollection.lua",
    collections = "frontend/apps/filemanager/filemanagercollection.lua", search = "frontend/apps/kos/usearch.lua", dictionary = "frontend/apps/reader/modules/readerdictionary.lua",
    wikipedia = "frontend/apps/reader/modules/readerwikipedia.lua", windows = "frontend/apps/kos/workspace.lua", assistant = "frontend/apps/kos/assistslot.lua",
    continue = "frontend/apps/reader/readerui.lua",
}

--- "@./frontend/ui/x.lua", "@/data/…/plugins/a.koplugin/main.lua" -> "frontend/ui/x.lua", "plugins/a.koplugin/main.lua"
function Docs.place(source)
    local s = source:gsub("^@", ""):gsub("\\", "/"):gsub("^%./", "")
    return s:match("^.*/(plugins/[^/]+%.koplugin/.+)$") or s:match("^.*/(frontend/.+)$") or s
end

function Docs.sourceOf(fn, deep)
    if type(fn) ~= "function" then return nil end
    local info = debug.getinfo(fn, "S")
    if not info or info.what == "C" then return nil end
    local file = Docs.place(info.source)
    if PASSES[file] and (deep or 0) < 3 then
        for i = 1, 60 do
            local name, value = debug.getupvalue(fn, i)
            if not name then break end
            local inner = type(value) == "function" and (name == "fn" or name == "callback" or name == "tap") and value
                or type(value) == "table" and (name == "it" or name == "item" or name == "b" or name == "o") and rawget(value, "callback")
            local f, line = Docs.sourceOf(inner, (deep or 0) + 1)
            if f and not PASSES[f] then return f, line end
        end
    end
    return file, info.linedefined
end

--- where = { [source file] = page }
function Docs.pageOf(where, file)
    if where[file] then return where[file] end
    local plugin = file:match("^(plugins/[^/]+%.koplugin/)")
    return plugin and where[plugin .. "main.lua"] or nil
end

function Docs.readWhere(text)
    local out = {}
    for file, page in (text or ""):gmatch("([^\t\r\n]+)\t([^\t\r\n]+)") do out[file] = page end
    return out
end

---------------------------------------------------------------- on the device

local function read(path)
    local f = io.open(path, "rb")
    local text = f and f:read("*a")
    if f then f:close() end
    return text
end

function Docs.folder() return require("apps/kos/qfractal").here() .. "/docs" end

--- The pages that came with this UniOS, said in one line: it differs when any of them does.
local function edition()
    local lfs, out = require("libs/libkoreader-lfs"), {}
    for _i, zip in ipairs(Docs.PAGES) do
        local a = lfs.attributes(zip)
        if a then
            local f = io.open(zip, "rb")
            f:seek("end", -math.min(a.size, 65536)) -- the list at the end of a ZIP holds a checksum of every file
            out[#out + 1] = a.size .. " " .. require("ffi/sha2").md5(f:read("*a"))
            f:close()
        end
    end
    return table.concat(out, " ")
end

--- Main pages of earlier versions. A page that is still the same as one of these was never touched by its owner.
local SHIPPED = { ["65e28d522597ccec664e3d61931f2ae4"] = true, ["5b4769c00bcb1a91165175320b2d672e"] = true }
local function owned(path) return not SHIPPED[require("ffi/sha2").md5(read(path) or "")] end

local installing
function Docs.install(done)
    done = done or function() end
    if installing then installing[#installing + 1] = done return end
    local folder, now = Docs.folder(), edition()
    if now == "" or read(folder .. "/.edition") == now then return done() end
    local FileGate, UIManager = require("apps/kos/filegate"), require("ui/uimanager")
    local util, lfs = require("util"), require("libs/libkoreader-lfs")
    installing = { done }
    local all = true
    local shown = require("apps/kos/work").start{ key = "docs", owner = "docs", step = require("gettext")("Unpacking the pages"), state = "loading" }
    local work = coroutine.wrap(function()
        for _i, zip in ipairs(Docs.PAGES) do
            local arc = lfs.attributes(zip) and require("ffi/archiver").Reader:new()
            if arc and arc:open(zip) then
                local count, total = 0, 0
                for _entry in arc:iterate() do total = total + 1 end
                for entry in arc:iterate() do
                    local path = folder .. "/" .. entry.path
                    local old = entry.mode == "file" and not entry.path:find("%.%./") and lfs.attributes(path)
                    -- the main page belongs to its owner: once changed there, it is never written again
                    if entry.mode == "file" and not entry.path:find("%.%./") and not (old and entry.path == Docs.MAIN and owned(path)) then
                        local text = entry.size == 0 and "" or arc:extractToMemory(entry.index)
                        if not text then all = false
                        elseif not (old and old.size == #text and read(path) == text) then
                            util.makePath((path:match("^(.*)/")))
                            all = util.writeToFile(text, path) and all
                        end
                    end
                    count = count + 1
                    shown:progress(count, total)
                    if count % 4 == 0 then coroutine.yield(true) end
                end
                arc:close()
            end
        end
        if all then util.writeToFile(now, folder .. "/.edition") end
        return false
    end)
    local function step()
        local ok, more = pcall(FileGate.as, FileGate.SYSTEM, work)
        if ok and more then return UIManager:scheduleIn(0.02, step) end
        if not ok then require("logger").warn("Docs: not installed", more) end
        shown:finish()
        Docs.where = nil
        local waiting = installing
        installing = nil
        for _i, f in ipairs(waiting) do f() end
    end
    step()
end

local function where()
    if not Docs.where then Docs.where = Docs.readWhere(read(Docs.folder() .. "/where.tsv")) end
    return Docs.where
end

--- A page made now from a source file of this device; its path.
local function own(file)
    local text = read(file)
    if not text then return nil end
    local util = require("util")
    local comment = text:gsub("^%-%- UniOS, by [^\n]*\n", ""):match("^%s*%-%-%[=*%[%-*\n?(.-)%]=*%]") or ""
    local fence = "```"
    while text:find(fence, 1, true) do fence = fence .. "`" end
    local path = require("datastorage"):getDataDir() .. "/cache/docs/" .. file:gsub("/", "-") .. ".md"
    util.makePath((path:match("^(.*)/")))
    util.writeToFile(("# %s\n\n%s\n\n## Source code\n\n### %s\n\n%slua\n%s\n%s\n"):format(file:match("[^/]*$"), comment, file, fence, text, fence), path)
    return path
end

function Docs.open(page, subtitle)
    page = page or Docs.MAIN
    local path = page:sub(1, 1) == "/" and page or Docs.folder() .. "/" .. page
    local function show() require("apps/kos/docpage").open(path, subtitle) end
    if require("libs/libkoreader-lfs").attributes(path) then show() show = nil end -- it is there already: no waiting for the other pages
    Docs.install(show)
end

function Docs.openFile(file, line)
    Docs.install(function()
        local page = Docs.pageOf(where(), file) or own(file)
        if page then return Docs.open(page, line and file .. ":" .. line or file) end
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = require("gettext")("There is no page about this yet.") .. "\n" .. file })
    end)
end

function Docs.openFor(callback)
    local file, line = Docs.sourceOf(callback)
    if file then Docs.openFile(file, line) end
end

function Docs.hold(callback)
    if not Docs.sourceOf(callback) or not require("apps/kos/winstyle").enabled() then return nil end
    return function() Docs.openFor(callback) end
end

function Docs.openApp(app)
    Docs.install(function()
        local page = where()["program:" .. app.id]
        if page then return Docs.open(page) end
        Docs.openFile(PROGRAMS[app.id] or app.plugin and "plugins/" .. app.id .. ".koplugin/main.lua" or app.tap_only and "frontend/apps/kos/claudeprograms.lua"
            or Docs.sourceOf(app.wrapper_launch or app.action) or "frontend/apps/kos/appregistry.lua")
    end)
end

return Docs
