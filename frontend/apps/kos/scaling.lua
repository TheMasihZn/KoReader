-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
dp / sp scaling for UniOS, the way Android does it.

KOReader normally scales the interface by the size of the screen (its shorter
side compared to a 600 px e-reader). On a foldable that means everything
doubles in size when you unfold: the screen "stretches".

Here, as on Android:

* dp (interface size): sizes follow the screen's real density, read again
  whenever the display changes. Unfolding gives you more room, not bigger
  buttons. "Interface size" scales all of it (like Android's display size).
* sp (text size): interface text is additionally scaled by "Text size"
  (like Android's font size), independent of the layout.

The first time it runs, the dp scale is calibrated so the screen you're on
looks exactly as before. Book text is not affected (books have their own
font size).

Window size classes (Android's compact / medium / expanded, by width in dp)
let apps adapt instead of stretching: Scaling.windowClass(width_px).
]]

local has_logger, logger = pcall(require, "logger")
if not has_logger then logger = { info = function() end, warn = function() end } end

local Scaling = {
    installed = false,
    -- Reference compact-phone window in real Android dp: anything smaller is a pop-up/freeform
    -- window and scales proportionally like a desktop app window (min 42% so text stays legible).
    POPUP_REF_SHORT_DP = 320,
    POPUP_REF_HEIGHT_DP = 460,
    POPUP_MIN_SCALE = 0.42,
    -- The smallest interface size: one unit of the interface is at least so many of Android's real dp. At 0.5 a row of a menu is
    -- 3.2 mm high; below that nobody can read or touch the way back to a larger one.
    LEAST = 0.5,
}

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

--- The smallest percentage the user may choose, for the calibration of this device.
function Scaling.leastPercent()
    return math.min(100, 100 * Scaling.LEAST / (G_reader_settings and G_reader_settings:readSetting("kos_dp_calibration") or 1))
end
--- The interface size in percent. A smaller one than allowed, stored by whoever, counts as the smallest.
function Scaling.uiPercent()
    local stored = G_reader_settings and G_reader_settings:readSetting("kos_ui_scale")
    return stored and math.max(stored, Scaling.leastPercent()) or 100
end
function Scaling.textPercent() return G_reader_settings and G_reader_settings:readSetting("kos_text_scale") or 100 end
function Scaling.popupAutoscaleEnabled()
    return not G_reader_settings or G_reader_settings:nilOrTrue("kos_popup_autoscale")
end

--- Pure: proportional scale factor (0.42..1.0) when the app runs in a small Android pop-up /
-- freeform window. Uses BOTH:
--   1. Physical display ratio sqrt((win_w/disp_w) * (win_h/disp_h)) when the window is smaller
--      than the physical screen (e.g. an 815x979 pop-up on an 1812x2176 Fold 5 -> ~0.45),
--   2. Real Android dp threshold when display dimensions aren't available.
-- Fullscreen phone, Fold cover/unfolded stay at 1.0.
function Scaling.windowFitScale(win_w, win_h, dpi, enabled, disp_w, disp_h)
    if enabled == false then return 1.0 end
    if not win_w or not win_h or win_w <= 0 or win_h <= 0 then return 1.0 end
    local scale = 1.0
    if disp_w and disp_h and disp_w > 0 and disp_h > 0 then
        -- Match orientation so rotation doesn't skew the ratio
        local dw, dh = disp_w, disp_h
        if (win_w > win_h) ~= (dw > dh) then dw, dh = dh, dw end
        local rw = math.min(1.0, win_w / dw)
        local rh = math.min(1.0, win_h / dh)
        -- Only activate when genuinely shrunk below fullscreen (ignore status/nav bar insets ~8%)
        if rw < 0.92 or rh < 0.92 then
            scale = math.min(scale, math.sqrt(rw * rh))
        end
    end
    local density = (dpi and dpi > 0 and dpi or 160) / 160
    local short_dp = math.min(win_w, win_h) / density
    local h_dp = win_h / density
    local sw = short_dp < Scaling.POPUP_REF_SHORT_DP and (short_dp / Scaling.POPUP_REF_SHORT_DP) or 1.0
    local sh = h_dp < Scaling.POPUP_REF_HEIGHT_DP and (h_dp / Scaling.POPUP_REF_HEIGHT_DP) or 1.0
    scale = math.min(scale, sw, sh)
    return clamp(scale, Scaling.POPUP_MIN_SCALE, 1.0)
end

--- Pure: computes responsive virtual keyboard height, key padding and font size for any window size.
-- Keeps the keyboard capped at <= 36% of window height (desktop/pop-up proportion, leaving >= 64%
-- for content and input) and scales key padding and label font proportionally when keys shrink.
function Scaling.keyboardMetrics(win_w, win_h, rows, cols, ideal_height, key_padding, base_font_size)
    rows = math.max(1, rows or 4)
    cols = math.max(1, cols or 10)
    win_w = math.max(1, win_w or 600)
    win_h = math.max(1, win_h or 800)
    ideal_height = math.max(rows * 16, ideal_height or math.floor(win_h * 0.34))
    key_padding = math.max(0, key_padding or 4)
    base_font_size = math.max(8, base_font_size or 22)

    local max_h = math.floor(win_h * 0.36)
    local min_h = math.min(math.floor(win_h * 0.44), rows * 20)
    local cap_h = math.max(min_h, max_h)
    local height = math.min(ideal_height, cap_h)

    local h_ratio = height / ideal_height
    -- Also shrink font/padding if keys become narrow horizontally (e.g. narrow pop-up window)
    local cell_w = (win_w - (cols + 1) * key_padding) / cols
    local cell_h = (height - (rows + 1) * key_padding) / rows
    local pad = math.max(1, math.floor(key_padding * math.min(1.0, h_ratio) + 0.5))
    if key_padding == 0 then pad = 0 end

    -- Keep label comfortably inside the smaller of key width or key height
    local size_ratio = math.min(1.0, h_ratio)
    if cell_w < 44 then
        size_ratio = math.min(size_ratio, cell_w / 44)
    end
    if cell_h < 38 then
        size_ratio = math.min(size_ratio, cell_h / 38)
    end
    local font_size = math.max(9, math.floor(base_font_size * size_ratio + 0.5))
    return {
        width = win_w,
        height = height,
        key_padding = pad,
        font_size = font_size,
        scale = size_ratio,
    }
end

--- KOReader's own formula, for calibration (see ffi/framebuffer.lua fb:scaleBySize).
local function legacyScale(fb)
    local size_scale = math.min(fb:getWidth(), fb:getHeight()) / 600
    local dpi_scale = fb.dpi_override and (fb:getDPI() / 160) or size_scale
    return (size_scale + dpi_scale) / 2
end

--- Pixels per "KOReader unit" per dp at 100 %: chosen once so nothing changes
-- on the screen in use the first time; after that, density alone decides.
function Scaling.calibration(fb)
    local c = G_reader_settings:readSetting("kos_dp_calibration")
    if not c then
        c = clamp(legacyScale(fb) / (fb:getDPI() / 160), 0.35, 2.0)
        G_reader_settings:saveSetting("kos_dp_calibration", c)
        logger.info("Scaling: calibrated dp scale", c)
    end
    return c
end

--- Size of our Android window: the buffer plus what Android's bars and the camera take of the window
-- (apps/kos/androidbars.lua). Without that share, showing the bars would look like a smaller window
-- and shrink the whole interface.
function Scaling.windowSize(fb)
    local bb = fb.full_bb or fb
    local ok, Bars = pcall(require, "apps/kos/androidbars")
    local w, h = 0, 0
    if ok then w, h = Bars.taken() end
    return bb:getWidth() + w, bb:getHeight() + h
end

--- Pixels for one KOReader size unit (dp), all factors included.
-- Uses full window buffer dimensions (full_bb) when available so Dock's viewport shrink
-- does not create a scaling feedback loop while the keyboard is open.
function Scaling.factor(fb)
    local win_w, win_h = Scaling.windowSize(fb)
    local disp_w, disp_h
    if fb.device and fb.device.getDisplaySize then
        local ok, dw, dh = pcall(fb.device.getDisplaySize, fb.device)
        if ok then disp_w, disp_h = dw, dh end
    end
    local fit = Scaling.windowFitScale(win_w, win_h, fb:getDPI(), Scaling.popupAutoscaleEnabled(), disp_w, disp_h)
    return (fb:getDPI() / 160) * Scaling.calibration(fb) * (Scaling.uiPercent() / 100) * fit
end

--- Pixels per real Android dp (density * uiPercent * popup fit), WITHOUT legacy
-- kos_dp_calibration inflation. Use this for exact dp layouts (search bar, dialogs).
function Scaling.dpFactor(fb)
    local win_w, win_h = Scaling.windowSize(fb)
    local disp_w, disp_h
    if fb.device and fb.device.getDisplaySize then
        local ok, dw, dh = pcall(fb.device.getDisplaySize, fb.device)
        if ok then disp_w, disp_h = dw, dh end
    end
    local fit = Scaling.windowFitScale(win_w, win_h, fb:getDPI(), Scaling.popupAutoscaleEnabled(), disp_w, disp_h)
    return (fb:getDPI() / 160) * (Scaling.uiPercent() / 100) * fit
end

function Scaling.dpToPx(dp, fb)
    if not fb then
        local ok, Device = pcall(require, "device")
        fb = ok and Device and Device.screen or nil
    end
    if not fb then return math.ceil(dp) end
    return math.ceil(dp * Scaling.dpFactor(fb))
end

--- Pure: exact box-model measurement for a pill search bar inside (avail_w, avail_h).
-- Guarantees FrameContainer:getSize() == (bar_w, bar_h) <= (avail_w, avail_h),
-- inner_w + 2*pad_x + 2*border == bar_w, inner_h + 2*pad_y + 2*border == bar_h,
-- and 2*(radius + border) <= bar_h so rounded corners never distort or overflow.
function Scaling.measureSearchBar(avail_w, avail_h, content_h, opts)
    opts = opts or {}
    avail_w = math.max(1, math.floor(avail_w or 1))
    avail_h = math.max(1, math.floor(avail_h or 1))
    content_h = math.max(1, math.floor(content_h or 1))

    local border = math.max(0, math.floor(opts.border or 1))
    local pad_x = math.max(0, math.floor(opts.pad_x or 0))
    local pad_y = math.max(0, math.floor(opts.pad_y or 0))
    local max_w = opts.max_w and math.floor(opts.max_w) or avail_w
    local min_h = math.max(1, math.floor(opts.min_h or 1))

    local bar_w = math.max(1, math.min(avail_w, max_w))
    -- Shrink border/padding gracefully if container is narrower than chrome
    if 2 * border >= bar_w then border = math.max(0, math.floor((bar_w - 1) / 2)) end
    if 2 * (border + pad_x) >= bar_w then
        pad_x = math.max(0, math.floor((bar_w - 2 * border - 1) / 2))
    end
    local inner_w = math.max(1, bar_w - 2 * border - 2 * pad_x)

    -- Height is driven by measured content height + vertical padding + borders, clamped to avail_h
    local wanted_h = math.max(min_h, content_h + 2 * pad_y + 2 * border)
    local bar_h = math.min(avail_h, wanted_h)
    if 2 * border >= bar_h then border = math.max(0, math.floor((bar_h - 1) / 2)) end
    if content_h + 2 * pad_y + 2 * border > bar_h then
        pad_y = math.max(0, math.floor((bar_h - 2 * border - content_h) / 2))
    end
    local inner_h = math.max(1, bar_h - 2 * border - 2 * pad_y)
    -- Recalculate bar_h if inner_h + chrome changed by 1px due to rounding
    bar_h = inner_h + 2 * border + 2 * pad_y

    -- FrameContainer adds bordersize to radius when painting background; keep 2*(radius+border) <= bar_h
    local max_radius = math.max(0, math.floor(bar_h / 2) - border)
    local desired_radius = opts.radius ~= nil and math.floor(opts.radius) or max_radius
    local radius = clamp(desired_radius, 0, max_radius)

    return {
        bar_w = bar_w,
        bar_h = bar_h,
        inner_w = inner_w,
        inner_h = inner_h,
        pad_x = pad_x,
        pad_y = pad_y,
        border = border,
        radius = radius,
    }
end

--- Pure: exact dialog width, input text_width, and clamped text_height bounds so an
-- InputDialog never exceeds screen width or produces zero/negative text_height.
function Scaling.measureDialog(screen_w, screen_h, opts)
    opts = opts or {}
    screen_w = math.max(1, math.floor(screen_w or 1))
    screen_h = math.max(1, math.floor(screen_h or 1))
    local border = math.max(0, math.floor(opts.border or 0))
    local margin_pad = math.max(0, math.floor(opts.margin_pad or 0))
    local input_chrome_w = math.max(0, math.floor(opts.input_chrome_w or 0))
    local max_fit = math.max(120, screen_w - 2 * border - 2 * margin_pad)
    if screen_w < 120 + 2 * border then
        max_fit = math.max(40, screen_w - 2 * border)
    end
    local width
    if opts.fullscreen then
        width = math.max(40, screen_w - 2 * border)
    elseif opts.explicit_width then
        width = math.min(math.floor(opts.explicit_width), max_fit)
    else
        local fallback_w = math.floor(math.min(screen_w, screen_h) * 0.85)
        local cap_w = opts.max_dialog_w and math.floor(opts.max_dialog_w) or fallback_w
        width = math.min(fallback_w, cap_w, max_fit)
    end
    local max_text_w = math.max(40, width - input_chrome_w)
    local text_w = opts.condensed and max_text_w or math.min(math.floor(width * 0.9), max_text_w)
    return {
        width = width,
        text_width = text_w,
        outer_width = width + 2 * border,
    }
end

--- Android-like window size class from a width in pixels.
-- compact < 600dp ≤ medium < 840dp ≤ expanded
function Scaling.windowClass(width_px)
    local Screen = require("device").screen
    width_px = width_px or Screen:getWidth()
    -- Real Android dp (density only), like WindowSizeClass, not KOReader's units.
    local dp = width_px / (Screen:getDPI() / 160)
    if dp >= 840 then return "expanded", dp end
    if dp >= 600 then return "medium", dp end
    return "compact", dp
end

--- Replaces scaleBySize on the screen, and makes interface fonts follow sp.
function Scaling.install(Device)
    if Scaling.installed then return end
    local fb = Device.screen
    Scaling.calibration(fb) -- before replacing the formula it calibrates against
    Scaling.orig_scaleBySize = fb.scaleBySize
    fb.scaleBySize = function(self, px)
        return math.ceil(px * Scaling.factor(self))
    end

    -- sp: done in installFont. Device:init runs while the "device" module is still loading, and
    -- ui/font requires "device": requiring it here would fail, and LuaJIT then refuses ui/font for
    -- good ("loop or previous error loading module"), which stops KOReader at start.
    if package.loaded["ui/font"] then Scaling.installFont() end

    Scaling.installed = true
    -- ui/size may already have been computed with the old formula.
    if package.loaded["ui/size"] then
        local ok, DisplayProfiles = pcall(require, "apps/kos/displayprofiles")
        if ok then DisplayProfiles.refreshSizes() end
    end
end

--- sp: interface text gets the text size on top of dp. Safe to call more than once; call it once
-- "device" has finished loading (Device:UIManagerReady does).
function Scaling.installFont()
    if Scaling.font_installed then return end
    local Font = require("ui/font")
    Scaling.font_installed = true
    local orig_getFace = Font.getFace
    Font.getFace = function(self, font, size, faceindex)
        if not size then size = self.sizemap[font] end
        local pct = Scaling.textPercent()
        if not size or pct == 100 then
            return orig_getFace(self, font, size, faceindex)
        end
        local face = orig_getFace(self, font, size * pct / 100, faceindex)
        -- Keep the unscaled size here: code that derives other faces from it
        -- (fallback fonts, "a bit smaller") calls getFace again, which scales once.
        if face then face.orig_size = size end
        return face
    end
end

--- Android only: the display's density can change when the device folds or
-- unfolds. Returns true if it changed.
function Scaling.refreshDensity(Device)
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.lib or not android.app then return false end
    local ok2, density = pcall(function() return android.lib.AConfiguration_getDensity(android.app.config) end)
    if not ok2 or not density or density <= 0 or density == Device.display_dpi then return false end
    logger.info("Scaling: display density", Device.display_dpi, "->", density)
    Device.display_dpi = density
    if not Device.screen.dpi_override then
        Device.screen:clearDPI() -- re-reads display_dpi
    end
    return true
end

--- Apply a change of interface or text size now.
function Scaling.apply(Device)
    local ok, DisplayProfiles = pcall(require, "apps/kos/displayprofiles")
    if ok then
        DisplayProfiles.refreshSizes()
        DisplayProfiles.relayout(Device)
    end
end

--- Menu items: Interface size (dp) and Text size (sp).
function Scaling.menuItems(Device)
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local T = require("ffi/util").template
    local function spin(title, info, key, current, touchmenu_instance)
        local SpinWidget = require("ui/widget/spinwidget")
        UIManager:show(SpinWidget:new{
            title_text = title,
            info_text = info,
            value = current,
            value_min = key == "kos_ui_scale" and math.ceil(Scaling.leastPercent()) or 50,
            value_max = 250,
            value_step = 5,
            value_hold_step = 25,
            unit = "%",
            default_value = 100,
            ok_text = _("Apply"),
            callback = function(s)
                G_reader_settings:saveSetting(key, s.value ~= 100 and s.value or nil)
                Scaling.apply(Device)
                if touchmenu_instance then touchmenu_instance:updateItems() end
            end,
        })
    end
    return {
        {
            text_func = function() return T(_("Interface size (dp): %1%"), math.floor(Scaling.uiPercent() + 0.5)) end,
            help_text = _("Buttons, icons, spacing and text, all together. Sizes follow the screen's real density, so they stay the same physical size when you unfold: you get more room instead of bigger things."),
            keep_menu_open = true,
            callback = function(tmi)
                spin(_("Interface size"), _("Like Android's display size. Applies right away."), "kos_ui_scale", Scaling.uiPercent(), tmi)
            end,
        },
        {
            text_func = function() return T(_("Text size (sp): %1%"), Scaling.textPercent()) end,
            help_text = _("Only the text of menus, dialogs and apps, on top of the interface size. Book text has its own font size."),
            keep_menu_open = true,
            callback = function(tmi)
                spin(_("Text size"), _("Like Android's font size. Applies right away."), "kos_text_scale", Scaling.textPercent(), tmi)
            end,
        },
        {
            text = _("Fit to the window on a long press on the desktop"),
            help_text = _("Every long press on the desktop fits the interface to the window again, together with the menu it opens."),
            checked_func = function() return G_reader_settings:nilOrTrue("kos_rescale_on_hold") end,
            callback = function() G_reader_settings:flipNilOrTrue("kos_rescale_on_hold") end,
            separator = true,
        },
    }
end

return Scaling
