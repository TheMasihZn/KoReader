-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The keyboard that is always there (masih, 2026-12-29): UniOS's keyboard stays open under every program and under Home, and the
page ends above it. It goes only when the user puts it away, and then the page takes its place: once for all programs or,
where a program is more to look at, for that one.

While no text field is open, what is typed goes to the search over programs, files and formulas. A text field brings its own
keyboard to the same place; when that one closes, this one is there again.

A toast for the window stack: everything that looks for the window in front passes over it. It lies directly above the
page, so menus and dialogs lie over it.

    Rest.install()                 once the UI is up
    Rest.wanted()                  should it be there, for the page in front?
    Rest.toggle()                  away or back, for the page in front
    Rest.pageOf(stack)             pure: index of the page in front in the window stack, or nil
    Rest.decide(choice, id)        pure: choice = { all = bool|nil, [id] = bool }

Settings: kos_keyboard_open (false = never by itself), kos_keyboard_away = { all or a program's id = true|false }
]]

local Rest = {}

-- Pages to read or to watch: they begin without the keyboard, and take it when it is called.
local LOOK = { book = true, files = true }

---------------------------------------------------------------- pure

--- Books, Explorer and full screens begin without it; everything else begins with it.
function Rest.decide(choice, id)
    local away = choice[id]
    if away == nil then away = LOOK[id] or false end
    return not away
end

function Rest.pageOf(stack)
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not w.toast and not w.is_keyboard and (w.name == "kos_desktop" or w.covers_fullscreen or w.allPanes or w.document or w.name == "filemanager") then return i end
    end
end

---------------------------------------------------------------- on the device

local function UI() return require("ui/uimanager") end
local function KbdPlace() return require("apps/kos/kbdplace") end

local function idOf(page)
    if not page then return nil end
    if page.name == "kos_desktop" then return "home" end
    local Wall = package.loaded["apps/kos/wall"]
    if Wall and Wall.current and page == Wall.current.window and Wall.isHome() then return "home" end
    local app = page.focused and page.focused.kos_app or page.kos_app
    if app then return app.id end
    if page.document or page.name == "ReaderUI" or page.ui and page.ui.document then return "book" end -- its page browser and book map too
    if page.name == "filemanager" then return "files" end
    return "other"
end

local function front()
    local stack = UI()._window_stack
    local at = Rest.pageOf(stack)
    return at and stack[at].widget, at
end

function Rest.enabled()
    local Device = require("device")
    if (Device:hasKeyboard() or Device:hasScreenKB()) and G_reader_settings:nilOrFalse("virtual_keyboard_enabled") then return false end -- real keys
    return G_reader_settings:nilOrTrue("kos_keyboard_open") and require("apps/kos/winstyle").enabled()
        and not G_reader_settings:isTrue("keyboard_use_system_ime")
end

function Rest.wanted()
    local page = front()
    if not page or not Rest.enabled() then return false end
    if page.maximized and page.maximized.blueprint then return false end -- its full screen shows nothing but the program
    local win = page.focused
    if win and require("apps/kos/nativewindow").idOf(win) then return false end -- Android's own text fields have the phone's keyboard
    return Rest.decide(G_reader_settings:readSetting("kos_keyboard_away") or {}, idOf(page))
end

--- What the keyboard types into while no text field is open.
local sink = setmetatable({ no_word_forms = true, addChars = function(_self, text)
    if not text or not text:match("%S") then return end
    local Own = package.loaded["apps/kos/corridorown"]
    local own = Own and Own.inFront()
    if own then own:ask("search", text) return own:turn() end
    local Corridor = package.loaded["apps/kos/corridor"]
    local s = Corridor and Corridor.inFront()
    local function search() require("apps/kos/usearch").show(text) end
    UI():nextTick(function() if s and not s.ended then s:run(search) else search() end end)
end, onCloseKeyboard = function() Rest.toggle() end }, { __index = function(_t, key)
    if type(key) == "string" and key:match("^%l+%u%a*$") and not key:match("^char") then return function() end end
end })

