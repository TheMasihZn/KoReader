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

local LatexSymbols = WidgetContainer:extend{
    name = "latexsymbols",
    is_doc_only = false,
}

function LatexSymbols:init()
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
    self:convertTyped()
end

function LatexSymbols:onShowLatexSymbols()
    self:convertTyped()
    return true
end

function LatexSymbols:convertTyped()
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
                self:showResult(latexsym.compile(input), input)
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
                    UIManager:show(TextViewer:new{
                        title = _("Supported LaTeX commands"),
                        text = latexsym.cheatsheet(),
                        text_type = "code",
                    })
                end,
            },
        },
    }
end

return LatexSymbols
