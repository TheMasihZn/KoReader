-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Everything UniOS can be asked to do, as one list, so that a drawn character, a button of the thumb area or a model can
call it by name.

    Actions.list()        { { id, title, note, group, icon }, ... }; `note` says what it is good for
    Actions.get(id)       one of them, or nil
    Actions.run(id)       -> true, or false and why
    Actions.meaning(id)   "do:<id>": how a character stands for it (apps/kos/magiccharset.lua)
    Actions.book()        the whole list as text for a language model
    Actions.register{ group, title, list }   actions of another file, called <group>.<name>

Ids:  system.back … (below)      app.<UniOS app>      android.<package>      action.<KOReader action>

Volume, and what reaches over other Android apps, goes through the launcher (system/ThumbBridge.kt): attach().
Texts of the KOReader actions are their titles only; Actions.explain() lets the model on the phone write what one is
good for, and keeps it in <home>/kosMagic/notes.jsonl.
]]

local _ = require("gettext")
local T = require("ffi/util").template

local Actions = {}

local launcher -- launcher(name, text or nil), nil off Android or with an older launcher

function Actions.attach(call)
    launcher = call("thumbState") and call or nil
end

--- What the launcher says: { done, allowed, volume }, all texts. {} without it.
function Actions.state()
    local out = {}
    for k, v in ((launcher and launcher("thumbState")) or ""):gmatch("(%w+)=([^;]*)") do out[k] = v end
    return out
end

--- Asks the launcher. -> true when it did it.
function Actions.android(what)
    if not launcher then return false end
    launcher("thumbDo", what)
    return Actions.state().done == "1"
end

--- Tells the phone's one-hand mode (OneHand.kt) where UniOS's keys begin: its touch area is the strip above them.
-- high: UniOS's area, which ends above its own lines at the bottom; whole: the window, which Android measures by
local told = 0
function Actions.keys(place, high, whole)
    local r = place.visible and place.rect
    -- a floating keyboard leaves the corner to the touch area
    local top = r and r.y > 0 and r.y + r.h >= high * 0.95 and math.floor(r.y * 1000 / whole) or 0
    if not launcher or top == told then return end
    told = top
    launcher("thumbDo", "keys:" .. top)
end

local function UI() return require("ui/uimanager") end
local function broadcast(name) UI():broadcastEvent(require("ui/event"):new(name)) return true end
local function pointer() return require("apps/kos/pointer") end

local function needsPermission(what)
    return function()
        if Actions.android(what) then return true end
        if launcher and Actions.state().allowed ~= "1" then
            return false, _("Android asks for your permission first: Thumb input > Allow Android's buttons.")
        end
        return false, _("This works on the phone only.")
    end
end

local function volume(what)
    return function()
        if Actions.android(what) then return true end
        return false, _("The volume can be changed on the phone only.")
    end
end

local function light(step)
    return function()
        local Device = require("device")
        if not Device:hasFrontlight() then return false, _("This screen's brightness can't be changed from here.") end
        local powerd = Device:getPowerDevice()
        local by = math.max(1, math.floor((powerd.fl_max - powerd.fl_min) / 12))
        powerd:setIntensity(math.max(powerd.fl_min, math.min(powerd.fl_max, powerd:frontlightIntensity() + step * by)))
        return true
    end
end

local function thumb(name)
    return function() return require("apps/kos/thumbinput")[name]() ~= false end
end

