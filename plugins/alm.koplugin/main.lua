-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
ALM always answers.

  * A question goes to the language model: the one inside the APK, or any OpenAI-compatible server.
  * With an empty field, or when no model can answer (still unpacking, switched off, not reachable), the
    first ALM answers: one of its 302 answers, from source.csv next to this file (apps/kos/almanswers.lua).

Every answer is added by itself to the chronicle in Q/alm, together with what the always-on speech store
heard since the answer before it (apps/kos/chronicle.lua). Nothing has to be pasted or imported.

Ways in:
  * a long press on any corner of the screen (apps/kos/almcorner.lua), the app "ALM" on the desktop, in Start, on the
    taskbar and in search, and the gesture "ALM: ask": one random answer at once, on a card that goes by itself.
    ⋯ on the card opens the window with the field, the files and the model; holding the card lists all ALM can do
  * menu: Tools > ALM
  * gestures: "ALM: window", "ALM: everything it can do", "ALM: answer without a model", "ALM: new conversation"
  * terminal emulator: `ko alm <question>` (see terminal.koplugin/ko)
  * any plugin: UIManager:broadcastEvent(Event:new("AlmAsk", text)); without text it is the card, "AlmWindow" the window

@module koplugin.alm
--]]

local AlmAnswers = require("apps/kos/almanswers")
local AlmGlance = require("apps/kos/almglance")
local Chronicle = require("apps/kos/chronicle")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local JSON = require("json")
local LocalModel = require("apps/kos/localmodel")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local DEFAULT_ENDPOINT = LocalModel.ENDPOINT -- the model inside the APK
local DEFAULT_MODEL = "local"
local LOCAL_HISTORY = 8 -- messages of the conversation sent along; the local model remembers 4096 tokens
local LOCAL_FILE_BYTES = 6000 -- of chosen files, for the same reason
local FILE_BYTES = 60000
local HEARD_SHOWN = 300 -- characters of what was heard that a window shows
local PLUGIN_DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "plugins/alm.koplugin/"

local Alm = WidgetContainer:extend{
    name = "alm",
    is_doc_only = false,
    app = {
        title = _("ALM"),
        description = _("One of ALM's answers, a question to the language model, or the chronicle of all answers."),
        order = 8,
        no_pair = true, card = true, -- a card, not a window
        launch = function(self) self:onAlmGlance(true) end,
    },
}

-- Shared by every ALM instance (reader and file manager), so the
-- conversation survives switching between them.
local conversation = {}
local told -- why the chronicle could not be written, as the user was last told
local answers -- the table of the first ALM, read when it is first needed

local function show(text, timeout) UIManager:show(InfoMessage:new{ text = text, timeout = timeout }) end

local function qRoot() return require("apps/kos/qfractal").here() end

local function chroniclePath()
    return Chronicle.path(qRoot(), G_reader_settings:readSetting("q_device_id") or require("device").model)
end

-- Lines that could not be written yet, in UniOS's own settings, where ALM may always write.
local function waitingPath()
    return require("datastorage"):getSettingsDir() .. "/alm.waiting.jsonl"
end

