-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Overview home screen: a wallpaper, pinned apps (none by default), and one search field.

Built only from KOReader's own widgets and fonts (Noto Sans, the "cfont" face), so it
looks like the rest of the shell and any restyle of KOReader restyles it too.
Long-press is switched off everywhere on this screen.
--]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputText = require("ui/widget/inputtext")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local Screen = Device.screen

local ok_mat, Material = pcall(require, "apps/kos/material")
if not ok_mat then Material = nil end
local ok_if, InfiniFrame = pcall(require, "apps/kos/infiniframe")
if not ok_if then InfiniFrame = nil end
local ok_vl, VoiceLyrics = pcall(require, "apps/kos/voicelyrics")
if not ok_vl then VoiceLyrics = nil end
local ok_ow, OledWear = pcall(require, "apps/kos/oledwear")
if not ok_ow then OledWear = nil end
local ok_tc, TouchCache = pcall(require, "apps/kos/touchcache")
if not ok_tc then TouchCache = nil end

-- Off-screen cached Institutional Gray backdrop: rendered ONCE per (w, h, dark, tint, gradient)
-- and blitted in a single C call (<0.4 ms) instead of 64 Lua gradient fills every repaint!
local BackdropCache = { key = nil, bb = nil }

local function getCachedBackdrop(w, h, kit, use_gradient, nm)
    if not (Material and kit and w > 0 and h > 0) then return nil end
    local key = string.format("%dx%d:%s:%s:%s:%s", w, h, tostring(kit.dark), tostring(kit.tint), tostring(use_gradient), tostring(nm))
    if BackdropCache.key == key and BackdropCache.bb then
        return BackdropCache.bb
    end
    if BackdropCache.bb then
        pcall(BackdropCache.bb.free, BackdropCache.bb)
        BackdropCache.bb = nil
    end
    local ok_bb, cached = pcall(Blitbuffer.new, w, h, Blitbuffer.TYPE_BBRGB32)
    if not ok_bb or not cached then return nil end
    if use_gradient then
        Material.paintGradientV(cached, 0, 0, w, h, kit.bg_top, kit.bg_bot, 64, nm)
    else
        cached:paintRectRGB32(0, 0, w, h, Material.toColor(kit.bg, nm))
    end
    BackdropCache.key = key
    BackdropCache.bb = cached
    return cached
end

local function getMaterialKit(theme)
    if not Material then return nil end
    if theme and theme.style == "classic" then return nil end
    local dark = (Screen.night_mode == true) or (theme and theme.invert == true)
    local kit = Material.surfaceKit{
        dark = dark,
        contrastMode = (theme and theme.contrastMode) or "balanced",
        grayTint = (theme and theme.grayTint) or "cool",
        elevation = (theme and theme.elevation) or 2,
    }
    -- Enforce non-black Ambient Home vs pure-black Lock Screen rule (OledWear)
    if OledWear and kit and kit.dark then
        local t_top, t_bot = OledWear.backdropTone(OledWear.state, os.time())
        if OledWear.state.mode == "black_lock" then
            kit.bg = { 0, 0, 0 }
            kit.bg_top = { 0, 0, 0 }
            kit.bg_bot = { 0, 0, 0 }
        else
            local tint = (theme and theme.grayTint) or "cool"
            kit.bg_top = Material.tone(math.max(6, t_top), tint)
            kit.bg_bot = Material.tone(math.max(8, t_bot), tint)
            kit.bg = Material.tone(math.max(7, (t_top + t_bot) * 0.5), tint)
        end
    end
    return kit
end

--- Lightweight 2D futuristic Material Institutional Gray gradient backdrop (zero timers).
local MaterialBackdrop = Widget:extend{
    w = 0,
    h = 0,
    kit = nil,
    use_gradient = true,
}

function MaterialBackdrop:getSize()
    return Geom:new{ w = self.w, h = self.h }
end

