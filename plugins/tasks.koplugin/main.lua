-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Task manager: what runs in UniOS, what each is doing and how far it is (apps/kos/work.lua), and how much of the phone's processing each may
use (apps/kos/tasks.lua).
]]
local Tasks = require("apps/kos/tasks")
local Work = require("apps/kos/work")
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

local STATES = { off = _("not running"), asleep = _("asleep"), calculating = _("calculating"), loading = _("loading"), waiting = _("waiting"), stuck = _("stuck"), failed = _("failed") }
local STEPS = { unpacking = _("Unpacking"), starting = _("Starting") }

local function state(task)
    local s = STATES[task.state] or "…"
    return task.running and not task.asleep and (task.share or 0) >= 0.05 and s .. " · " .. percent(task.share) or s
end

--- UniOS's own screen stood still not long ago: how long, when and what was in front.
local function stood()
    local s = Work.stood
    if not s or os.time() - s.at > 3600 then return nil end
    local text = T(_("stood still for %1 s at %2"), ("%.0f"):format(s.seconds), os.date("%H:%M", s.at))
    return s.what and s.what ~= "" and s.what ~= "nil" and text .. ", " .. s.what or text
end

local function duration(seconds)
    seconds = math.ceil(seconds)
    if seconds < 90 then return T(_("%1 s"), seconds) end
    if seconds < 5400 then return T(_("%1 min"), math.ceil(seconds / 60)) end
    return T(_("%1 h"), ("%.1f"):format(seconds / 3600))
end

--- A work: its name and step, and its state with how far it is.
local function words(w)
    local app = require("apps/kos/winstyle").appOf(w.owner)
    local title = w.title ~= w.owner and w.title or app and app.title or w.title or _("UniOS")
    if w.step then title = title .. " · " .. (STEPS[w.step] or w.step) end
    local right = STATES[w.state] or w.state
    if w.part then right = right .. " · " .. math.floor(w.part * 100) .. " %" elseif w.done then right = right .. " · " .. w.done end
    if w.left then right = right .. " · " .. T(_("%1 left"), duration(w.left)) end
    return title, right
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
            local still = task.key == "part:reader" and stood()
            local about = { KINDS[task.kind] .. " · " .. state(task) .. (task.running and " · " .. memory(task.memory) or "") }
            about[#about + 1] = task.kind == "model" and T(_("100 % is all %1 cores of this phone. A lower limit makes answers slower, and leaves the rest to everything else."), n)
                or T(_("100 % is all %1 cores of this phone. This one is limited in whole cores: one is %2."), n, limitText(100 / n))
            if still then about[#about + 1] = T(_("UniOS %1."), still) end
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

--- One work: all that is known of it, and Stop where that is possible.
function App:openWork(key, changed)
    local window
    local function find() for _i, w in ipairs(Work.list()) do if w.key == key then return w end end end
    local function text()
        local w = find()
        if not w then return _("This is finished.") end
        return select(2, words(w)) .. "\n" .. T(_("since %1"), duration(w.since))
            .. (w.state == "stuck" and "\n" .. T(_("For %1 seconds it neither got further nor used the processor."), Work.STUCK) or "") .. (w.why and "\n" .. tostring(w.why) or "")
    end
    local function close() (window.moved_to or window):close() changed() end
    local w = find()
    if not w then return changed() end
    local buttons = w.stop and { { { text = _("Stop it"), callback = function() w.stop() close() end } } }
        or w.state == "failed" and { { { text = _("Take it off the list"), callback = function() Work.forget(key) close() end } } } or nil
    window = require("apps/kos/listwindow").text{ title = (words(w)), text = text, buttons = buttons }
end

--- The programs whose windows are open, as rows: each waits for the user unless it has work.
local function programs(works)
    local out = {}
    local Windows = require("apps/kos/windows")
    for _i, win in ipairs(Windows.list) do
        local id = win.kos_app and win.kos_app.id
        if id ~= "tasks" and not win.moved_to then
            local right = win._minimized and _("ready, put aside") or _("ready")
            for _j, w in ipairs(works) do if id and w.owner == id then right = select(2, words(w)) break end end
            out[#out + 1] = { text = Windows.displayTitle(win), mandatory = right, callback = function() Windows.raise(win) end }
        end
    end
    if out[1] then table.insert(out, 1, { text = _("Open programs"), bold = true, select_enabled = false }) end
    return out
end

function App:launchApp()
    local window, bars, unwatch
    local function reload() if window then window.reload() end end
    local list
    local function items()
        local out = {}
        for i, task in ipairs(list or Tasks.list()) do
            local right = state(task)
            if task.running then right = right .. " · " .. memory(task.memory) end
            if task.limit < 100 then right = right .. " · " .. T(_("at most %1"), limitText(task.limit)) end
            if task.key == "part:reader" and stood() then right = T(_("stood still for %1 s"), ("%.0f"):format(Work.stood.seconds)) .. " · " .. memory(task.memory) end
            out[i] = { text = name(task), mandatory = right, mandatory_dim = not task.running or nil, dim = not task.running or nil,
                callback = function() self:open(task, reload) end }
        end
        for _i, row in ipairs(programs(Work.list())) do out[#out + 1] = row end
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
            bars = require("apps/kos/ui/workbars"):new{ width = width, most = math.max(height * 0.25, height * 0.45 - 3 * require("apps/kos/ui/quantum").rows(1)), words = words, open = function(w)
                if w then return self:openWork(w.key, reload) end
                require("apps/kos/listwindow").list{ title = _("What is being worked on"), items = function()
                    local all = {}
                    for i, v in ipairs(Work.list()) do
                        local left, right = words(v)
                        all[i] = { text = left, mandatory = right, callback = function() self:openWork(v.key, reload) end }
                    end
                    return all
                end }
            end }
            return require("ui/widget/verticalgroup"):new{ align = "left", bars, require("apps/kos/ui/taskspace"):new{ width = width, height = height * 0.45 - bars:getSize().h, tasks = bodies } }
        end,
        on_close = function(w) if unwatch and w == (window and (window.moved_to or window)) then unwatch() unwatch = nil end if w == (window and (window.moved_to or window)) then window = nil end end,
    }
    local Seen = require("apps/kos/ui/seen") -- a window nobody sees asks nothing
    UIManager:scheduleIn(0.7, Seen.each(EVERY, window, function()
        if not window then return false end
        reload()
    end))
    unwatch = Work.watch(function()
        local win = window and (window.moved_to or window)
        if not win or win.list_closed or not Seen.now(win) or require("device"):hasEinkScreen() then return end
        if not bars:renew() then return reload() end
        UIManager:setDirty(win, function() return "ui", bars.dimen end)
    end)
end

return App
