--[[--
KOReader widget renderer for the pure-Lua CSS engine (apps/kos/css.lua).

Turns declarative node trees into native KOReader widgets using computed CSS styles:
    local CSSWidget = require("apps/kos/csswidget")
    local bar = CSSWidget.render({
        tag = "div", class = "search-bar", id = "home-search",
        on_tap = function() ... end,
        children = {
            { tag = "span", class = "search-icon", text = "⌕" },
            { tag = "span", class = "search-placeholder", text = "Search apps, files…" },
        },
    }, parent_w, parent_h)

Also loads optional user overrides from <Q>/kos/user.css (reloaded automatically when modified)
so the entire OS look can be styled with CSS and synced across devices through Q.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local CSS = require("apps/kos/css")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local lfs = require("libs/libkoreader-lfs")
local Screen = Device.screen

local CSSWidget = {}

local cached_sheet = nil
local cached_mtime = nil
local cached_path = nil

local function userCssPath()
    local root = G_reader_settings and G_reader_settings:readSetting("q_root")
    if not root then
        local storage
        if Device:isAndroid() then
            local ok, android = pcall(require, "android")
            if ok and android.getExternalStoragePath then storage = android.getExternalStoragePath() end
        end
        storage = storage or Device.home_dir or os.getenv("HOME") or "."
        root = storage .. "/Q"
    end
    return root .. "/kos/user.css"
end

--- Returns the active parsed stylesheet (default + optional Q/kos/user.css), cached by mtime.
function CSSWidget.stylesheet(force)
    local path = userCssPath()
    local mtime = lfs.attributes(path, "modification") or 0
    if not force and cached_sheet and cached_path == path and cached_mtime == mtime then
        return cached_sheet
    end
    local sheet = CSS.parse(CSS.DEFAULT_STYLESHEET)
    if mtime > 0 then
        local f = io.open(path, "rb")
        if f then
            local user_src = f:read("*a")
            f:close()
            sheet = CSS.parse(user_src, sheet)
        end
    end
    cached_sheet = sheet
    cached_path = path
    cached_mtime = mtime
    return sheet
end

--- Converts a CSS color table to a KOReader Blitbuffer color.
function CSSWidget.toBlitColor(c, fallback)
    if not c or c.transparent then return fallback end
    if Device:hasColorScreen() and Blitbuffer.ColorRGB32 then
        return Blitbuffer.ColorRGB32(c.r, c.g, c.b, 0xFF)
    end
    return Blitbuffer.Color8(c.gray8)
end

local function fontMapName(family)
    if family == "mono" or family == "monospace" then return "infont" end
    if family == "serif" then return "rifont" end
    return "cfont"
end

local function scaleDp(dp)
    return Screen:scaleBySize(dp)
end

--- Convenience: resolves computed CSS box metrics for a single element descriptor.
function CSSWidget.boxFor(el, parent_w, parent_h, ancestors, sheet)
    sheet = sheet or CSSWidget.stylesheet()
    local style = CSS.compute(sheet, el, ancestors, el.style)
    return CSS.box(style, {
        scale = scaleDp,
        parent_w = parent_w or Screen:getWidth(),
        parent_h = parent_h or Screen:getHeight(),
    }), style
end

local TappableBox = InputContainer:extend{
    on_tap = nil,
    on_hold = nil,
}

function TappableBox:init()
    self.dimen = self[1]:getSize()
    self.ges_events = {}
    if self.on_tap then
        self.ges_events.CssTap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } }
    end
    if self.on_hold then
        self.ges_events.CssHold = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } }
    end
end

function TappableBox:onCssTap()
    if self.on_tap then self.on_tap() end
    return true
end

function TappableBox:onCssHold()
    if self.on_hold then self.on_hold() end
    return true
end