function MaterialBackdrop:paintTo(bb, x, y)
    if not (Material and self.kit) then
        bb:paintRect(x, y, self.w, self.h, Blitbuffer.COLOR_WHITE)
        return
    end
    local nm = Screen.night_mode == true
    local cached = getCachedBackdrop(self.w, self.h, self.kit, self.use_gradient, nm)
    if cached then
        bb:blitFrom(cached, x, y, 0, 0, self.w, self.h)
        return
    end
    if self.use_gradient then
        Material.paintGradientV(bb, x, y, self.w, self.h, self.kit.bg_top, self.kit.bg_bot, 64, nm)
    else
        bb:paintRectRGB32(x, y, self.w, self.h, Material.toColor(self.kit.bg, nm))
    end
end

--- Lightweight 2D Material elevated rounded surface (shadow + fill + hairline border + specular rim).
local MaterialSurface = Widget:extend{
    w = 0,
    h = 0,
    radius = 0,
    border_width = 1,
    kit = nil,
}

function MaterialSurface:getSize()
    return Geom:new{ w = self.w, h = self.h }
end

function MaterialSurface:paintTo(bb, x, y)
    if not (Material and self.kit) then return end
    Material.paintSurface(bb, x, y, self.w, self.h, self.kit, {
        night_mode = Screen.night_mode == true,
        radius = self.radius,
        border_width = self.border_width,
    })
end

--- One tappable line in the results list.
local Row = InputContainer:extend{
    width = nil,
    title = nil, -- small grey line: app · chat · time
    body = "",
    bold = false,
    callback = nil,
    kit = nil,
}

function Row:init()
    local pad_h = math.min(Size.padding.large, math.max(4, math.floor(self.width * 0.08)))
    local inner_w = math.max(20, self.width - 2 * pad_h)
    local nm = Screen.night_mode == true
    local title_fg = (Material and self.kit) and Material.toColor(self.kit.muted, nm) or Blitbuffer.COLOR_DARK_GRAY
    local body_fg = (Material and self.kit) and Material.toColor(self.kit.fg, nm) or Blitbuffer.COLOR_BLACK
    local row_bg = (Material and self.kit) and Material.toColor(self.kit.surface, nm) or Blitbuffer.COLOR_WHITE
    local group = VerticalGroup:new{ align = "left" }
    if self.title then
        table.insert(group, TextWidget:new{
            text = self.title,
            face = Font:getFace("x_smallinfofont"),
            fgcolor = title_fg,
            max_width = inner_w,
        })
    end
    table.insert(group, TextBoxWidget:new{
        text = self.body,
        face = Font:getFace(self.bold and "smallinfofontbold" or "smallinfofont"),
        fgcolor = body_fg,
        bgcolor = row_bg,
        width = inner_w,
    })
    self[1] = FrameContainer:new{
        bordersize = 0,
        padding = pad_h,
        padding_top = Size.padding.default,
        padding_bottom = Size.padding.default,
        width = self.width,
        background = row_bg,
        group,
    }
    self.dimen = Geom:new{ w = self.width, h = self[1]:getSize().h }
    self.ges_events = {
        TapRow = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
    }
end

function Row:onTapRow()
    if self.callback then self.callback() end
    return true
end

local OverviewScreen = InputContainer:extend{
    name = "overview_screen",
    covers_fullscreen = true,
    is_always_active = true, -- receive row & background taps while VirtualKeyboard is on top of _window_stack
    plugin = nil,
    results = nil, -- array of row specs { title, body, bold, callback }
}

local function dpPx(n)
    local ok, Scaling = pcall(require, "apps/kos/scaling")
    if ok and Scaling.dpToPx then return Scaling.dpToPx(n, Screen) end
    return Quantum.scale(n)
end