--- The last characters of a text, never cutting one in half.
local function ending(text, count)
    local starts = {}
    for i in text:gmatch("()[%z\1-\127\194-\244]") do starts[#starts + 1] = i end
    if #starts <= count then return text end
    return "…" .. text:sub(starts[#starts - count + 1])
end

function Alm:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    self:onKosServiceLlmChanged()
end

function Alm:isLocal()
    return self:getSetting("alm_endpoint", DEFAULT_ENDPOINT) == LocalModel.ENDPOINT
end

-- The model on this phone runs while the LLM switch is on and ALM asks it (not another server).
function Alm:onKosServiceLlmChanged()
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if self:isLocal() and not (ok_sv and not Services.enabled("llm")) then
        LocalModel.start()
    else
        LocalModel.stop()
    end
    return false
end

function Alm:onDispatcherRegisterActions()
    Dispatcher:registerAction("alm_glance",
        { category = "none", event = "AlmGlance", title = _("ALM: one answer"), general = true })
    Dispatcher:registerAction("alm_menu",
        { category = "none", event = "AlmMenu", title = _("ALM: everything it can do"), general = true })
    Dispatcher:registerAction("alm_ask",
        { category = "none", event = "AlmAsk", title = _("ALM: ask"), general = true })
    Dispatcher:registerAction("alm_window",
        { category = "none", event = "AlmWindow", title = _("ALM: window"), general = true })
    -- the name of the first ALM's action, so gestures set for it work again
    Dispatcher:registerAction("alm_run_script",
        { category = "none", event = "AlmRunScript", title = _("ALM: answer without a model"), general = true })
    Dispatcher:registerAction("alm_reset",
        { category = "none", event = "AlmReset", title = _("ALM: new conversation"), general = true, separator = true })
end

function Alm:getSetting(key, default)
    local value = G_reader_settings:readSetting(key)
    if value == nil or value == "" then return default end
    return value
end

function Alm:addToMainMenu(menu_items)
    menu_items.alm = {
        text = _("ALM"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("One answer"),
                callback = function() self:onAlmGlance() end,
            },
            {
                text = _("Ask…"),
                callback = function() self:onAlmWindow() end,
            },
            {
                text = _("Answer without a model"),
                callback = function() self:onAlmRunScript() end,
            },
            {
                text = _("Chronicle"),
                callback = function() self:showChronicle() end,
            },
            {
                text = _("New conversation"),
                callback = function() self:onAlmReset() end,
                separator = true,
            },
            self:settingItem(_("Server address"), "alm_endpoint", DEFAULT_ENDPOINT),
            self:settingItem(_("Model"), "alm_model", DEFAULT_MODEL),
            self:settingItem(_("API key (optional)"), "alm_api_key", "", true),
            self:settingItem(_("System prompt (optional)"), "alm_system_prompt", ""),
        },
    }
end

function Alm:settingItem(title, key, default, secret)
    return {
        text_func = function()
            local value = self:getSetting(key, default)
            if secret and value ~= "" then value = "••••" end
            return value ~= "" and T("%1: %2", title, value) or title
        end,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            local dialog
            dialog = InputDialog:new{
                title = title,
                input = self:getSetting(key, default),
                buttons = {{
                    { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                    { text = _("Default"), callback = function()
                        G_reader_settings:delSetting(key)
                        self:onKosServiceLlmChanged()
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                    end },
                    { text = _("Save"), is_enter_default = true, callback = function()
                        G_reader_settings:saveSetting(key, dialog:getInputText())
                        self:onKosServiceLlmChanged()
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                    end },
                }},
            }
            UIManager:show(dialog)
            dialog:onShowKeyboard()
        end,
    }
end

function Alm:onAlmReset()
    conversation = {}
    UIManager:show(InfoMessage:new{ text = _("ALM: new conversation"), timeout = 2 })
    return true
end

--- With text: the question goes to the model. Without: ALM answers at once, by itself.
function Alm:onAlmAsk(text)
    if type(text) ~= "string" or text == "" then return self:onAlmGlance() end
    self:ask(text)
    return true
end

--- The window with the field for a question, what was said, and files. `a`: the answer on the card it was opened from.
function Alm:onAlmWindow(a)
    -- files that appeared since ALM was last opened (the first time: in the last day)
    local now = os.time()
    local since = G_reader_settings:readSetting("alm_files_seen") or now - 86400
    local new_files = Chronicle.newFiles(qRoot(), since, require("libs/libkoreader-lfs"))
    G_reader_settings:saveSetting("alm_files_seen", now)
    self:openAsk("", {}, new_files, type(a) == "table" and a or nil)
    return true
end

--- One random answer in ALM's line above the taskbar; `whole`: on its card too, until it is put away.
-- Shown first and written down after, so nothing delays it.
function Alm:onAlmGlance(whole)
    local a = self:drawAnswer()
    if not a then return true end
    AlmGlance.show(a, { number = answers.position[a.index], count = #answers.order,
        on_more = function() self:onAlmWindow(a) end, on_hold = function() self:onAlmMenu(a) end }, whole == true)
    UIManager:nextTick(function() self:recordAnswer(a, "", {}) end)
    return true
end

--- Everything ALM can do, in one list. `a`: the answer that was just shown, if any.
function Alm:onAlmMenu(a)
    local dialog
    local function item(text, run)
        return {{ text = text, align = "left", callback = function()
            UIManager:close(dialog)
            run()
        end }}
    end
    local buttons = {}
    if type(a) == "table" and a.index then
        buttons[1] = item(T(_("Open this answer (#%1)"), a.index), function() self:showOldAnswer(a, "", {}) end)
        buttons[2] = item(_("Save it with a note"), function() self:askNote(a) end)
    end
    for _i, b in ipairs{
        item(_("One answer"), function() self:onAlmGlance() end),
        item(_("Ask…"), function() self:onAlmWindow() end),
        item(_("Chronicle"), function() self:showChronicle() end),
        item(_("New conversation"), function() self:onAlmReset() end),
    } do buttons[#buttons + 1] = b end
    dialog = require("ui/widget/buttondialog"):new{ title = _("ALM"), buttons = buttons }
    UIManager:show(dialog)
    return true
end

function Alm:onAlmRunScript()
    self:answerWithoutModel("", {})
    return true
end

function Alm:openAsk(text, files, new_files, a)
    local dialog
    local heard = Chronicle.heard(qRoot(), chroniclePath(), nil, waitingPath())
    local names = {}
    for i, path in ipairs(files) do names[i] = "+ " .. path:match("[^/]*$") end
    local sources = {
        { text = _("What I said"), enabled = heard ~= nil, callback = function()
            dialog:addTextToInput(heard.text)
        end },
        { text = _("Choose file…"), callback = function()
            require("apps/kos/filepicker").pick(qRoot() .. "/alm/files", function(paths)
                if #paths == 0 then return end
                local question = dialog:getInputText()
                UIManager:close(dialog)
                for _i, path in ipairs(paths) do table.insert(files, path) end
                self:openAsk(question, files, new_files, a)
            end)
        end },
    }
    if new_files[1] then
        table.insert(sources, { text = T(_("New files (%1)"), #new_files), callback = function()
            self:showNewFiles(new_files, dialog)
        end })
    end
    dialog = InputDialog:new{
        title = _("Ask ALM"),
        title_bar_close = true,
        description = names[1] and table.concat(names, "\n") or nil,
        input = text,
        input_hint = _("May stay empty"),
        allow_newline = true,
        buttons = { sources, {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Ask"), is_enter_default = true, callback = function()
                local question = dialog:getInputText()
                UIManager:close(dialog)
                self:ask(question, files)
            end },
        }, {
            { text = _("Everything ALM can do…"), callback = function()
                UIManager:close(dialog)
                self:onAlmMenu(a)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Alm:showNewFiles(new_files, ask_dialog)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    for i = 1, math.min(#new_files, 12) do
        local file = new_files[i]
        buttons[i] = {{
            text = file.path:match("[^/]*$") .. "  ·  " .. os.date("%d/%m %H:%M", file.time),
            align = "left",
            callback = function()
                UIManager:close(dialog)
                UIManager:close(ask_dialog)
                require("apps/filemanager/filemanagerutil").openFile(self.ui, file.path)
            end,
        }}
    end
    dialog = ButtonDialog:new{ title = _("New files"), buttons = buttons }
    UIManager:show(dialog)
end

--- Adds one line to the chronicle, with what was heard since the last one, and shows the file at once.
function Alm:record(entry)
    local path = chroniclePath()
    if entry.kind == "ask" then
        local heard = Chronicle.heard(qRoot(), path, nil, waitingPath())
        if heard then entry.heard, entry.heard_from, entry.heard_to = heard.text, heard.from, heard.to end
    end
    local makePath = require("util").makePath
    local ok, err, kept = Chronicle.keep(path, waitingPath(), entry, makePath)
    if not ok then
        logger.warn("ALM: chronicle not written", err)
        local later = kept and _("ALM's answers are kept in UniOS's settings until they can go into the chronicle.") or _("This answer is not kept.")
        -- the user's own "Never" can be taken back here; anything else is told once, not at every answer
        if not require("apps/kos/filewatch").reconsider("alm", path, later, function() Chronicle.flush(path, waitingPath(), makePath) end)
                and (told ~= err or not kept) then
            told = err
            show(T(_("ALM could not write its chronicle: %1"), err or "?") .. "\n" .. later)
        end
        return entry
    end
    told = nil
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local fm = FileManager and FileManager.instance
    if fm and fm.file_chooser and fm.file_chooser.path == path:gsub("/[^/]*$", "") then fm:onRefresh() end
    return entry
end

--- Always answers: the model when it can, else the first ALM, which says why the model did not.
function Alm:ask(question, files)
    files = files or {}
    if not question:find("%S") and #files == 0 then
        self:answerWithoutModel("", files)
        return
    end
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("llm") then
        self:answerWithoutModel(question, files, _("The LLM is switched off in Quick settings."))
        return
    end
    if self:isLocal() then
        local wait_text = LocalModel.waitText()
        LocalModel.start() -- also after Android ended it in the background
        if wait_text then
            self:answerWithoutModel(question, files, wait_text)
            return
        end
    end
    local asked = question
    -- a spoken question goes with the places the pointer was at while it was said (apps/kos/pointing.lua)
    local ok, Pointing = pcall(require, "apps/kos/pointing")
    if ok then asked = Pointing.withPlaces(question) end
    -- the window of the answer is there at once; where the next word comes, the letters burn (apps/kos/ui/loading.lua)
    local so_far, job
    local function keep(answer, why)
        self:record{ kind = "ask", by = "model", q = question, answer = answer, why = why, files = files }
    end
    local window = self:showAnswer(question, nil, function() -- closed before the end
        job.stop()
        if so_far then keep(so_far, _("closed before the end")) end
    end)
    job = self:request(asked, files, function(text)
        so_far = text
        window.tell(text, true)
    end, function(answer, err)
        if not answer then
            window.close()
            if so_far then keep(so_far, err) end
            self:answerWithoutModel(question, files, T(_("The model did not answer: %1"), err or _("no answer")))
            return
        end
        window.tell(answer)
        keep(answer)
    end)
end

--- One of the 302 answers of the first ALM, or nil when its table can't be read (which is then said).
function Alm:drawAnswer()
    if not answers then
        local err
        answers, err = AlmAnswers.load(PLUGIN_DIR .. "source.csv")
        if not answers then
            show(T(_("ALM has no answers: %1"), err or "?"))
            return
        end
    end
    return answers:draw()
end

function Alm:recordAnswer(a, question, files, why)
    return self:record{ kind = "ask", by = "alm", q = question ~= "" and question or nil, index = a.index,
        value = a.value, answer = a.verdict .. "\n" .. a.advice, why = why, files = files }
end

--- An answer in a window that stays. `why`: what kept the model from answering, if it was asked.
function Alm:answerWithoutModel(question, files, why)
    local a = self:drawAnswer()
    if not a then return end
    self:showOldAnswer(a, question, files, why, self:recordAnswer(a, question, files, why).heard)
end

function Alm:showOldAnswer(a, question, files, why, heard)
    local viewer
    local function go(to)
        return function()
            UIManager:close(viewer)
            self:showOldAnswer(to, question, files, why, heard)
        end
    end
    local before, after = answers:step(a.index, -1), answers:step(a.index, 1)
    local parts = { a.verse, a.verdict, a.advice }
    if why then table.insert(parts, 1, why) end -- on top: a long verse would push it out of sight
    if question ~= "" then table.insert(parts, 1, "▸ " .. ending(question, HEARD_SHOWN)) end
    if heard and heard ~= question then table.insert(parts, T(_("Heard since the last answer: %1"), ending(heard, HEARD_SHOWN))) end
    local buttons = {{
        { text = _("Previous"), enabled = before ~= nil, callback = before and go(before) },
        { text = _("Next"), enabled = after ~= nil, callback = after and go(after) },
        { text = _("Save"), callback = function()
            UIManager:close(viewer)
            self:askNote(a)
        end },
        { text = _("Close"), id = "close", callback = function() UIManager:close(viewer) end },
    }}
    if why then
        table.insert(buttons, 1, {{ text = _("Ask the model again"), callback = function()
            UIManager:close(viewer)
            self:ask(question, files)
        end }})
    end
    -- a scrolling window: some verses are longer than the screen
    viewer = TextViewer:new{
        title = "ALM #" .. a.index,
        text = table.concat(parts, "\n\n"),
        buttons_table = buttons,
    }
    UIManager:show(viewer)
end

--- Keeps an answer with a few words of your own, as the first ALM did.
function Alm:askNote(a)
    local dialog
    dialog = InputDialog:new{
        title = "ALM #" .. a.index,
        title_bar_close = true,
        input_hint = _("Your note"),
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                self:record{ kind = "note", index = a.index, value = a.value, note = dialog:getInputText() }
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Alm:showChronicle()
    local entries = Chronicle.read(chroniclePath(), waitingPath())
    local out = {}
    for i = #entries, math.max(1, #entries - 99), -1 do
        local e = entries[i]
        local head = tostring(e.ts) .. (e.index and "  ·  #" .. e.index or "") .. (e.by == "model" and "  ·  " .. _("model") or "")
        local lines = { head }
        if e.q then lines[#lines + 1] = "▸ " .. e.q end
        if e.heard and e.heard ~= e.q then lines[#lines + 1] = T(_("Heard: %1"), ending(e.heard, HEARD_SHOWN)) end
        if e.answer then lines[#lines + 1] = e.answer end
        if e.note and e.note ~= "" then lines[#lines + 1] = "✎ " .. e.note end
        out[#out + 1] = table.concat(lines, "\n")
    end
    UIManager:show(TextViewer:new{
        title = _("Chronicle"),
        text = out[1] and table.concat(out, "\n\n") or _("Nothing yet. Every answer of ALM is added here by itself."),
    })
end

--- The question with the text of the chosen files in front of it; a file that is not text is only named.
function Alm:withFiles(question, files)
    if #files == 0 then return question end
    local left = self:isLocal() and LOCAL_FILE_BYTES or FILE_BYTES
    local parts = {}
    for _i, path in ipairs(files) do
        local name = path:match("[^/]*$")
        local f = io.open(path, "rb")
        local text = f and f:read(left + 1) or ""
        if f then f:close() end
        if text == "" or text:find("%z") then
            parts[#parts + 1] = "File " .. name .. " (its content can't be read as text)"
        else
            local cut = #text > left
            if cut then text = text:sub(1, left):gsub("[\192-\255][\128-\191]*$", "") end
            left = left - #text
            parts[#parts + 1] = "File " .. name .. (cut and " (only its beginning)" or "") .. ":\n" .. text
        end
        if left <= 0 then break end
    end
    parts[#parts + 1] = question
    return table.concat(parts, "\n\n")
end

function Alm:buildMessages(question, files)
    local messages = {}
    local system_prompt = self:getSetting("alm_system_prompt", "")
    if system_prompt ~= "" then
        table.insert(messages, { role = "system", content = system_prompt })
    end
    -- an even number, so what is sent still starts with a question
    local first = self:isLocal() and math.max(1, #conversation - LOCAL_HISTORY + 1) or 1
    if self:isLocal() and #files > 0 then first = #conversation + 1 end -- the files need the room
    for i = first, #conversation do
        table.insert(messages, conversation[i])
    end
    table.insert(messages, { role = "user", content = self:withFiles(question, files) })
    return messages
end

--- told(text) each time more of the answer is there, done(answer) or done(nil, why). Returns a job with stop().
function Alm:request(question, files, told, done)
    local body = JSON.encode({
        model = self:getSetting("alm_model", DEFAULT_MODEL),
        messages = self:buildMessages(question, files),
        stream = true,
        max_tokens = self:isLocal() and LocalModel.MAX_TOKENS or nil,
    })
    local key = self:getSetting("alm_api_key", "")
    return LocalModel.stream{
        url = self:getSetting("alm_endpoint", DEFAULT_ENDPOINT), body = body, owner = "alm", title = "ALM",
        headers = key ~= "" and { ["Authorization"] = "Bearer " .. key } or nil,
        told = told,
        done = function(answer, why)
            if answer then
                table.insert(conversation, { role = "user", content = question })
                table.insert(conversation, { role = "assistant", content = answer })
            else logger.warn("ALM: request failed", why) end
            done(answer, why)
        end,
    }
end

--- A window with the answer. answer nil: it is still to come; given_up() when the window is closed before. Returns tell(text, more comes) and close().
function Alm:showAnswer(question, answer, given_up)
    local viewer
    local waiting = answer == nil
    viewer = TextViewer:new{
        title = question,
        text = answer or _("ALM is thinking…"),
        waiting = waiting,
        buttons_table = {{
            { text = _("New conversation"), callback = function()
                UIManager:close(viewer)
                self:onAlmReset()
            end },
            { text = _("Read aloud"), callback = function()
                if answer and not require("apps/kos/speech").say(answer) then
                    UIManager:show(InfoMessage:new{ text = _("This device has no speech engine.") })
                end
            end },
            { text = _("Follow up"), callback = function()
                UIManager:close(viewer)
                self:onAlmWindow()
            end },
            { text = _("Close"), callback = function() UIManager:close(viewer) end },
        }},
    }
    local closed = viewer.onCloseWidget
    function viewer:onCloseWidget()
        closed(self)
        if waiting then waiting = false given_up() end
    end
    UIManager:show(viewer)
    return {
        tell = function(text, more)
            answer, waiting = text, more or false
            viewer:setText(text, more)
        end,
        close = function()
            waiting = false
            UIManager:close(viewer)
        end,
    }
end

return Alm
