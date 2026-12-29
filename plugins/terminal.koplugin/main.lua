--[[--
This plugin provides a terminal emulator (VT52 (+some ANSI and some VT100))

@module koplugin.terminal
]]

local Device = require("device")
local logger = require("logger")
local buffer = require("string.buffer")
local util = require("util")
local ffi = require("ffi")
local C = ffi.C
require("ffi/posix_h")

local function check_prerequisites()
    -- We of course need to be able to manipulate pseudoterminals,
    -- but Kobo's init scripts fail to set this up...
    if Device:isKobo() then
        os.execute([[if [ ! -d "/dev/pts" ] ; then
            mkdir -p /dev/pts
            mount -t devpts devpts /dev/pts
            fi]])
    end

    local ptmx = C.open("/dev/ptmx", bit.bor(C.O_RDWR, C.O_NONBLOCK, C.O_CLOEXEC))
    if ptmx == -1 then
        logger.warn("Terminal: cannot open /dev/ptmx:", ffi.string(C.strerror(ffi.errno())))
        return false
    end

    if C.grantpt(ptmx) ~= 0 then
        logger.warn("Terminal: cannot use grantpt:", ffi.string(C.strerror(ffi.errno())))
        C.close(ptmx)
        return false
    end
    if C.unlockpt(ptmx) ~= 0 then
        logger.warn("Terminal: cannot use unlockpt:", ffi.string(C.strerror(ffi.errno())))
        C.close(ptmx)
        return false
    end
    C.close(ptmx)
    return true
end

-- grantpt and friends are necessary (introduced on Android in API 21).
-- So sorry for the Tolinos with (Android 4.4.x).
-- Maybe https://f-droid.org/de/packages/jackpal.androidterm/ could be an alternative then.
if (Device:isAndroid() and Device.firmware_rev < 21) or not check_prerequisites() then
    logger.warn("Terminal: Device doesn't meet some of the plugin's requirements")
    return { disabled = true, }
end

local Aliases = require("aliases")
local Dispatcher = require("dispatcher")
local DataStorage = require("datastorage")
local Event = require("ui/event")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local ButtonTable = require("ui/widget/buttontable")
local InputDialog = require("ui/widget/inputdialog")
local MultiConfirmBox = require("ui/widget/multiconfirmbox")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local TermInputText = require("terminputtext")
local TextWidget = require("ui/widget/textwidget")
local bit = require("bit")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local C_ = _.pgettext
local T = ffiUtil.template

local CHUNK_SIZE = 80 * 40 -- max. nb of read bytes (reduce this, if taps are not detected)

local shared_asker -- the file browser and the reader each have a copy of this plugin

local Terminal = WidgetContainer:extend{
    name = "terminal",
    history = "",
    is_shell_open = false,
    buffer_size = 1024 * G_reader_settings:readSetting("terminal_buffer_size", 16), -- size in kB
    refresh_time = 0.2,
    terminal_data = ".",
}

function Terminal:isExecutable(file)
    -- check if file is an executable or a command in PATH
    return ffiUtil.isExecutable(file) or util.which(file) ~= nil
end

-- Try SHELL environment variable and some standard shells
function Terminal:getDefaultShellExecutable()
    if self.default_shell_executable then return self.default_shell_executable end

    local shell = {
        "bash",
        "ash",
        "sh",
        "zsh",  -- RPROMPTs aren't really handled well, so we deprioritize it a bit
        "dash",
        "hush",
        "ksh",
        "mksh",
    }
    local env_shell = os.getenv("SHELL")
    if env_shell then
        table.insert(shell, 1, env_shell)
    end

    for dummy, file in ipairs(shell) do
        if self:isExecutable(file) then
            self.default_shell_executable = file
            break
        end
    end
    logger.dbg("Terminal: default shell is", self.default_shell_executable)

    return self.default_shell_executable
end