local keyboard
local function make()
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    local kb = VirtualKeyboard:new{ inputbox = sink, toast = true, invisible = true, owns_touch = true, modal = false, resting = true }
    kb.key_events = {} -- Back is for the page
    local handle = kb.handleEvent
    kb.handleEvent = function(self, event)
        if event.handler ~= "onGesture" then
            -- a toast is told of every event: only what belongs to the keyboard itself
            if event.handler == "onShow" or event.handler == "onCloseWidget" or event.handler == "onScreenResize"
                or event.handler == "onSetDimensions" then return handle(self, event) end
            return false
        end
        return handle(self, event)
    end
    return kb
end

--- Another keyboard is there and types into a text field.
local function typing()
    for _i, e in ipairs(UI()._window_stack) do
        if e.widget.is_keyboard and e.widget ~= keyboard then return true end
    end
    return false
end

local function shownOf(widget)
    for i, e in ipairs(UI()._window_stack) do if e.widget == widget then return i end end
end
local function shown() return shownOf(keyboard) end

--- Shows it, laid out for the screen, the hand and the language of now.
local function show()
    local Screen = require("device").screen
    local now = table.concat({ Screen:getWidth(), Screen:getHeight(), Screen:getDPI(), KbdPlace().mode(), require("apps/kos/ui/focus").hand(),
        tostring(G_reader_settings:readSetting("keyboard_layout")) }, " ")
    if not keyboard then keyboard = make()
    elseif keyboard.laid_for ~= now then keyboard:init() end
    keyboard.laid_for = now
    UI():show(keyboard)
end

--- Directly above the page, so that menus, dialogs and the ring of controls lie over it.
local function settle(at)
    local stack = UI()._window_stack
    local _page, below = front()
    if not below or at == below + 1 then return end
    local entry = table.remove(stack, at)
    _page, below = front()
    table.insert(stack, below + 1, entry)
end

local busy
function Rest.update()
    if busy then return end
    busy = true
    local um = UI()
    local want = Rest.wanted() and not typing()
    local at = keyboard and shown()
    if not want and at then
        um:close(keyboard)
    elseif want then
        if not at then
            show()
            at = shown()
        end
        settle(at)
    end
    busy = nil
end

--- Away, or back again. What was chosen for a program stays.
function Rest.toggle()
    local page = front()
    local id = idOf(page)
    if not id then return end
    local choice = G_reader_settings:readSetting("kos_keyboard_away") or {}
    choice[id] = Rest.wanted()
    G_reader_settings:saveSetting("kos_keyboard_away", choice)
    if choice[id] == false then G_reader_settings:saveSetting("kos_keyboard_open", true) end
    Rest.update()
    UI():setDirty("all", "ui")
end

--- Laid out again (another scale, another set of keys).
function Rest.remake() if keyboard then keyboard:onScreenResize() end end

function Rest.isUp() return keyboard ~= nil and shown() ~= nil end

function Rest.install()
    local um = UI()
    if um._kos_rest then return end
    um._kos_rest = true
    local waiting
    local function soon()
        if waiting or busy then return end
        waiting = true
        um:nextTick(function() waiting = nil Rest.update() end)
    end
    for _i, name in ipairs{ "show", "close" } do
        local base = um[name]
        um[name] = function(self, widget, ...)
            if name == "show" and widget and widget.is_keyboard and widget ~= keyboard and keyboard and shown() then
                busy = true
                base(self, widget, ...)
                local Dock = require("ui/dock")
                if Dock.adopt(keyboard, widget) or not Dock.isDocked(keyboard) then
                    um:close(keyboard)
                else -- another height: the pages are laid out again, and the dialog that is just opening has to be there first
                    um:nextTick(function()
                        um:close(keyboard)
                        Dock.attachVisible()
                    end)
                end
                busy = nil
                return
            end
            if name == "close" and widget and widget.is_keyboard and widget ~= keyboard and keyboard and not busy and Rest.wanted() and shownOf(widget) then
                busy = true -- the field is done: this keyboard is there again before the other one goes
                show()
                require("ui/dock").adopt(widget, keyboard)
                busy = nil
            end
            local r = base(self, widget, ...)
            if widget and not (widget.toast and widget ~= keyboard) then
                local at = name == "show" and not busy and keyboard and shown()
                if at then settle(at) end
                soon()
            end
            return r
        end
    end
    soon()
end

return Rest