--- `again`: staying on it repeats it.
local SYSTEM = {
    { "back", _("Back"), "kos.win.back", _("One step back: closes the window, menu or dialog in front."),
        function() return require("apps/kos/inputlayer").key("Back", "thumb") end },
    { "home", _("Home"), "kos.win.home", _("Goes to the desktop. Open windows stay open."),
        function() return require("apps/kos/startpage").go() end },
    { "windows", _("Windows"), "kos.win.tasks", _("Shows all open windows, to switch between them."),
        function() require("apps/kos/windows").showSwitcher() return true end },
    { "notifications", _("Notices"), "kos.menu.screen_notification", _("Pulls down Android's notifications."),
        needsPermission("notifications") },
    { "tiles", _("Tiles"), "kos.menu.quick_toggles", _("Opens UniOS's quick settings: Wi-Fi, night mode, text size and more."),
        function() return broadcast("ShowQuickToggles") end },
    { "androidTiles", _("Android tiles"), "kos.menu.android", _("Opens Android's own quick settings."),
        needsPermission("quickSettings") },
    { "louder", _("Louder"), "kos.menu.sound", _("Raises the volume a little. Stay on it to go on."), volume("volumeUp"), true },
    { "quieter", _("Quieter"), "kos.menu.sound", _("Lowers the volume a little. Stay on it to go on."), volume("volumeDown"), true },
    { "mute", _("Mute"), "kos.menu.off", _("Switches the sound off, or on again."), volume("mute") },
    { "brighter", _("Brighter"), "kos.menu.light", _("Makes the screen a little brighter. Stay on it to go on."), light(1), true },
    { "darker", _("Darker"), "kos.menu.night_mode", _("Makes the screen a little darker. Stay on it to go on."), light(-1), true },
    { "lock", _("Lock"), "kos.menu.lock", _("Switches the screen off and locks the phone."), needsPermission("lockScreen") },
    { "screenshot", _("Picture"), "kos.menu.screenshot", _("Takes a picture of the screen."), function()
        if Actions.android("screenshot") then return true end
        local dir = require("ui/widget/screenshoter"):getScreenshotDir()
        require("util").makePath(dir)
        local name = os.date(dir .. "/thumb_%Y-%m-%d_%H%M%S.png")
        require("device").screen:shot(name)
        UI():show(require("ui/widget/notification"):new{ text = T(_("Saved: %1"), name) })
        return true
    end },
    { "recents", _("Android apps"), "kos.menu.windows", _("Shows Android's own list of open apps."), needsPermission("recents") },
    { "androidHome", _("Android home"), "kos.menu.device", _("Goes to the phone's home screen."), needsPermission("home") },
    { "androidBack", _("Android back"), "kos.menu.android_back_button", _("Presses Android's back button, in any app."), needsPermission("back") },
    { "oneHand", _("One hand"), "kos.menu.press", _("Opens or closes the touch area for the thumb, with a mouse pointer over every app."),
        needsPermission("oneHand") },
    { "click", _("Click"), "kos.menu.press", _("Clicks where the pointer is."), function() return pointer().click(1) end },
    { "hold", _("Long press"), "kos.menu.long_press", _("A long press where the pointer is: menus and more choices."),
        function() return pointer().hold() end },
    { "send", _("Send"), "kos.menu.send", _("Hands what was drawn to UniOS, as if it was typed on the start screen."), thumb("send") },
    { "erase", _("Erase"), "kos.menu.delete", _("Takes back the last drawn character. Stay on it to go on."), thumb("erase"), true },
    { "characters", _("Characters"), "kos.app.characters", _("Opens your characters: draw new ones, see what each one means."),
        thumb("openCharacters") },
}

local groups = { system = _("System"), app = _("UniOS apps"), action = _("Actions"), android = _("Android apps") }

-- Actions of other files: Actions.register{ group = "point", title = "Pointing", list = { { name, title, icon, note, fn }, … } }
local registered = {}
function Actions.register(r)
    groups[r.group] = r.title
    registered[r.group] = r.list
end

---------------------------------------------------------------- the list

local function notesFile() return require("apps/kos/home").get() .. "/kosMagic/notes.jsonl" end

local notes
local function noteOf(id)
    if not notes then
        notes = {}
        local JSON = require("json")
        local f = io.open(notesFile())
        if f then
            for line in f:lines() do
                local ok, r = pcall(JSON.decode, line)
                if ok and type(r) == "table" and r.id then notes[r.id] = r.note end
            end
            f:close()
        end
    end
    return notes[id]
