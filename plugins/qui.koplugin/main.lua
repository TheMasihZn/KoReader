--[[--
QUI on the screen: the command window, the panels, and the files behind them.
The language is apps/kos/qui.lua, the state apps/kos/qstate.lua, the design doc/qui.md.
Nothing here runs on a timer: files are read when a command runs or KOReader comes back.

Other code sends Event "QuiRun" with a script, or uses the Dispatcher action "QUI commands".
Event "QuiSentence" takes a sentence in plain language (apps/kos/quisentence.lua), without one it asks for it.
A sentence never runs by itself: its commands are shown first.
]]
local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local DataStorage = require("datastorage")
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local QCentral = require("apps/kos/qcentral")
local QFractal = require("apps/kos/qfractal")
local QState = require("apps/kos/qstate")
local QUI = require("apps/kos/qui")
local QuiSentence = require("apps/kos/quisentence")
local Snapshot = require("apps/kos/snapshot")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local _ = require("gettext")

local Qui = WidgetContainer:extend{ name = "qui", is_doc_only = false }

-- Shared by the file browser's and the reader's copy of the plugin: one device, one state.
local shared = { windows = {}, report = "" }

local fs = {}
function fs.kind(p) return lfs.attributes(p, "mode") end
function fs.size(p) return lfs.attributes(p, "size") end
function fs.mkdir(p) return util.makePath(p) end
function fs.read(p, offset)
    local h = io.open(p, "rb")
    if not h then return end
    if offset then h:seek("set", offset) end
    local s = h:read("*a")
    h:close()
    return s
end
function fs.append(p, s)
    local h = assert(io.open(p, "ab"))
    assert(h:write(s))
    assert(h:close())
