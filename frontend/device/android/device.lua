local A, android = pcall(require, "android")  -- luacheck: ignore
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Generic = require("device/generic/device")
local UIManager
local ffi = require("ffi")
local C = ffi.C
local FFIUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local _ = require("gettext")
local T = FFIUtil.template

local function yes() return true end
local function no() return false end

local function getCodename()
    local api = android.app.activity.sdkVersion
    local codename = ""

    if api > 30 then
        codename = "S"
    elseif api == 30 then
        codename = "R"
    elseif api == 29 then
        codename = "Q"
    elseif api == 28 then
        codename = "Pie"
    elseif api == 27 or api == 26 then
        codename = "Oreo"
    elseif api == 25 or api == 24 then
        codename = "Nougat"
    elseif api == 23 then
        codename = "Marshmallow"
    elseif api == 22 or api == 21 then
        codename = "Lollipop"
    elseif api == 19 then
        codename = "KitKat"
    elseif api < 19 and api >= 16 then
        codename = "Jelly Bean"
    elseif api < 16 and api >= 14 then
        codename = "Ice Cream Sandwich"
    end

    return codename
end

-- third-party app support
local external = require("device/thirdparty"):new{
    dicts = {
        { "Aard2", "Aard2", false, "itkach.aard2", "aard2" },
        { "Alpus", "Alpus", false, "com.ngcomputing.fora.android", "search" },
        { "ColorDict", "ColorDict", false, "com.socialnmobile.colordict", "send" },
        { "DictTango", "DictTango", false, "cn.jimex.dict", "send" },
        { "Eudic", "Eudic", false, "com.eusoft.eudic", "send" },
        { "EudicPlay", "Eudic (Google Play)", false, "com.qianyan.eudic", "send" },
        { "Fora", "Fora Dict", false, "com.ngc.fora", "search" },
        { "ForaPro", "Fora Dict Pro", false, "com.ngc.fora.android", "search" },
        { "GoldenFree", "GoldenDict Free", false, "mobi.goldendict.android.free", "send" },
        { "GoldenPro", "GoldenDict Pro", false, "mobi.goldendict.android", "send" },
        { "Kiwix", "Kiwix", false, "org.kiwix.kiwixmobile", "text" },
        { "KiwixStandalone", "Kiwix (F-Droid)", false, "org.kiwix.kiwixmobile.standalone", "text" },
        { "LookUp", "Look Up", false, "gaurav.lookup", "send" },
        { "LookUpPro", "Look Up Pro", false, "gaurav.lookuppro", "send" },
        { "Mdict", "Mdict", false, "cn.mdict", "send" },
        { "OSS-Dict", "OSS-Dict", false, "com.akylas.aard2", "send" },
        { "QuickDic", "QuickDic", false, "de.reimardoeffinger.quickdic", "quickdic" },
    },
    check = function(self, app)
        return android.isPackageEnabled(app)
    end,
}

local Device = Generic:extend{
    isAndroid = yes,
    model = android.prop.product,
    hasKeys = yes,
    hasDPad = no,
    hasSeamlessWifiToggle = no, -- Requires losing focus to the sytem's network settings and user interaction
    hasExitOptions = no,
    hasEinkScreen = function() return android.isEink() end,
    hasColorScreen = android.isColorScreen() and yes or no,
    hasFrontlight = android.hasLights,
    hasNaturalLight = android.isWarmthDevice,
    canRestart = yes, -- the launcher's main process starts it again (UiRestart.kt)
    canSuspend = no,
    firmware_rev = android.app.activity.sdkVersion,
    home_dir = android.getExternalStoragePath(),
    display_dpi = android.lib.AConfiguration_getDensity(android.app.config),
    isHapticFeedbackEnabled = yes,
    isDefaultFullscreen = function() return android.app.activity.sdkVersion >= 19 end,
    hasClipboard = yes,
    hasOTAUpdates = android.ota.isEnabled,
    hasOTARunning = function() return android.ota.isRunning end,
    hasFastWifiStatusQuery = yes,
    hasSystemFonts = yes,
    canOpenLink = yes,
    openLink = function(self, link)
        if not link or type(link) ~= "string" then return end
        return android.openLink(link)
    end,
    canImportFiles = function() return android.app.activity.sdkVersion >= 19 end,
    hasExternalSD = function() return android.getExternalSdPath() end,
    importFile = function(path) android.importFile(path) end,
    canShareText = yes,
    doShareText = function(self, text, reason, title, mimetype)
        android.sendText(text, reason, title, mimetype)
    end,

    canExternalDictLookup = yes,
    getExternalDictLookupList = function() return external.dicts end,
    doExternalDictLookup = function (self, text, method, callback)
        external.when_back_callback = callback
        local _, app, action = external:checkMethod("dict", method)
        if action then
            android.dictLookup(text, app, action)
        end
    end,
}

