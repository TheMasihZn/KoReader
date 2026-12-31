-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Settings of pointing and speaking (apps/kos/pointing.lua) and of the reader (apps/kos/screeneye.lua), and the lessons
in which a person teaches sentences of their own.
]]

local Actions = require("apps/kos/actions")
local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Pointing = require("apps/kos/pointing")
local ScreenEye = require("apps/kos/screeneye")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local Plugin = WidgetContainer:extend{ name = "pointspeak", is_doc_only = false }

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("kos_eye", { category = "none", event = "ToggleScreenEye", title = _("Screen reader on / off"), general = true })
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    Pointing.start()
end

function Plugin:onToggleScreenEye()
    ScreenEye.setOn(not ScreenEye.isOn())
    return true
end

---------------------------------------------------------------- a lesson

function Plugin:lesson(action, done)
    if not Pointing.canLearn() then
        UIManager:show(InfoMessage:new{ text = _("Sentences are learned from their sound. Switch on Voice wave > Write sounds (IPA) first. This works on the phone only.") })
        return
    end
    local win
    local said, stop = _("Say your sentence for this now. Say it three times, with a short pause in between."), nil
    win = AppWindow:open{ title = T(_("Teach: %1"), action.title), max_content_dp = 520,
        build = function(w, width)
            local group = VerticalGroup:new{ align = "left" }
            table.insert(group, TextBoxWidget:new{ text = "\n" .. (action.note or "") .. "\n\n" .. said .. "\n",
                face = Font:getFace("infofont", 20), width = width - Screen:scaleBySize(16) })
            table.insert(group, ButtonTable:new{ width = width, show_parent = w,
                buttons = { { { text = stop and _("Done") or _("Stop"), callback = function() win:close() end } } } })
            return group
        end,
        on_close = function()
            Pointing.stopTeaching()
            if done then done() end
        end }
    local started = Pointing.teach(action.id, function(what, like)
        if what == "done" then
            said, stop = _("Learned. From now on this sentence does it."), true
        elseif what == "unlike" then
            said = _("The three did not sound alike. Say it three times again.")
        elseif what == "taken" then
            local other = Actions.get(like)
            said = T(_("This sounds like your sentence for “%1”. Choose another one, and say it three times."), other and other.title or like)
        else
            said = T(_("Heard: %1 of 3"), what)
        end
        win:refresh()
    end)
    if not started then
        said, stop = _("The lesson could not begin."), true
        win:refresh()
    end
end

function Plugin:sentences()
    local win
    local function again() win:refresh() end
    win = AppWindow:open{ title = _("My sentences"), max_content_dp = 520, build = function(w, width)
        local rows = {}
        for _i, s in ipairs(Pointing.taught()) do
            local a = Actions.get(s.id) or { id = s.id, title = s.id }
            rows[#rows + 1] = {
                { text = a.title, align = "left", callback = function() self:lesson(a, again) end },
                { text = "✕", width = math.floor(width * 0.14), callback = function()
                    UIManager:show(ConfirmBox:new{ text = T(_("Forget your sentence for “%1”? Its recordings are put aside, not deleted."), a.title),
                        ok_text = _("Forget"), ok_callback = function() Pointing.forget(s.id) again() end })
                end },
            }
        end
        rows[#rows + 1] = { { text = _("Teach a sentence"), callback = function()
            Actions.pick(_("What should your sentence do?"), function(a) self:lesson(a, again) end)
        end } }
        return ButtonTable:new{ width = width, buttons = rows, show_parent = w }
    end }
end

---------------------------------------------------------------- the app

function Plugin:editWatchWords(done)
    local d
    d = InputDialog:new{ title = _("Words to watch for"), input = table.concat(ScreenEye.watchWords(), "\n"),
        description = _("One on each line. When one comes up on the screen, the reader points at it."), allow_newline = true,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Save"), callback = function()
                local list = {}
                for line in (d:getInputText() .. "\n"):gmatch("(.-)\n") do
                    line = line:gsub("^%s+", ""):gsub("%s+$", "")
                    if line ~= "" then list[#list + 1] = line end
                end
                G_reader_settings:saveSetting("kos_eye_watch", list)
                UIManager:close(d)
                done()
            end },
        } } }
    UIManager:show(d)
    d:onShowKeyboard()
end

local HOW = _([[Point with the thumb area's stick or with a finger and say "from here". Point at the end and say "up to here". What you say next is saved as a comment on that text; in a book it becomes a highlight with a note. "Never mind" takes it back.

The reader follows the screen with its own pointer: blue is what it reads, red is what needs you. Say "press Save", "drag A to B" or "type hello into Search", and press Confirm. What can't be undone is your decision. Passwords are never read, and nothing it reads leaves the phone. A finger on the small eye switches it off.]])

function Plugin:launchApp()
    local win
    local function again() win:refresh() end
    local function switch(text, on) return text .. ": " .. (on and _("on") or _("off")) end
    win = AppWindow:open{ title = _("Point and speak"), max_content_dp = 520, build = function(w, width)
        local rows = {
            { { text = switch(_("Pointing and speaking"), Pointing.isOn()), callback = function()
                G_reader_settings:saveSetting("kos_point_on", not Pointing.isOn())
                Pointing.start()
                again()
            end } },
            { { text = T(_("My sentences: %1"), #Pointing.taught()), callback = function() self:sentences() end } },
            { { text = switch(_("Reader of the screen"), ScreenEye.isOn()), callback = function() self:onToggleScreenEye() again() end } },
            { { text = T(_("Words to watch for: %1"), #ScreenEye.watchWords()), callback = function() self:editWatchWords(again) end } },
        }
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, ButtonTable:new{ width = width, buttons = rows, show_parent = w })
        table.insert(group, TextBoxWidget:new{ text = "\n" .. HOW, face = Font:getFace("infofont", 17), width = width - Screen:scaleBySize(16) })
        return group
    end }
end

return Plugin
