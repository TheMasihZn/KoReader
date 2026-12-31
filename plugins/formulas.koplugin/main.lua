-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Formulas: live math compiler app for UniOS (.formulas files).

Self-similar structure:
  A .formulas file -> sections -> a formula system -> tapping any derived output opens the
  exact same page for Mathc.subsystem(sys, name), zooming into the dependency tree until you
  reach leaf inputs and constants.

Labels ([KNOWN PHYSICS], [MASIH HYPOTHESIS], [GUESS]) are kept verbatim.
The compiler computes what the formulas state; it does not prove a hypothesis.
]]

local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Mathc = require("apps/kos/mathc")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local Formulas = WidgetContainer:extend{
    name = "formulas",
    is_doc_only = false,
}

function Formulas:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_formulas", {
        category = "none",
        event = "ShowFormulas",
        title = _("Formulas (math compiler)"),
        general = true,
    })
end

function Formulas:onShowFormulas()
    self:launchApp()
    return true
end

function Formulas:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
    if ok then
        FileHandlers:register{
            id = "formulas",
            title = _("Formulas"),
            extensions = { "formulas" },
            open = function(file) self:openFile(file) end,
        }
    else
        logger.warn("Formulas: FileHandlers not available", FileHandlers)
    end
end

function Formulas:addToMainMenu(menu_items)
    menu_items.kos_formulas = {
        text = _("Formulas (math compiler)"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

local function readFile(path)
    local f, err = io.open(path, "rb")
    if not f then return nil, err end
    local s = f:read("*a")
    f:close()
    return s
end

function Formulas:bundledPath()
    return (self.path or "plugins/formulas.koplugin") .. "/masterplan.formulas"
end

function Formulas:launchApp()
    self:openFile(self:bundledPath())
end

function Formulas:openFile(path)
    local src, err = readFile(path)
    if not src then
        UIManager:show(InfoMessage:new{
            text = T(_("Could not open %1:\n%2"), tostring(path), tostring(err)),
            icon = "notice-warning",
        })
        return
    end
    if self.ui.animator and require("apps/kos/formulafield").read(src) then return self.ui.animator:open(path) end -- an animation
    local doc = Mathc.parse(src)
    local sections = doc.sections or { doc }
    self:openSystem(sections[1], {
        sections = sections,
        section_index = 1,
        path = path,
        overrides = {},
    })
end

local function tagSuffix(label)
    return label and ("  [" .. label .. "]") or ""
end

--- Opens a formula system (or a fractal subsystem) in an AppWindow.
-- Tapping any output opens this same function on Mathc.subsystem(sys, def.name).
function Formulas:openSystem(sys, ctx)
    ctx = ctx or {}
    local overrides = ctx.overrides or {}
    local sections = ctx.sections
    local section_index = ctx.section_index or 1
    local win

    local function showLatex(current_sys)
        local tex = Mathc.systemLatex(current_sys)
        local viewer
        local row = {{
            text = _("Copy"),
            enabled = Device:hasClipboard(),
            callback = function()
                Device.input.setClipboardText(tex)
                UIManager:show(InfoMessage:new{ text = _("Copied LaTeX."), timeout = 1 })
            end,
        }}
        viewer = TextViewer:new{
            title = T(_("LaTeX — %1"), current_sys.title or _("Formulas")),
            text = tex,
            text_type = "code",
            add_default_buttons = true,
            buttons_table = { row },
        }
        UIManager:show(viewer)
    end

    local function editInput(inp)
        local cur = overrides[inp.name]
        if cur == nil then cur = inp.default end
        local d
        d = InputDialog:new{
            title = inp.name .. tagSuffix(inp.label),
            input = cur ~= nil and tostring(cur) or "",
            input_hint = _("number (e.g. 300 or 1e-12)"),
            buttons = {{
                { text = _("Cancel"), callback = function() UIManager:close(d) end },
                { text = _("Reset"), enabled = overrides[inp.name] ~= nil, callback = function()
                    overrides[inp.name] = nil
                    UIManager:close(d)
                    if win then win:refresh() end
                end },
                { text = _("Set"), is_enter_default = true, callback = function()
                    local raw = d:getInputText()
                    local num = tonumber(raw)
                    if not num then
                        UIManager:show(InfoMessage:new{ text = _("Enter a valid number."), icon = "notice-warning", timeout = 2 })
                        return
                    end
                    overrides[inp.name] = num
                    UIManager:close(d)
                    if win then win:refresh() end
                end },
            }},
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function build(w, width, height)
        local current_sys = (sections and sections[section_index]) or sys
        local compiled, cerr = Mathc.compile(current_sys)
        local values, errs = {}, {}
        if compiled then
            values, errs = compiled:eval(overrides)
        end

        local group = VerticalGroup:new{ align = "left" }

        -- Top bar: section navigation (when file has multiple sections) + LaTeX + Open file
        local top_row = {}
        if sections and #sections > 1 then
            top_row[#top_row + 1] = {
                text = "◀",
                enabled = section_index > 1,
                callback = function()
                    section_index = section_index - 1
                    w:setTitle(sections[section_index].title)
                    w:refresh()
                end,
            }
            top_row[#top_row + 1] = {
                text = string.format("%d/%d", section_index, #sections),
                callback = function()
                    local ButtonDialog = require("ui/widget/buttondialog")
                    local dlg
                    local btns = {}
                    for i, sec in ipairs(sections) do
                        btns[#btns + 1] = {{
                            text = (i == section_index and "● " or "  ") .. sec.title,
                            callback = function()
                                UIManager:close(dlg)
                                section_index = i
                                w:setTitle(sec.title)
                                w:refresh()
                            end,
                        }}
                    end
                    dlg = ButtonDialog:new{ title = _("Sections"), buttons = btns }
                    UIManager:show(dlg)
                end,
            }
            top_row[#top_row + 1] = {
                text = "▶",
                enabled = section_index < #sections,
                callback = function()
                    section_index = section_index + 1
                    w:setTitle(sections[section_index].title)
                    w:refresh()
                end,
            }
        end
        top_row[#top_row + 1] = { text = _("LaTeX"), callback = function() showLatex(current_sys) end }
        if ctx.path then
            top_row[#top_row + 1] = { text = _("Open…"), callback = function()
                local PathChooser = require("ui/widget/pathchooser")
                UIManager:show(PathChooser:new{
                    title = _("Open a .formulas file"),
                    select_directory = false,
                    select_file = true,
                    path = require("apps/kos/home").get(),
                    file_filter = function(f) return f:lower():match("%.formulas$") ~= nil end,
                    onConfirm = function(file) self:openFile(file) end,
                })
            end }
        end
        local top_bar = ButtonTable:new{ buttons = { top_row }, width = width, show_parent = w }
        table.insert(group, top_bar)

        -- Error banner if compile failed
        if not compiled then
            table.insert(group, TextBoxWidget:new{
                face = Font:getFace("infont", 15),
                width = width,
                text = _("Compile error: ") .. tostring(cerr),
            })
            return group
        end

        -- Formula lines rendered in Unicode (with honest labels)
        local formula_lines = {}
        for _i, def in ipairs(compiled.order) do
            formula_lines[#formula_lines + 1] = def.name .. " = " .. Mathc.unicode(def.ast) .. tagSuffix(def.label)
        end
        formula_lines[#formula_lines + 1] = ""
        formula_lines[#formula_lines + 1] = _("Note: computes what the formulas say and preserves labels; calculation does not prove a hypothesis.")

        -- Interactive buttons: inputs first (tap to edit), then outputs (tap to zoom into subsystem)
        local btn_rows = {}
        local inputs = Mathc.inputs(compiled)
        for _i, inp in ipairs(inputs) do
            local v = overrides[inp.name]
            if v == nil then v = inp.default end
            local val_str = v ~= nil and Mathc.formatNumber(v) or _("unset")
            btn_rows[#btn_rows + 1] = {{
                text = "✎ " .. inp.name .. " = " .. val_str .. tagSuffix(inp.label),
                align = "left",
                callback = function() editInput(inp) end,
            }}
        end

        local outputs = Mathc.outputs(compiled)
        for _i, def in ipairs(outputs) do
            local val_str
            if errs[def.name] then
                val_str = "ERR: " .. errs[def.name]
            elseif values[def.name] ~= nil then
                val_str = Mathc.formatNumber(values[def.name])
            else
                val_str = "—"
            end
            btn_rows[#btn_rows + 1] = {{
                text = "▸ " .. def.name .. " = " .. val_str .. tagSuffix(def.label),
                align = "left",
                callback = function()
                    local sub, serr = Mathc.subsystem(current_sys, def.name)
                    if not sub then
                        UIManager:show(InfoMessage:new{ text = tostring(serr), icon = "notice-warning" })
                        return
                    end
                    -- Self-similar drill-down: share overrides so live edits propagate cleanly
                    self:openSystem(sub, { overrides = overrides })
                end,
            }}
        end

        local controls = ButtonTable:new{ buttons = btn_rows, width = width, show_parent = w }
        local used_h = top_bar:getSize().h + controls:getSize().h + Size.padding.default
        local text_h = math.max(Size.padding.fullscreen * 3, height - used_h)

        table.insert(group, ScrollTextWidget:new{
            text = table.concat(formula_lines, "\n"),
            face = Font:getFace("infont", 14),
            width = width,
            height = text_h,
            dialog = w,
        })
        table.insert(group, VerticalSpan:new{ width = Size.padding.small })
        table.insert(group, controls)
        return group
    end

    win = AppWindow:open{
        title = (sections and sections[section_index] and sections[section_index].title) or sys.title or _("Formulas"),
        subtitle = ctx.root and _("Subsystem (self-similar zoom)") or nil,
        build = build,
    }
    return win
end

return Formulas
