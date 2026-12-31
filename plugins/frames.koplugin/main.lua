-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Frames app: raw value frames now, labels later (apps/kos/lazyframes.lua).
File: <home>/kosFrames/frames.record. New frames are appended; labelling rewrites the file with the same frames.
]]
local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Home = require("apps/kos/home")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LazyFrames = require("apps/kos/lazyframes")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local FramesApp = WidgetContainer:extend{ name = "kosFrames", is_doc_only = false }

local function path()
    local d = Home.get() .. "/kosFrames"
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    return d .. "/frames.record"
end

local function loadAll()
    local f = io.open(path(), "r")
    if not f then return {} end
    local text = f:read("*a")
    f:close()
    return LazyFrames.parseRecord(text)
end

local function saveAll(frames)
    local f = io.open(path(), "w")
    if not f then return false end
    f:write(LazyFrames.toRecord(frames))
    f:close()
    return true
end

local function fmt(v) return string.format("%.6g", v) end

local function ask(title, input, hint, done)
    local d
    d = InputDialog:new{ title = title, input = input or "", input_hint = hint, buttons = {{
        { text = _("Cancel"), callback = function() UIManager:close(d) end },
        { text = _("OK"), is_enter_default = true, callback = function()
            local v = d:getInputText(); UIManager:close(d); done(v)
        end },
    }} }
    UIManager:show(d)
    d:onShowKeyboard()
end

function FramesApp:showFrame(frames, idx, win)
    local f = frames[idx]
    local eps = tonumber(G_reader_settings:readSetting("kos_frames_epsilon")) or 1e-9
    local lines = { os.date("%Y-%m-%d %H:%M", f.t), "" }
    for i, p in ipairs(LazyFrames.pairs(f)) do
        lines[#lines + 1] = string.format("%d.  %s  =  %s", i, fmt(p.value), p.label or "?")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = _("Runs (repeats grouped):")
    for _i, r in ipairs(LazyFrames.runs(f.values)) do
        local sum, zero = LazyFrames.effective(r.sum, eps)
        lines[#lines + 1] = string.format("  %s × %d = %s%s", fmt(r.value), r.count, fmt(sum), zero and "  (effectively zero)" or "")
    end
    local steps, freq = LazyFrames.stutter(f.values)
    lines[#lines + 1] = T(_("Stutter: %1 of %2 steps repeat the one before (frequency %3, working definition)."),
        steps, math.max(0, #f.values - 1), string.format("%.2f", freq))
    local viewer
    viewer = require("ui/widget/textviewer"):new{
        title = _("Frame"), text = table.concat(lines, "\n"),
        buttons_table = {{
            { text = _("Label a value…"), callback = function()
                ask(_("Which value (number in the list) and its label"), "", _("1 intake (s)"), function(v)
                    local i, label = v:match("^%s*(%d+)%s+(.+)$")
                    if i and LazyFrames.label(f, tonumber(i), label) then
                        saveAll(frames)
                        UIManager:close(viewer)
                        self:showFrame(frames, idx, win)
                        win:refresh()
                    end
                end)
            end },
            { text = _("Close"), callback = function() UIManager:close(viewer) end },
        }},
    }
    UIManager:show(viewer)
end

function FramesApp:launchApp()
    local win
    local function build(w, width, height)
        local frames = loadAll()
        local group = VerticalGroup:new{ align = "left" }
        local waiting = 0
        for _i, f in ipairs(frames) do waiting = waiting + LazyFrames.unlabelled(f) end
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width, text = T(_(
            "Type the values first; labels can wait. %1 values are still waiting for a label."), waiting) })
        local rows = {{ { text = _("New frame…"), callback = function()
            ask(_("Values, in order"), "", "5, 1.5, 10, 10, 10", function(v)
                local f = LazyFrames.new(v)
                if #f.values == 0 then
                    UIManager:show(InfoMessage:new{ text = _("No numbers found."), timeout = 2 })
                    return
                end
                frames[#frames + 1] = f
                saveAll(frames)
                win:refresh()
            end)
        end } }, { { text = _("Entropy frames, one by one"), enabled = #frames > 0, callback = function()
            local EntropyFrames = require("apps/kos/entropyframes")
            local states, labels = {}, {}
            for i, f in ipairs(frames) do states[i], labels[i] = f.values, os.date("%d %b %H:%M", f.t) end
            EntropyFrames.show(EntropyFrames.chain(states, labels), "frames", "my frames", win)
        end } }}
        for i = #frames, math.max(1, #frames - 12), -1 do
            local f = frames[i]
            local vs = {}
            for j, v in ipairs(f.values) do vs[j] = fmt(v) .. (f.labels[j] and "" or "?") end
            rows[#rows + 1] = {{ text = os.date("%d %b %H:%M", f.t) .. "  " .. table.concat(vs, ", "),
                callback = function() self:showFrame(frames, i, win) end }}
        end
        table.insert(group, ButtonTable:new{ buttons = rows, width = width, show_parent = w })
        return group
    end
    win = AppWindow:open{ title = _("Frames"), build = build }
end

return FramesApp
