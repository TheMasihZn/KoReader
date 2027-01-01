-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Android's own bars, camera and navigation buttons, as UniOS uses them.

The launcher (system/SystemBars.kt) gives KOReader a drawing surface that ends where Android's status
bar, navigation bar and camera begin. So the screen size KOReader sees *is* the free area: nothing here
or in any window has to subtract anything, and folding, splitting, rotating or a bar that comes and goes
is an ordinary resize.

This module
* tells the launcher which bars the user wants where they are now (everywhere, in books, in one app),
* puts buttons of the window in front beside the camera when the status bar is off,
* turns Android's back, home and recents into UniOS's own Back, start page and window switcher.

Both bars are shown unless the user chooses otherwise.

Settings: kos_android_bars = { status = "show"|"hide", nav = "show"|"hide",
                               places = { book = {status=…, nav=…}, ["app:<id>"] = {…} },
                               camera = nil (as Android says) | 0..1 (share of the display's width) }
          kos_android_home, kos_android_recents, kos_camera_buttons, kos_phone_keyboard_room (default on)

The functions above "on the device" are pure and tested by tools/corridor/androidbars_test.lua.
]]

local AndroidBars = {}

---------------------------------------------------------------- pure

--- What the launcher reports: "l,t,r,b;strip;keyboard;x:name,x:name;button size;w,h;covered" -> table, or nil.
-- An older launcher leaves out the last part.
function AndroidBars.parseState(s)
    local l, t, r, b, strip, keyboard, buttons, size, w, h, covered =
        (s or ""):match("^(%d+),(%d+),(%d+),(%d+);(%d+);(%d+);([^;]*);(%d+);(%d+),(%d+);?(%d*)$")
    if not l then return nil end
    local st = {
        left = tonumber(l), top = tonumber(t), right = tonumber(r), bottom = tonumber(b),
        strip = tonumber(strip), keyboard = tonumber(keyboard), size = tonumber(size), buttons = {},
        w = tonumber(w), h = tonumber(h), covered = tonumber(covered) or 0,
    }
    for x, name in buttons:gmatch("(%-?%d+):(%a+)") do
        st.buttons[#st.buttons + 1] = { x = tonumber(x), name = name }
    end
    return st
end

--- The camera button under a point in surface coordinates (the strip lies above the surface: y < 0).
function AndroidBars.buttonAt(st, x, y)
    if not st or st.strip <= 0 or y >= 0 or y < -st.strip then return nil end
    for _, b in ipairs(st.buttons) do
        local left = b.x - st.left -- the buttons are in window pixels
        if x >= left and x < left + st.size then return b.name end
    end
end

--- Is a bar shown at a place ("book", "app:<id>" or nil)? The place's own choice first, then everywhere.
function AndroidBars.shown(conf, bar, place)
    local own = place and conf.places and conf.places[place]
    return (own and own[bar] or conf[bar] or "show") ~= "hide"
end

--- The next choice when a place is tapped in the menu: as everywhere -> show -> hide -> as everywhere.
function AndroidBars.nextChoice(v)
    if v == nil then return "show" end
    if v == "show" then return "hide" end
    return nil
end

--- The text for the launcher (BarsWish.parse).
function AndroidBars.wish(w)
    local function flag(v) return v and "1" or "0" end
    local t = { "status=" .. flag(w.status), "nav=" .. flag(w.nav), "buttons=" .. table.concat(w.buttons or {}, ","),
        "bg=" .. (w.bg or "ff000000"), "dark=" .. flag(w.dark), "home=" .. flag(w.home), "recents=" .. flag(w.recents) }
    if w.room then t[#t + 1] = "room=1" end
    if w.covered then t[#t + 1] = "covered=1" end
    if w.camera then t[#t + 1] = string.format("camera=%d.%03d", math.floor(w.camera), math.floor(w.camera % 1 * 1000 + 0.5)) end
    return table.concat(t, ";")
end

---------------------------------------------------------------- on the device

local logger = require("logger")

local state          -- last parsed report of the launcher
local sent           -- last wish sent
local call           -- call(name, text or nil) -> string or nil: the launcher's method (device.lua)
local switcher       -- our window list, once recents opened it: recents then belongs to Android
local caption_window -- the window whose buttons are beside the camera

function AndroidBars.state() return state end

--- Left and top of the surface in the Android window: touches arrive in window pixels.
function AndroidBars.offset()
    if not state then return 0, 0 end
    return state.left, state.top
end

--- Pixels around the surface (both sides together), for "how much of the display is our window".
function AndroidBars.taken()
    if not state then return 0, 0 end
    return state.left + state.right, state.top + state.bottom
end

--- Size of the surface as the launcher last heard it from Android; nil before there is one. (The native
-- window itself keeps its old size until something is drawn on it.)
function AndroidBars.size()
    if state and state.w > 0 and state.h > 0 then return state.w, state.h end
end

--- Height of the phone's own keyboard while it is open, 0 otherwise.
function AndroidBars.phoneKeyboardHeight() return state and state.keyboard or 0 end

function AndroidBars.available() return state ~= nil end

--- How many of the lowest rows Android may cover for a moment without telling (its taskbar sliding up, or
-- the hidden navigation bar after a swipe). Only what matters least belongs there: UniOS's own bar.
function AndroidBars.coveredRows() return state and state.covered or 0 end

--- Does UniOS end above the phone's keyboard while that is open?
function AndroidBars.makesRoom()
    return state ~= nil and G_reader_settings:nilOrTrue("kos_phone_keyboard_room")
end

local function conf()
    local c = G_reader_settings:readSetting("kos_android_bars")
    return type(c) == "table" and c or {}
end

local function save(c)
    G_reader_settings:saveSetting("kos_android_bars", c)
    AndroidBars.sync()
end

--- Reads the launcher's report again. False without a launcher that sends one (e-ink, older APK).
function AndroidBars.read()
    local new = call and AndroidBars.parseState(call("screenState"))
    if new then state = new end
    return new ~= nil
end

--- The window in front that fills the screen, whatever dialogs lie over it.
local function frontWindow()
    local stack = require("ui/uimanager")._window_stack or {}
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w and not w.toast and (w.covers_fullscreen or w.document or w.name == "ReaderUI") then return w end
    end
end

local function placeOf(win)
    if not win then return nil end
    if win.document or win.name == "ReaderUI" then return "book" end
    local app = win.kos_app or (win.focused and win.focused.kos_app)
    return app and app.id and "app:" .. app.id or nil
end

--- Which buttons stand beside the camera for this window: only a full-screen app window has all four,
-- and only while the user has the window controls at the top (kos_win_controls, wintitlebar.lua).
local function buttonsFor(win)
    if not G_reader_settings:nilOrTrue("kos_camera_buttons") then return {} end
    local bar = require("apps/kos/wintitlebar")
    if bar.atBottom and bar.atBottom() then return { "home" } end
    local Windows = package.loaded["apps/kos/windows"]
    for _, w in ipairs(Windows and Windows.list or {}) do
        if w == win and not w.workspace and w.title_bar and not (w.ratio and w.ratio > 0) then
            return { "home", "restore", "close" }, win
        end
    end
    return { "home" }
end

local function atHome(win)
    return win ~= nil and win.in_switcher == false or false
end

--- Tells the launcher what this place wants, if that changed.
function AndroidBars.sync()
    if not call then return end
    local win = frontWindow()
    local place = placeOf(win)
    local c = conf()
    local buttons, owner = buttonsFor(win)
    local Windows = package.loaded["apps/kos/windows"]
    local text = AndroidBars.wish{
        status = AndroidBars.shown(c, "status", place), nav = AndroidBars.shown(c, "nav", place),
        buttons = buttons, camera = c.camera, room = AndroidBars.makesRoom(), covered = true,
        home = G_reader_settings:nilOrTrue("kos_android_home") and not atHome(win),
        recents = G_reader_settings:nilOrTrue("kos_android_recents")
            and Windows ~= nil and #Windows.list > 0 and (switcher == nil or win ~= switcher),
    }
    caption_window = owner
    if text == sent then return end
    sent = text
    call("screenWish", text)
end

--- True while the buttons of this window stand beside the camera (its title bar leaves them out).
local function captionElsewhere(show_parent)
    return state ~= nil and state.strip > 0 and #state.buttons > 1 and show_parent ~= nil and show_parent == caption_window
end

local function refreshCaption(before)
    local win = caption_window
    if win and win._layout and captionElsewhere(win) ~= before then
        local UIManager = require("ui/uimanager")
        win:_layout()
        UIManager:setDirty(win, "ui")
    end
end

--- Runs a key of Android ("home", "recents") or a button beside the camera.
function AndroidBars.act(name)
    local Windows = require("apps/kos/windows")
    if name == "home" then
        require("apps/kos/startpage").go()
    elseif name == "recents" then
        Windows.showSwitcher()
        switcher = frontWindow()
        AndroidBars.sync()
    elseif caption_window then
        if name == "min" then Windows.minimize(caption_window)
        elseif name == "restore" then Windows.place(caption_window, "float")
        elseif name == "close" then Windows.putAway(caption_window) end
    end
end

--- Called when the launcher woke KOReader. Returns input events to handle ("back" as the Back key),
-- or nil. `check_size` looks whether the surface has another size (it changes a moment after the report).
function AndroidBars.wake(check_size, key_event)
    local before = captionElsewhere(caption_window)
    local rows = AndroidBars.coveredRows()
    AndroidBars.read()
    check_size()
    if AndroidBars.coveredRows() ~= rows then
        require("ui/uimanager"):nextTick(function()
            require("ui/uimanager"):broadcastEvent(require("ui/event"):new("CoveredRowsChanged"))
        end)
    end
    refreshCaption(before)
    local SystemInput = package.loaded["apps/kos/systeminput"]
    if SystemInput then SystemInput.wake() end
    local WordFeed = package.loaded["apps/kos/wordfeed"] -- the phone keyboard's words, for Characters
    if WordFeed then pcall(WordFeed.wake) end
    local events
    for key in (call("navTake") or ""):gmatch("%a+") do
        if key == "knock" then -- a finger tapped the back of the phone
            require("ui/uimanager"):nextTick(function() require("apps/kos/thumbinput").knocked() end)
        elseif key == "gaze" then -- an order of the eyes, while UniOS is in front already
            local order = call("gazeTake")
            if order and order ~= "" then require("ui/uimanager"):nextTick(function() require("apps/kos/gaze").order(order) end) end
        elseif key == "restart" then -- the user, by the lock button or the start screen (UiRestart.kt)
            require("ui/uimanager"):nextTick(function()
                require("ui/uimanager"):flushSettings()
                require("ui/uimanager"):quit(85)
            end)
        elseif key == "back" then
            events = events or {}
            events[#events + 1] = key_event(1)
            events[#events + 1] = key_event(0)
        else
            require("ui/uimanager"):nextTick(function() AndroidBars.act(key) end)
        end
    end
    return events
end

--- A tap on the strip beside the camera never reaches a window.
local function gestureHook(_, ges)
    local pos = ges.pos
    if not pos or pos.y >= 0 or not state or state.strip <= 0 then return end
    if ges.ges ~= "tap" and ges.ges ~= "hold" and ges.ges ~= "hold_release" and ges.ges ~= "double_tap" then return end
    local name = ges.ges == "tap" and AndroidBars.buttonAt(state, pos.x, pos.y)
    ges.ges = "camera_strip"
    if name then require("ui/uimanager"):nextTick(function() AndroidBars.act(name) end) end
end

--- Once, from Device:init. `caller(name, text)` calls the launcher.
function AndroidBars.attach(caller)
    call = caller
    if not AndroidBars.read() then call = nil end
    return call ~= nil
end

--- Once the input exists.
function AndroidBars.install(input, abs_event, code_x, code_y)
    if not call then return end
    input:registerEventAdjustHook(function(_, ev)
        if ev.type ~= abs_event then return end
        if ev.code == code_x then ev.value = ev.value - state.left
        elseif ev.code == code_y then ev.value = ev.value - state.top end
    end)
    input:registerGestureAdjustHook(gestureHook)
end

--- Once the UI is up: the launcher hears about every change of the window in front.
function AndroidBars.start()
    if not call then return end
    local UIManager = require("ui/uimanager")
    local planned = false
    local function later()
        if planned then return end
        planned = true
        UIManager:nextTick(function()
            planned = false
            local ok, err = pcall(AndroidBars.sync)
            if not ok then logger.warn("AndroidBars:", err) end
        end)
    end
    for _, name in ipairs{ "show", "close" } do
        local orig = UIManager[name]
        UIManager[name] = function(self, ...)
            later()
            return orig(self, ...)
        end
    end
    require("apps/kos/wintitlebar").caption_elsewhere = captionElsewhere
    later()
end

---------------------------------------------------------------- menu

function AndroidBars.menu()
    local _ = require("gettext")
    local T = require("ffi/util").template

    local function barMenu(bar, name)
        local function choice(place)
            local own = (conf().places or {})[place]
            return own and own[bar]
        end
        local function placeItem(place, text)
            return {
                text_func = function()
                    local v = choice(place)
                    return T("%1: %2", text, v == "show" and _("show") or v == "hide" and _("hide") or _("as everywhere"))
                end,
                keep_menu_open = true,
                callback = function(menu)
                    local c = conf()
                    c.places = c.places or {}
                    c.places[place] = c.places[place] or {}
                    c.places[place][bar] = AndroidBars.nextChoice(c.places[place][bar])
                    if next(c.places[place]) == nil then c.places[place] = nil end
                    save(c)
                    if menu then menu:updateItems() end
                end,
            }
        end
        local function set(v) return function() local c = conf(); c[bar] = v; save(c) end end
        return {
            text_func = function()
                return T("%1: %2", name, AndroidBars.shown(conf(), bar) and _("show") or _("hide"))
            end,
            sub_item_table = {
                { text = _("Show"), radio = true, checked_func = function() return AndroidBars.shown(conf(), bar) end,
                  callback = set(nil) },
                { text = _("Hide, swipe from the edge to see it"), radio = true, separator = true,
                  checked_func = function() return not AndroidBars.shown(conf(), bar) end, callback = set("hide") },
                placeItem("book", _("In books")),
                { text = _("In one app"), sub_item_table_func = function()
                    local items = {}
                    for _i, app in ipairs(require("apps/kos/appregistry"):getApps()) do
                        if app.id then items[#items + 1] = placeItem("app:" .. app.id, app.title or app.id) end
                    end
                    return items
                end },
            },
        }
    end
    local function camera(text, at)
        return { text = text, radio = true, checked_func = function() return conf().camera == at end,
            callback = function() local c = conf(); c.camera = at; save(c) end }
    end
    local function toggle(text, key, help)
        return { text = text, help_text = help, checked_func = function() return G_reader_settings:nilOrTrue(key) end,
            callback = function() G_reader_settings:flipNilOrTrue(key); AndroidBars.sync() end }
    end
    return {
        text = _("Android's bars and buttons"),
        sub_item_table = {
            barMenu("status", _("Status bar")),
            barMenu("nav", _("Navigation bar")),
            { text = _("Camera"), separator = true, sub_item_table = {
                toggle(_("Window buttons beside the camera"), "kos_camera_buttons",
                    _("Without the status bar, Home, float and close stand beside the camera, and nothing else is drawn there.")),
                camera(_("Camera: where Android says"), nil),
                camera(_("Camera: top, middle"), 0.5),
                camera(_("Camera: top, middle of the right half"), 0.75),
                camera(_("Camera: top, middle of the left half"), 0.25),
            } },
            toggle(_("Make room for the phone's keyboard"), "kos_phone_keyboard_room",
                _("While the phone's own keyboard is open, UniOS ends above it. Otherwise the keyboard covers the bottom of the windows.")),
            toggle(_("Android's Home opens the UniOS start page first"), "kos_android_home",
                _("Works while UniOS (KoLauncher) is the phone's home app. Press Home again to leave.")),
            toggle(_("Android's recents opens the UniOS windows first"), "kos_android_recents",
                _("Press recents again for Android's own list.")),
        },
    }
end

return AndroidBars