function Device:otaModel()
    -- "x86", "x64", "arm", "arm64", "ppc", "mips" or "mips64".
    local arch = jit.arch
    local model
    if arch == "arm64" then
        model = "android-arm64"
    elseif arch == "x86" then
        model = "android-x86"
    elseif arch == "x64" then
        model = "android-x86_64"
    else
        model = "android"
    end
    return model, "link"
end

-- Split-screen / freeform window support.
-- The launcher reports the size of the whole display, which is wrong as soon
-- as we only get part of it (multi-window). Our native window knows its real
-- size, so when it is smaller than the display, use that instead.
local display_width, display_height -- the launcher's original functions
local AndroidBars = require("apps/kos/androidbars")

-- Calls a method of the launcher's MainActivity that takes one text or nothing and returns text or
-- nothing. nil when this launcher doesn't have it.
local function callLauncher(name, text)
    return android.jni:context(android.app.activity.vm, function(jni)
        local env, object = jni.env, android.app.activity.clazz
        local class = env[0].GetObjectClass(env, object)
        local method = env[0].GetMethodID(env, class, name, text and "(Ljava/lang/String;)V" or "()Ljava/lang/String;")
        env[0].DeleteLocalRef(env, class)
        if method == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        if text then
            local arg = env[0].NewStringUTF(env, text)
            env[0].CallVoidMethod(env, object, method, arg)
            env[0].DeleteLocalRef(env, arg)
            return nil
        end
        local result = env[0].CallObjectMethod(env, object, method)
        if result == nil then return nil end
        local s = jni:to_string(result)
        env[0].DeleteLocalRef(env, result)
        return s
    end)
end

local function getWindowSize()
    local bars_w, bars_h = AndroidBars.size()
    if bars_w then return bars_w, bars_h end
    local window = android.app.window
    if window == nil then return end
    local ok, w, h = pcall(function()
        return android.lib.ANativeWindow_getWidth(window), android.lib.ANativeWindow_getHeight(window)
    end)
    if not ok or w <= 0 or h <= 0 then return end
    return w, h
end

local function getMultiWindowSize()
    local w, h = getWindowSize()
    if not w then return end
    -- The launcher keeps our surface clear of Android's bars and the camera: it is the screen.
    if AndroidBars.available() then return w, h end
    -- A full-screen window covers at least the usable display area
    -- (the display size minus the notch, if any).
    if w < display_width() or h < display_height() then
        return w, h
    end
end

local function installWindowSizeHooks()
    if display_width then return end -- once
    display_width = android.getScreenWidth
    display_height = android.getScreenHeight
    android.getScreenWidth = function()
        local w = getMultiWindowSize()
        return w or display_width()
    end
    android.getScreenHeight = function()
        local _, h = getMultiWindowSize()
        return h or display_height()
    end
end

Device._resize_listen_until = 0

--- Size of the physical display (not our window): for per-screen DPI. Kept for a second, and until the window changes: every size that
-- UniOS calculates asks for it (apps/kos/scaling.lua, for each word and icon), and Android answers through Java, thousands of times slower.
local shown = {}
function Device:getDisplaySize()
    local now = time.now()
    if not shown.at or now - shown.at > time.s(1) then shown.w, shown.h, shown.at = display_width(), display_height(), now end
    return shown.w, shown.h
end

-- Android's bars moved, or its back, home or recents was pressed. The launcher writes a code to the
-- event socket that ffi/input_android doesn't know: waitForEvent wakes up without an event, which
-- hardly ever happens otherwise, and that is the moment to look.
function Device:_installAndroidBars()
    if not AndroidBars.available() then return end
    AndroidBars.install(self.input, C.EV_ABS, C.ABS_MT_POSITION_X, C.ABS_MT_POSITION_Y)
    local backend = self.input.input
    local waitForEvent = backend.waitForEvent
    local function key(value)
        local ms = require("ui/time").to_ms(require("ui/time").now())
        return { type = C.EV_KEY, code = C.AKEYCODE_BACK, value = value,
            time = { sec = math.floor(ms / 1000), usec = ms % 1000 * 1000 } }
    end
    backend.waitForEvent = function(sec, usec)
        local ok, ev, timer = waitForEvent(sec, usec)
        if ok == false and ev == C.EINTR then
            require("apps/kos/nativewindow").wake()
            local events = AndroidBars.wake(function() self:_checkWindowSize() end, key)
            if events and not android.isBackButtonIgnored() then return true, events end
        end
        return ok, ev, timer
    end
end