function Terminal:init()
    G_reader_settings:readSetting("terminal_shell", self:getDefaultShellExecutable())

    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)

    self.chunk = buffer.new(CHUNK_SIZE)

    self.terminal_data = DataStorage:getDataDir()
    lfs.mkdir(self.terminal_data .. "/scripts")
    os.remove("terminal.pid") -- clean leftover from last run
    shared_asker = self
    if Device:isAndroid() then -- for the script "linux"
        local android = require("android")
        C.setenv("UNIOS_LIB", android.nativeLibraryDir, 1)
        C.setenv("UNIOS_LINUX", (android.dir:gsub("/files/?$", "")) .. "/app_apkintellij", 1)
    end
end

function Terminal:spawnShell(cols, rows)
    if self.is_shell_open then
        self.input_widget:resize(rows, cols)
        self.input_widget:interpretAnsiSeq(self:receive())
        return true
    end

    local ptmx_name = "/dev/ptmx"
    self.ptmx = C.open(ptmx_name, bit.bor(C.O_RDWR, C.O_NONBLOCK, C.O_CLOEXEC))

    if self.ptmx == -1 then
        logger.err("Terminal: can not open", ptmx_name .. ":", ffi.string(C.strerror(ffi.errno())))
        return false
    end

    if C.grantpt(self.ptmx) ~= 0 then
        logger.err("Terminal: can not grantpt:", ffi.string(C.strerror(ffi.errno())))
        C.close(self.ptmx)
        return false
    end
    if C.unlockpt(self.ptmx) ~= 0 then
        logger.err("Terminal: can not unlockpt:", ffi.string(C.strerror(ffi.errno())))
        C.close(self.ptmx)
        return false
    end

    local ptsname = C.ptsname(self.ptmx)
    if ptsname then
        self.slave_pty = ffi.string(ptsname)
    else
        logger.err("Terminal: ptsname failed")
        C.close(self.ptmx)
        return false
    end

    logger.dbg("Terminal: slave_pty", self.slave_pty)

    -- Prepare shell call
    local function get_readline_wrapper()
        if self:isExecutable("rlfe") then
            return "rlfe"
        elseif self:isExecutable("rlwrap") then
            return "rlwrap"
        end
    end
    local profile_file = "./plugins/terminal.koplugin/profile"
    local rlw = get_readline_wrapper()
    local shell = G_reader_settings:readSetting("terminal_shell")
    local args = {}
    if shell:find("bash") then
        args = { "--rcfile", profile_file}
    end

    if not self:isExecutable(shell) then
        UIManager:show(InfoMessage:new{
            text = _("Shell is not executable"),
        })
        return false
    end

    logger.info("Terminal: spawning shell", shell)
    local pid = C.fork()
    if pid < 0 then
        logger.err("Terminal: fork failed:", ffi.string(C.strerror(ffi.errno())))
        return false
    elseif pid == 0 then
        C.close(self.ptmx)
        C.setsid()

        pid = C.getpid()
        local pid_file = io.open("terminal.pid", "w")
        if pid_file then
            pid_file:write(pid)
            pid_file:close()
        end

        local pts = C.open(self.slave_pty, C.O_RDWR)
        if pts == -1 then
            logger.err("Terminal: cannot open slave pty: ", pts)
            return false
        end

        C.dup2(pts, 0);
        C.dup2(pts, 1);
        C.dup2(pts, 2);
        C.close(pts);

        if cols and rows then
            if not Device:isAndroid() then
                os.execute("stty cols " .. cols .. " rows " .. rows)
            end
        end

        C.setenv("TERM", "vt52", 1)
        C.setenv("ENV", profile_file, 1) -- when bash is started as sh
        C.setenv("BASH_ENV", profile_file, 1) -- when bash is started non-interactive
        C.setenv("TERMINAL_DATA", self.terminal_data, 1)
        if Device:isAndroid() then
            C.setenv("ANDROID", "ANDROID", 1)
        end
        C.setenv("TERMINAL_HOME", lfs.currentdir(), 1)
        C.setenv("UNIOS_ASK", require("ask").folder(self), 1)

        -- Here we attempt to use an existing readline wrapper
        if (rlw and C.execlp(rlw, rlw, shell, unpack(args)) ~= 0)
            or C.execlp(shell, shell, unpack(args)) ~= 0 then

            -- the following two prints are shown in the terminal emulator.
            print("Terminal: something has gone really wrong in spawning the shell\n\n:-(\n")
            print("Maybe an incorrect shell: '" .. shell .. "'\nor  an incorrect wrapper: " .. tostring(rlw) .. "'\n")
            os.exit()
        end
        os.exit()
        return
    end

    self.is_shell_open = true
    if Device:isAndroid() then
        -- feed the following commands to the running shell
        self:transmit("export TERM=vt52\n")
        self:transmit("stty cols " .. cols .. " rows " .. rows .."\n")
    end

    self.input_widget:resize(rows, cols)
    self.input_widget:interpretAnsiSeq(self:receive())

    logger.info("Terminal: spawn done")
    return true