end
function fs.list(d)
    local out = {}
    if lfs.attributes(d, "mode") ~= "directory" then return out end
    for f in lfs.dir(d) do if f ~= "." and f ~= ".." then out[#out + 1] = f end end
    table.sort(out)
    return out
end

function Qui:init()
    Dispatcher:registerAction("qui_commands", { category = "none", event = "ShowQui", title = _("QUI commands"), general = true })
    Dispatcher:registerAction("qui_sentence", { category = "none", event = "QuiSentence", title = _("QUI: say it in a sentence"), general = true })
    shared.plugin = self
end

-- The Q folder and this device's name come from the Q plugin, so both always mean the same Q.
function Qui:place()
    local q = self.ui and self.ui.q
    if q and q.root and q.instanceId then return q.root, q:instanceId() end
    local kodir = QFractal.koreaderDir{ data_dir = DataStorage:getDataDir(), cwd = lfs.currentdir() }
    local root = QFractal.resolveRoot(fs, { setting = G_reader_settings:readSetting("q_root"), kodir = kodir, home = Device.home_dir })
    local id = G_reader_settings:readSetting("q_instance_id")
        or (tostring(Device.model or "device") .. "-" .. (DataStorage:getDataDir():match("([^/]+)/?$") or "koreader"))
    return root, (id:gsub("[^%w%.%-_]", "_"))
end

function Qui:engine()
    shared.plugin = self
    local root, instance = self:place()
    if shared.engine and shared.root == root and shared.engine.store.instance == instance then return shared.engine end
    shared.root = root
    local store = QState.open(fs, { dir = root .. "/.q/state/desktop", instance = instance,
        clock = function() return os.time() * 1000 end })
    shared.engine = QUI.new{
        store = store,
        references = function()
            local out = {}
            for _i, lv in ipairs(QFractal.levels(fs, root)) do out[#out + 1] = fs.read(lv.path .. "/" .. QUI.REFERENCE) end
            return out
        end,
        apps = function()
            local out = {}
            for _i, app in ipairs(require("apps/kos/appregistry"):getApps()) do out[app.id] = app.title end
            return out
        end,
        counter = function(names)
            local best = -1
            for _i, n in ipairs(names) do best = math.max(best, Snapshot.counterValue(n) or -1) end
            return Snapshot.counterName(best + 1)
        end,
        open = function(id, target, title, place) return shared.plugin:openPanel(id, target, title, place) end,
        close = function(id)
            local win = shared.windows[id]
            shared.windows[id] = nil
            if win then (win.moved_to or win):close() end
        end,
        write = function(text)
            local master = QCentral.master(fs, root)
            if master and master ~= instance then return nil, ("the master, %s, writes it"):format(master) end
            local active = QFractal.active(fs, root)
            local dir = active and active.path or root
            util.makePath(dir)
            local h, err = io.open(dir .. "/" .. QUI.OUTPUT, "wb")
            if not h then return nil, err end
            h:write(text)
            h:close()
            return true
        end,
        send = function()
            local q = shared.plugin.ui and shared.plugin.ui.q
            if q and q.syncAsap and q:syncAsap() and q:triggerAsapTransport() then return _("sending to Drive") end
        end,
    }
    return shared.engine
end

--- Closing the window by hand closes the panel in the state too.
function Qui:watch(id, win)
    shared.windows[id] = win
    local before = win.on_close
    win.on_close = function(w)
        if before then before(w) end
        if shared.windows[id] then
            shared.windows[id] = nil
            shared.engine:windowClosed(id)
        end
    end
end

function Qui:openPanel(id, target, title, place)
    local Windows = require("apps/kos/windows")
    local open = shared.windows[id]
    if open then
        open = open.moved_to or open
        if place then open = Windows.place(open, place); shared.windows[id] = open end
        Windows.raise(open)
        return true
    end
    local app_id, rel = target:match("^app:(.+)$"), target:match("^q:(.+)$")
    if app_id then
        local Registry = require("apps/kos/appregistry")
        for _i, app in ipairs(Registry:getApps()) do
            if app.id == app_id then
                if app.tap_only then return nil, app.title .. _(" opens only when you tap it") end
                if place and not Registry:canSplit(app) then return nil, app.title .. _(" cannot be docked yet; open it without a place") end
                local known = {}
                for _j, w in ipairs(Windows.list) do known[w] = true end
                Registry:launch(app, place and { split = { place = place } } or nil)
                for _j, w in ipairs(Windows.list) do
                    if not known[w] then self:watch(id, w) break end
                end
                return true
            end
        end
        return nil, _("no app with the id ") .. app_id
    elseif rel then
        local path = shared.root .. "/" .. rel
        if fs.kind(path) ~= "file" then return nil, _("not in Q: ") .. rel end
        require("apps/filemanager/filemanagerutil").openFile(self.ui, path)
        return true
    end
    AppWindow.pending_target = place and { place = place } or nil
    self:watch(id, AppWindow:open{ title = title, build = function(win, w) return self:buildPanel(id, win, w) end })
    return true
end

function Qui:buildPanel(id, win, width)
    local qui = self:engine()
    local adding = qui.store:get("panel." .. id .. ".adding")
    local group = VerticalGroup:new{ align = "left" }
    local rows = {{
        { text = qui:sign(id), callback = function() self:run("delta " .. id) end },
    }}
    if adding then
        rows[1][2] = { text = _("Add a line…"), callback = function()
            self:ask(_("Add a line"), false, function(text) self:run("delta " .. id .. " + " .. text) end)
        end }
    end
    for n, line in ipairs(qui:lines(id)) do
        local row = { { text = tostring(line), align = "left", callback = function() end } }
        if adding then
            row[2] = { text = "−", width = math.floor(width * 0.15), callback = function() self:run("delta " .. id .. " - " .. n) end }
        end
        rows[#rows + 1] = row
    end
    group[1] = ButtonTable:new{ buttons = rows, width = width, show_parent = win }
    return group
end

function Qui:ask(title, multi, done, text)
    local d
    d = InputDialog:new{
        title = title, allow_newline = multi, input_height = multi and 5 or nil, input = text,
        input_hint = multi and "panel open terminal right" or nil,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Run"), is_enter_default = not multi, callback = function()
                local text = d:getInputText()
                UIManager:close(d)
                if text:find("%S") then done(text) end
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- Runs a script, refreshes what is on the screen, returns the report.
-- sentence: what the person said, when the script was made from it; the log keeps it.
function Qui:run(text, sentence)
    local fine, report, ok = pcall(function() return self:engine():script(text, sentence) end)
    if not fine then report, ok = "✗ " .. tostring(report), false end
    shared.report = report
    for _i, w in pairs(shared.windows) do
        w = w.moved_to or w
        if w.refresh and not w._minimized then w:refresh() end
    end
    if shared.main and not shared.main._minimized then
        shared.main:refresh()
    elseif not ok then
        UIManager:show(InfoMessage:new{ text = report })
    end
    return report, ok
end

--- Shows the commands for a sentence; nothing has run yet.
function Qui:propose(sentence, lines)
    local text = table.concat(lines, "\n")
    local d
    d = ButtonDialog:new{
        title = sentence .. "\n\n" .. QuiSentence.explain(lines, self:engine()),
        buttons = {
            { { text = _("Run"), callback = function() UIManager:close(d); self:run(text, sentence) end } },
            { { text = _("Correct"), callback = function() UIManager:close(d); self:correct(sentence, text) end },
              { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
end

--- The person writes the commands for a sentence; the next time it is known.
function Qui:correct(sentence, text)
    self:ask(sentence, true, function(t) self:run(t, sentence) end, text)
end

function Qui:notUnderstood(sentence, why)
    local d
    d = ButtonDialog:new{
        title = sentence .. "\n\n" .. why,
        buttons = {
            { { text = _("Write the commands"), callback = function() UIManager:close(d); self:correct(sentence) end } },
            { { text = _("Close"), id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
end

--- Asks the model's server; runs in a subprocess, so it returns text only: "+" and the answer, or "-" and why not.
local function askModel(endpoint, body)
    local JSON = require("json")
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local sink = {}
    socketutil:set_timeout(10, 180)
    local ok, code = http.request{
        url = endpoint, method = "POST",
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#body) },
        source = ltn12.source.string(body), sink = ltn12.sink.table(sink),
    }
    socketutil:reset_timeout()
    if not ok or code ~= 200 then return "-" .. tostring(code) end
    local fine, data = pcall(JSON.decode, table.concat(sink))
    local answer = fine and type(data) == "table" and data.choices and data.choices[1]
        and data.choices[1].message and data.choices[1].message.content
    return type(answer) == "string" and "+" .. answer or "-" .. _("could not read the answer")
end

--[[--
A sentence to commands; nothing runs. done(lines, sure) or done(nil, why).
sure: nothing was guessed: the person confirmed this sentence before, or every word is known (and our own model agrees).
ask(work, answered) runs work() beside the screen and calls answered(text); it may never call it, when the person stops it.
]]
function Qui:understand(sentence, ask, done)
    sentence = sentence:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local qui = self:engine()
    local lines, how = QuiSentence.known(sentence, qui)
    if how == "learned" then return done(lines, true) end

    -- Our own small model reads every sentence when its file is there: it is right more often than the known words.
    -- Without it, the known words come first and the large model gets the rest.
    local LocalModel = require("apps/kos/localmodel")
    local small, enabled = LocalModel.commands, require("apps/kos/services").enabled("llm")
    if enabled then small.start() end
    local own = enabled and small.state() == "ready"
    if not own then
        if lines then return done(lines, true) end
        if how == "not" then return done(nil, _("This says what not to do, so nothing was done.")) end
        if enabled and LocalModel.state() ~= "ready" then
            local state = small.state()
            if state == "off" or state == "starting" or state == "unpacking" then return done(nil, small.waitText()) end
        end
        if not enabled or LocalModel.state() == "none" then
            return done(nil, _("Not understood, and the model on this device is not available."))
        end
        local wait = LocalModel.waitText()
        if wait then
            LocalModel.start()
            return done(nil, wait)
        end
    end
    local request, why = QuiSentence[own and "compact" or "request"](sentence, qui)
    if not request then return done(nil, why) end
    local body, endpoint = require("json").encode(request), own and small.ENDPOINT or LocalModel.ENDPOINT
    ask(function() return askModel(endpoint, body) end, function(answer)
        answer = answer or "-"
        if answer:sub(1, 1) == "-" then
            if lines then return done(lines, true) end
            return done(nil, _("The model did not answer: ") .. answer:sub(2))
        end
        local found, reason = QuiSentence.read(answer:sub(2), qui, sentence)
        -- sure only when the model and the known words say the same
        if found then return done(found, lines ~= nil and table.concat(found, "\n") == table.concat(lines, "\n")) end
        if lines then return done(lines, false) end
        if how == "not" then return done(nil, _("This says what not to do, so nothing was done.")) end
        done(nil, reason == "none" and _("There is no command for this.") or _("Not understood: ") .. tostring(reason))
    end)
end

function Qui:explain(lines) return QuiSentence.explain(lines, self:engine()) end

function Qui:sentence(sentence)
    sentence = sentence:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    self:understand(sentence, function(work, answered)
        local Trapper = require("ui/trapper")
        Trapper:wrap(function()
            local completed, answer = Trapper:dismissableRunInSubprocess(work, _("Reading the sentence… (tap to stop)"), true)
            Trapper:clear()
            if completed then answered(answer) end
        end)
    end, function(lines, why)
        if lines then return self:propose(sentence, lines) end
        self:notUnderstood(sentence, why)
    end)
end

function Qui:onQuiSentence(sentence)
    if shared.plugin ~= self then return end -- one copy answers
    if type(sentence) == "string" and sentence:find("%S") then
        self:sentence(sentence)
    else
        -- so that it is awake when the sentence is written
        if require("apps/kos/services").enabled("llm") then require("apps/kos/localmodel").commands.start() end
        self:ask(_("What should be done?"), false, function(t) self:sentence(t) end)
    end
    return true
end

function Qui:onQuiRun(text)
    if shared.plugin ~= self then return end -- one copy answers
    self:run(text)
    return true
end

function Qui:onShowQui()
    self:launchApp()
    return true
end

function Qui:launchApp()
    local function build(win, width)
        local qui = self:engine()
        local open = qui:openIds()
        local head = ("φ = %d    %s %s"):format(qui.store.phi, _("open:"), #open > 0 and table.concat(open, ", ") or "–")
        return VerticalGroup:new{
            align = "left",
            ButtonTable:new{ width = width, show_parent = win, buttons = {
                { { text = _("Sentence…"), callback = function() self:onQuiSentence() end } },
                { { text = _("Command…"), callback = function() self:ask(_("QUI commands"), true, function(t) self:run(t) end) end },
                  { text = _("Back"), callback = function() self:run("back") end } },
                { { text = _("Snapshot"), callback = function() self:run("snapshot") end },
                  { text = _("Sync"), callback = function() self:run("sync") end },
                  { text = _("Resume here"), callback = function() self:run("resume") end } },
            } },
            TextBoxWidget:new{ text = head .. "\n\n" .. shared.report, face = Font:getFace("infont", 15), width = width },
        }
    end
    shared.main = AppWindow:open{ title = _("QUI"), build = build, on_close = function() shared.main = nil end }
end

return Qui
