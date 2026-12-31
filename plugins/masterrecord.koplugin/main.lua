-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Master record: every file that programs make, and who may write where (apps/kos/filewatch.lua, functions/masterRecord.function).
]]
local ButtonDialog = require("ui/widget/buttondialog")
local FileGate = require("apps/kos/filegate")
local FileWatch = require("apps/kos/filewatch")
local InfoMessage = require("ui/widget/infomessage")
local MasterRecord = require("apps/kos/masterrecord")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "masterrecord", is_doc_only = false }

local SHOWN = 300 -- changes in the list
local DID = { create = _("made"), change = _("changed"), move = _("moved"), remove = _("deleted"), found = _("found") }
local ANSWER = { allow = _("may write"), refuse = _("may not write"), ask = _("ask me") }

local function size(bytes)
    if bytes >= 1024 * 1024 then return ("%.3g MB"):format(bytes / 1024 / 1024) end
    return bytes >= 1024 and ("%.3g KB"):format(bytes / 1024) or ("%d B"):format(bytes)
end

local function who(program) return program == "unknown" and _("unknown") or FileWatch.title(program) end

function App:init() self.ui.menu:registerToMainMenu(self) end

function App:addToMainMenu(menu_items)
    menu_items.masterrecord = { text = _("Master record"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

-- Android may end UniOS at any moment once it is in the back
function App:onSuspend() pcall(FileWatch.leave) end
function App:onFlushSettings() pcall(FileWatch.leave) end
function App:onResume() pcall(FileWatch.back) end

local function headline(r)
    if not r then return _("The record is being read…") end
    local lines = { T(_("%1 files · %2 parts of at most %3"), r.files, #r.parts + (#r.memory > 0 and #r.parts == 0 and 1 or 0), size(r.threshold)) }
    if FileWatch.problem then
        lines[2] = T(_("Could not be written: %1"), FileWatch.problem)
    elseif #r.memory > 0 then
        lines[2] = T(_("%1 changes are only in memory (%2)"), #r.memory, size(r.bytes))
    else
        lines[2] = _("Everything is on permanent storage")
    end
    if #FileWatch.large > 0 then
        local names = {}
        for i, dir in ipairs(FileWatch.large) do names[i] = FileWatch.short(dir) end
        lines[3] = T(_("Too many files to look at each: %1"), table.concat(names, ", "))
    end
    return table.concat(lines, "\n")
end

local function details(rec)
    local lines = { rec.path, "", ("%s · %s"):format(DID[rec.did] or rec.did or "", who(rec.program)), os.date("%Y-%m-%d %H:%M:%S", rec.t / 1000) }
    if rec.new then lines[#lines + 1] = size(rec.new.size) end
    if rec.old then lines[#lines + 1] = T(_("before: %1"), size(rec.old.size)) end
    if rec.from then lines[#lines + 1] = T(_("from %1"), rec.from) end
    if rec.new and rec.new.program and rec.new.program ~= rec.program then lines[#lines + 1] = T(_("made by %1"), who(rec.new.program)) end
    return table.concat(lines, "\n")
end

local function items(app, r)
    local out = {}
    for _i, g in ipairs(FileGate.waiting()) do
        out[#out + 1] = { text = T(_("%1 waits for your answer: %2"), FileWatch.title(g.program), FileWatch.short(g.folder)), bold = true,
            mandatory = #g.files > 0 and tostring(#g.files) or nil, callback = function() FileWatch.ask() end }
    end
    out[#out + 1] = { text = app.all and _("Hide UniOS's own files") or _("Show UniOS's own files too"), callback = function()
        app.all = not app.all
        app:redraw()
    end }
    for _i, rec in ipairs(r and r:recent(SHOWN) or {}) do
        if app.all or not FileGate.free(rec.path) then out[#out + 1] = { text = FileWatch.short(rec.path), mandatory = ("%s · %s · %s"):format(DID[rec.did] or "", who(rec.program), os.date("%m-%d %H:%M", rec.t / 1000)),
            dim = rec.new == nil or nil, callback = function() UIManager:show(InfoMessage:new{ text = details(rec) }) end } end
    end
    return out
end

--- Asks for one of several things. rows: { { text, fn }, … }
local function choose(title, rows)
    local dialog
    local buttons = {}
    for i, row in ipairs(rows) do
        buttons[i] = { { text = row[1], callback = function()
            UIManager:close(dialog)
            row[2]()
        end } }
    end
    dialog = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dialog)
end

function App:chooseSize()
    local r, rows, sizes = FileWatch.record(), {}, { unpack(MasterRecord.THRESHOLDS) }
    table.sort(sizes)
    for _i, bytes in ipairs(sizes) do rows[#rows + 1] = { (r and r.threshold == bytes and "✓ " or "") .. size(bytes), function() FileWatch.setThreshold(bytes) self:redraw() end } end
    choose(_("A part of the record is at most this large. When it gets larger, the next part begins."), rows)
end

function App:chooseWriting()
    local auto = not FileWatch.record() or FileWatch.record().auto
    choose(_("When does the record go from memory to permanent storage? What is only in memory is lost when UniOS ends."), {
        { (auto and "✓ " or "") .. _("By itself"), function() FileWatch.setAuto(true) self:redraw() end },
        { (auto and "" or "✓ ") .. _("Only when I say so"), function() FileWatch.setAuto(false) self:redraw() end },
    })
end

function App:permissions()
    local rows, system = {}, false
    for _i, p in ipairs(FileGate.list()) do
        system = system or p.program == FileGate.SYSTEM and p.folder == "/"
        rows[#rows + 1] = { ("%s · %s · %s"):format(FileWatch.title(p.program), p.folder == "/" and _("everywhere") or FileWatch.short(p.folder), ANSWER[p.answer]),
            function() self:permission(p) end }
    end
    if not system then
        table.insert(rows, 1, { ("%s · %s · %s"):format("UniOS", _("everywhere"), ANSWER.allow), function() self:permission{ program = FileGate.SYSTEM, folder = "/", answer = "allow" } end })
    end
    choose(_("Which program may write where. A program that is not here asks the first time. Every program may write its own settings."), rows)
end

function App:permission(p)
    local rows = {}
    for _i, a in ipairs{ "allow", "ask", "refuse" } do
        rows[#rows + 1] = { (p.answer == a and "✓ " or "") .. ANSWER[a], function()
            if a == "allow" then FileGate.allow(p.program, p.folder, "list") elseif a == "refuse" then FileGate.refuse(p.program, p.folder, "list") else FileGate.forget(p.program, p.folder) end
            self:redraw()
            self:permissions()
        end }
    end
    choose(("%s · %s"):format(FileWatch.title(p.program), p.folder == "/" and _("everywhere") or FileWatch.short(p.folder)), rows)
end

function App:redraw() if self.window then self.window:refresh() end end

function App:buttons(r)
    return {
        {
            { text = _("Write now"), enabled = r ~= nil and #r.memory > 0, callback = function() FileWatch.write() end },
            { text = _("Look again"), enabled = r ~= nil, callback = function() FileWatch.look(function() self:redraw() end) end },
        },
        {
            { text = _("Permissions"), callback = function() self:permissions() end },
            { text = _("Size of a part"), enabled = r ~= nil, callback = function() self:chooseSize() end },
            { text = _("When to write"), enabled = r ~= nil, callback = function() self:chooseWriting() end },
        },
    }
end

function App:launchApp()
    pcall(FileWatch.settle)
    FileWatch.on_record = function() self:redraw() end
    self.window = require("apps/kos/appwindow"):open{
        title = _("Master record"),
        on_close = function()
            self.window = nil
            FileWatch.on_record = nil
        end,
        build = function(win, width)
            local r = FileWatch.record()
            return { y = {
                [1] = require("ui/widget/textboxwidget"):new{ text = headline(r), face = require("ui/font"):getFace("smallinfofont"), width = width },
                [2] = { rest = 0.4, function(w, h)
                    return require("ui/widget/menu"):new{ width = w, height = h, no_title = true, is_borderless = true, is_popout = false, item_table = items(self, r), show_parent = win,
                        onMenuSelect = function(_self, item) item.callback() return true end }
                end },
                [-1] = require("ui/widget/buttontable"):new{ width = width, buttons = self:buttons(r), show_parent = win },
            } }
        end,
    }
end

return App
