--[[--
Google Drive (Q) Workspace App for KOReader OS (`plugins/gdrive.koplugin`).

Implements Masih's exact sidebar-free Google Drive visual architecture in Institutional Gray
Material Design 3:
  * NO left drawer menu — 100% width dedicated to the workspace list & show-path bar.
  * Row 1: `🔍✦ Get answers from Drive` search & AI bar.
  * Row 2: Interactive breadcrumb path bar (`... > () Q > Folder ▾`) + `[✓ ☰ | ⊞]` List/Grid toggle.
  * Row 3: `[✦ Ask Gemini]` filled accent pill + `[Suggest file moves]` tonal pill +
           `[Type ▾]` `[People ▾]` `[Modified ▾]` `[Source ▾]` filter chips.
  * Row 4: Sortable `Name ↑ | Owner | Date modified | File size | ≡ Sort` table header.
  * Rows 5+: File/folder rows (or Grid cards) with badge, name, `me`, date, size, and `⋮` menu,
             live-backed by `/sdcard/Q` + non-blocking `rclone lsjson gdrive:Q` sync.
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local FileHandlers = require("apps/kos/filehandlers")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local GDriveUI = require("apps/kos/gdriveui")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LineWidget = require("ui/widget/linewidget")
local Material = require("apps/kos/material")
local PngToSvg = require("apps/kos/pngtosvg")
local GestureRange = require("ui/gesturerange")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TouchCache = require("apps/kos/touchcache")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{
    name = "gdrive",
    is_doc_only = false,
}

local State = {
    subpath = "",
    query = "",
    view_mode = "list", -- "list" | "grid"
    type_idx = 1,
    people_idx = 1,
    modified_idx = 1,
    source_idx = 1,
    sort_by = "name",
    sort_asc = true,
    page = 1,
    remote_cache = {}, -- [subpath] = array of remote entries
    win = nil,
}

local function qRoot()
    local saved = G_reader_settings and G_reader_settings:readSetting("q_root")
    if type(saved) == "string" and saved ~= "" then return saved end
    if lfs.attributes("/sdcard/Q", "mode") == "directory" then return "/sdcard/Q" end
    if lfs.attributes("D:/Q", "mode") == "directory" then return "D:/Q" end
    return "/sdcard/Q"
end

local function ensureDir(path)
    if lfs.attributes(path, "mode") == "directory" then return true end
    local cur = path:match("^([A-Za-z]:)") or ""
    local rest = (cur ~= "") and path:sub(#cur + 1) or path
    for part in rest:gmatch("[^/\\]+") do
        cur = cur .. "/" .. part
        if lfs.attributes(cur, "mode") ~= "directory" then lfs.mkdir(cur) end
    end
    return lfs.attributes(path, "mode") == "directory"
end

local function fullPathFor(subpath)
    local root = qRoot()
    local norm = GDriveUI.normalizeSubpath(subpath)
    return (norm == "") and root or (root .. "/" .. norm)
end

local function scanLocalEntries(subpath)
    local dir = fullPathFor(subpath)
    ensureDir(dir)
    local out = {}
    local ok, iter, dir_obj = pcall(lfs.dir, dir)
    if not ok or not iter then return out end
    for name in iter, dir_obj do
        if not GDriveUI.isHiddenName(name) then
            local full = dir .. "/" .. name
            local attr = lfs.attributes(full)
            if attr then
                out[#out + 1] = {
                    name = name,
                    full_path = full,
                    is_dir = (attr.mode == "directory"),
                    size = attr.size or 0,
                    mtime = attr.modification or 0,
                    owner = "me",
                    source = "local",
                }
            end
        end
    end
    return out
end

local function loadCachedRemoteEntries(subpath)
    local norm = GDriveUI.normalizeSubpath(subpath)
    if State.remote_cache[norm] then return State.remote_cache[norm] end
    local cache_file = qRoot() .. "/.q/gdrive-lsjson-" .. (norm == "" and "root" or norm:gsub("/", "_")) .. ".json"
    local f = io.open(cache_file, "rb")
    if f then
        local raw = f:read("*a")
        f:close()
        State.remote_cache[norm] = GDriveUI.parseRcloneLsJson(raw)
        return State.remote_cache[norm]
    end
    return {}
end

local function triggerAsyncRcloneSync(subpath, pull_file)
    local root = qRoot()
    ensureDir(root .. "/.q")
    local norm = GDriveUI.normalizeSubpath(subpath)
    local cache_file = root .. "/.q/gdrive-lsjson-" .. (norm == "" and "root" or norm:gsub("/", "_")) .. ".json"
    local remote_path = "gdrive:Q" .. (norm ~= "" and ("/" .. norm) or "")
    if pull_file then
        local target_local = fullPathFor(norm)
        os.execute(string.format("rclone copy %q %q >/dev/null 2>&1 &", remote_path .. "/" .. pull_file, target_local))
    else
        -- Refresh remote listing + background bisync/copy without blocking UI thread
        os.execute(string.format("rclone lsjson %q > %q 2>/dev/null &", remote_path, cache_file))
        local sync_sh = root .. "/.q/bin/q-sync.sh"
        if lfs.attributes(sync_sh, "mode") == "file" then
            os.execute(string.format("sh %q >/dev/null 2>&1 &", sync_sh))
        end
    end
    UIManager:scheduleIn(1.5, function()
        State.remote_cache[norm] = nil
        loadCachedRemoteEntries(norm)
        if State.win then State.win:refresh() end
    end)
end

---------------------------------------------------------------- custom Drive row widget

local TapBox = InputContainer:extend{
    box_w = 100,
    box_h = 40,
    bg = nil,
    border = 0,
    border_color = nil,
    radius = 0,
    pad_h = 8,
    child = nil,
    on_tap = nil,
    on_hold = nil,
}

function TapBox:init()
    self.dimen = Geom:new{ w = self.box_w, h = self.box_h }
    self[1] = FrameContainer:new{
        width = self.box_w,
        height = self.box_h,
        padding = 0,
        padding_left = self.pad_h,
        padding_right = self.pad_h,
        margin = 0,
        bordersize = self.border,
        color = self.border_color or Blitbuffer.COLOR_GRAY_9,
        background = self.bg,
        radius = self.radius,
        CenterContainer:new{
            dimen = Geom:new{
                w = math.max(8, self.box_w - 2 * self.pad_h - 2 * self.border),
                h = math.max(8, self.box_h - 2 * self.border),
            },
            self.child,
        },
    }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
end

function TapBox:onTap()
    if self.on_tap then
        TouchCache.global:primeZone("gdrive_tap", { ts = os.time() })
        self.on_tap()
        return true
    end
end

function TapBox:onHold()
    if self.on_hold then
        self.on_hold()
        return true
    end
end

---------------------------------------------------------------- actions

function Plugin:openEntry(entry)
    local norm = GDriveUI.normalizeSubpath(State.subpath)
    local child_sub = (norm == "") and entry.name or (norm .. "/" .. entry.name)
    if entry.is_dir then
        State.subpath = child_sub
        State.page = 1
        if State.win then State.win:refresh() end
        return
    end
    local full = fullPathFor(child_sub)
    if lfs.attributes(full, "mode") ~= "file" and entry.source == "gdrive" then
        triggerAsyncRcloneSync(State.subpath, entry.name)
        UIManager:show(InfoMessage:new{
            text = T(_("Downloading %1 asynchronously from Google Drive into Q…"), entry.name),
            timeout = 2.5,
        })
        return
    end
    if FileHandlers and FileHandlers.openFile and FileHandlers:openFile(full) then
        return
    end
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(full)
end

function Plugin:showEntryMenu(entry)
    local norm = GDriveUI.normalizeSubpath(State.subpath)
    local child_sub = (norm == "") and entry.name or (norm .. "/" .. entry.name)
    local full = fullPathFor(child_sub)
    local dlg
    local buttons = {
        {{
            text = entry.is_dir and _("Open folder") or _("Open file"),
            callback = function()
                UIManager:close(dlg)
                self:openEntry(entry)
            end,
        }},
        {{
            text = _("Sync with Google Drive now"),
            callback = function()
                UIManager:close(dlg)
                triggerAsyncRcloneSync(State.subpath, entry.source == "gdrive" and entry.name or nil)
                UIManager:show(InfoMessage:new{
                    text = T(_("Queued async Google Drive sync for %1."), entry.name),
                    timeout = 2,
                })
            end,
        }},
        {{
            text = _("Ask Gemini about this item"),
            callback = function()
                UIManager:close(dlg)
                local prompt = string.format("Explain or summarize Google Drive Q item /Q/%s (%s, %s).",
                    child_sub, entry.badge, GDriveUI.formatSize(entry.size, entry.is_dir))
                UIManager:broadcastEvent(Event:new("AskColabAI", prompt))
            end,
        }},
    }
    if not entry.is_dir and tostring(entry.name):lower():match("%.png$") then
        buttons[#buttons + 1] = {{
            text = _("Transform PNG → closest SVG (Rule of Thumb)"),
            callback = function()
                UIManager:close(dlg)
                local ok_bb, RenderImage = pcall(require, "ui/renderimage")
                local bb = ok_bb and RenderImage and RenderImage:renderImageFile(full, false)
                if bb then
                    local svg = PngToSvg.fromBlitbuffer(bb, { max_dim = 64 })
                    local svg_path = full:gsub("%.[Pp][Nn][Gg]$", ".svg")
                    local f = io.open(svg_path, "wb")
                    if f then
                        f:write(svg)
                        f:close()
                    end
                    if bb.free then pcall(bb.free, bb) end
                    if State.win then State.win:refresh() end
                    UIManager:show(InfoMessage:new{
                        text = T(_("Saved closest vector SVG:\n%1"), svg_path),
                        timeout = 2.5,
                    })
                end
            end,
        }}
    end
    dlg = ButtonDialog:new{
        title = entry.name,
        buttons = buttons,
    }
    UIManager:show(dlg)
end

function Plugin:promptSearchOrAsk(entries, ask_gemini_direct)
    local dlg
    dlg = InputDialog:new{
        title = ask_gemini_direct and _("✦ Ask Gemini about Drive") or _("✦ Get answers from Drive"),
        input = State.query,
        input_hint = _("Filter files or ask Gemini a question about this folder…"),
        buttons = {{
            {
                text = _("Clear"),
                callback = function()
                    UIManager:close(dlg)
                    State.query = ""
                    State.page = 1
                    if State.win then State.win:refresh() end
                end,
            },
            {
                text = _("Filter list"),
                callback = function()
                    State.query = dlg:getInputText() or ""
                    State.page = 1
                    UIManager:close(dlg)
                    if State.win then State.win:refresh() end
                end,
            },
            {
                text = _("✦ Ask Gemini"),
                is_enter_default = ask_gemini_direct and true or false,
                callback = function()
                    local q = dlg:getInputText() or ""
                    UIManager:close(dlg)
                    local prompt = GDriveUI.buildGeminiPrompt(State.subpath, entries, q)
                    UIManager:broadcastEvent(Event:new("AskColabAI", prompt))
                end,
            },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function Plugin:runSuggestFileMoves(entries)
    local moves = GDriveUI.suggestFileMoves(entries, State.subpath)
    if #moves == 0 then
        UIManager:show(InfoMessage:new{
            text = _("This folder is already cleanly organized — no file moves needed."),
            timeout = 2.5,
        })
        return
    end
    local preview = {}
    for i = 1, math.min(#moves, 8) do
        preview[#preview + 1] = string.format("• %s  →  %s/", moves[i].name, moves[i].to_dir)
    end
    if #moves > 8 then
        preview[#preview + 1] = string.format("…and %d more", #moves - 8)
    end
    UIManager:show(ConfirmBox:new{
        text = T(_("Suggested file moves (%1 items):\n\n%2\n\nApply these moves inside Q now?"),
            #moves, table.concat(preview, "\n")),
        ok_text = _("Move files"),
        ok_callback = function()
            local moved = 0
            local root = qRoot()
            for _i, m in ipairs(moves) do
                ensureDir(root .. "/" .. m.to_dir)
                local ok = os.rename(root .. "/" .. m.from, root .. "/" .. m.to)
                if ok then moved = moved + 1 end
            end
            if State.win then State.win:refresh() end
            UIManager:show(InfoMessage:new{
                text = T(_("Moved %1 files into thematic folders."), moved),
                timeout = 2,
            })
        end,
    })
end

---------------------------------------------------------------- plugin hooks & Drive workspace renderer

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_kos_gdrive", {
        category = "none",
        event = "ShowKosGDrive",
        title = _("Google Drive (Q)"),
        general = true,
    })
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.kos_gdrive = {
        text = _("Google Drive (Q Workspace)"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function Plugin:onShowKosGDrive(subpath)
    if type(subpath) == "string" then
        State.subpath = GDriveUI.normalizeSubpath(subpath)
    end
    self:launchApp()
    return true
end

function Plugin:launchApp()
    if State.win then
        pcall(UIManager.close, UIManager, State.win)
        State.win = nil
    end

    State.win = AppWindow:open{
        title = _("Google Drive"),
        subtitle = _("Q Entangled Workspace · No Sidebar"),
        on_close = function() State.win = nil end,
        build = function(_w_self, width, height)
            -- Institutional Gray dark Material palette matching Masih's Drive screenshot
            local pal = Material.palette(true, "balanced")
            local bg_canvas   = Blitbuffer.gray(pal.bg / 255)
            local bg_pill     = Blitbuffer.gray(pal.surface_hi / 255)
            local bg_chip     = Blitbuffer.gray(pal.surface_mid / 255)
            local bg_accent   = Blitbuffer.gray(math.min(1, (pal.surface_top + 28) / 255))
            local fg_primary  = Blitbuffer.gray(pal.ink / 255)
            local fg_muted    = Blitbuffer.gray(pal.ink_muted / 255)
            local hairline    = Blitbuffer.gray(pal.outline / 255)

            local pad = Size.padding.default
            local inner_w = math.max(200, width - 2 * pad)
            local finger = require("apps/kos/winstyle").dp(42) -- nothing to touch is lower than a finger needs

            local merged = GDriveUI.mergeEntries(
                scanLocalEntries(State.subpath),
                loadCachedRemoteEntries(State.subpath)
            )
            local tf = GDriveUI.TYPE_FILTERS[State.type_idx] or "all"
            local pf = GDriveUI.PEOPLE_FILTERS[State.people_idx] or "all"
            local mf = GDriveUI.MODIFIED_FILTERS[State.modified_idx] or "any"
            local sf = GDriveUI.SOURCE_FILTERS[State.source_idx] or "all"

            local visible = GDriveUI.queryEntries(merged, {
                query = State.query,
                type_filter = tf,
                people_filter = pf,
                modified_filter = mf,
                source_filter = sf,
                sort_by = State.sort_by,
                sort_asc = State.sort_asc,
            })

            local face_sm = Font:getFace("xx_smallinfofont")
            local face_md = Font:getFace("x_smallinfofont")
            local face_path = Font:getFace("smallinfofont")

            -- ROW 1: Top "🔍✦ Get answers from Drive" pill bar
            local search_h = Size.item.height_big
            local sync_w = math.min(math.max(92, 2 * finger), math.floor(inner_w * 0.22))
            local pill_w = inner_w - sync_w - pad
            local search_txt = (State.query ~= "")
                and ("🔍  " .. State.query .. "   (✕ tap to edit)")
                or _("🔍✦  Get answers from Drive")
            local search_pill = TapBox:new{
                box_w = pill_w,
                box_h = search_h,
                bg = bg_pill,
                border = 1,
                border_color = hairline,
                radius = math.floor(search_h / 2),
                pad_h = 14,
                child = TextWidget:new{
                    text = search_txt,
                    face = face_md,
                    fgcolor = (State.query ~= "") and fg_primary or fg_muted,
                    max_width = pill_w - 32,
                },
                on_tap = function() self:promptSearchOrAsk(visible, false) end,
            }
            local sync_pill = TapBox:new{
                box_w = sync_w,
                box_h = search_h,
                bg = bg_chip,
                border = 1,
                border_color = hairline,
                radius = math.floor(search_h / 2),
                pad_h = 8,
                child = TextWidget:new{
                    text = _("⟳ Sync"),
                    face = face_sm,
                    fgcolor = fg_primary,
                },
                on_tap = function()
                    triggerAsyncRcloneSync(State.subpath, nil)
                    UIManager:show(InfoMessage:new{
                        text = _("Syncing Q ↔ Google Drive asynchronously…"),
                        timeout = 1.8,
                    })
                end,
            }
            local row1 = HorizontalGroup:new{
                search_pill,
                HorizontalSpan:new{ width = pad },
                sync_pill,
            }

            -- ROW 2: Show-path breadcrumb bar (`... > () Q > Folder ▾`) + `[✓ ☰ | ⊞]` toggle
            local crumbs = GDriveUI.buildBreadcrumbs(State.subpath, "() Q")
            local toggle_w = math.max(104, 2 * finger)
            local path_max_w = inner_w - toggle_w - pad
            local crumb_group = HorizontalGroup:new{}
            local used_pw = 0
            for idx, c in ipairs(crumbs) do
                if idx > 1 then
                    local sep = TextWidget:new{ text = "  ›  ", face = face_md, fgcolor = fg_muted }
                    crumb_group[#crumb_group + 1] = sep
                    used_pw = used_pw + sep:getSize().w
                end
                local tw = TextWidget:new{
                    text = c.label,
                    face = face_path,
                    bold = c.is_current,
                    fgcolor = fg_primary,
                    max_width = math.max(48, math.floor(path_max_w / #crumbs) - 12),
                }
                local cw = math.min(path_max_w - used_pw, math.max(finger, tw:getSize().w + 16))
                if cw > 24 then
                    crumb_group[#crumb_group + 1] = TapBox:new{
                        box_w = cw,
                        box_h = math.max(finger, Size.item.height_default),
                        bg = bg_canvas,
                        border = 0,
                        radius = 8,
                        pad_h = 4,
                        child = tw,
                        on_tap = function()
                            State.subpath = c.subpath
                            State.page = 1
                            if State.win then State.win:refresh() end
                        end,
                    }
                    used_pw = used_pw + cw
                end
            end
            local view_toggle = TapBox:new{
                box_w = toggle_w,
                box_h = math.max(finger, Size.item.height_default),
                bg = bg_chip,
                border = 1,
                border_color = hairline,
                radius = math.floor(Size.item.height_default / 2),
                pad_h = 8,
                child = TextWidget:new{
                    text = (State.view_mode == "list") and "✓ ☰  │  ⊞" or "☰  │  ✓ ⊞",
                    face = face_sm,
                    fgcolor = fg_primary,
                },
                on_tap = function()
                    State.view_mode = (State.view_mode == "list") and "grid" or "list"
                    if State.win then State.win:refresh() end
                end,
            }
            local crumb_w = crumb_group:getSize().w
            local row2 = HorizontalGroup:new{
                crumb_group,
                HorizontalSpan:new{ width = math.max(4, inner_w - crumb_w - toggle_w) },
                view_toggle,
            }

            -- ROW 3: `[✦ Ask Gemini]` + `[Suggest file moves]` + `[Type ▾]` `[People ▾]` `[Modified ▾]` `[Source ▾]`
            local chip_h = math.max(finger, math.floor(Size.item.height_default * 0.86))
            local function makeChip(label, filled, cb)
                local tw = TextWidget:new{
                    text = label,
                    face = face_sm,
                    bold = filled and true or false,
                    fgcolor = fg_primary,
                }
                local bw = math.min(math.floor(inner_w * 0.34), tw:getSize().w + 20)
                return TapBox:new{
                    box_w = bw,
                    box_h = chip_h,
                    bg = filled and bg_accent or bg_chip,
                    border = 1,
                    border_color = hairline,
                    radius = math.floor(chip_h / 2),
                    pad_h = 8,
                    child = tw,
                    on_tap = cb,
                }
            end

            local chips = {
                makeChip(_("✦ Ask Gemini"), true, function()
                    self:promptSearchOrAsk(visible, true)
                end),
                makeChip(_("Suggest file moves"), false, function()
                    self:runSuggestFileMoves(visible)
                end),
                makeChip((tf == "all" and _("Type ▾") or ("Type: " .. tf .. " ▾")), false, function()
                    State.type_idx = (State.type_idx % #GDriveUI.TYPE_FILTERS) + 1
                    State.page = 1
                    if State.win then State.win:refresh() end
                end),
                makeChip((pf == "all" and _("People ▾") or ("People: " .. pf .. " ▾")), false, function()
                    State.people_idx = (State.people_idx % #GDriveUI.PEOPLE_FILTERS) + 1
                    State.page = 1
                    if State.win then State.win:refresh() end
                end),
                makeChip((mf == "any" and _("Modified ▾") or ("Mod: " .. mf .. " ▾")), false, function()
                    State.modified_idx = (State.modified_idx % #GDriveUI.MODIFIED_FILTERS) + 1
                    State.page = 1
                    if State.win then State.win:refresh() end
                end),
                makeChip((sf == "all" and _("Source ▾") or ("Src: " .. sf .. " ▾")), false, function()
                    State.source_idx = (State.source_idx % #GDriveUI.SOURCE_FILTERS) + 1
                    State.page = 1
                    if State.win then State.win:refresh() end
                end),
            }
            -- Pack chips into 1 or 2 horizontal rows depending on window width (popup-window responsive!)
            local chip_rows = VerticalGroup:new{ align = "left" }
            local cur_line = HorizontalGroup:new{}
            local cur_w = 0
            for idx, ch in ipairs(chips) do
                local cw = ch.box_w
                if cur_w > 0 and (cur_w + 6 + cw) > inner_w then
                    chip_rows[#chip_rows + 1] = cur_line
                    chip_rows[#chip_rows + 1] = VerticalSpan:new{ width = 4 }
                    cur_line = HorizontalGroup:new{}
                    cur_w = 0
                end
                if cur_w > 0 then
                    cur_line[#cur_line + 1] = HorizontalSpan:new{ width = 6 }
                    cur_w = cur_w + 6
                end
                cur_line[#cur_line + 1] = ch
                cur_w = cur_w + cw
            end
            if #cur_line > 0 then chip_rows[#chip_rows + 1] = cur_line end

            -- ROW 4: Column Header (`Name ↑ | Owner | Date modified | File size | ≡ Sort`)
            local wide = (inner_w >= 520)
            local col_menu_w = finger
            local col_size_w = wide and math.floor(inner_w * 0.14) or math.floor(inner_w * 0.22)
            local col_date_w = wide and math.floor(inner_w * 0.24) or 0
            local col_owner_w = wide and math.floor(inner_w * 0.12) or 0
            local col_name_w = inner_w - col_owner_w - col_date_w - col_size_w - col_menu_w

            local arrow = State.sort_asc and " ↑" or " ↓"
            local hdr_h = math.max(finger, math.floor(Size.item.height_default * 0.85))
            local header_row = HorizontalGroup:new{
                TapBox:new{
                    box_w = col_name_w, box_h = hdr_h, bg = bg_canvas, pad_h = 4,
                    child = TextWidget:new{
                        text = _("Name") .. (State.sort_by == "name" and arrow or ""),
                        face = face_sm, bold = true, fgcolor = fg_muted, max_width = col_name_w - 8,
                    },
                    on_tap = function()
                        if State.sort_by == "name" then State.sort_asc = not State.sort_asc
                        else State.sort_by = "name"; State.sort_asc = true end
                        if State.win then State.win:refresh() end
                    end,
                },
            }
            if col_owner_w > 0 then
                header_row[#header_row + 1] = TapBox:new{
                    box_w = col_owner_w, box_h = hdr_h, bg = bg_canvas, pad_h = 4,
                    child = TextWidget:new{ text = _("Owner"), face = face_sm, bold = true, fgcolor = fg_muted },
                }
            end
            if col_date_w > 0 then
                header_row[#header_row + 1] = TapBox:new{
                    box_w = col_date_w, box_h = hdr_h, bg = bg_canvas, pad_h = 4,
                    child = TextWidget:new{
                        text = _("Date modified") .. (State.sort_by == "mtime" and arrow or ""),
                        face = face_sm, bold = true, fgcolor = fg_muted, max_width = col_date_w - 8,
                    },
                    on_tap = function()
                        if State.sort_by == "mtime" then State.sort_asc = not State.sort_asc
                        else State.sort_by = "mtime"; State.sort_asc = false end
                        if State.win then State.win:refresh() end
                    end,
                }
            end
            header_row[#header_row + 1] = TapBox:new{
                box_w = col_size_w + col_menu_w, box_h = hdr_h, bg = bg_canvas, pad_h = 4,
                child = TextWidget:new{
                    text = _("File size") .. (State.sort_by == "size" and arrow or " · ≡"),
                    face = face_sm, bold = true, fgcolor = fg_muted, max_width = col_size_w + col_menu_w - 8,
                },
                on_tap = function()
                    if State.sort_by == "size" then State.sort_asc = not State.sort_asc
                    else State.sort_by = "size"; State.sort_asc = false end
                    if State.win then State.win:refresh() end
                end,
            }

            -- ROWS 5+: Paginated File Rows (zero scroll lag, exact fit inside `height`)
            local row_h = math.max(finger, Size.item.height_default)
            local chrome_h = search_h + row_h + chip_rows:getSize().h + hdr_h + pad * 6 + row_h
            local avail_h = math.max(row_h * 3, height - chrome_h)
            local per_page = math.max(3, math.floor(avail_h / (row_h + 2)))
            if State.view_mode == "grid" then per_page = per_page * 2 end
            local total_pages = math.max(1, math.ceil(#visible / per_page))
            if State.page > total_pages then State.page = total_pages end
            local start_i = (State.page - 1) * per_page + 1
            local end_i = math.min(#visible, start_i + per_page - 1)

            local list_group = VerticalGroup:new{ align = "left" }
            list_group[#list_group + 1] = LineWidget:new{
                dimen = Geom:new{ w = inner_w, h = 1 },
                background = hairline,
            }

            if #visible == 0 then
                list_group[#list_group + 1] = VerticalSpan:new{ width = pad }
                list_group[#list_group + 1] = TextWidget:new{
                    text = _("No matching items in this Q / Drive folder."),
                    face = face_md,
                    fgcolor = fg_muted,
                    max_width = inner_w,
                }
            elseif State.view_mode == "grid" then
                local cols = wide and 3 or 2
                local cell_w = math.floor((inner_w - (cols - 1) * 8) / cols)
                local idx = start_i
                while idx <= end_i do
                    local rline = HorizontalGroup:new{}
                    for c = 1, cols do
                        local entry = visible[idx]
                        if entry then
                            if c > 1 then rline[#rline + 1] = HorizontalSpan:new{ width = 8 } end
                            rline[#rline + 1] = TapBox:new{
                                box_w = cell_w,
                                box_h = row_h + 10,
                                bg = bg_chip,
                                border = 1,
                                border_color = hairline,
                                radius = 10,
                                pad_h = 8,
                                child = TextWidget:new{
                                    text = string.format("[%s] %s", entry.badge, entry.name),
                                    face = face_sm,
                                    fgcolor = fg_primary,
                                    max_width = cell_w - 18,
                                },
                                on_tap = function() self:openEntry(entry) end,
                                on_hold = function() self:showEntryMenu(entry) end,
                            }
                        end
                        idx = idx + 1
                    end
                    list_group[#list_group + 1] = VerticalSpan:new{ width = 6 }
                    list_group[#list_group + 1] = rline
                end
            else
                for i = start_i, end_i do
                    local entry = visible[i]
                    local src_dot = (entry.source == "gdrive") and " ☁" or ((entry.source == "synced") and " ✓" or "")
                    local item_row = HorizontalGroup:new{
                        TapBox:new{
                            box_w = col_name_w, box_h = row_h, bg = bg_canvas, pad_h = 4,
                            child = TextWidget:new{
                                text = string.format("[%s]  %s%s", entry.badge, entry.name, src_dot),
                                face = face_md,
                                bold = entry.is_dir,
                                fgcolor = fg_primary,
                                max_width = col_name_w - 10,
                            },
                            on_tap = function() self:openEntry(entry) end,
                            on_hold = function() self:showEntryMenu(entry) end,
                        },
                    }
                    if col_owner_w > 0 then
                        item_row[#item_row + 1] = TapBox:new{
                            box_w = col_owner_w, box_h = row_h, bg = bg_canvas, pad_h = 4,
                            child = TextWidget:new{
                                text = "● " .. (entry.owner or "me"),
                                face = face_sm, fgcolor = fg_muted, max_width = col_owner_w - 8,
                            },
                            on_tap = function() self:openEntry(entry) end,
                        }
                    end
                    if col_date_w > 0 then
                        item_row[#item_row + 1] = TapBox:new{
                            box_w = col_date_w, box_h = row_h, bg = bg_canvas, pad_h = 4,
                            child = TextWidget:new{
                                text = GDriveUI.formatDate(entry.mtime, entry.owner),
                                face = face_sm, fgcolor = fg_muted, max_width = col_date_w - 8,
                            },
                            on_tap = function() self:openEntry(entry) end,
                        }
                    end
                    item_row[#item_row + 1] = TapBox:new{
                        box_w = col_size_w, box_h = row_h, bg = bg_canvas, pad_h = 4,
                        child = TextWidget:new{
                            text = GDriveUI.formatSize(entry.size, entry.is_dir),
                            face = face_sm, fgcolor = fg_muted, max_width = col_size_w - 8,
                        },
                        on_tap = function() self:openEntry(entry) end,
                    }
                    item_row[#item_row + 1] = TapBox:new{
                        box_w = col_menu_w, box_h = row_h, bg = bg_canvas, pad_h = 2,
                        child = TextWidget:new{ text = "⋮", face = face_md, bold = true, fgcolor = fg_primary },
                        on_tap = function() self:showEntryMenu(entry) end,
                    }
                    list_group[#list_group + 1] = item_row
                    list_group[#list_group + 1] = LineWidget:new{
                        dimen = Geom:new{ w = inner_w, h = 1 },
                        background = hairline,
                    }
                end
            end

            -- Footer pagination + Up folder bar
            local footer = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {{
                    {
                        text = _("↑ Up"),
                        enabled = (GDriveUI.normalizeSubpath(State.subpath) ~= ""),
                        callback = function()
                            local norm = GDriveUI.normalizeSubpath(State.subpath)
                            State.subpath = norm:match("^(.*)/[^/]+$") or ""
                            State.page = 1
                            if State.win then State.win:refresh() end
                        end,
                    },
                    {
                        text = "◀",
                        enabled = State.page > 1,
                        callback = function()
                            State.page = math.max(1, State.page - 1)
                            if State.win then State.win:refresh() end
                        end,
                    },
                    {
                        text = string.format("%d / %d (%d)", State.page, total_pages, #visible),
                        enabled = false,
                        callback = function() end,
                    },
                    {
                        text = "▶",
                        enabled = State.page < total_pages,
                        callback = function()
                            State.page = math.min(total_pages, State.page + 1)
                            if State.win then State.win:refresh() end
                        end,
                    },
                }},
            }

            return FrameContainer:new{
                width = width,
                height = height,
                padding = pad,
                margin = 0,
                bordersize = 0,
                background = bg_canvas,
                VerticalGroup:new{
                    align = "left",
                    row1,
                    VerticalSpan:new{ width = math.floor(pad * 0.6) },
                    row2,
                    VerticalSpan:new{ width = math.floor(pad * 0.6) },
                    chip_rows,
                    VerticalSpan:new{ width = math.floor(pad * 0.5) },
                    header_row,
                    list_group,
                    VerticalSpan:new{ width = math.floor(pad * 0.5) },
                    footer,
                },
            }
        end,
    }
end

return Plugin
