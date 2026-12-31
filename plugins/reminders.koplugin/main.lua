-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Event-driven ("entropic") reminders. The rules live in apps/kos/eventreminders.lua; this plugin feeds it
KOReader's own events and shows what is due. Stored in the setting kos_event_reminders.
]]
local AppWindow = require("apps/kos/appwindow")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local ConfirmBox = require("ui/widget/confirmbox")
local EventReminders = require("apps/kos/eventreminders")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local Reminders = WidgetContainer:extend{ name = "kosReminders", is_doc_only = false }

local function load() return G_reader_settings:readSetting("kos_event_reminders") or {} end
local function save(list) G_reader_settings:saveSetting("kos_event_reminders", list) end

-- Both the file browser and the reader load this plugin; only fire once per event.
local last_fired = {}

function Reminders:fire(event, arg)
    local key = event .. ":" .. tostring(arg)
    local now = os.time()
    if event ~= "pages" and last_fired[key] and now - last_fired[key] < 2 then return end
    last_fired[key] = now
    local list = load()
    local due = EventReminders.feed(list, event, arg)
    save(list)
    for _i, r in ipairs(due) do
        UIManager:show(InfoMessage:new{ text = r.text, icon = "notice-info" })
    end
end

function Reminders:onResume() self:fire("resume") end
function Reminders:onSuspend() self:fire("suspend") end
function Reminders:onCharging() self:fire("charging") end
function Reminders:onNotCharging() self:fire("notcharging") end
function Reminders:onNetworkConnected() self:fire("online") end
function Reminders:onNetworkDisconnected() self:fire("offline") end
function Reminders:onReaderReady() self:fire("book") end
function Reminders:onPageUpdate() if self.ui and self.ui.document then self:fire("pages") end end
function Reminders:onShowAppLauncher() self:fire("home") end
function Reminders:onKosAppOpened(id) self:fire("app", id) end

function Reminders:add(win)
    local buttons = {}
    for _i, key in ipairs(EventReminders.ORDER) do
        buttons[#buttons + 1] = {{ text = EventReminders.EVENTS[key], callback = function()
            UIManager:close(self.pick)
            local d
            local fields = { { description = _("Remind me of"), text = "" } }
            if key == "pages" then fields[#fields + 1] = { description = _("Every how many page turns"), text = "20" } end
            if key == "app" then fields[#fields + 1] = { description = _("App id (as in Home), empty = any app"), text = "" } end
            d = require("ui/widget/multiinputdialog"):new{
                title = T(_("When %1"), EventReminders.EVENTS[key]),
                fields = fields,
                buttons = {{
                    { text = _("Cancel"), callback = function() UIManager:close(d) end },
                    { text = _("Once"), callback = function()
                        local f = d:getFields(); UIManager:close(d)
                        self:store(key, f, true, win)
                    end },
                    { text = _("Every time"), is_enter_default = true, callback = function()
                        local f = d:getFields(); UIManager:close(d)
                        self:store(key, f, false, win)
                    end },
                }},
            }
            UIManager:show(d)
            d:onShowKeyboard()
        end }}
    end
    self.pick = ButtonDialog:new{ title = _("Remind me when…"), buttons = buttons }
    UIManager:show(self.pick)
end

function Reminders:store(key, f, once, win)
    local list = load()
    local r, err = EventReminders.add(list, {
        text = f[1], on = key, once = once,
        every = key == "pages" and tonumber(f[2]) or 1,
        arg = key == "app" and f[2] ~= "" and f[2] or nil,
    })
    if not r then
        UIManager:show(InfoMessage:new{ text = err, timeout = 3 })
        return
    end
    save(list)
    win:refresh()
end

function Reminders:launchApp()
    local win
    local function build(w, width, height)
        local list = load()
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width, text = #list == 0
            and _("No reminders yet. They fire when something happens, not at a time.")
            or _("Tap one to delete it.") })
        local rows = {{ { text = _("New reminder…"), callback = function() self:add(win) end } }}
        for _i, r in ipairs(list) do
            rows[#rows + 1] = {{ text = r.text .. " — " .. EventReminders.describe(r), callback = function()
                UIManager:show(ConfirmBox:new{ text = T(_("Delete “%1”?"), r.text), ok_text = _("Delete"),
                    ok_callback = function()
                        local l = load(); EventReminders.remove(l, r.id); save(l); win:refresh()
                    end })
            end }}
        end
        table.insert(group, ButtonTable:new{ buttons = rows, width = width, show_parent = w })
        return group
    end
    win = AppWindow:open{ title = _("Reminders"), build = build }
end

return Reminders
