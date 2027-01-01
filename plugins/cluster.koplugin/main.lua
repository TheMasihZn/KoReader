-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Cluster: all devices of one person as one computer. The list of the devices, and the programs that run on all of them at once: Lua files
in <Q>/cluster, on every device the same through Q, and the examples that come with UniOS. apps/kos/cluster.lua does the work.
]]
local Cluster = require("apps/kos/cluster")
local JSON = require("json")
local ListWindow = require("apps/kos/listwindow")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "cluster", is_doc_only = false }

local EXAMPLES = "plugins/cluster.koplugin/examples"
local CHARGING = { no = _("on battery"), wireless = _("wireless charger"), usb = _("USB"), mains = _("charging") }

function App:init() Cluster.watch() end

local function folder() return require("apps/kos/qfractal").here() .. "/cluster" end

--- Every program: yours first.
function App.programs()
    local lfs, out = require("libs/libkoreader-lfs"), {}
    for i, dir in ipairs{ folder(), EXAMPLES } do
        local list = {}
        if lfs.attributes(dir, "mode") == "directory" then
            for name in lfs.dir(dir) do
                if name:find("%.lua$") and name:sub(1, 1) ~= "." then list[#list + 1] = { name = name:sub(1, -5), path = dir .. "/" .. name, example = i == 2 } end
            end
        end
        table.sort(list, function(a, b) return a.name < b.name end)
        for _i, p in ipairs(list) do out[#out + 1] = p end
    end
    return out
end

local function why(text)
    return text == "off" and _("The connections do not run. Open Devices and switch them on.") or text == "late" and _("No answer yet.") or text
end

local function state(node)
    if node.error then return node.error == "not near" and _("not near") or node.error end
    if not node.computes then return _("does not compute") end
    return node.room > 0 and T(_("%1 of %2 cores free"), node.room, node.cores) or _("rests now")
end

local function details(node)
    local out = { node.name .. (node.truth and "  ·  " .. _("source of truth") or ""), state(node) }
    local function add(name, value) if value and value ~= "" then out[#out + 1] = name .. ": " .. value end end
    add(_("Device"), node.model)
    add(_("Memory"), node.memory and T(_("%1 GB, %2 GB free"), ("%.1f"):format(node.memory / 2 ^ 30), ("%.1f"):format((node.free or 0) / 2 ^ 30)))
    add(_("Power"), CHARGING[node.charging])
    add(_("Battery"), node.battery and node.battery .. " %")
    add(_("Temperature"), node.celsius and node.celsius .. " °C")
    add(_("Attached"), node.resources and table.concat(node.resources, ", "))
    if not node.self and not node.error then add(_("I may use there"), node.may and #node.may > 0 and table.concat(node.may, ", ") or _("nothing yet; allow it on that device under Devices")) end
    return table.concat(out, "\n")
end

--- An answer as text. Numbers as Lua writes them, lists below each other.
function App.show(v)
    if type(v) ~= "table" then return tostring(v) end
    if type(v[1]) == "table" and #v[1] > 0 and type(v[1][1]) ~= "table" then
        local rows = {}
        for i, r in ipairs(v) do
            local cells = {}
            for k, c in ipairs(r) do cells[k] = type(c) == "number" and ("%.6g"):format(c) or tostring(c) end
            rows[i] = table.concat(cells, "    ")
        end
        return table.concat(rows, "\n")
    end
    local simple = #v > 0
    for _i, x in ipairs(v) do simple = simple and type(x) ~= "table" end
    if simple then
        local rows = {}
        for i, x in ipairs(v) do rows[i] = tostring(x) end
        return table.concat(rows, "\n")
    end
    return JSON.encode(v)
end

local function used(s)
    local out = {}
    for name, u in pairs(s.used or {}) do
        out[#out + 1] = T(_("%1 parts, %2 s of computing: %3"), u.inputs, ("%.1f"):format(u.cpu or 0), name)
    end
    table.sort(out)
    local ok, Energy = pcall(require, "apps/kos/energy")
    if ok and #out > 0 then
        local jobs = {}
        for name, u in pairs(s.used) do jobs[#jobs + 1] = { device = name, watts = u.watts, seconds = u.cpu } end
        local e = Energy.sum(jobs)
        if e.unknown < #jobs then out[#out + 1] = T(_("Energy, reckoned: %1 J, %2 euros"), ("%.3g"):format(e.joules), ("%.2g"):format(e.euros)) end
        if e.unknown > 0 then out[#out + 1] = T(_("Energy not known on %1 devices; say in Devices what a busy core draws."), e.unknown) end
    end
    for name, reason in pairs(s.lost or {}) do out[#out + 1] = name .. ": " .. reason end
    return table.concat(out, "\n")
end

function App:run(program)
    local f = io.open(program.path, "rb")
    if not f then return end
    local code = f:read("*a")
    f:close()
    local text, job, window, ended = _("Starting…"), nil, nil, false
    local function say(s)
        text = s
        local w = window and (window.moved_to or window)
        if w and not ended then w:refresh() end
    end
    window = ListWindow.text{ title = program.name, text = function() return text end, on_close = function()
        ended = true
        if job and not job.done then job:stop() end
    end }
    job = Cluster.map({ code = code, title = program.name }, function(answer, err, s)
        job.done = true
        if err then return say(why(err)) end
        say(App.show(answer) .. "\n\n" .. T(_("%1 s"), ("%.1f"):format(s.ms / 1000)) .. "\n" .. used(s))
    end, function(s) say(T(_("%1 of %2 parts"), s.finished, s.total) .. "\n\n" .. used(s)) end)
end

function App:items()
    local items = {}
    local function head(text) items[#items + 1] = { text = text, bold = true, select_enabled = false } end
    head(_("Programs"))
    for _i, p in ipairs(App.programs()) do
        items[#items + 1] = { text = p.name, mandatory = p.example and _("example") or nil, callback = function() self:run(p) end,
            hold_callback = function()
                local edit = require("apps/kos/openfile").choice("text", p.path)
                if edit then edit.open() end
            end }
    end
    items[#items + 1] = { text = T(_("Your own: Lua files in %1"), folder()), select_enabled = false, dim = true }
    -- The answers come late: they lie below everything that can be pressed, so that nothing moves away under the finger.
    head(_("Devices"))
    items[#items + 1] = { text = _("Pair devices, allow them to compute…"), callback = function()
        if not require("apps/kos/claudeprograms").screen("zn.masih.mesh.MeshActivity", {}) then
            UIManager:show(require("ui/widget/infomessage"):new{ text = _("On a computer this is done in the window of the cluster program.") })
        end
    end }
    if self.error then items[#items + 1] = { text = why(self.error), select_enabled = false } end
    for _i, node in ipairs(self.list or {}) do
        items[#items + 1] = { text = node.name, mandatory = state(node), dim = node.error ~= nil,
            callback = function() ListWindow.text{ title = node.name, text = details(node) } end }
    end
    return items
end

function App:look()
    if not self.window then return end
    local Seen = require("apps/kos/ui/seen")
    if not Seen.now(self.window) then return Seen.wait(self.window, self.again) end
    Cluster.nodes(function(list, err)
        self.list, self.error = list, err
        if self.window then self.window.reload() end
        UIManager:unschedule(self.again)
        UIManager:scheduleIn(5, self.again)
    end)
end

function App:launchApp()
    self.again = self.again or function() self:look() end
    self.window = ListWindow.list{ title = _("Cluster"), items = function() return self:items() end,
        on_close = function()
            self.window = nil
            UIManager:unschedule(self.again)
        end }
    self:look()
end

return App
