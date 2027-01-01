-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The book of UniOS on a device (functions/book.function). The book itself is made by tools/book.py: one line for everything that was said,
everything that happened and every source file; its pages come as frontend/apps/kos/docsBook.zip and are shown by apps/kos/docpage.lua.

    Book.open()              the book; its page "this device" is written anew before
    Book.say(text, done)     one more line in <Q>/book/<device>.record; `tools/book.py add --device` takes it into the book
    Book.here(words, files, signals, time)    pure: the page "this device"

Each device writes only its own file, and only at its end. A line is what tools/book.py makes of a message:
    {"at":"2027-01-01T17:18Z","by":"masih","did":"said","id":"said/…","result":"","title":"…","words":"…"}
]]
local QState = require("apps/kos/qstate")
local RecordHeader = require("apps/kos/recordheader")

local Book = { PAGES = "frontend/apps/kos/docsBook.zip" }

local HEAD = { type = "book" }
local DID = { create = "+", change = "±", move = "→", remove = "−", found = "?" } -- made, changed, moved, deleted, found

--- pure: the line for a message. instance: the device; at: its moment in UTC
function Book.line(text, instance, at)
    local title = text:match("[^\r\n]+") or ""
    local cut = title:sub(1, 80):gsub("[\192-\255][\128-\191]*$", "") -- never through the middle of a letter
    title = #title > 80 and cut .. "…" or title
    return QState.encode{ id = ("said/%s/%s/%s"):format(at, instance, title), did = "said", at = at, by = "masih", title = title, words = text, result = "" }
end

--- pure: the lines of a device's file, oldest first. A line that a power cut left unfinished is passed over.
function Book.read(text)
    local _header, body = RecordHeader.split(text or "")
    local out = {}
    for line in body:gmatch("[^\n]+") do
        local ok, x = pcall(QState.decode, line)
        if ok and type(x) == "table" and x.did == "said" then out[#out + 1] = x end
    end
    return out
end

local function fenced(text)
    local fence = "```"
    while text:find(fence, 1, true) do fence = fence .. "`" end
    return fence .. "\n" .. text .. "\n" .. fence
end

--- words: Book.read; files: changes of the master record, newest first; signals: text; time: ms -> text
function Book.here(words, files, signals, time)
    local out = { "# این دستگاه\n", "[کتاب](book.md)\n", "## به کتاب گفته‌ای\n" }
    for i = #words, 1, -1 do out[#out + 1] = ("**%s**\n\n> %s\n"):format(words[i].at:gsub("T", " "):gsub("Z$", " UTC"), (words[i].words:gsub("\n", "\n> "))) end
    if #words == 0 then out[#out + 1] = "هنوز چیزی نگفته‌ای.\n" end
    out[#out + 1] = "## فایل‌هایی که اینجا عوض شدند\n"
    for _i, f in ipairs(files) do
        out[#out + 1] = ("- `%s` · **%s** · %s · %s"):format(f.path, time(f.t), f.program or "", DID[f.did] or f.did or "")
    end
    if #files == 0 then out[#out + 1] = "هنوز چیزی ثبت نشده." end
    out[#out + 1] = "\n## سیگنال‌ها\n"
    out[#out + 1] = signals ~= "" and fenced(signals) or "هنوز چیزی ثبت نشده."
    return table.concat(out, "\n") .. "\n"
end

---------------------------------------------------------------- on the device

local FILES = 200 -- changes on the page; the master record holds all of them

local function instance()
    return (require("apps/kos/livestate").instance())
end

local function path() return require("apps/kos/qfractal").here() .. "/book/" .. instance() .. ".record" end

local function read(file)
    local f = io.open(file, "rb")
    local text = f and f:read("*a")
    if f then f:close() end
    return text
end

local function asSystem(fn)
    local FileGate = require("apps/kos/filegate")
    return FileGate.as(FileGate.SYSTEM, fn)
end

--- true, or nil and why not
function Book.say(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "" end
    return asSystem(function()
        local file = path()
        require("util").makePath((file:match("^(.*)/")))
        local old = read(file)
        local f, err = io.open(file, "ab")
        if not f then return nil, err end
        local new = (old and old ~= "") and (old:sub(-1) == "\n" and "" or "\n") or RecordHeader.assemble(HEAD, "")
        local ok, why = f:write(new, Book.line(text, instance(), os.date("!%Y-%m-%dT%H:%MZ")), "\n")
        f:close()
        return ok and true or nil, why
    end)
end

local function writeHere()
    local record = require("apps/kos/filewatch").record()
    local ok, signals = pcall(function() return require("apps/kos/executor").report() end)
    local files, docs = {}, require("apps/kos/docs").folder() .. "/"
    for _i, f in ipairs(record and record:recent(10 * FILES) or {}) do -- the pages themselves are no news
        if #files < FILES and f.path:sub(1, #docs) ~= docs then files[#files + 1] = f end
    end
    local text = Book.here(Book.read(read(path())), files, ok and signals or "",
        function(t) return os.date("%Y-%m-%d %H:%M", math.floor((t or 0) / 1000)) end)
    asSystem(function() require("util").writeToFile(text, require("apps/kos/docs").folder() .. "/book-here.md") end)
end

function Book.open(page)
    local Docs = require("apps/kos/docs")
    Docs.install(function()
        writeHere()
        Docs.open(page or "book.md")
    end)
end

return Book