end

local function entry(group, name, title, icon, note, again)
    local id = group .. "." .. name
    return { id = id, name = name, group = group, group_title = groups[group], title = title, icon = icon,
        note = noteOf(id) or note, again = again }
end

--- `quick`: without the lists of Android apps and actions, which take longer to collect.
function Actions.list(quick)
    local out = {}
    for _i, s in ipairs(SYSTEM) do out[#out + 1] = entry("system", s[1], s[2], s[3], s[4], s[6]) end
    for _i, app in ipairs(require("apps/kos/appregistry"):getApps()) do
        out[#out + 1] = entry("app", app.id, app.title or app.id, nil, app.description or _("Opens this app."))
        out[#out].icon_file = app.icon_file
    end
    for group, list in pairs(registered) do
        for _i, s in ipairs(list) do out[#out + 1] = entry(group, s[1], s[2], s[3], s[4], s[6]) end
    end
    if quick then return out end
    local Dispatcher = require("dispatcher")
    Dispatcher:init()
    local more = {}
    for name, def in pairs(Dispatcher.settingsList) do
        if def.category == "none" and def.title and (def.condition == nil or def.condition == true) then
            more[#more + 1] = entry("action", name, def.title, nil, nil)
        end
    end
    for _i, app in ipairs(require("apps/kos/voicecommands").listApps()) do
        more[#more + 1] = entry("android", app.package, app.label, nil, _("Opens this Android app."))
    end
    table.sort(more, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return a.title:lower() < b.title:lower()
    end)
    for _i, e in ipairs(more) do out[#out + 1] = e end
    return out
end

local function system(name)
    for _i, s in ipairs(SYSTEM) do if s[1] == name then return s end end
end

function Actions.get(id)
    local group, name = tostring(id):match("^(%a+)%.(.+)$")
    if group == "system" then
        local s = system(name)
        return s and entry("system", s[1], s[2], s[3], s[4], s[6])
    end
    for _i, s in ipairs(registered[group] or {}) do
        if s[1] == name then return entry(group, s[1], s[2], s[3], s[4], s[6]) end
    end
    for _i, a in ipairs(Actions.list(group == "app")) do if a.id == id then return a end end
end

function Actions.meaning(id) return "do:" .. id end

--- Through the executor: written in the chronicle, and an error stays an answer.
function Actions.run(id) return require("apps/kos/executor").run(tostring(id), Actions.act, id) end

function Actions.act(id)
    local group, name = tostring(id):match("^(%a+)%.(.+)$")
    if group == "system" or registered[group] then
        local s = group == "system" and system(name)
        for _i, other in ipairs(registered[group] or {}) do if other[1] == name then s = other end end
        if s then
            local ok, done, why = pcall(s[5])
            if not ok then require("logger").warn("Actions:", id, done) return false, tostring(done) end
            if done == false then return false, why end
            return true
        end
    elseif group == "app" then
        local Registry = require("apps/kos/appregistry")
        for _i, app in ipairs(Registry:getApps()) do
            if app.id == name then Registry:launch(app) return true end
        end
    elseif group == "android" then
        if require("apps/kos/voicecommands").openApp(name) then return true end
        return false, T(_("Could not open %1."), name)
    elseif group == "action" then
        local Dispatcher = require("dispatcher")
        Dispatcher:init()
        if Dispatcher.settingsList[name] then Dispatcher:execute({ [name] = true }) return true end
    end
    return false, T(_("UniOS doesn't know “%1”."), tostring(id))
end

--- One line for each: "id | title | what it is good for".
function Actions.book()
    local out = {}
    for _i, a in ipairs(Actions.list()) do
        out[#out + 1] = a.id .. " | " .. a.title .. " | " .. (a.note or "")
    end
    return table.concat(out, "\n")
end

---------------------------------------------------------------- explained by the model on the phone

function Actions.keepNote(id, note)
    noteOf(id)
    notes[id] = note
    local file = notesFile()
    require("util").makePath(file:match("^(.*)/"))
    local f = io.open(file, "a")
    if not f then return end
    f:write(require("json").encode({ id = id, note = note, by = "model" }), "\n")
    f:close()
end

-- Runs in a process of its own. "+" and the answer, or "-" and why not.
local function ask(body)
    local http, ltn12, socketutil = require("socket.http"), require("ltn12"), require("socketutil")
    local sink = {}
    socketutil:set_timeout(10, 120)
    local ok, code = http.request{
        url = require("apps/kos/localmodel").ENDPOINT, method = "POST",
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#body) },
        source = ltn12.source.string(body), sink = ltn12.sink.table(sink),
    }
    socketutil:reset_timeout()
    if not ok or code ~= 200 then return "-" .. tostring(code) end
    local fine, data = pcall(require("json").decode, table.concat(sink))
    local answer = fine and type(data) == "table" and data.choices and data.choices[1]
        and data.choices[1].message and data.choices[1].message.content
    return type(answer) == "string" and "+" .. answer or "-"
end

--- done(note) or done(nil, why).
function Actions.explain(a, done)
    local LocalModel = require("apps/kos/localmodel")
    if LocalModel.state() == "none" then return done(nil, _("The model is on the phone only.")) end
    local wait = LocalModel.waitText()
    if wait then LocalModel.start() return done(nil, wait) end
    local body = require("json").encode({
        max_tokens = 60, temperature = 0,
        messages = { { role = "user", content = "UniOS is a phone interface with windows, books and apps. It has an action called \""
            .. a.title .. "\" (" .. a.id .. "). Say in one short sentence what a person would use it for. Only the sentence." } },
    })
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local completed, answer = Trapper:dismissableRunInSubprocess(function() return ask(body) end,
            _("Asking the model… (tap to stop)"), true)
        Trapper:clear()
        if not completed then return end
        answer = answer or "-"
        local text = answer:sub(2):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
        if answer:sub(1, 1) == "-" or text == "" then return done(nil, _("The model did not answer.")) end
        Actions.keepNote(a.id, text)
        done(text)
    end)
end

---------------------------------------------------------------- choosing one

--- A list to choose from. choose(action) gets the entry.
function Actions.pick(title, choose)
    local Menu = require("ui/widget/menu")
    local menu
    local function items(filter)
        local out = {}
        for _i, a in ipairs(Actions.list()) do
            if not filter or (a.title .. " " .. (a.note or "") .. " " .. a.id):lower():find(filter, 1, true) then
                out[#out + 1] = { text = a.note and a.title .. ": " .. a.note or a.title, mandatory = a.group_title, action = a }
            end
        end
        return out
    end
    menu = Menu:new{
        title = title, subtitle = _("Long-press one to ask what it is good for"),
        item_table = items(), covers_fullscreen = true, is_borderless = true, multilines_show_more_text = true,
        title_bar_left_icon = "appbar.search",
        onLeftButtonTap = function()
            local d
            d = require("ui/widget/inputdialog"):new{ title = _("Search actions"), buttons = { {
                { text = _("Cancel"), id = "close", callback = function() UI():close(d) end },
                { text = _("Search"), is_enter_default = true, callback = function()
                    local s = d:getInputText():lower()
                    UI():close(d)
                    menu:switchItemTable(nil, items(s ~= "" and s or nil))
                end },
            } } }
            UI():show(d)
            d:onShowKeyboard()
        end,
    }
    menu.onMenuSelect = function(_self, item) UI():close(menu) choose(item.action) end
    menu.onMenuHold = function(_self, item)
        Actions.explain(item.action, function(note, why)
            UI():show(require("ui/widget/infomessage"):new{ text = item.action.title .. "\n\n" .. (note or why) })
            if note then
                item.text = item.action.title .. ": " .. note
                menu:updateItems()
            end
        end)
        return true
    end
    UI():show(menu)
end

return Actions
