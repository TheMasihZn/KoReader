--[[--
LaTeX symbols for KOReader. Menu: Tools > LaTeX symbols.
  - Convert typed LaTeX      type or paste LaTeX, see the symbols, copy them
  - Convert this book        (plain-text/.tex book) converted copy saved to Q/latex
  - Symbol table             every supported command
Text selection menu (reader): "LaTeX → symbols".
]]

local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local _ = require("gettext")

local latexsym = require("latexsym")

-- Same rule as q.koplugin in the KOReader corridor fork: <root of storage>/Q, "q_root" overrides.
local function qRoot()
    local root = G_reader_settings:readSetting("q_root")
    if root then return root end
    local storage
    if Device:isAndroid() then
        local ok, android = pcall(require, "android")
        if ok and android.getExternalStoragePath then storage = android.getExternalStoragePath() end
    end
    storage = storage or Device.home_dir or os.getenv("HOME") or "."
    return storage .. "/Q"
end

-- LaTeX in all text: every non-editable text KOReader draws (menus, dialogs, viewers, notes) goes
-- through latexsym once, when its widget is built. Text being typed is never changed. On unless
-- "latex_everywhere" is turned off; `raw` is set while showing LaTeX source on purpose.
local raw = false
local function hasLatex(t) return not raw and type(t) == "string" and t:find("\\%a") ~= nil end
local function patchEverywhere()
    local TextBoxWidget = require("ui/widget/textboxwidget")
    if TextBoxWidget._latex_everywhere or not G_reader_settings:nilOrTrue("latex_everywhere") then return end
    TextBoxWidget._latex_everywhere = true
    local TextWidget = require("ui/widget/textwidget")
    local box_init, line_size = TextBoxWidget.init, TextWidget.updateSize
    TextBoxWidget.init = function(w, ...)
        if not w.editable and not w.charlist and hasLatex(w.text) then w.text = latexsym.compile(w.text) end
        return box_init(w, ...)
    end
    TextWidget.updateSize = function(w, ...)
        if not w._updated and hasLatex(w.text) then w.text = latexsym.compile(w.text) end
        return line_size(w, ...)
    end
end

local LatexSymbols = WidgetContainer:extend{
    name = "latexsymbols",
    is_doc_only = false,
}

function LatexSymbols:init()
    patchEverywhere()
    self.ui.menu:registerToMainMenu(self)
    if self.ui.highlight then
        self.ui.highlight:addToHighlightDialog("13_latex_symbols", function(this)
            return {
                text = _("LaTeX → symbols"),
                callback = function()
                    local text = util.cleanupSelectedText(this.selected_text.text)
                    this:onClose(true)
                    self:showResult(latexsym.compile(text), text)
                end,
            }
        end)
    end
end

function LatexSymbols:showResult(text, source)
    local viewer
    local row = {
        {
            text = _("Copy"),
            enabled = Device:hasClipboard(),
            callback = function()
                Device.input.setClipboardText(text)
                UIManager:show(InfoMessage:new{ text = _("Copied."), timeout = 1 })
            end,
        },
    }
    -- LaTeX view (KOReader OS) renders the source as a formatted page: fractions, sub/superscripts, sections
    if source and self.ui.latexview then
        table.insert(row, {
            text = _("Formatted"),
            callback = function()
                local path = self:saveTex(source)
                if path then
                    UIManager:close(viewer)
                    self.ui.latexview:openFile(path)
                end
            end,
        })
    end
    viewer = TextViewer:new{
        title = _("LaTeX symbols"),
        text = text,
        text_type = "code",
        add_default_buttons = true,
        buttons_table = { row },
    }
    UIManager:show(viewer)
end

--- Saves typed LaTeX to <Q>/latex/typed-<time>.tex (wrapped in $…$ when it has no math or document markup).
function LatexSymbols:saveTex(source)
    local dir = qRoot() .. "/latex"
    util.makePath(dir)
    if not source:find("\\begin{", 1, true) and not source:find("$", 1, true) and not source:find("\\[", 1, true) then
        source = "$" .. source .. "$"
    end
    local path = dir .. "/typed-" .. os.date("%Y%m%d-%H%M%S") .. ".tex"
    local f = io.open(path, "wb")
    if not f then
        UIManager:show(InfoMessage:new{ text = _("Cannot write ") .. path })
        return nil
    end
    f:write(source, "\n")
    f:close()
    return path
