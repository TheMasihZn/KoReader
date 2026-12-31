-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Task manager: what runs in UniOS and how much of the phone's processing each may use (apps/kos/tasks.lua).
]]
local Tasks = require("apps/kos/tasks")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "tasks", is_doc_only = false }

local EVERY = 2 -- seconds between two looks while the window is open

local PARTS = { [""] = _("UniOS, Android screens"), reader = _("UniOS, this screen"), ide = _("IntelliJ, its window"), djai = _("DJAI"), models = _("Models, its window") }
local KINDS = { model = _("Model"), program = _("Linux program"), part = _("Part of UniOS"), other = _("Other") }

local function name(task)
    if task.kind == "part" then return PARTS[task.title] or task.title end
    return task.kind == "program" and task.key == "program:windows" and _("Windows of Linux programs") or task.title
end

local function percent(v) return ("%.3g %%"):format(v < 10 and math.floor(v * 10 + 0.5) / 10 or math.floor(v + 0.5)) end
local function limitText(v) return ("%.3g %%"):format(v) end

local function memory(bytes)
    return bytes >= 1e9 and ("%.1f GB"):format(bytes / 1e9) or ("%d MB"):format(math.floor(bytes / 1e6 + 0.5))
end

local function state(task)
    if not task.running then return _("not running") end
    return task.asleep and _("asleep") or task.share and percent(task.share) or "…"
end

function App:init()
    self.ui.menu:registerToMainMenu(self)
    UIManager:scheduleIn(3, function() pcall(Tasks.ensure) end)
end

function App:onResume() pcall(Tasks.ensure) end

function App:addToMainMenu(menu_items)
    menu_items.tasks = { text = _("Task manager"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

--- One task: its limit as a ruler, and End.
function App:open(task, changed)
    local AppWindow = require("apps/kos/appwindow")
    local n = #Tasks.cores()
    local steps = Tasks.steps(task.kind, n, task.screen)
    local values, panel, window = { limit = task.limit }, nil, nil
    local waiting
    local function apply()
        waiting = nil
        Tasks.setLimit(task, values.limit)
        changed()
    end
    local function current() return window.moved_to or window end
    window = AppWindow:open{
        title = name(task),
        on_close = function()
            if waiting then UIManager:unschedule(waiting) waiting() end
        end,
        build = function(win, width, height)
            local specs = { { key = "limit", name = _("May use at most"), unit = "%", min = steps.min, max = 100, step = steps.step } }
            if panel then panel:setWidth(width, height) else
                panel = require("apps/kos/ui/controls").new{ width = width, height = height, specs = specs, state = values, show_parent = win, changed = function()
                    if waiting then UIManager:unschedule(waiting) end
                    waiting = apply
                    UIManager:scheduleIn(0.4, waiting) -- when the finger rests
                end }
            end
            panel.show_parent = win
            local about = { KINDS[task.kind] .. " · " .. state(task) .. (task.running and " · " .. memory(task.memory) or "") }
            about[#about + 1] = task.kind == "model" and T(_("100 % is all %1 cores of this phone. A lower limit makes answers slower, and leaves the rest to everything else."), n)
                or T(_("100 % is all %1 cores of this phone. This one is limited in whole cores: one is %2."), n, limitText(100 / n))
            local row = { { text = _("No limit"), callback = function()
                values.limit = 100
                if waiting then UIManager:unschedule(waiting) end
                apply()
                current():refresh()
            end } }
            if task.running and not task.screen then
                row[2] = { text = _("End it"), callback = function()
                    UIManager:show(require("ui/widget/confirmbox"):new{ text = T(_("End %1 now? What it has not saved is lost."), name(task)), ok_text = _("End it"), ok_callback = function()
                        Tasks.stop(task)
                        current():close()
                        UIManager:scheduleIn(0.5, changed)
                    end })
                end }
            end
            local gap = require("ui/widget/verticalspan"):new{ width = require("ui/size").padding.large }
            return require("ui/widget/verticalgroup"):new{ align = "left", -- no y[-1]: the window is as high as this
                require("ui/widget/textboxwidget"):new{ text = table.concat(about, "\n"), face = require("ui/font"):getFace("smallinfofont"), width = width },
                gap, panel, gap,
                require("ui/widget/buttontable"):new{ width = width, buttons = { row }, show_parent = win },
            }
        end,
    }
end

function App:launchApp()
    local window
    local function reload() if window then window.reload() end end
    local list
    local function items()
        local out = {}
        for i, task in ipairs(list or Tasks.list()) do
            local right = state(task)
            if task.running then right = right .. " · " .. memory(task.memory) end
            if task.limit < 100 then right = right .. " · " .. T(_("at most %1"), limitText(task.limit)) end
            out[i] = { text = name(task), mandatory = right, mandatory_dim = not task.running or nil, dim = not task.running or nil,
                callback = function() self:open(task, reload) end }
        end
        return out
    end
    Tasks.list() -- the first look: what is used is the difference between two
    window = require("apps/kos/listwindow").list{
        title = _("Task manager"),
        items = items,
        head = function(_win, width, height)
            list = Tasks.list()
            local bodies = {}
            for _i, task in ipairs(list) do
                if task.running and (task.share or 0) >= 0.5 then
                    bodies[#bodies + 1] = { name = name(task), share = task.share, callback = function() self:open(task, reload) end }
                end
            end
            return require("apps/kos/ui/taskspace"):new{ width = width, height = height * 0.45, tasks = bodies }
        end,
        on_close = function(w) if w == (window and (window.moved_to or window)) then window = nil end end,
    }
    local function again()
        if not window or (window.moved_to or window).list_closed then return end
        reload()
        UIManager:scheduleIn(EVERY, again)
    end
    UIManager:scheduleIn(0.7, again)
end

return App
