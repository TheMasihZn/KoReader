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
local KeyInject = require("ui/data/keyinject")

local TEXT_SUFFIXES = { txt = true, md = true, tex = true, lua = true, csv = true }
local MAX_CORPUS_BYTES = 8 * 1024 * 1024

--- Root of the shared Q tree (set by the Q plugin; falls back to <storage>/Q).
local function qRoot()
    local root = G_reader_settings:readSetting("q_root")
    if root then return root end
    local Device = require("device")
    local home = Device.home_dir or (Device:isAndroid() and require("android").getExternalStoragePath()) or "."
    return home .. "/Q"
end

local KeyboardLayout = WidgetContainer:extend{
    name = "keyboardlayout",
    is_doc_only = false,
}

function KeyboardLayout:init()
    self.settings = G_reader_settings:readSetting("keyboardlayout", {
        iters = 100000, restarts = 6, seed = 0, fix = "",
    })
    self.ui.menu:registerToMainMenu(self)
    -- File browser: long-press a layout report (Q app or this plugin) -> "Use in keyboard"
    if self.ui.file_chooser and self.ui.addFileDialogButtons then
        self.ui:addFileDialogButtons("keyboardlayout_use", function(file, is_file)
            -- only small report files: the Q app writes Q/keyboard/layout-*.txt, this plugin *.layout.txt
            if not is_file or not file:match("%.txt$") or not (file:find("/keyboard/", 1, true) or file:find("layout", 1, true)) then return end
            if (require("libs/libkoreader-lfs").attributes(file, "size") or 0) > 65536 then return end
            local layout = KeyInject.parse(util.readFromFile(file, "rb"))
            if not layout then return end
            return {{ text = _("Use in KOReader keyboard"), callback = function()
                local dialog = self.ui.file_chooser and self.ui.file_chooser.file_dialog
                if dialog then UIManager:close(dialog) end
                self:applyLayout(layout, file)
            end }}
        end)
    end
end

function KeyboardLayout:addToMainMenu(menu_items)
    menu_items.keyboard_layout_optimizer = {
        text = _("Keyboard layout optimizer"),
        sorting_hint = "tools",
        callback = function() self:showMenu() end,
    }
end

--- KOReader OS home screen / app list
function KeyboardLayout:launchApp()
    self:showMenu()
end

function KeyboardLayout:onShowKeyboardOptimizer()
    self:showMenu()
    return true
end

--- Makes `layout` the letters of KOReader's "qk" keyboard and switches the keyboard to it.
function KeyboardLayout:applyLayout(layout, source)
    if not KeyInject.valid(layout) then
        UIManager:show(InfoMessage:new{ text = _("Not a keyboard layout: ") .. tostring(layout) })
        return
    end
    G_reader_settings:saveSetting("keyboard_qk_layout", layout)
    G_reader_settings:saveSetting("keyboard_qk_source", source)
    -- VirtualKeyboard requires layouts once: drop the cached one so the next keyboard is rebuilt
    package.loaded["ui/data/keyboardlayouts/qk_keyboard"] = nil
    local layouts = G_reader_settings:readSetting("keyboard_layouts", {})
    if not util.arrayContains(layouts, KeyInject.LANG) then
        if #layouts == 0 then layouts[1] = "en" end -- keep English one tap away on the globe key
        table.insert(layouts, 1, KeyInject.LANG)
        while #layouts > 4 do table.remove(layouts) end
        G_reader_settings:saveSetting("keyboard_layouts", layouts)
    end
    G_reader_settings:saveSetting("keyboard_layout", KeyInject.LANG)
    G_reader_settings:saveSetting("keyboard_layout_default", KeyInject.LANG)
    UIManager:show(InfoMessage:new{
        text = _("KOReader's keyboard now uses this layout (\"qk\" on the globe key):") .. "\n\n"
            .. KeyInject.preview(layout) .. "\n\n" .. _("From: ") .. tostring(source),
    })
end

function KeyboardLayout:useNewestFromQ()
    local path, layout = KeyInject.newestInDir(qRoot() .. "/keyboard", require("libs/libkoreader-lfs"))
    if not layout then
        UIManager:show(InfoMessage:new{ text = _("No layout file found in ") .. qRoot() .. "/keyboard" })
        return
    end
    self:applyLayout(layout, path)
end

function KeyboardLayout:pickLayoutFile()
    UIManager:show(PathChooser:new{
        select_directory = false,
        select_file = true,
        path = qRoot() .. "/keyboard",
        onConfirm = function(path)
            local layout = KeyInject.parse(util.readFromFile(path, "rb"))
            if not layout then
                UIManager:show(InfoMessage:new{ text = _("No layout string in this file.") })
                return
            end
            self:applyLayout(layout, path)
        end,
    })
end

function KeyboardLayout:backToEnglish()
    G_reader_settings:saveSetting("keyboard_layout", "en")
    G_reader_settings:saveSetting("keyboard_layout_default", "en")
    UIManager:show(InfoMessage:new{ text = _("KOReader's keyboard is English (QWERTY) again. \"qk\" stays on the globe key."), timeout = 3 })
end

function KeyboardLayout:showMenu()
    local dialog
    local current = G_reader_settings:readSetting("keyboard_layout") == KeyInject.LANG
    dialog = ButtonDialog:new{
        title = _("Keyboard layout optimizer"),
        buttons = {
            {{ text = _("Use newest layout in Q/keyboard in KOReader keyboard"), callback = function()
                UIManager:close(dialog)
                self:useNewestFromQ()
            end }},
            {{ text = _("Use a layout file in KOReader keyboard…"), callback = function()
                UIManager:close(dialog)
                self:pickLayoutFile()
            end }},
            {{ text = current and _("Back to the English (QWERTY) keyboard") or _("Keyboard: try it now"), callback = function()
                UIManager:close(dialog)
                if current then
                    self:backToEnglish()
                else
                    local InputDialog = require("ui/widget/inputdialog")
                    local try
                    try = InputDialog:new{
                        title = _("Type here"),
                        allow_newline = true,
                        buttons = {{ { text = _("Close"), id = "close", callback = function() UIManager:close(try) end } }},
                    }
                    UIManager:show(try)
                    try:onShowKeyboard()
                end
            end }},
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
    local layout = Optimizer.layoutString(result.best)
    local viewer
    viewer = TextViewer:new{
        title = _("Keyboard layout"),
        text = report,
        text_type = "code",
        add_default_buttons = true,
        buttons_table = {{
            { text = _("Use in KOReader keyboard"), callback = function()
                UIManager:close(viewer)
                self:applyLayout(layout, saved or corpusName)
            end },
        }},
    }
    UIManager:show(viewer)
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
