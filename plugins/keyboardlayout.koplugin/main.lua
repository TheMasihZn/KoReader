--[[--
Keyboard layout optimizer inside KOReader.

Tools > Keyboard layout optimizer:
  * corpus: built-in sample, one file you pick (any path, raw storage), or every
    text file (.txt .md .tex .lua .csv) in the Q tree
  * options: iterations, restarts, seed, fixed keys
  * result: shown as text and saved to <Q>/keyboard/<time>.layout.txt, so the
    other devices get it through the Q sync

The algorithm is optimizer.lua (pure Lua, same model as LaTeX/keyboard/optimize.lua).
]]

local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local PathChooser = require("ui/widget/pathchooser")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

-- plugin folder on package.path so optimizer.lua loads the same way as on a desktop
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "plugins/keyboardlayout.koplugin"
local Optimizer = dofile(plugin_dir .. "/optimizer.lua")

local TEXT_SUFFIXES = { txt = true, md = true, tex = true, lua = true, csv = true }
local MAX_CORPUS_BYTES = 8 * 1024 * 1024

local KeyboardLayout = WidgetContainer:extend{
    name = "keyboardlayout",
    is_doc_only = false,
}

function KeyboardLayout:init()
    self.settings = G_reader_settings:readSetting("keyboardlayout", {
        iters = 100000, restarts = 6, seed = 0, fix = "",
    })
    self.ui.menu:registerToMainMenu(self)
end

function KeyboardLayout:addToMainMenu(menu_items)
    menu_items.keyboard_layout_optimizer = {
        text = _("Keyboard layout optimizer"),
        sorting_hint = "tools",
        callback = function() self:showMenu() end,
    }
end

--- Root of the shared Q tree (set by the Q plugin; falls back to <storage>/Q).
local function qRoot()
    local root = G_reader_settings:readSetting("q_root")
    if root then return root end
    local Device = require("device")
    local home = Device.home_dir or (Device:isAndroid() and require("android").getExternalStoragePath()) or "."
    return home .. "/Q"
end

function KeyboardLayout:showMenu()
    local dialog
    dialog = ButtonDialog:new{
        title = _("Keyboard layout optimizer"),
        buttons = {
            {{ text = _("Built-in English sample"), callback = function()
                UIManager:close(dialog)
                self:run(Optimizer.SAMPLE, _("built-in English sample"))
            end }},
            {{ text = _("Pick a file…"), callback = function()
                UIManager:close(dialog)
                self:pickFile()
            end }},
            {{ text = _("All text files in Q"), callback = function()
                UIManager:close(dialog)
                self:runOnQ()
            end }},
            {{ text = _("Options…"), callback = function()
                UIManager:close(dialog)
                self:showOptions()
            end }},
        },
    }
    UIManager:show(dialog)
end

function KeyboardLayout:pickFile()
    UIManager:show(PathChooser:new{
        select_directory = false,
        select_file = true,
        path = G_reader_settings:readSetting("home_dir") or qRoot(),
        onConfirm = function(path)
            local data = util.readFromFile(path, "rb")
            if not data then
                UIManager:show(InfoMessage:new{ text = _("Could not read the file.") })
                return
            end
            self:run(data, path)
        end,
    })
end

function KeyboardLayout:runOnQ()
    local root = qRoot()
    local parts, size, count = {}, 0, 0
    util.findFiles(root, function(path, name)
        if path:find("/%.q/") then return end -- Q's own metadata
        local suffix = util.getFileNameSuffix(name):lower()
        if TEXT_SUFFIXES[suffix] and size < MAX_CORPUS_BYTES then
            local data = util.readFromFile(path, "rb")
            if data then
                parts[#parts + 1] = data
                size = size + #data
                count = count + 1
            end
        end
    end)
    if count == 0 then
        UIManager:show(InfoMessage:new{ text = _("No text files found in ") .. root })
        return
    end
    self:run(table.concat(parts, "\n"), ("%d text files in %s"):format(count, root))
end

function KeyboardLayout:showOptions()
    local s = self.settings
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Optimizer options"),
        fields = {
            { description = _("Iterations per restart"), text = tostring(s.iters), input_type = "number" },
            { description = _("Restarts"), text = tostring(s.restarts), input_type = "number" },
            { description = _("Seed (0 = time)"), text = tostring(s.seed), input_type = "number" },
            { description = _("Keys that keep their QWERTY place"), text = s.fix },
        },
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local f = dialog:getFields()
                s.iters = math.max(1000, math.floor(tonumber(f[1]) or s.iters))
                s.restarts = math.max(1, math.floor(tonumber(f[2]) or s.restarts))
                s.seed = math.floor(tonumber(f[3]) or 0)
                s.fix = f[4] or ""
                G_reader_settings:saveSetting("keyboardlayout", s)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function KeyboardLayout:run(text, corpusName)
    local s = self.settings
    local busy = InfoMessage:new{ text = _("Optimizing layout…"), dismissable = false }
    UIManager:show(busy)
    UIManager:forceRePaint()
    local t0 = os.time()
    local result, err = Optimizer.run{
        text = text, iters = s.iters, restarts = s.restarts,
        seed = (s.seed ~= 0) and s.seed or os.time(), fix = s.fix,
    }
    UIManager:close(busy)
    if not result then
        UIManager:show(InfoMessage:new{ text = err })
        return
    end
    local report = Optimizer.report(result, corpusName)
    report = report .. ("\n\nseconds: %d"):format(os.time() - t0)
    local saved = self:save(report)
    if saved then report = report .. "\nsaved: " .. saved end
    UIManager:show(TextViewer:new{
        title = _("Keyboard layout"),
        text = report,
        text_type = "code",
    })
end

function KeyboardLayout:save(report)
    local dir = qRoot() .. "/keyboard"
    local ok = util.makePath(dir)
    if not ok then return end
    local path = dir .. "/" .. os.date("%Y%m%d-%H%M%S") .. ".layout.txt"
    local done, err = util.writeToFile(report .. "\n", path, true)
    if not done then
        logger.warn("keyboardlayout: cannot save", path, err)
        return
    end
    return path
end

return KeyboardLayout