function OverviewScreen:_searchChrome(w)
    local ok_t, Theme = pcall(require, "apps/kos/theme")
    local theme = ok_t and Theme.default() or {}
    -- Harmonic mutual pixel-aligned spacing (tight, rhythmically coupled gaps!)
    local sp = InfiniFrame and InfiniFrame.mutualSpacing(dpPx(4)) or {
        unit = dpPx(4), tight = dpPx(4), gutter = dpPx(8), card_pad = dpPx(12), pill_pad = dpPx(6),
    }
    local margin = math.min(sp.gutter, math.max(4, math.floor(w * 0.03)))
    local avail_w = math.max(80, w - 2 * margin)
    local bar_w = math.min(avail_w, dpPx(420))
    local bw = math.max(1, dpPx(math.min(theme.lineWidth or 1, 2)))
    local pad_x = sp.card_pad
    local pad_y = math.max(4, math.floor(sp.pill_pad * 0.75))
    local gap = sp.gutter
    local icon_px = math.max(12, dpPx(18))
    if 2 * (bw + pad_x) + icon_px + gap + 40 > bar_w then
        pad_x = math.max(4, math.floor((bar_w - 2 * bw - icon_px - gap - 40) / 2))
    end
    local input_w = math.max(40, bar_w - 2 * bw - 2 * pad_x - icon_px - gap)
    return {
        theme = theme,
        spacing = sp,
        margin = margin,
        tight_gap = sp.tight,
        card_pad_or_margin = sp.card_pad,
        avail_w = avail_w,
        bar_w = bar_w,
        bar_x = math.floor((w - bar_w) / 2),
        bw = bw,
        pad_x = pad_x,
        pad_y = pad_y,
        gap = gap,
        icon_px = icon_px,
        input_w = input_w,
        font_size = math.min(theme.fontSize or 16, 17),
    }
end

function OverviewScreen:_buildInput(text, chrome)
    local input = InputText:new{
        text = text or "",
        hint = _("Search"),
        width = chrome.input_w,
        bordersize = 0,
        margin = 0,
        padding = 0,
        face = Font:getFace("cfont", chrome.font_size),
        scroll = false,
        focused = true,
        parent = self,
        edit_callback = function() self:scheduleSearch() end,
        enter_callback = function() self:openFirstResult() end,
    }
    -- no long-press menu (clipboard, selection) on the field either
    input.onHoldTextBox = function() return true end
    input.onHoldReleaseTextBox = function() return true end
    return input
end

function OverviewScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    local everywhere = function() return self.dimen end
    self.ges_events = {
        TapBackground = { GestureRange:new{ ges = "tap", range = everywhere } },
        -- long-press is not enabled on the home screen: swallow it
        HoldAnywhere = { GestureRange:new{ ges = "hold", range = everywhere } },
        HoldReleaseAnywhere = { GestureRange:new{ ges = "hold_release", range = everywhere } },
    }
    if Device:hasKeys() then
        self.key_events = { ClearOrStay = { { Device.input.group.Back } } }
    end

    local chrome = self:_searchChrome(self.dimen.w)
    self._input_dp_ref = dpPx(100)
    self.input = self:_buildInput("", chrome)

    self:layout()
end

function OverviewScreen:onScreenResize()
    local new_w, new_h = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = new_w, h = new_h }
    if self.input then
        local chrome = self:_searchChrome(new_w)
        local dp_ref = dpPx(100)
        if chrome.input_w ~= self.input.width or dp_ref ~= self._input_dp_ref then
            local kb_vis = self.input:isKeyboardVisible()
            local cur_text = self.input:getText()
            if kb_vis then self.input:onCloseKeyboard() end
            self.input:onCloseWidget()
            self._input_dp_ref = dp_ref
            self.input = self:_buildInput(cur_text, chrome)
            if kb_vis then self.input:onShowKeyboard() end
        end
    end
    self:layout()
    UIManager:setDirty(self, "full")
    return false
end

function OverviewScreen:onSetDimensions()
    return self:onScreenResize()
end

function OverviewScreen:wallpaper(w, h, kit, theme)
    local path = G_reader_settings:readSetting("overview_wallpaper")
    if path and lfs.attributes(path, "mode") == "file" then
        local ok, img = pcall(ImageWidget.new, ImageWidget, {
            file = path, width = w, height = h, scale_factor = 0, file_do_cache = false,
        })
        if ok and img then
            return FrameContainer:new{
                bordersize = 0, padding = 0, background = Blitbuffer.COLOR_WHITE,
                CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, img },
            }
        end
    end
    if Material and kit then
        return MaterialBackdrop:new{
            w = w,
            h = h,
            kit = kit,
            use_gradient = (not theme) or (theme.gradient ~= false),
        }
    end
    return FrameContainer:new{
        bordersize = 0, padding = 0, background = Blitbuffer.COLOR_WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, TextWidget:new{ text = "", face = Font:getFace("cfont") } },
    }
