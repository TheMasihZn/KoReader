-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Cursor frame: where we are, at every moment (stated by Masih, 2026-12-19).

One cursor for the OS's LLM (and for you): every move is a dotted path
(apps/kos/dotpath), every move and every stop is written as a step of a
`.action` file (apps/kos/actionfile), and when the active directory changes the
UI goes there by itself (the file browser opens that folder).

    local frame = CursorFrame.new{ qRoot = "/sdcard/Q", actionFile = "/sdcard/Q/actions/1.session.action" }
    frame:go("Apps.Notes")     -- moves, logs a "go" step, the file browser follows
    frame:stop()               -- logs a "stop" step with the whole trail (reproducible)
]]

local Action = require("apps/kos/actionfile")
local DotPath = require("apps/kos/dotpath")

local CursorFrame = {}
CursorFrame.__index = CursorFrame

local function appendLine(path, line)
    if not path then return end
    local f = io.open(path, "ab")
    if f then f:write(line .. "\n"); f:close() end
end

--- Opens a folder in KOReader's file browser, if it is running.
function CursorFrame.showInUi(disk_path)
    local ok = pcall(function()
        local FileManager = require("apps/filemanager/filemanager")
        local fm = FileManager.instance
        if fm and fm.file_chooser then fm.file_chooser:changeToPath(disk_path) end
    end)
    return ok
end

function CursorFrame.new(opts)
    opts = opts or {}
    local self = setmetatable({
        qRoot = opts.qRoot or "/sdcard/Q",
        actionFile = opts.actionFile,
        clock = opts.clock or os.time,
        follow = opts.follow ~= false,
    }, CursorFrame)
    self.cursor = DotPath.cursor(opts.default or { "Q" })
    self.cursor.onActiveDirectory = function(_, folders)
        if self.follow then CursorFrame.showInUi(DotPath.toDisk(folders, self.qRoot)) end
    end
    if self.actionFile then
        local f = io.open(self.actionFile, "rb")
        local exists = f ~= nil
        if f then f:close() end
        if not exists then
            appendLine(self.actionFile, Action._encode{ type = "action", title = opts.title or "cursor", thread = opts.thread or "main" })
        end
    end
    self.n = 0
    return self
end

function CursorFrame:log(step)
    self.n = self.n + 1
    step.n, step.t = self.n, self.clock()
    appendLine(self.actionFile, Action._encode(step))
    return step
end

function CursorFrame:go(address)
    local step, err = self.cursor:go(address)
    if not step then return nil, err end
    return self:log(step)
end

function CursorFrame:stop()
    return self:log(self.cursor:stop(self.clock()))
end

function CursorFrame:where() return self.cursor:where() end

return CursorFrame
