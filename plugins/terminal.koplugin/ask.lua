-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The model on this phone and the terminal, linked: a sentence becomes commands in the terminal that is open, and what they
print goes back to the model (apps/kos/shellagent.lua). Only commands that just read run by themselves; every other one is
shown first and needs a yes, each time.
]]
local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LocalModel = require("apps/kos/localmodel")
local ShellAgent = require("apps/kos/shellagent")
local ShellGuard = require("apps/kos/shellguard")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")

local Ask = {}

local POLL = 0.2
local READ_TIME = 30 -- seconds a command that only reads may take

-- Lua's side of the shell: `sh run.sh` runs command.sh in the open terminal and leaves output and exit code in files
local RUN = [[
cd_="%s"
: > "$cd_/started"
trap ':' INT
printf '\033[A\033[K$ '; cat "$cd_/shown"; echo
linux() { sh "$TERMINAL_HOME/plugins/terminal.koplugin/linux" "$@"; }
{ ( . "$cd_/command.sh" ) %s 2>&1; echo $? > "$cd_/code.new"; } | tee "$cd_/output"
[ -s "$cd_/code.new" ] || echo 130 > "$cd_/code.new"
mv "$cd_/code.new" "$cd_/code"
]]

--- A folder that only UniOS can write to: another program must not change a command between the yes and the run.
function Ask.folder(terminal)
    local ok, android = pcall(require, "android")
    local dir = ok and type(android) == "table" and android.dir and (android.dir:gsub("/files/?$", "")) .. "/no_backup"
        or terminal.terminal_data .. "/cache"
    lfs.mkdir(dir)
    dir = dir .. "/terminal"
    lfs.mkdir(dir)
    return dir
end

local function write(path, text)
    local f = assert(io.open(path, "wb"))
    f:write(text)
    f:close()
end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

--- Runs a command in the open terminal, where the person sees it. ended(exit code, output), or ended(nil, why).
function Ask.run(terminal, command, run, ended)
    if not terminal:atPrompt() then return ended(nil, _("Another program is running in the terminal.")) end
    local dir = Ask.folder(terminal)
    for _i, name in ipairs{ "started", "code", "code.new", "output" } do os.remove(dir .. "/" .. name) end
    write(dir .. "/shown", command)
    write(dir .. "/command.sh", run .. "\n")
    local only_reads = run ~= command or ShellGuard.reads(command) ~= nil
    write(dir .. "/run.sh", RUN:format(dir, only_reads and "< /dev/null" or ""))
    terminal:transmit('sh "$UNIOS_ASK/run.sh"\r') -- short, so that run.sh can take this line away
    local waited = 0
    local function look()
        if not terminal.is_shell_open or not terminal.input_dialog then return ended(nil, _("The terminal was closed.")) end
        local code = read(dir .. "/code")
        if code then return ended(tonumber(code) or 1, read(dir .. "/output") or "") end
        waited = waited + POLL
        if waited > 5 and not lfs.attributes(dir .. "/started") then return ended(nil, _("The terminal does not answer.")) end
        if only_reads and waited > READ_TIME then
            terminal:transmit("\003")
            waited = 0
        end
        UIManager:scheduleIn(POLL, look)
    end
    UIManager:scheduleIn(POLL, look)
end

local function confirm(command, sign, decided)
    -- "never" in the program Master record holds here too; "always" does not: a model's command is asked for each time
    local known, answer = pcall(function() return require("apps/kos/filegate").mayRun("llm", command) end)
    if known and answer == "refuse" then return decided(nil) end
    local d
    local function close(answer)
        UIManager:close(d)
        decided(answer)
    end
    d = ButtonDialog:new{
        title = _("This can change something on this device. Run it?") .. "\n\n" .. command,
        dismissable = false,
        buttons = {
            { { text = _("Run once"), callback = function() close(command) end } },
            { { text = _("Correct"), callback = function()
                UIManager:close(d)
                Ask.input(_("Correct the command"), command, _("Run"), decided)
            end },
            { text = _("Don't run"), id = "close", callback = function() close(nil) end } },
        },
    }
    UIManager:show(d)
end

--- A line of text; done(text) or done(nil).
function Ask.input(title, text, button, done)
    local d
    local function close(answer)
        UIManager:close(d)
        done(answer)
    end
    d = InputDialog:new{
        title = title, input = text, allow_newline = false,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() close(nil) end },
            { text = button, is_enter_default = true, callback = function()
                local typed = d:getInputText()
                close(typed:find("%S") and typed or nil)
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

--- Why the model can't be asked now, or nil.
local function missing()
    if not require("apps/kos/services").enabled("llm") or LocalModel.state() == "none" then
        return _("The model on this device is not available.")
    end
    local wait = LocalModel.waitText()
    if wait then LocalModel.start() end
    return wait
end

local function record(command, allowed, code, bytes)
    if allowed == true then pcall(function() require("apps/kos/filewatch").after("llm") end) end
    -- only the program's name: the log of signals never holds what was typed
    pcall(function()
        require("apps/kos/executor").output("shell", ShellGuard.program(command), { value = code, asked = "llm", allowed = allowed,
            bytes = bytes, failed = allowed == false and "refused" or code ~= 0 and "exit " .. tostring(code) or nil })
    end)
end

--- Asks for a sentence when there is none, and answers it in the terminal.
function Ask.sentence(terminal, sentence)
    if terminal.asking then return end
    local why = missing()
    if why then return UIManager:show(InfoMessage:new{ text = why }) end
    if not sentence then
        return Ask.input(_("What should be done?"), nil, _("Ask"), function(text) if text then Ask.sentence(terminal, text) end end)
    end
    terminal.asking = true
    local linux = os.getenv("UNIOS_LINUX")
    ShellAgent.run(sentence, {
        linux = linux and lfs.attributes(linux .. "/rootfs/usr/bin", "mode") == "directory",
        ask = function(request, answered)
            local body = require("json").encode(request)
            local Trapper = require("ui/trapper")
            Trapper:wrap(function()
                local completed, answer = Trapper:dismissableRunInSubprocess(function()
                    return LocalModel.ask(LocalModel.ENDPOINT, body)
                end, _("The model is thinking… (tap to stop)"), true)
                Trapper:clear()
                if not completed then return answered(nil, _("Stopped.")) end
                answer = answer or "-"
                if answer:sub(1, 1) == "+" then return answered(answer:sub(2)) end
                answered(nil, _("The model did not answer: ") .. answer:sub(2))
            end)
        end,
        confirm = confirm,
        shell = function(command, run, ended) Ask.run(terminal, command, run, ended) end,
        record = record,
        done = function(text, ok)
            terminal.asking = false
            if text then terminal:tell((ok and _("Model: ") or "✗ ") .. text) end
        end,
    })
end

return Ask