end

function OverviewScreen:pinnedWidgets(w, h)
    local list = {}
    for _i, pin in ipairs(self.plugin.layout.pinned or {}) do
        local app = self.plugin:findKoreaderApp(pin.action)
        if app then
            local widget = Row:new{
                width = math.floor(w * (pin.width or 0.4)),
                body = app.label,
                callback = function() self.plugin:runKoreaderApp(app) end,
            }
            widget.overlap_offset = { math.floor(w * pin.x), math.floor(h * pin.y) }
            table.insert(list, widget)
        end
    end
    return list
end

function OverviewScreen:layout()
    local w, h = self.dimen.w, self.dimen.h
    -- When Dock has already shrunk Screen.viewport to the strip above the keyboard,
    -- self.dimen.h is ALREADY above the keyboard — do not subtract keyboard_h a second time.
    local docked_vp = Screen.full_bb
        and Screen.viewport
        and Screen:getRotationMode() == 0
        and Screen.viewport.y == 0
        and Screen.viewport.h < Screen.full_bb:getHeight()
    local keyboard_h = (not docked_vp and self.input:isKeyboardVisible()) and self.input:getKeyboardDimen().h or 0
    local chrome = self:_searchChrome(w)
    local margin = chrome.margin
    local kit = getMaterialKit(chrome.theme)
    local nm = Screen.night_mode == true
    local surf_bg = (Material and kit) and Material.toColor(kit.surface, nm) or Blitbuffer.COLOR_WHITE
    local surf_border = (Material and kit) and Material.toColor(kit.border, nm) or Blitbuffer.Color8(0x88)
    local divider_col = (Material and kit) and Material.toColor(kit.border, nm) or Blitbuffer.COLOR_LIGHT_GRAY

    local use_mat = (Material ~= nil and kit ~= nil)
    -- Sync InputText and its inner TextBoxWidget colors to the Institutional Gray surface
    if self.input and use_mat then
        local fg_col = Material.toColor(kit.fg, nm)
        self.input.bgcolor = surf_bg
        self.input.fgcolor = fg_col
        if self.input.text_widget then
            self.input.text_widget.bgcolor = surf_bg
            self.input.text_widget.fgcolor = fg_col
        end
    end

    local row = HorizontalGroup:new{
        align = "center",
        IconWidget:new{ icon = "appbar.search", width = chrome.icon_px, height = chrome.icon_px, alpha = true },
        HorizontalSpan:new{ width = chrome.gap },
        self.input,
    }
    local row_h = math.max(chrome.icon_px, self.input:getSize().h)
    local ok_s, Scaling = pcall(require, "apps/kos/scaling")
    local max_bar_h = math.max(1, h - keyboard_h - 2 * margin)
    local pill_m
    if ok_s and Scaling.measureSearchBar then
        pill_m = Scaling.measureSearchBar(chrome.avail_w, max_bar_h, row_h, {
            max_w = chrome.bar_w,
            min_h = dpPx(42),
            border = chrome.bw,
            pad_x = chrome.pad_x,
            pad_y = chrome.pad_y,
            radius = dpPx(math.max(chrome.theme.cornerRadius or 6, 18)),
        })
    else
        local bar_h = math.min(max_bar_h, math.max(dpPx(42), row_h + 2 * chrome.pad_y + 2 * chrome.bw))
        pill_m = {
            bar_w = chrome.bar_w,
            bar_h = bar_h,
            inner_w = math.max(1, chrome.bar_w - 2 * chrome.bw - 2 * chrome.pad_x),
            inner_h = math.max(1, bar_h - 2 * chrome.bw - 2 * chrome.pad_y),
            pad_x = chrome.pad_x,
            pad_y = chrome.pad_y,
            border = chrome.bw,
            radius = math.max(0, math.min(dpPx(18), math.floor(bar_h / 2) - chrome.bw)),
        }
    end

    local field_x = math.max(margin, math.floor((w - pill_m.bar_w) / 2))
    local field_y = math.max(margin, h - keyboard_h - pill_m.bar_h - margin)

    local search_bar = FrameContainer:new{
        width = pill_m.bar_w,
        height = pill_m.bar_h,
        padding_left = pill_m.pad_x,
        padding_right = pill_m.pad_x,
        padding_top = pill_m.pad_y,
        padding_bottom = pill_m.pad_y,
        margin = 0,
        bordersize = use_mat and 0 or pill_m.border,
        radius = use_mat and 0 or pill_m.radius,
        color = surf_border,
        background = use_mat and nil or surf_bg,
        overlap_offset = { field_x, field_y },
        LeftContainer:new{
            dimen = Geom:new{ w = pill_m.inner_w, h = pill_m.inner_h },
            row,
        },
    }

    local layers = OverlapGroup:new{
        dimen = Geom:new{ w = w, h = h },
        self:wallpaper(w, h, kit, chrome.theme),
    }

    -- Lock Screen mode: pure blackness (#000000) OR touch-locked rotating status constellation
    local lock_mode = OledWear and OledWear.state and OledWear.state.mode or "unlocked"
    if lock_mode == "black_lock" then
        self[1] = FrameContainer:new{
            bordersize = 0, padding = 0, margin = 0,
            width = w, height = h,
            background = Screen.night_mode and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
            CenterContainer:new{
                dimen = Geom:new{ w = w, h = h },
                TextWidget:new{ text = "", face = Font:getFace("cfont") },
            },
        }
        UIManager:setDirty(self, "ui")
        return
    end

    -- Equal-pixel-wear orbiting contextual constellation (active on Home & Ambient Lock; hides while typing results)
    if OledWear and not (self.results and #self.results > 0) then
        OledWear.allocateLeastWornZone(OledWear.state.tracker, 1.0)
        local batt = Device:hasBattery() and Device:getPowerDevice() and Device:getPowerDevice():getCapacity() or nil
        local status_line = OledWear.contextLine{
            time_str = os.date("%H:%M"),
            nodes = G_reader_settings:readSetting("q_node_count") or 3,
            ai_env = G_reader_settings:readSetting("colab_ai_url") and "Colab/Cluster" or "Local/Ready",
            battery = batt,
            locked = (lock_mode == "ambient_lock"),
        }
        local muted_col = (Material and kit) and Material.toColor(kit.muted, nm) or Blitbuffer.COLOR_DARK_GRAY
        local status_w = TextWidget:new{
            text = status_line,
            face = Font:getFace("xx_smallinfofont"),
            fgcolor = muted_col,
            max_width = math.max(80, w - 2 * margin),
        }
        local sw, sh = status_w:getSize().w, status_w:getSize().h
        local safe_h = math.max(sh + 8, math.floor((field_y - margin * 2) * 0.42))
        local orb = OledWear.orbitPosition(os.time(), math.max(sw + 8, w - 2 * margin), safe_h, sw, sh, 45)
        status_w.overlap_offset = { margin + orb.x, margin + orb.y }
        table.insert(layers, status_w)
    end

    if lock_mode == "ambient_lock" then
        self[1] = layers
        UIManager:setDirty(self, "ui")
        return
    end

    for _i, pin in ipairs(self:pinnedWidgets(w, h)) do
        table.insert(layers, pin)
    end

    self.scroller = nil
    if self.results and #self.results > 0 then
        local panel_bw = pill_m.border
        local list_w = math.max(40, pill_m.bar_w - 2 * panel_bw)
        local group = VerticalGroup:new{ align = "left" }
        local row_w = math.max(40, list_w - ScrollableContainer:getScrollbarWidth())
        for i, spec in ipairs(self.results) do
            if i > 1 then
                table.insert(group, LineWidget:new{
                    background = divider_col,
                    dimen = Geom:new{ w = row_w, h = Size.line.thin },
                })
            end
            table.insert(group, Row:new{
                width = row_w, title = spec.title, body = spec.body, bold = spec.bold, callback = spec.callback, kit = kit,
            })
        end
        local available_h = math.max(1, field_y - 2 * margin - 2 * panel_bw)
        local list_h = math.min(group:getSize().h, available_h)
        self.scroller = ScrollableContainer:new{
            dimen = Geom:new{ w = list_w, h = list_h },
            show_parent = self,
            ignore_events = { "hold", "hold_pan", "hold_release" },
            group,
        }
        local panel_pad = use_mat and (chrome.tight_gap or dpPx(4)) or 0
        local panel_h = list_h + 2 * panel_bw + 2 * panel_pad
        local panel_gap = chrome.tight_gap or dpPx(4)
        local panel_y = math.max(margin, field_y - panel_gap - panel_h)
        local panel_r = math.min(pill_m.radius, dpPx(12))
        if use_mat then
            local p_surf = MaterialSurface:new{
                w = pill_m.bar_w, h = panel_h, radius = panel_r, border_width = panel_bw, kit = kit,
            }
            p_surf.overlap_offset = { field_x, panel_y }
            table.insert(layers, p_surf)
        end
        local panel = FrameContainer:new{
            bordersize = use_mat and 0 or panel_bw,
            radius = use_mat and 0 or panel_r,
            color = surf_border,
            padding = use_mat and panel_bw or 0,
            padding_top = use_mat and (panel_bw + panel_pad) or 0,
            padding_bottom = use_mat and (panel_bw + panel_pad) or 0,
            background = use_mat and nil or surf_bg,
            self.scroller,
        }
        panel.overlap_offset = { field_x, panel_y }
        table.insert(layers, panel)
    end

    -- Spotify-lyrics-style live transcription backdrop (strictly above Search pill; yields to search results)
    if VoiceLyrics and not (self.results and #self.results > 0) then
        local vl_lines = VoiceLyrics.visibleLines(VoiceLyrics.state, 3)
        local is_listening = VoiceLyrics.state and VoiceLyrics.state.listening
        if #vl_lines > 0 or is_listening then
            local lyrics_w = math.max(120, math.min(w - 2 * chrome.card_pad_or_margin, pill_m.bar_w))
            local lyrics_group = VerticalGroup:new{ align = "left" }
            local base_bg = (Material and kit) and kit.bg or { 16, 19, 24 }
            local base_fg = (Material and kit) and kit.fg or { 235, 238, 242 }
            local muted_rgb = (Material and kit) and kit.muted or { 140, 148, 160 }
            local bg_col = (Material and kit) and Material.toColor(base_bg, nm) or Blitbuffer.COLOR_WHITE

            for _i, item in ipairs(vl_lines) do
                local is_active = (item.role == "active")
                local rgb_col = (InfiniFrame and Material)
                    and InfiniFrame.blendRgb(base_fg, base_bg, item.weight)
                    or (is_active and base_fg or muted_rgb)
                local fg_col = Material and Material.toColor(rgb_col, nm)
                    or (is_active and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_DARK_GRAY)
                local face_name = is_active and "cfont" or "smallinfofont"
                local face_size = is_active and 24 or 17
                table.insert(lyrics_group, TextBoxWidget:new{
                    text = item.text,
                    face = Font:getFace(face_name, face_size),
                    bold = is_active,
                    fgcolor = fg_col,
                    bgcolor = bg_col,
                    width = lyrics_w,
                })
                table.insert(lyrics_group, VerticalSpan:new{ width = chrome.tight_gap or dpPx(6) })
            end

            local cue_text = is_listening
                and _("● Listening — say \"type …\" to type or \"paste\" to paste")
                or _("Tap the voice pills below to dictate · say \"type …\" or \"paste\"")
            table.insert(lyrics_group, TextWidget:new{
                text = cue_text,
                face = Font:getFace("x_smallinfofont"),
                fgcolor = Material and Material.toColor(muted_rgb, nm) or Blitbuffer.COLOR_DARK_GRAY,
                max_width = lyrics_w,
            })

            local lg_size = lyrics_group:getSize()
            local avail_top = math.max(margin, field_y - margin)
            if lg_size.h < avail_top then
                local ly = math.max(margin, math.floor((avail_top - lg_size.h) * 0.58))
                local lx = math.floor((w - lyrics_w) / 2)
                lyrics_group.overlap_offset = { lx, ly }
                table.insert(layers, lyrics_group)
            end
        end
    end

    if use_mat then
        local sb_surf = MaterialSurface:new{
            w = pill_m.bar_w, h = pill_m.bar_h, radius = pill_m.radius, border_width = pill_m.border, kit = kit,
        }
        sb_surf.overlap_offset = { field_x, field_y }
        table.insert(layers, sb_surf)
    end
    table.insert(layers, search_bar)
    -- Pre-register the Search touch zone in TouchCache for 0-ms immediate optimistic touch response
    if TouchCache then
        TouchCache.registerZone(
            TouchCache.global,
            "overview_search_bar",
            { x = field_x, y = field_y, w = pill_m.bar_w, h = pill_m.bar_h },
            function(r)
                return { kind = "search_focus_ready", x = r.x, y = r.y, w = r.w, h = r.h }
            end
        )
    end
    self[1] = layers
    UIManager:setDirty(self, "ui")
end

function OverviewScreen:scheduleSearch()
    if self._search_pending then return end
    self._search_pending = true
    UIManager:scheduleIn(0.045, function()
        self._search_pending = false
        self.results = self.plugin:search(self.input:getText())
        self:layout()
    end)
end

function OverviewScreen:openFirstResult()
    local first = self.results and self.results[1]
    if first and first.callback then first.callback() end
end

function OverviewScreen:clear()
    self.input:setText("")
    self.results = nil
    self:layout()
end

-- InputText calls this when the field is tapped (instead of opening the keyboard itself)
function OverviewScreen:onSwitchFocus()
    if OledWear and OledWear.state and OledWear.state.mode ~= "unlocked" then
        return true
    end
    if TouchCache then
        TouchCache.global:commitTouch("overview_search_bar")
    end
    self.input:onShowKeyboard()
    self:layout()
end

-- VirtualKeyboard calls this when its own close key hides it
function OverviewScreen:onKeyboardClosed()
    self:layout()
end

function OverviewScreen:onTapBackground(_arg, ges)
    if OledWear and OledWear.state and OledWear.state.mode ~= "unlocked" then
        local now = os.time()
        local in_unlock_corner = (not ges or not ges.pos)
            or (ges.pos.x >= self.dimen.w * 0.55 and ges.pos.y <= self.dimen.h * 0.30)
        if in_unlock_corner and (now - (OledWear.state.last_tap_ts or 0)) <= 2 then
            OledWear.state.mode = "unlocked"
            OledWear.state.last_tap_ts = 0
            self:layout()
        else
            OledWear.state.last_tap_ts = now
        end
        return true
    end
    if self.input:isKeyboardVisible() then
        self.input:onCloseKeyboard()
        self:layout()
    end
    return true
end

function OverviewScreen:onHoldAnywhere() return true end
function OverviewScreen:onHoldReleaseAnywhere() return true end

-- Back clears the search; if locked, unlocks back to Ambient Home; on an empty home screen it stays Home,
-- or goes back to the desktop when that is Home (Windows look)
function OverviewScreen:onClearOrStay()
    if OledWear and OledWear.state and OledWear.state.mode ~= "unlocked" then
        OledWear.state.mode = "unlocked"
        self:layout()
        return true
    end
    if self.input:getText() ~= "" or self.input:isKeyboardVisible() then
        self.input:onCloseKeyboard()
        self:clear()
    elseif G_reader_settings:nilOrTrue("kos_win_look") then
        self.plugin:hide()
        UIManager:broadcastEvent(require("ui/event"):new("ShowAppLauncher"))
    end
    return true
end

function OverviewScreen:onCloseWidget()
    self.input:onCloseKeyboard()
    self.plugin:onScreenClosed()
end

-- the screen has its own keyboard handling; make sure KOReader's focus logic leaves it alone
function OverviewScreen:onFocus() return true end

return OverviewScreen