-- Android is answered while UniOS computes (touchguard.lua). Work of more than 3 s is written down with the window that was in front.
function Device:_installTouchGuard(framebuffer)
    if lfs.attributes(require("datastorage"):getDataDir() .. "/noTouchGuard", "mode") then return end -- an empty file switches it off
    local Guard = require("device/android/touchguard")
    local ok, why = Guard.install(android, require("ffi/input_android"), framebuffer)
    if not ok then return logger.warn("TouchGuard:", why) end
    local Workbar = require("device/android/workbar")
    Guard.screen = self.screen
    Workbar.install(Guard, require("datastorage"):getSettingsDir() .. "/longwork.tsv", function() return android.getScreenWidth(), android.getScreenHeight() end)
    Guard.on_long = function(ms, kept)
        local manager = require("ui/uimanager")
        local top = manager:getTopmostVisibleWidget() or {}
        local what, its = manager:longest()
        local line = ("%s\t%.1f\t%d\t%s\t%s %.1f"):format(os.date("%Y-%m-%d %H:%M:%S"), ms / 1000, kept, tostring(top.name or top.title or top.id):gsub("%s+", " "):sub(1, 60), what, its / 1000)
        logger.warn("UniOS was busy, seconds, touches kept, window, what took longest:", line)
        pcall(function() require("apps/kos/work").long(ms, what) end) -- for the Task manager
        Workbar.took(what, its)
        local file = io.open(require("datastorage"):getSettingsDir() .. "/longwork.tsv", "a")
        if file then file:write(line, "\n") file:close() end
    end
end

function Device:_checkWindowSize()
    shown.at = nil
    -- Folding / unfolding switches the physical display: its density may differ,
    -- and a DPI may be stored for it. Apply both first.
    local dpi_changed = false
    local ok_s, Scaling = pcall(require, "apps/kos/scaling")
    if ok_s and Scaling.refreshDensity(self) then
        dpi_changed = true
    end
    local ok, DisplayProfiles = pcall(require, "apps/kos/displayprofiles")
    if ok and display_width then
        local key = DisplayProfiles.key(display_width(), display_height())
        if key ~= self._display_key then
            local first = self._display_key == nil -- startup: DPI already applied in init
            self._display_key = key
            if not first then
                dpi_changed = DisplayProfiles.onDisplayChanged(self, display_width(), display_height()) or dpi_changed
            end
        end
    end
    local size_changed = android.screen.width ~= android.getScreenWidth()
        or android.screen.height ~= android.getScreenHeight()
    if not size_changed and not dpi_changed then
        return false
    end
    local function resize() self:_resizeWindow(size_changed, dpi_changed, ok_s and Scaling, ok and DisplayProfiles) end
    local SystemInput = package.loaded["apps/kos/systeminput"]
    if SystemInput then SystemInput.whileResizing(resize) else resize() end
    return true
end