--- Renders a declarative CSS node tree into a KOReader widget.
-- Node fields: { tag, id, class, state, style, text, children, on_tap, on_hold }
function CSSWidget.render(node, parent_w, parent_h, sheet, ancestors)
    sheet = sheet or CSSWidget.stylesheet()
    parent_w = parent_w or Screen:getWidth()
    parent_h = parent_h or Screen:getHeight()
    ancestors = ancestors or {}

    local box = CSSWidget.boxFor(node, parent_w, parent_h, ancestors, sheet)
    if box.display == "none" then
        return HorizontalSpan:new{ width = 0 }
    end

    local pad_h = box.padding_left + box.padding_right
    local pad_v = box.padding_top + box.padding_bottom
    local bw = box.border_width or 0
    local avail_w = (box.width or parent_w) - pad_h - 2 * bw
    if avail_w < 1 then avail_w = 1 end
    local avail_h = box.height and math.max(1, box.height - pad_v - 2 * bw) or parent_h

    local inner
    if node.children and #node.children > 0 then
        local child_ancestors = {}
        for i, a in ipairs(ancestors) do child_ancestors[i] = a end
        child_ancestors[#child_ancestors + 1] = node

        local is_row = (box.display == "flex" and box.flex_direction == "row")
        local group
        if is_row then
            local align = "center"
            if box.align_items == "flex-start" then align = "top"
            elseif box.align_items == "flex-end" then align = "bottom" end
            group = HorizontalGroup:new{ align = align }
        else
            local align = "left"
            if box.align_items == "center" then align = "center"
            elseif box.align_items == "flex-end" then align = "right" end
            group = VerticalGroup:new{ align = align }
        end

        -- Pre-render children (respecting gap & flex-grow for row layouts)
        local rendered = {}
        local fixed_w = 0
        local grow_total = 0
        local gap = box.gap or 0
        local n_children = #node.children
        for i, ch in ipairs(node.children) do
            local cbox = CSSWidget.boxFor(ch, avail_w, avail_h, child_ancestors, sheet)
            if is_row and cbox.flex_grow > 0 then
                grow_total = grow_total + cbox.flex_grow
                rendered[i] = { node = ch, grow = cbox.flex_grow }
            else
                local w = CSSWidget.render(ch, avail_w, avail_h, sheet, child_ancestors)
                rendered[i] = { widget = w, grow = 0 }
                if is_row then fixed_w = fixed_w + w:getSize().w end
            end
        end
        if is_row and grow_total > 0 then
            local rem_w = math.max(1, avail_w - fixed_w - gap * math.max(0, n_children - 1))
            for i, entry in ipairs(rendered) do
                if entry.grow > 0 then
                    local cw = math.max(1, math.floor(rem_w * (entry.grow / grow_total)))
                    entry.widget = CSSWidget.render(entry.node, cw, avail_h, sheet, child_ancestors)
                end
            end
        end

        -- Optional space-between on row
        local spacer_w = gap
        if is_row and box.justify_content == "space-between" and n_children > 1 and grow_total == 0 then
            local extra = avail_w - fixed_w
            if extra > 0 then spacer_w = math.floor(extra / (n_children - 1)) end
        end

        for i, entry in ipairs(rendered) do
            table.insert(group, entry.widget)
            if i < n_children and spacer_w > 0 then
                if is_row then
                    table.insert(group, HorizontalSpan:new{ width = spacer_w })
                else
                    table.insert(group, VerticalSpan:new{ width = spacer_w })
                end
            end
        end
        inner = group
    elseif node.text ~= nil then
        local face = Font:getFace(fontMapName(box.font_family), box.font_size_sp or 15)
        local fg = CSSWidget.toBlitColor(box.color, Blitbuffer.COLOR_BLACK)
        local bg = CSSWidget.toBlitColor(box.bg, nil)
        inner = TextWidget:new{
            text = tostring(node.text),
            face = face,
            bold = box.font_bold,
            fgcolor = fg,
            bgcolor = bg,
            max_width = avail_w,
        }
    else
        inner = HorizontalSpan:new{ width = 0 }
    end

    -- Align inner content inside fixed width/height when specified
    if box.width or box.height then
        local cw = box.width and avail_w or inner:getSize().w
        local ch = box.height and avail_h or inner:getSize().h
        local dim = Geom:new{ w = cw, h = ch }
        if box.justify_content == "center" or box.text_align == "center" then
            inner = CenterContainer:new{ dimen = dim, inner }
        elseif box.justify_content == "flex-end" or box.text_align == "right" then
            inner = RightContainer:new{ dimen = dim, inner }
        else
            inner = LeftContainer:new{ dimen = dim, inner }
        end
    end

    local framed = inner
    if bw > 0 or box.bg or pad_h > 0 or pad_v > 0 or (box.border_radius and box.border_radius > 0) then
        framed = FrameContainer:new{
            padding_top = box.padding_top,
            padding_right = box.padding_right,
            padding_bottom = box.padding_bottom,
            padding_left = box.padding_left,
            margin = 0,
            bordersize = bw,
            radius = box.border_radius or 0,
            color = CSSWidget.toBlitColor(box.border_color, Blitbuffer.COLOR_DARK_GRAY),
            background = CSSWidget.toBlitColor(box.bg, nil),
            inner,
        }
    end

    if node.on_tap or node.on_hold then
        return TappableBox:new{
            on_tap = node.on_tap,
            on_hold = node.on_hold,
            framed,
        }
    end
    return framed
end

return CSSWidget