end

-- KOReader OS: home screen tile, and the "LaTeX" setting
function LatexSymbols:launchApp()
    local source = G_reader_settings:readSetting("latexsymbols_last") or "\\alpha + \\beta \\leq \\gamma \\rightarrow \\infty"
    local window
    window = require("apps/kos/listwindow").text{
        title = _("LaTeX to symbols"),
        text = function() return source .. "\n\n" .. latexsym.compile(source) end,
        monospace = true,
        buttons = function()
            local row = {
                { text = _("Type…"), callback = function()
                    self:convertTyped(function(input)
                        source = input;
                        (window.moved_to or window):refresh()
                    end)
                end },
                { text = _("Copy"), enabled = Device:hasClipboard() and true or false, callback = function()
                    Device.input.setClipboardText(latexsym.compile(source))
                    UIManager:show(InfoMessage:new{ text = _("Copied."), timeout = 1 })
                end },
            }
            if self.ui.latexview then
                table.insert(row, { text = _("Formatted"), callback = function()
                    local path = self:saveTex(source)
                    if path then self.ui.latexview:openFile(path) end
                end })
            end
            return { row }
        end,
    }
end

function LatexSymbols:onShowLatexSymbols()
    self:convertTyped()
    return true
end

--- @param show optional function(source): shows the result (default: a text viewer)
function LatexSymbols:convertTyped(show)
    local dialog
    dialog = InputDialog:new{
        title = _("LaTeX to symbols"),
        input = G_reader_settings:readSetting("latexsymbols_last") or "\\alpha + \\beta \\leq \\gamma \\rightarrow \\infty",
        allow_newline = true,
        buttons = {{
            { text = _("Close"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Convert"), is_enter_default = true, callback = function()
                local input = dialog:getInputText()
                G_reader_settings:saveSetting("latexsymbols_last", input)
                UIManager:close(dialog)
                if show then show(input) else self:showResult(latexsym.compile(input), input) end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function LatexSymbols:convertBook()
    local file = self.ui.document and self.ui.document.file
    if not file then return end
    local f = io.open(file, "rb")
    if not f then
        UIManager:show(InfoMessage:new{ text = _("Cannot read the book file.") })
        return
    end
    local content = f:read("*a")
    f:close()
    local out = latexsym.compile(content)
    local dir = qRoot() .. "/latex"
    if lfs.attributes(dir, "mode") ~= "directory" then
        lfs.mkdir(qRoot())
        lfs.mkdir(dir)
    end
    local _dir, name = util.splitFilePathName(file)
    local target = dir .. "/" .. name:gsub("%.[^.]+$", "") .. ".symbols.txt"
    local w = io.open(target, "wb")
    if not w then
        UIManager:show(InfoMessage:new{ text = _("Cannot write ") .. target })
        return
    end
    w:write(out)
    w:close()
    UIManager:show(InfoMessage:new{ text = _("Saved to ") .. target })
end

function LatexSymbols:addToMainMenu(menu_items)
    menu_items.latex_symbols = {
        text = _("LaTeX symbols"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Convert typed LaTeX"),
                callback = function() self:convertTyped() end,
            },
            {
                text = _("Convert this book (saved to Q/latex)"),
                enabled_func = function()
                    local file = self.ui.document and self.ui.document.file
                    return file ~= nil and file:match("%.[tT][eE][xX]$") ~= nil
                        or (file ~= nil and file:match("%.[tT][xX][tT]$") ~= nil)
                end,
                callback = function() self:convertBook() end,
            },
            {
                text = _("Symbol table"),
                callback = function()
                    raw = true   -- the table shows each command next to its symbol
                    local ok, viewer = pcall(TextViewer.new, TextViewer, {
                        title = _("Supported LaTeX commands"),
                        text = latexsym.cheatsheet(),
                        text_type = "code",
                    })
                    raw = false
                    if ok then UIManager:show(viewer) end
                end,
            },
            {
                text = _("LaTeX as symbols in all text (after restart)"),
                checked_func = function() return G_reader_settings:nilOrTrue("latex_everywhere") end,
                callback = function() G_reader_settings:flipNilOrTrue("latex_everywhere") end,
            },
        },
    }
end

return LatexSymbols