function Device:_resizeWindow(size_changed, dpi_changed, Scaling, DisplayProfiles)
    if size_changed then self.screen:resize() end
    -- Pop-up / freeform window resize: check if proportional window-fit scaling changed,
    -- so ui/size paddings, borders and fonts adapt live like a desktop app.
    if size_changed and Scaling and Scaling.installed and Scaling.windowFitScale then
        local fb = self.screen
        local win_w = (fb.full_bb and fb.full_bb:getWidth()) or fb:getWidth()
        local win_h = (fb.full_bb and fb.full_bb:getHeight()) or fb:getHeight()
        local taken_w, taken_h = AndroidBars.taken()
        win_w, win_h = win_w + taken_w, win_h + taken_h
        local dw, dh = display_width and display_width(), display_height and display_height()
        local fit = Scaling.windowFitScale(win_w, win_h, fb:getDPI(), Scaling.popupAutoscaleEnabled(), dw, dh)
        if self._popup_fit_scale ~= fit then
            self._popup_fit_scale = fit
            dpi_changed = DisplayProfiles and true or dpi_changed -- another scale: sizes and book text too, not only the layout
        end
    end
    local new_size = self.screen:getSize()
    logger.info("Resizing screen to", new_size, dpi_changed and "with new scale" or "")
    if dpi_changed then
        -- Recompute shared sizes, rebuild the UI, resize book text (it's in pixels).
        DisplayProfiles.refreshSizes()
        DisplayProfiles.relayout(self)
        return
    end
    local FileManager = require("apps/filemanager/filemanager")
    UIManager:broadcastEvent(Event:new("SetDimensions", new_size))
    UIManager:broadcastEvent(Event:new("ScreenResize", new_size))
    UIManager:broadcastEvent(Event:new("RedrawCurrentPage"))
    if FileManager.instance then
        FileManager.instance:reinit(FileManager.instance.path,
            FileManager.instance.focused_file)
    end
end

function Device:init()
    AndroidBars.attach(callLauncher)
    self.restartLauncher = function(why) callLauncher("restartUi", why) end
    require("apps/kos/nativewindow").attach(callLauncher)
    require("apps/kos/closedwindows").attach(callLauncher)
    require("apps/kos/dragshape").attach(callLauncher)
    require("apps/kos/actions").attach(callLauncher)
    installWindowSizeHooks()
    if AndroidBars.available() then -- set before the hooks, from the whole display
        android.screen.width, android.screen.height = android.getScreenWidth(), android.getScreenHeight()
    end
    -- It shows a white picture as soon as it exists. The launcher's start picture stays instead, until the
    -- first window is drawn.
    local Framebuffer = require("ffi/framebuffer_android")
    local updateWindow = Framebuffer._updateWindow
    Framebuffer._updateWindow = function() end
    self.screen = Framebuffer:new{device = self, debug = logger.dbg}
    Framebuffer._updateWindow = updateWindow
    self.screen.whole_window = not android.isEink() -- every refresh copies the whole picture (UIManager:_repaint)
    self:_installTouchGuard(Framebuffer)
    -- the window outside the viewport keeps the theme background, never flashes white
    pcall(function() require("apps/kos/screenfill").install(self.screen) end)
    -- shell-bridge calls from outside core UniOS ask first (apps/kos/privgate.lua)
    pcall(function() require("apps/kos/privgate").install(android) end)
    self.powerd = require("device/android/powerd"):new{device = self}

    local event_map = dofile("frontend/device/android/event_map.lua")

    -- Keys KOReader has no use for right now go back to Android (see keygate.lua).
    require("device/android/keygate").install(android, function()
        local ReaderUI = package.loaded["apps/reader/readerui"]
        return {
            event_map = self.input and self.input.event_map or event_map,
            volume_keys_in_use = not android.getVolumeKeysIgnored()
                and ReaderUI ~= nil and ReaderUI.instance ~= nil,
        }
    end)
    -- Back walks KOReader's own stack, then closes KOReader so Android shows the app it
    -- came from. Nothing is parked in the background (readerback.lua, filemanager.lua).
    if G_reader_settings:hasNot("back_to_exit") then
        G_reader_settings:saveSetting("back_to_exit", "leave")
    end

    self.input = require("device/input"):new{
        device = self,
        event_map = event_map,
        handleMiscEv = function(this, ev)
            logger.dbg("Android application event", ev.code)
            -- UniOS: without a surface nobody sees anything of it, so no picture is made (apps/kos/ui/seen.lua)
            if ev.code == C.APP_CMD_PAUSE and package.loaded["device/android/touchguard"] then package.loaded["device/android/touchguard"].keep(android.app, android.lib) end
            if ev.code == C.APP_CMD_TERM_WINDOW then require("apps/kos/ui/seen").leave(true)
            elseif ev.code == C.APP_CMD_INIT_WINDOW then require("apps/kos/ui/seen").leave(false) end
            if ev.code == C.APP_CMD_SAVE_STATE then
                if not this.device.own_page then UIManager:broadcastEvent(Event:new("FlushSettings")) end
            elseif ev.code == C.APP_CMD_DESTROY then
                UIManager:quit()
            elseif ev.code == C.APP_CMD_GAINED_FOCUS
                or ev.code == C.APP_CMD_INIT_WINDOW
                or ev.code == C.APP_CMD_WINDOW_REDRAW_NEEDED then
                -- The window surface may only get its new size shortly after a
                -- configuration change (split-screen, freeform window resize).
                if not ((AndroidBars.available() or ev.code == C.APP_CMD_WINDOW_REDRAW_NEEDED
                            and os.time() <= this.device._resize_listen_until)
                        and this.device:_checkWindowSize()) then
                    this.device.screen:_updateWindow()
                end
            elseif ev.code == C.APP_CMD_LOST_FOCUS
                or ev.code == C.APP_CMD_TERM_WINDOW then
                this.device.input:resetState()
            elseif ev.code == C.APP_CMD_CONFIG_CHANGED then
                -- orientation and size changes, split-screen divider moved, freeform window resized
                this.device._resize_listen_until = os.time() + 3
                this.device:_checkWindowSize()
            elseif ev.code == C.APP_CMD_WINDOW_RESIZED then
                -- Native window surface resized (freeform/pop-up window drag): always check immediately
                this.device._resize_listen_until = os.time() + 3
                this.device:_checkWindowSize()
            elseif ev.code == C.APP_CMD_CONTENT_RECT_CHANGED then
                -- Only follow-ups of a configuration change: the on-screen keyboard
                -- must not make us relayout the whole UI.
                if os.time() <= this.device._resize_listen_until then
                    this.device:_checkWindowSize()
                end
                -- to-do: keyboard connected, disconnected
            elseif ev.code == C.APP_CMD_RESUME then
                if this.device.own_page then
                    this.device.own_page = nil -- it was away for a moment only, and nothing was put to rest
                elseif not android.prop.brokenLifecycle then
                    UIManager:broadcastEvent(Event:new("Resume"))
                end
                if external.when_back_callback then
                    external.when_back_callback()
                    external.when_back_callback = nil
                end

                -- what happened on Android's side meanwhile
                UIManager:nextTick(function() require("apps/kos/executor").drain() end)
                if android.ota.isPending then
                    UIManager:scheduleIn(0.1, self.install)
                else
                    local new_file = android.getIntent()
                    if new_file == "kos:quicksettings" then
                        -- KoLauncher's Control panel: Home, which has the switches too (apps/kos/windesktop.lua)
                        UIManager:scheduleIn(0.1, function()
                            UIManager:broadcastEvent(Event:new(require("apps/kos/winstyle").enabled() and "ShowAppLauncher" or "ShowQuickToggles"))
                        end)
                    elseif new_file == "kos:assistant" then
                        UIManager:scheduleIn(0.1, function() require("apps/kos/executor").assistant() end)
                    elseif new_file ~= nil and new_file:match("^kos:gaze\n") then
                        -- what the eyes ask for
                        UIManager:scheduleIn(0.1, function() require("apps/kos/gaze").order(new_file) end)
                    elseif new_file ~= nil and new_file:match("^kos:%l+/") then
                        -- another program asks for a file, or shows one in Files
                        UIManager:scheduleIn(0.1, function() require("apps/kos/choosefile").intent(new_file) end)
                    elseif new_file ~= nil and lfs.attributes(new_file, "mode") == "file" then
                        -- we cannot blit to a window here since we have no focus yet.
                        local InfoMessage = require("ui/widget/infomessage")
                        local BD = require("ui/bidi")
                        UIManager:scheduleIn(0.1, function()
                            UIManager:show(InfoMessage:new{
                                text = T(_("Opening file '%1'."), BD.filepath(new_file)),
                                timeout = 0.0,
                            })
                        end)
                        UIManager:scheduleIn(0.2, function()
                            -- .kos / .record and other kos file types go to their app, books to the reader
                            local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
                            if not (ok and FileHandlers:openShared(new_file)) then
                                require("apps/reader/readerui"):doShowReader(new_file)
                            end
                        end)
                    else
                        -- check if we're resuming from importing content.
                        local content_path = android.getLastImportedPath()
                        if content_path ~= nil then
                            local FileManager = require("apps/filemanager/filemanager")
                            UIManager:scheduleIn(0.5, function()
                                if FileManager.instance then
                                    FileManager.instance:onRefresh()
                                else
                                    FileManager:showFiles(content_path)
                                end
                            end)
                        end
                    end
                end
            elseif ev.code == C.APP_CMD_PAUSE then
                if this.device:pausedByOwnPage() then return end
                if not android.prop.brokenLifecycle then
                    UIManager:broadcastEvent(Event:new("RequestSuspend"))
                end
            elseif ev.code == C.AEVENT_POWER_CONNECTED then
                UIManager:broadcastEvent(Event:new("Charging"))
            elseif ev.code == C.AEVENT_POWER_DISCONNECTED then
                UIManager:broadcastEvent(Event:new("NotCharging"))
            elseif ev.code == C.AEVENT_DOWNLOAD_COMPLETE then
                android.ota.isRunning = false
                if android.isResumed() then
                    self:install()
                else
                    android.ota.isPending = true
                end
            end
        end,
        hasClipboardText = function()
            return android.hasClipboardText()
        end,
        getClipboardText = function()
            return android.getClipboardText()
        end,
        setClipboardText = function(text)
            return android.setClipboardText(text)
        end,
    }

    -- disable translation for specific models, where media keys follow gravity, see https://github.com/koreader/koreader/issues/12423
    local models = {
        go7 = true,
        gocolor7 = true,
        gocolor7_2 = true,
        hibreak = true,
        moaanmix7 = true,
        xiaomi_reader = true,
    }

    if models[android.prop.model] then
        self.input:disableRotationMap()
    end

    -- check if we have a keyboard
    if android.lib.AConfiguration_getKeyboard(android.app.config)
       == C.ACONFIGURATION_KEYBOARD_QWERTY
    then
        self.hasKeyboard = yes
    end
    -- check if we have a touchscreen
    if android.lib.AConfiguration_getTouchscreen(android.app.config)
       ~= C.ACONFIGURATION_TOUCHSCREEN_NOTOUCH
       or android.prop.brokenTouchReport
    then
        self.isTouchDevice = yes
    end

    -- check if we use custom timeouts
    if android.needsWakelocks() then
        android.timeout.set(C.AKEEP_SCREEN_ON_ENABLED)
    else
        local timeout = G_reader_settings:readSetting("android_screen_timeout")
        if timeout then
            if timeout == C.AKEEP_SCREEN_ON_ENABLED
                or timeout > C.AKEEP_SCREEN_ON_DISABLED
                and android.settings.hasPermission("settings")
            then
                android.timeout.set(timeout)
            end
        end
    end

    -- check if we disable fullscreen support
    if G_reader_settings:isTrue("disable_android_fullscreen") then
        self:toggleFullscreen()
    end

    -- check if we allow haptic feedback in spite of system settings
    if G_reader_settings:isTrue("haptic_feedback_override") then
        android.setHapticOverride(true)
    end

    -- check if we ignore volume keys and then they're forwarded to system services.
    if G_reader_settings:isTrue("android_ignore_volume_keys") then
        android.setVolumeKeysIgnored(true)
    end

    -- check if we ignore the back button completely
    if G_reader_settings:isTrue("android_ignore_back_button") then
        android.setBackButtonIgnored(true)
    end

    -- Per-screen DPI (foldables): start with the DPI stored for the screen in use.
    pcall(function()
        local DisplayProfiles = require("apps/kos/displayprofiles")
        G_reader_settings:saveSetting("screen_dpi", DisplayProfiles.startupDPI(display_width(), display_height()))
    end)
    Generic.init(self)
    self:_installAndroidBars()
    -- Child processes (background rerendering, cover extraction, plugins…) must
    -- end with _exit(): a plain exit() runs the GPU driver's exit-time cleanup,
    -- which crashes on Samsung/Adreno devices (SIGSEGV in libGLESv2_adreno.so
    -- under __cxa_finalize) and makes the parent think its helper died.
    require("ffi/util").addRunInSubProcessAfterForkFunc("android_child_safe_exit", function()
        local c_ffi = require("ffi")
        os.exit = function(code) -- luacheck: ignore 122
            pcall(io.stdout.flush, io.stdout)
            pcall(io.stderr.flush, io.stderr)
            if code == nil or code == true then code = 0 elseif code == false then code = 1 end
            c_ffi.C._exit(tonumber(code) or 0)
        end
    end)
    -- dp/sp: size things by the screen's real density, not its size, so the
    -- interface doesn't stretch when a foldable unfolds (apps/kos/scaling.lua).
    local ok, err = pcall(function() require("apps/kos/scaling").install(self) end)
    if not ok then logger.warn("Scaling: not installed:", err) end
end

function Device:UIManagerReady(uimgr)
    UIManager = uimgr
    UIManager.unseen = function() return android.app.window == nil end -- left: the thread takes the window's end before UniOS hears of it
    -- "device" has finished loading now, so ui/font can load: text size (sp) of apps/kos/scaling.lua
    pcall(function() require("apps/kos/scaling").installFont() end)
    -- In case we were started directly in a split-screen window.
    UIManager:nextTick(function() self:_checkWindowSize() end)
    -- The keyboard and its dialog get their own strip instead of covering the screen
    -- (ui/dock.lua). After start-up: the widget modules require UIManager themselves.
    uimgr:nextTick(function()
        AndroidBars.start()
        -- UniOS was started from the entry of a closed program in Android's recents
        uimgr:scheduleIn(1, function() require("apps/kos/nativewindow").wake() end)
        local ok, err = pcall(function() require("ui/dock").install() end)
        if not ok then logger.warn("Dock: not installed", err) end
    end)
end

function Device:initNetworkManager(NetworkMgr)
    function NetworkMgr:turnOnWifi(complete_callback)
        android.openWifiSettings()
        if complete_callback then
            complete_callback()
        end
    end
    function NetworkMgr:turnOffWifi(complete_callback)
        android.openWifiSettings()
        if complete_callback then
            complete_callback()
        end
    end

    function NetworkMgr:openSettings()
        android.openWifiSettings()
    end

    function NetworkMgr:isConnected()
        local ok = android.getNetworkInfo()
        ok = tonumber(ok)
        if not ok then return false end
        return ok == 1
    end
    NetworkMgr.isWifiOn = NetworkMgr.isConnected
end

function Device:performHapticFeedback(type)
    android.hapticFeedback(C["AHAPTIC_"..type])
end

function Device:setIgnoreInput(enable)
    logger.dbg("android.setIgnoreInput", enable)
    android.setIgnoreInput(enable)
end

function Device:retrieveNetworkInfo()
    local ok, type = android.getNetworkInfo()
    ok, type = tonumber(ok), tonumber(type)
    if not ok or not type or type == C.ANETWORK_NONE then
        return _("Not connected")
    else
        if type == C.ANETWORK_WIFI then
            return _("Connected to Wi-Fi")
        elseif type == C.ANETWORK_MOBILE then
            return _("Connected to mobile data network")
        elseif type == C.ANETWORK_ETHERNET then
            return _("Connected to Ethernet")
        end
    end
end

function Device:setViewport(x, y, w, h)
    logger.info(string.format("Switching viewport to new geometry [x=%d,y=%d,w=%d,h=%d]", x, y, w, h))
    local viewport = Geom:new{x=x, y=y, w=w, h=h}
    self.screen:setViewport(viewport)
end

-- fullscreen

-- to-do: implement fullscreen toggle in API19+
local function canToggleFullscreen()
    local api = android.app.activity.sdkVersion
    return api < 19, api
end

-- toggle fullscreen API 19+
function Device:_toggleFullscreenImmersive()
    logger.dbg("ignoring fullscreen toggle, reason: always in immersive mode")
end

-- toggle fullscreen API 17-18
function Device:_toggleFullscreenLegacy()
    local width = android.getScreenWidth()
    local height = android.getScreenHeight()
    -- NOTE: Since we don't do HW rotation here, this should always match width
    local available_width = android.getScreenAvailableWidth()
    local available_height = android.getScreenAvailableHeight()

    local is_fullscreen = android.isFullscreen()
    android.setFullscreen(not is_fullscreen)
    G_reader_settings:saveSetting("disable_android_fullscreen", is_fullscreen)

    self.fullscreen = android.isFullscreen()
    if self.fullscreen then
        self:setViewport(0, 0, width, height)
    else
        self:setViewport(0, 0, available_width, available_height)
    end
end

-- toggle fullscreen API 14-16
function Device:_toggleStatusBarVisibility()
    local is_fullscreen = android.isFullscreen()
    android.setFullscreen(not is_fullscreen)
    logger.dbg(string.format("requesting fullscreen: %s", not is_fullscreen))
    local width = android.getScreenWidth()
    local height = android.getScreenHeight()
    local statusbar_height = android.getStatusBarHeight()
    local new_height = height - statusbar_height

    local Input = require("device/input")
    if not is_fullscreen and self.viewport then
        statusbar_height = 0
        -- reset touchTranslate to normal
        -- (since we don't setup any hooks besides the viewport one,
        -- (we can just reset the hook to the default NOP instead of piling on +/- translations...)
        self.input.eventAdjustHook = Input.eventAdjustHook
    end

    local viewport = Geom:new{x=0, y=statusbar_height, w=width, h=new_height}
    logger.info(string.format("Switching viewport to new geometry [x=%d,y=%d,w=%d,h=%d]",
        0, statusbar_height, width, new_height))

    self.screen:setViewport(viewport)
    if is_fullscreen and self.viewport and self.viewport.y ~= 0 then
        self.input:registerEventAdjustHook(
            self.input.adjustTouchTranslate,
            {x = 0 - self.viewport.x, y = 0 - self.viewport.y}
        )
    end

    self.fullscreen = is_fullscreen
end

function Device:isAlwaysFullscreen()
    return not canToggleFullscreen()
end

function Device:toggleFullscreen()
    local is_fullscreen = android.isFullscreen()
    logger.dbg(string.format("requesting fullscreen: %s", not is_fullscreen))
    local dummy, api = canToggleFullscreen()
    if api >= 19 then
        self:_toggleFullscreenImmersive()
    elseif api >= 16 then
        self:_toggleFullscreenLegacy()
    else
        self:_toggleStatusBarVisibility()
    end
end

function Device:info()
    local is_eink, eink_platform = android.isEink()
    local product_type = android.getPlatformName()

    local common_text = T(_("%1\n\nOS: Android %2, api %3 on %4\nBuild flavor: %5\n"),
        android.prop.product, getCodename(), Device.firmware_rev, jit.arch, android.prop.flavor)

    local platform_text = ""
    if product_type ~= "android" then
        platform_text = "\n" .. T(_("Device type: %1"), product_type) .. "\n"
    end

    local eink_text = ""
    if is_eink then
        eink_text = "\n" .. T(_("E-ink display supported.\nPlatform: %1"), eink_platform) .. "\n"
    end

    local wakelocks_text = ""
    if android.needsWakelocks() then
        wakelocks_text = "\n" .. _("This device needs CPU, screen and touchscreen always on.\nScreen timeout will be ignored while the app is in the foreground!") .. "\n"
    end

    return common_text..platform_text..eink_text..wakelocks_text
end

function Device:isDeprecated()
    return self.firmware_rev < 18
end

function Device:test()
    android.runTest()
end

function Device:exit()
    Generic.exit(self)
    require("device/android/touchguard").stop()

    android.LOGI(string.format("Stopping %s main activity", android.prop.name))
    android.lib.ANativeActivity_finish(android.app.activity)
end

function Device:canExecuteScript(file)
    local file_ext = string.lower(util.getFileNameSuffix(file))
    if android.prop.flavor ~= "fdroid" and file_ext == "sh" then
        return true
    end
end

function Device:isValidPath(path)
    -- the fast check
    if android.isPathInsideSandbox(path) then
        return true
    end

    -- the thorough check
    local real_ext_storage = FFIUtil.realpath(android.getExternalStoragePath())
    local real_path = FFIUtil.realpath(path)

    if real_path then
        return real_path:sub(1, #real_ext_storage) == real_ext_storage
    else
        return false
    end
end

function Device:showLightDialog()
    -- Delay it until next tick so that the event loop gets a chance to drain the input queue,
    -- and consume the APP_CMD_LOST_FOCUS event.
    -- This helps prevent ANRs on Tolino (c.f., #6583 & #7552).
    UIManager:nextTick(function() self:_showLightDialog() end)
end

function Device:_showLightDialog()
    local title = android.isEink() and _("Frontlight settings") or _("Light settings")
    android.lights.showDialog(title, _("Brightness"), _("Warmth"), _("OK"), _("Cancel"))

    local action = android.lights.dialogState()
    while action == C.ALIGHTS_DIALOG_OPENED do
        FFIUtil.usleep(250) -- dont pin the CPU
        action = android.lights.dialogState()
    end
    if action == C.ALIGHTS_DIALOG_OK then
        self.powerd.fl_intensity = self.powerd:frontlightIntensityHW()
        self.powerd:_decideFrontlightState()
        logger.dbg("Dialog OK, brightness: " .. self.powerd.fl_intensity)
        if android.isWarmthDevice() then
            self.powerd.fl_warmth = self.powerd:frontlightWarmthHW()
            logger.dbg("Dialog OK, warmth: " .. self.powerd.fl_warmth)
        end
        UIManager:broadcastEvent(Event:new("FrontlightStateChanged"))
    elseif action == C.ALIGHTS_DIALOG_CANCEL then
        logger.dbg("Dialog Cancel, brightness: " .. self.powerd.fl_intensity)
        self.powerd:setIntensityHW(self.powerd.fl_intensity)
        if android.isWarmthDevice() then
            logger.dbg("Dialog Cancel, warmth: " .. self.powerd.fl_warmth)
            self.powerd:setWarmth(self.powerd.fl_warmth)
        end
    end
end

function Device:download(link, name, ok_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    local InfoMessage = require("ui/widget/infomessage")
    local ok = android.download(link, name)
    if ok == C.ADOWNLOAD_EXISTS then
        self:install()
    elseif ok == C.ADOWNLOAD_OK then
        android.ota.isRunning = true
        UIManager:show(InfoMessage:new{
            text = ok_text,
            timeout = 3,
        })
    elseif ok == C.ADOWNLOAD_FAILED then
        UIManager:show(ConfirmBox:new{
            text = _("Your device seems to be unable to download packages.\nRetry using the browser?"),
            ok_text = _("Retry"),
            ok_callback = function() self:openLink(link) end,
        })
    end
end

--- A closed window's entry for the recents (apps/kos/closedwindows.lua) opens a page of ours, which goes to the back at once.
-- Android pauses UniOS for that. It is no reason to save everything and to put all to rest; when UniOS does not come back, it is.
function Device:pausedByOwnPage()
    local at = self.own_page_at
    self.own_page_at = nil
    if not at or os.time() - at > 5 then return false end
    local mark = {}
    self.own_page = mark
    UIManager:scheduleIn(3, function()
        if self.own_page ~= mark then return end
        self.own_page = nil
        UIManager:broadcastEvent(Event:new("RequestSuspend"))
        UIManager:broadcastEvent(Event:new("FlushSettings"))
    end)
    return true
end

function Device:install()
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = _("Update is ready. Install it now?"),
        ok_text = _("Install"),
        ok_callback = function()
            UIManager:broadcastEvent(Event:new("FlushSettings"))
            UIManager:tickAfterNext(function()
                android.ota.install()
                android.ota.isPending = false
            end)
        end,
    })
end

-- todo: Wouldn't we like an android.deviceIdentifier() method, so we can use better default paths?
function Device:getDefaultCoverPath()
    local DataStorage = require("datastorage")
    if android.prop.product == "ntx_6sl" then -- Tolino HD4 and other
        return DataStorage:getDataDir() .. "/suspend_others.jpg"
    else
        return DataStorage:getDataDir() .. "/cover.jpg"
    end
end

android.LOGI(string.format("Android %s - %s (API %d) - flavor: %s",
    android.prop.version, getCodename(), Device.firmware_rev, android.prop.flavor))

return Device
