-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
JSON viewer & pretty-printer for UniOS (.json, .jsonl, .ndjson, .geojson).

Registers with FileHandlers so any JSON file in FileManager (including Q/ configs
and manifests) opens directly with lossless pretty-print, 2/4-space or minified toggle,
A-Z key sort, search, copy, and lossless save (preserving any .record header).
]]

local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local JsonPretty = require("apps/kos/jsonpretty")
local PathChooser = require("ui/widget/pathchooser")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local JsonView = WidgetContainer:extend{
    name = "jsonview",
    is_doc_only = false,
}

function JsonView:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_json_viewer", {
        category = "none",
        event = "ShowJsonViewer",
        title = _("JSON viewer"),
        general = true,
    })
end

function JsonView:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
    if ok then
        FileHandlers:register{
            id = "jsonview",
            title = _("JSON viewer"),
            extensions = { "json", "jsonl", "ndjson", "geojson" },
            open = function(file) self:openFile(file) end,
        }
    else
        logger.warn("JsonView: FileHandlers not available", FileHandlers)
    end
end

function JsonView:onShowJsonViewer()
    self:launchApp()
    return true
end

function JsonView:addToMainMenu(menu_items)
    menu_items.kos_jsonview = {
        text = _("JSON viewer (pretty print)"),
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

local function writeFile(path, content)
    local f, err = io.open(path, "wb")
    if not f then return false, err end
    local ok, werr = f:write(content)
    f:close()
    if not ok then return false, werr end
    return true
end

local function baseName(path)
    return tostring(path or "JSON"):match("([^/\\]+)$") or tostring(path or "JSON")
end

local function isJsonlPath(path)
    local ext = tostring(path or ""):match("%.([^/%.]+)$")
    if not ext then return false end
    ext = ext:lower()
    return ext == "jsonl" or ext == "ndjson"
end

function JsonView:launchApp()
    local home = G_reader_settings:readSetting("home_dir") or "/sdcard/Q"
    UIManager:show(PathChooser:new{
        title = _("Open JSON file"),
        select_directory = false,
        path = home,
        file_filter = function(file)
            local ext = tostring(file):match("%.([^/%.]+)$")
            if not ext then return false end
            ext = ext:lower()
            return ext == "json" or ext == "jsonl" or ext == "ndjson" or ext == "geojson" or ext == "record"
        end,
        onConfirm = function(path)
            self:openFile(path)
        end,
    })
end

function JsonView:openFile(path)
    local raw, err = readFile(path)
    if not raw then
        UIManager:show(InfoMessage:new{
            text = T(_("Could not open %1:\n%2"), tostring(path), tostring(err)),
            icon = "notice-warning",
        })
        return
    end
    self:openSource(raw, { path = path, title = baseName(path) })
end

function JsonView:openSource(raw, opts)
    opts = opts or {}
    local path = opts.path
    local title = opts.title or _("JSON")
    local is_jsonl = isJsonlPath(path)

    -- Format modes: "pretty2" (default), "pretty4", "minify"
    local state = {
        mode = "pretty2",
        sort_keys = false,
        search_query = nil,
        raw = raw,
        node = nil,
        header = nil,
        parse_err = nil,
        rendered = raw,
        summary = "",
    }

    local function recompute()
        local node, err, header = JsonPretty.parseAny(state.raw, is_jsonl)
        state.node = node
        state.header = header
        state.parse_err = err
        if not node then
            state.rendered = state.raw
            state.summary = _("Invalid JSON: ") .. tostring(err)
            return
        end
        local formatted
        if state.mode == "minify" then
            formatted = JsonPretty.minify(node, { sort_keys = state.sort_keys })
        else
            local indent = (state.mode == "pretty4") and 4 or 2
            formatted = JsonPretty.pretty(node, { indent = indent, sort_keys = state.sort_keys })
        end
        state.rendered = formatted or state.raw
        local mode_tag = (state.mode == "minify") and _("minified")
            or ((state.mode == "pretty4") and _("4-space") or _("2-space"))
        local order_tag = state.sort_keys and _(" · A-Z") or ""
        local rec_tag = state.header and _(" · .record") or ""
        state.summary = JsonPretty.summary(node) .. " · " .. mode_tag .. order_tag .. rec_tag
    end

    recompute()

    local win
    local function modeLabel()
        if state.mode == "pretty2" then return _("Pretty: 2sp")
        elseif state.mode == "pretty4" then return _("Pretty: 4sp")
        else return _("Minified") end
    end

    local function cycleMode()
        if state.mode == "pretty2" then state.mode = "pretty4"
        elseif state.mode == "pretty4" then state.mode = "minify"
        else state.mode = "pretty2" end
        recompute()
        if win then win:refresh() end
    end

    local function toggleSort()
        state.sort_keys = not state.sort_keys
        recompute()
        if win then win:refresh() end
    end

    local function openSearch()
        local dlg
        dlg = InputDialog:new{
            title = _("Search in JSON"),
            input = state.search_query or "",
            input_hint = _("Key or value"),
            buttons = {{
                {
                    text = _("Clear"),
                    callback = function()
                        UIManager:close(dlg)
                        state.search_query = nil
                        if win then win:refresh() end
                    end,
                },
                {
                    text = _("Find"),
                    is_enter_default = true,
                    callback = function()
                        local q = dlg:getInputText()
                        UIManager:close(dlg)
                        state.search_query = (q and q ~= "") and q or nil
                        if win then win:refresh() end
                    end,
                },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    local function copyFormatted()
        if not Device:hasClipboard() then
            UIManager:show(InfoMessage:new{ text = _("Clipboard is not available on this device."), timeout = 2 })
            return
        end
        Device.input.setClipboardText(state.rendered or "")
        UIManager:show(InfoMessage:new{ text = _("Copied formatted JSON."), timeout = 1.5 })
    end

    local function saveFormatted()
        if not path then
            UIManager:show(InfoMessage:new{ text = _("No file path to save to."), timeout = 2 })
            return
        end
        if not state.node then
            UIManager:show(InfoMessage:new{ text = _("Cannot save: JSON has a syntax error."), icon = "notice-warning", timeout = 3 })
            return
        end
        -- For JSONL pretty view (which adds // [i/n] headers), save valid minified JSONL lines instead
        local to_write = state.rendered
        if state.node.kind == "jsonl" and state.mode ~= "minify" then
            to_write = JsonPretty.minify(state.node, { sort_keys = state.sort_keys })
        end
        local payload = JsonPretty.reassemble(state.header, to_write .. "\n")
        local ok, werr = writeFile(path, payload)
        if ok then
            state.raw = payload
            UIManager:show(InfoMessage:new{ text = T(_("Saved formatted JSON to %1"), baseName(path)), timeout = 2 })
        else
            UIManager:show(InfoMessage:new{ text = T(_("Save failed: %1"), tostring(werr)), icon = "notice-warning", timeout = 3 })
        end
    end

    win = AppWindow:open{
        title = title,
        subtitle = state.summary,
        build = function(w_self, width, height)
            local pad = Size.padding.default
            local inner_w = math.max(80, width - 2 * pad)

            local display_text = state.rendered or ""
            local status_line = state.summary
            if state.search_query and state.search_query ~= "" then
                local hits = JsonPretty.search(display_text, state.search_query)
                if #hits == 0 then
                    status_line = T(_("No matches for \"%1\""), state.search_query)
                else
                    status_line = T(_("%1 matches for \"%2\" (filtered)"), #hits, state.search_query)
                    local lines = {}
                    for _i, h in ipairs(hits) do
                        lines[#lines + 1] = string.format("%4d | %s", h.line, h.text)
                    end
                    display_text = table.concat(lines, "\n")
                end
            end

            local summary_box = TextBoxWidget:new{
                text = status_line,
                face = Font:getFace("x_smallinfofont"),
                width = inner_w,
            }

            local buttons = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {
                    {
                        { text = modeLabel(), enabled = state.node ~= nil, callback = cycleMode },
                        { text = state.sort_keys and _("Sort: A-Z") or _("Sort: File"), enabled = state.node ~= nil, callback = toggleSort },
                        { text = state.search_query and _("Filter*") or _("Search"), callback = openSearch },
                    },
                    {
                        { text = _("Copy"), enabled = Device:hasClipboard(), callback = copyFormatted },
                        { text = _("Save"), enabled = path ~= nil and state.node ~= nil, callback = saveFormatted },
                    },
                },
            }

            local used_h = summary_box:getSize().h + buttons:getSize().h + 3 * pad
            local scroll_h = math.max(80, height - used_h)

            local scroller = ScrollTextWidget:new{
                text = display_text,
                face = Font:getFace("infont", 15),
                width = inner_w,
                height = scroll_h,
                dialog = w_self,
            }

            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = pad },
                summary_box,
                VerticalSpan:new{ width = math.floor(pad / 2) },
                buttons,
                VerticalSpan:new{ width = math.floor(pad / 2) },
                scroller,
            }
        end,
    }
end

return JsonView