end

function Terminal:receive()
    local ptr = self.chunk:reset():ref()
    local free = CHUNK_SIZE
    repeat
        C.tcdrain(self.ptmx)
        local count = tonumber(C.read(self.ptmx, ptr, free))
        if count <= 0 then
            break
        end
        ptr = ptr + count
        free = free - count
    until free == 0
    return self.chunk:commit(CHUNK_SIZE - free):get()
end

function Terminal:refresh()
    if not self.input_widget then return end
    local next_text = self:receive()
    if next_text ~= "" then
        self.input_widget:interpretAnsiSeq(next_text)
        self.input_widget:trimBuffer(self.buffer_size)
        if self.is_shell_open then
            UIManager:tickAfterNext(function()
                UIManager:scheduleIn(self.refresh_time, Terminal.refresh, self)
            end)
        end
    else
        if self.is_shell_open then
            if self.refresh_time > 5 then
                self.refresh_time = self.refresh_time
            elseif self.refresh_time > 1 then
                self.refresh_time = self.refresh_time * 1.1
            else
                self.refresh_time = self.refresh_time * 2
            end
            UIManager:scheduleIn(self.refresh_time, Terminal.refresh, self)
        end
    end
end

function Terminal:transmit(chars)
    C.write(self.ptmx, chars, #chars)
    self.refresh_time = 1/32
    UIManager:unschedule(Terminal.refresh)
    UIManager:tickAfterNext(function()
        UIManager:scheduleIn(self.refresh_time, Terminal.refresh, self)
    end)
end

--- Is the shell waiting for a command, or does a program run in it? True also when the system does not say.
function Terminal:atPrompt()
    local TIOCGPGRP = 0x540F -- Linux on ARM and x86
    local front, pid = ffi.new("int[1]"), self:killShell(true)
    if not self.is_shell_open or C.ioctl(self.ptmx, TIOCGPGRP, front) ~= 0 then return self.is_shell_open end
    return front[0] == pid
end

--- Writes a line into the window that does not come from the shell, and lets the shell show its prompt again.
function Terminal:tell(text)
    if not self.input_widget then return end
    self.input_widget:interpretAnsiSeq("\r\27[K" .. text:gsub("\27", "") .. "\r\n")
    if self:atPrompt() then self:transmit("\r") end
end

--- A sentence for the model, which works in this terminal (ask.lua). Without one it is asked for.
function Terminal:onTerminalAsk(sentence)
    if shared_asker ~= self then return end -- one copy answers
    if not self.input_dialog then self:launchApp() end
    if self.shell_attached then require("ask").sentence(self, sentence) end
    return true
end

--- kills a running shell
-- @param ask if true ask if a shell is running, don't kill
-- @return pid if shell is running, -1 otherwise
function Terminal:killShell(ask)
    UIManager:unschedule(Terminal.refresh)
    local pid_file = io.open("terminal.pid", "r")
    if not pid_file then
        return -1
    end

    local pid = pid_file:read("*n")
    pid_file:close()

    if ask then
        return pid
    else
        local terminate = "\03\n\nexit\n"
        self:transmit(terminate)
        -- do other things before killing first
        self.is_shell_open = false
        self.history = ""
        os.remove("terminal.pid")
        C.close(self.ptmx)

        C.kill(pid, C.SIGTERM)

        local status = ffi.new('int[1]')
        -- status = tonumber(status[0])
        -- If still running: ret = 0 , status = 0
        -- If exited: ret = pid , status = 0 or 9 if killed
        -- If no more running: ret = -1 , status = 0
        C.waitpid(pid, status, 0) -- wait until shell is terminated

        return -1
    end
end

function Terminal:getCharSize()
    local tmp = TextWidget:new{
        text = " ",
        face = self.input_face,
    }
    return tmp:getSize().w
end

--- The buttons under the text; built again for every window size.
function Terminal:buttonRows()
    local rows = {{
        { text = _("Ask"), callback = function() self:onTerminalAsk() end },
        { text = "↹", callback = function() self:transmit("\009") end }, -- tabulator
        { text = "/", callback = function() self:transmit("/") end },
        -- @translators This is the ESC-key on the keyboard.
        { text = _("Esc"), callback = function() self:transmit("\027") end },
        -- @translators This is the CTRL-key on the keyboard.
        { text = _("Ctrl"), callback = function() self.ctrl = true end },
        {
            -- @translators This is the CTRL-C key combination.
            text = _("Ctrl-C"),
            callback = function()
                self:transmit("\003")
                -- consume and drop everything
                C.tcflush(self.ptmx, C.TCIFLUSH)
                while self:receive() ~= "" do
                    C.tcflush(self.ptmx, C.TCIFLUSH)
                end
                self.input_widget:addChars("\003", true) -- as we flush the queue
            end,
        },
        {
            text = "⇧",
            callback = function() self.input_widget:upLine() end,
            hold_callback = function() self.input_widget:scrollUp() end,
        },
        {
            text = "⇩",
            callback = function() self.input_widget:downLine() end,
            hold_callback = function() self.input_widget:scrollDown() end,
        },
        {
            text = "☰", -- settings menu
            callback = function()
                self.input_widget:onCloseKeyboard()
                Aliases:show(self.terminal_data .. "/scripts/aliases",
                    function()
                        self.input_widget:onShowKeyboard()
                        UIManager:setDirty(self.input_widget.parent, "ui")
                    end,
                    self)
            end,
        },
    }}
    if G_reader_settings:nilOrTrue("kos_keyboard_toolbar") then
        local ok, KeyboardToolbar = pcall(require, "apps/kos/keyboardtoolbar")
        if ok then
            table.insert(rows, KeyboardToolbar.row{ input = {
                addTextToInput = function(_self, text) self:transmit(text) end,
                addChars = function(_self, chars) self:transmit(chars) end,
                getInputText = function() return self.input_widget:getText() end,
            } })
        end
    end
    return rows
end

function Terminal:newInput(window, width, height)
    local input
    input = TermInputText:new{
        text = self.history,
        input_type = "string",
        face = self.input_face,
        para_direction_rtl = false,
        cursor_at_end = true,
        focused = true,
        scroll = true,
        width = width,
        height = height,
        padding = Size.padding.default,
        margin = Size.margin.default,
        parent = window,
        del_word_callback = function()
            self:transmit("\023") -- Ctrl+U
        end,
        enter_callback = function()
            self:transmit("\r")
        end,
        strike_callback = function(chars)
            if self.ctrl and #chars == 1 then
                local n = chars:upper():byte() - ("A"):byte()+1
                if n >= 0 then
                    chars = string.char(n)
                end
                self.ctrl = false
            end
            if chars == "\n" then
                chars = "\r\n"
            end
            self:transmit(chars)
        end,
        osc_callback = function(payload) self:onShellOsc(payload) end,
    }
    -- A tap doesn't move the cursor in a terminal; it brings the keyboard back.
    input.onTapTextBox = function() input:onShowKeyboard() return true end
    return input
end

--- How much of the window's bottom an overlaying keyboard hides (none where the keyboard has its own strip).
local function hiddenByKeyboard(window)
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    local info = ok and KbdPlace.get()
    if not (info and info.visible and info.rect) or info.mode == "floating" or info.mode == "slot" then return 0 end
    local ok_d, Dock = pcall(require, "ui/dock")
    if ok_d and Dock.isDocked(KbdPlace.keyboard) then return 0 end
    local r = window.rect
    local bar = window.workspace and 0 or window.nav_bar and window.nav_bar:getSize().h or 0
    local all = r or window.dimen -- the screen itself may be smaller now, beside docked parts
    local bottom = all and all.y + all.h or Device.screen:getHeight()
    local hidden = bottom - bar - info.rect.y
    return hidden > 0 and hidden + Size.padding.default or 0
end

--- A narrow window gets more rows, so every button stays wide enough to tap.
local function splitRows(rows, width)
    local most = math.max(2, math.floor(width / Device.screen:scaleBySize(48)))
    local out = {}
    for _i, row in ipairs(rows) do
        local parts = math.ceil(#row / most)
        local per = math.ceil(#row / parts)
        for from = 1, #row, per do
            local part = {}
            for k = from, math.min(#row, from + per - 1) do part[#part + 1] = row[k] end
            out[#out + 1] = part
        end
    end
    return out
end

--- The window's content. The text widget is one and the same for the life of the window: a new size
-- (docked, floated, resized, keyboard) only lays it out again and tells the shell.
function Terminal:build(window, width, height)
    self.input_dialog = window
    self.covered = hiddenByKeyboard(window)
    window.flows_around = true -- it ends above the keyboard, so nothing of it is bent (apps/kos/lensview.lua)
    local room = math.max(1, height - self.covered)
    local buttons = ButtonTable:new{ width = width, buttons = splitRows(self:buttonRows(), width), zero_sep = true, show_parent = window }
    local chrome = 2 * (Size.border.inputtext + Size.padding.default + Size.margin.default)
    if room - buttons:getSize().h - chrome < 5 * (self.line_height or 20) then -- a low window: text before Paste and audio
        buttons:free()
        buttons = ButtonTable:new{ width = width, buttons = splitRows({ self:buttonRows()[1] }, width), zero_sep = true, show_parent = window }
    end
    local text_w = math.max(40, width - chrome)
    local text_h = math.max(self.line_height or 20, room - buttons:getSize().h - chrome)
    local input = self.input_widget
    if input then
        input.parent, input.width, input.height = window, text_w, text_h
        input.top_line_num = nil
        input:initTextBox()
    else
        input = self:newInput(window, text_w, text_h)
        self.input_widget = input
    end
    self.line_height = input:getLineHeight()
    window.onCloseDialog = function(w) w:close() end -- Esc on a real keyboard
    window.onKeyboardPlacementChanged = function(w)
        UIManager:nextTick(function()
            if self.input_dialog == w and hiddenByKeyboard(w) ~= self.covered then w:refresh() end
        end)
    end

    local scroll_bar_width = ScrollTextWidget.scroll_bar_width + ScrollTextWidget.text_scroll_span
    local maxc = math.max(10, math.floor((text_w - scroll_bar_width) / self:getCharSize()))
    local maxr = math.max(2, math.floor(text_h / self.line_height))
    if not self.is_shell_open or not self.shell_attached then
        self.maxc, self.maxr = maxc, maxr
        self.shell_attached = self:spawnShell(maxc, maxr)
        if self.shell_attached then self:setPtySize(maxc, maxr) end
    elseif maxc ~= self.maxc or maxr ~= self.maxr then
        self.maxc, self.maxr = maxc, maxr
        input:resize(maxr, maxc)
        self:setPtySize(maxc, maxr)
    end
    return VerticalGroup:new{ align = "left", input, buttons }
end

--- Tells the kernel the terminal's size; running programs (less, vi, the shell) get SIGWINCH and redraw.
function Terminal:setPtySize(cols, rows)
    local TIOCSWINSZ = 0x5414 -- Linux on ARM and x86
    local ok, ret = pcall(function()
        return C.ioctl(self.ptmx, TIOCSWINSZ, ffi.new("unsigned short[4]", rows, cols, 0, 0))
    end)
    if not ok or ret ~= 0 then logger.warn("Terminal: cannot set the size:", ret) end
end

--- Closing asks what happens to the shell. `do_close` closes the window.
function Terminal:confirmClose(do_close)
    if not self.is_shell_open then return do_close() end
    UIManager:show(MultiConfirmBox:new{
        text = _("You can close the terminal, but leave the shell open for further commands or quit it now."),
        choice1_text = _("Close"),
        choice1_callback = function()
            -- trim trailing spaces and newlines
            self.history = self.input_widget:getText():gsub("[ \n]+$", "")
            do_close()
        end,
        choice2_text = _("Quit"),
        choice2_callback = function()
            self.history = ""
            self:killShell()
            do_close()
        end,
    })
end

function Terminal:onClose()
    self:killShell()
end

--- Home / app launcher entry: start the terminal, or bring the open one back.
function Terminal:launchApp()
    if self.input_dialog then
        require("apps/kos/windows").raise(self.input_dialog)
        self.input_widget:onShowKeyboard(true)
        return
    end
    self:onTerminalStart()
end

-- Kill the shell on plugin teardown
function Terminal:onCloseWidget()
    self:killShell()
end

function Terminal:onTerminalStart(touchmenu_instance)
    self.touchmenu_instance = touchmenu_instance

    self.input_face = Font:getFace("smallinfont",
        G_reader_settings:readSetting("terminal_font_size", 14))
    self.ctrl = false
    self.input_widget = nil
    self.shell_attached = false
    self.store_position = 1
    if self.input_dialog then self.input_dialog:close(true) end
    -- An ordinary app window: full screen, docked, floating or beside others (apps/kos/windows.lua).
    require("apps/kos/appwindow"):open{
        title = _("Terminal"),
        build = function(window, width, height) return self:build(window, width, height) end,
        confirm_close = function(_window, do_close) self:confirmClose(do_close) end,
        on_close = function()
            UIManager:unschedule(Terminal.refresh)
            if self.input_widget then self.input_widget:onCloseKeyboard() end
            self.input_dialog, self.input_widget = nil, nil
            if self.touchmenu_instance then self.touchmenu_instance:updateItems() end
        end,
    }
    if self.shell_attached then
        UIManager:scheduleIn(0.25, Terminal.refresh, self, true)
        self.input_widget:onShowKeyboard(true)
    else
        self.input_dialog:close(true)
    end
end

function Terminal:addToMainMenu(menu_items)
    menu_items.terminal = {
        text = _("Terminal emulator"),
--        sorting_hint = "more_tools",
        keep_menu_open = true,
        sub_item_table = {
            {
                text = _("About terminal emulator"),
                callback = function()
                    local about_text = _([[Terminal emulator can start a shell (command prompt).

There are two environment variables TERMINAL_HOME and TERMINAL_DATA containing the path of the install and the data folders.

Commands to be executed on start can be placed in:
'$TERMINAL_DATA/scripts/profile.user'.

Aliases (shortcuts) to frequently used commands can be placed in:
'$TERMINAL_DATA/scripts/aliases'.]])
                    if not Device:isAndroid() then
                        about_text = about_text .. "\n\n" .. _("You can use 'shfm' as a file manager, '?' shows shfm’s help message.")
                    end

                    UIManager:show(InfoMessage:new{
                        text = about_text,
                    })
                end,
                keep_menu_open = true,
                separator = true,
            },
            {
                text_func = function()
                    local state = self.is_shell_open and _("running") or _("not running")
                    return T(_("Open terminal session (%1)"), state)
                end,
                callback = function(touchmenu_instance)
                    self:onTerminalStart(touchmenu_instance)
                end,
                keep_menu_open = true,
            },
            {
                text = _("End terminal session"),
                enabled_func = function()
                    return self:killShell(true) >= 0
                end,
                callback = function(touchmenu_instance)
                    self:killShell()
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                end,
                keep_menu_open = true,
                separator = true,
            },
            {
                text_func = function()
                    return T(_("Font size: %1"),
                        G_reader_settings:readSetting("terminal_font_size", 14))
                end,
                callback = function(touchmenu_instance)
                    local cur_size = G_reader_settings:readSetting("terminal_font_size")
                    local size_spin = SpinWidget:new{
                        value = cur_size,
                        value_min = 8,
                        value_max = 30,
                        value_hold_step = 2,
                        default_value = 14,
                        title_text = _("Terminal emulator font size"),
                        callback = function(spin)
                            G_reader_settings:saveSetting("terminal_font_size", spin.value)
                            if touchmenu_instance then touchmenu_instance:updateItems() end
                        end,
                    }
                    UIManager:show(size_spin)
                end,
                keep_menu_open = true,
            },
            {
                text_func = function()
                    return T(_("Buffer size: %1 kB"),
                        G_reader_settings:readSetting("terminal_buffer_size", 16))
                end,
                callback = function(touchmenu_instance)
                    local cur_buffer = G_reader_settings:readSetting("terminal_buffer_size")
                    local buffer_spin = SpinWidget:new{
                        value = cur_buffer,
                        value_min = 10,
                        value_max = 30,
                        value_hold_step = 2,
                        default_value = 16,
                        unit = C_("Data storage size", "kB"),
                        title_text = _("Terminal emulator buffer size (kB)"),
                        callback = function(spin)
                            G_reader_settings:saveSetting("terminal_buffer_size", spin.value)
                            if touchmenu_instance then touchmenu_instance:updateItems() end
                        end,
                    }
                    UIManager:show(buffer_spin)
                end,
                keep_menu_open = true,
            },
            {
                text_func = function()
                    return T(_("Shell executable: %1"), G_reader_settings:readSetting("terminal_shell"))
                end,
                callback = function(touchmenu_instance)
                    self.shell_dialog = InputDialog:new{
                        title = _("Shell to use"),
                        description = T(_("Here you can select the startup shell.\nDefault: %1"),
                                      self:getDefaultShellExecutable()),
                        input = G_reader_settings:readSetting("terminal_shell"),
                        buttons = {{
                            {
                                text = _("Cancel"),
                                callback = function()
                                    UIManager:close(self.shell_dialog)
                                end,
                            },
                            {
                                text = _("Default"),
                                callback = function()
                                    G_reader_settings:saveSetting("terminal_shell", self:getDefaultShellExecutable())
                                    UIManager:close(self.shell_dialog)
                                    if touchmenu_instance then
                                        touchmenu_instance:updateItems()
                                    end
                                end,
                            },
                            {
                                text = _("Save"),
                                is_enter_default = true,
                                callback = function()
                                    local new_shell = self.shell_dialog:getInputText()
                                    if new_shell == "" then
                                        new_shell = "sh"
                                    end
                                    if self:isExecutable(new_shell) then
                                        G_reader_settings:saveSetting("terminal_shell", new_shell)
                                        UIManager:close(self.shell_dialog)
                                        if touchmenu_instance then
                                            touchmenu_instance:updateItems()
                                        end
                                    else
                                        UIManager:show(InfoMessage:new{
                                            text = _("Shell is not executable"),
                                        })
                                    end
                                end
                            },
                        }}}
                    UIManager:show(self.shell_dialog)
                    self.shell_dialog:onShowKeyboard()
                end,
                keep_menu_open = true,
            },
        }
    }
end

--[[--
Bridge from the shell to the rest of KOReader.

The `ko` script (on the terminal's PATH) prints an OSC string
`ESC ] koreader;<verb>;<argument> BEL`, which lands here:

    ko action <dispatcher action>   run any action the gestures can run
    ko event <EventName> [text]     broadcast an event to every plugin
    ko alm <question>               ask the ALM plugin
    ko close                        close the terminal window
--]]
function Terminal:onShellOsc(payload)
    local verb, arg = payload:match("^koreader;([%w_]+);?(.*)$")
    if not verb then return end
    logger.dbg("Terminal: shell bridge", verb, arg)
    if verb == "action" and arg ~= "" then
        UIManager:nextTick(function()
            Dispatcher:execute({ [arg] = true })
        end)
    elseif verb == "event" and arg ~= "" then
        local name, text = arg:match("^([%w_]+);?(.*)$")
        if name then
            UIManager:nextTick(function()
                UIManager:broadcastEvent(Event:new(name, text ~= "" and text or nil))
            end)
        end
    elseif verb == "alm" then
        UIManager:nextTick(function()
            UIManager:broadcastEvent(Event:new("AlmAsk", arg ~= "" and arg or nil))
        end)
    elseif verb == "close" then
        UIManager:nextTick(function()
            if self.input_dialog then
                self.input_dialog:close(true)
            end
        end)
    end
end

function Terminal:onDispatcherRegisterActions()
    Dispatcher:registerAction("terminal",
        {category = "none", event = "TerminalStart", title = _("Terminal emulator"), device = true})
end

return Terminal
