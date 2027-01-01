local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FocusManager = require("ui/widget/focusmanager")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local KeyboardLayoutDialog = require("ui/widget/keyboardlayoutdialog")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local Screen = Device.screen

local keyboard_state = {
    force_current_layout = false, -- Set to true to get/set current layout (instead of default layout)
}

local DEFAULT_LABEL_SIZE = 22

local VirtualKeyPopup

local VirtualKey = InputContainer:extend{
    key = nil,
    icon = nil,
    label = nil,
    bold = nil,

    keyboard = nil,
    callback = nil,
    -- This is to inhibit the key's own refresh (useful to avoid conflicts on Layer changing keys)
    skiptap = nil,
    skiphold = nil,

    width = nil,
    height = math.max(Screen:getWidth(), Screen:getHeight())*0.33,
    bordersize = 0,
    focused_bordersize = Size.border.default,
    radius = 0,
    face = Font:getFace("infont"),
}

-- For caps lock, it's necessary because after setLayout, the new shift key is no longer the same virtual key
-- thus rendering its preset .ignore_key_release property useless
local ignore_key_release

function VirtualKey:init()
    if self.keyboard.symbolmode_keys[self.label] ~= nil then
        self.callback = function () self.keyboard:setLayer("Sym") end
        self.skiptap = true
    elseif self.keyboard.shiftmode_keys[self.label] ~= nil or self.keyboard.shiftmode_keys[self.key] ~= nil then
        -- self.key needed because the shift key's label could be the capslock instead of the shift
        local key = self.key or self.label
        local releasable = key == ""
        self.callback = function()
            self.keyboard.release_shift = releasable
            self.keyboard:setLayer("Shift")
        end
        self.hold_callback = function()
            ignore_key_release = true
            if releasable then self.keyboard.release_shift = false end
            self.keyboard:setLayer("Shift")
        end
        self.skiptap = true
    elseif self.keyboard.utf8mode_keys[self.label] ~= nil then
        self.key_chars = self:genKeyboardLayoutKeyChars()
        self.callback = function ()
            self.keyboard:onSwitchingKeyboardLayout()
            local current = G_reader_settings:readSetting("keyboard_layout")
            local default = G_reader_settings:readSetting("keyboard_layout_default")
            local keyboard_layouts = G_reader_settings:readSetting("keyboard_layouts", {})
            local next_layout = nil
            local layout_index = util.arrayContains(keyboard_layouts, current)
            if layout_index then
                if layout_index == #keyboard_layouts then
                    layout_index = 1
                else
                    layout_index = layout_index + 1
                end
            else
                if default and current ~= default then
                    next_layout = default
                else
                    layout_index = 1
                end
            end
            next_layout = next_layout or keyboard_layouts[layout_index] or "en"
            self.keyboard:setKeyboardLayout(next_layout)
        end
        self.hold_callback = function()
            self.keyboard:onSwitchingKeyboardLayout()
            if util.tableSize(self.key_chars) > 7 then -- 2 or more layouts enabled (+ ⌨ phone keyboard)
                self.popup = VirtualKeyPopup:new{
                    parent_key = self,
                }
            else
                self.keyboard_layout_dialog = KeyboardLayoutDialog:new{
                    parent = self,
                    keyboard_state = keyboard_state,
                }
                UIManager:show(self.keyboard_layout_dialog)
            end
        end
        self.hold_cb_is_popup = true
        self.swipe_callback = function(ges)
            self.keyboard:onSwitchingKeyboardLayout()
            local key_function = self.key_chars[ges.direction.."_func"]
            if key_function then
                key_function()
            end
        end
        self.skiptap = true
    elseif self.keyboard.umlautmode_keys[self.label] ~= nil then
        self.callback = function () self.keyboard:setLayer("Äéß") end
        self.skiptap = true
    elseif self.label == "" then
        self.callback = function () self.keyboard:delChar() end
        self.hold_callback = function ()
            self.ignore_key_release = true -- don't have delChar called on release
            self.keyboard:delToStartOfLine()
        end
        self.swipe_callback = function(ges)
            if ges.direction == "west" then
                self.keyboard:delWord(true) -- left to cursor
            elseif ges.direction == "north" then
                self.keyboard:delWord()
            end
        end
        --self.skiphold = true
    elseif self.label == "←" then
        self.callback = function() self.keyboard:leftChar() end
        self.hold_callback = function()
            self.ignore_key_release = true
            self.keyboard:goToStartOfLine()
        end
    elseif self.label == "→" then
        self.callback = function() self.keyboard:rightChar() end
        self.hold_callback = function()
            self.ignore_key_release = true
            self.keyboard:goToEndOfLine()
        end
    elseif self.label == "↑" then
        self.callback = function() self.keyboard:upLine() end
        self.hold_callback = function()
            self.ignore_key_release = true
            self.keyboard:scrollUp()
        end
    elseif self.label == "↓" then
        self.callback = function() self.keyboard:downLine() end
        self.hold_callback = function()
            self.ignore_key_release = true
            self.keyboard:scrollDown()
        end
    else
        self.callback = function()
            self.keyboard:addChar(self.key)
            if self.close_after_callback_widget then
                UIManager:close(self.close_after_callback_widget)
            end
            if self.keyboard.shiftmode and not self.keyboard.symbolmode and self.keyboard.release_shift then
                self.keyboard:setLayer("Shift")
            end
        end
        self.hold_callback = function()
            -- an own key (apps/kos/texkeys.lua): change or remove it
            if self.keyboard.tex_page and self.keyboard:texKeyEdit(self) then return end
            if not self.key_chars then return end
            if self.keyboard and self.keyboard.thumb_arc and self.keyboard.activateInlineAlternates
                    and G_reader_settings:nilOrTrue("keyboard_inline_alternates") then
                self.ignore_key_release = true
                if self.keyboard:activateInlineAlternates(self) then
                    return
                end
            end

            VirtualKeyPopup:new{
                parent_key = self,
            }
        end
        self.hold_cb_is_popup = true
        self.swipe_callback = function(ges)
            local key_string = self.key_chars[ges.direction] or self.key
            local key_function = self.key_chars[ges.direction.."_func"]

            if not key_function and key_string then
                if type(key_string) == "table" and key_string.key then
                    key_string = key_string.key
                end
                self.keyboard:addChar(key_string)
            elseif key_function then
                key_function()
            end
        end
    end

    self:look()
    self.flash_keyboard = G_reader_settings:nilOrTrue("flash_keyboard")
end

--- What is seen of the key, and where it is touched: made again when only its size changes (label_size: of this key alone).
function VirtualKey:look()
    if self[1] then self[1]:free() end
    local label_font_size = self.label_size or (self.keyboard and (self.keyboard.label_size or self.keyboard.scaled_label_size))
        or G_reader_settings:readSetting("keyboard_key_font_size", DEFAULT_LABEL_SIZE)
    self.face = Font:getFace("infont", label_font_size)
    self.bold = G_reader_settings:isTrue("keyboard_key_bold")
    local label_widget
    if self.icon then
        -- Scale icon to fit other characters height
        -- (use *1.5 as our icons have a bit of white padding)
        local icon_height = math.ceil(self.face.size * 1.5)
        label_widget = ImageWidget:new{
            file = self.icon,
            scale_factor = 0, -- keep icon aspect ratio
            height = icon_height,
            width = self.width - 2*self.bordersize,
        }
    else
        label_widget = TextWidget:new{
            text = self.label,
            face = self.face,
            bold = self.bold or false,
        }
        -- Make long labels fit by decreasing font size
        local max_width = self.width - 2*self.bordersize - 2*Size.padding.small
        local first, rest = self.label:match("^(%w%w+)%s+(.+)$") -- not "( )"
        while label_widget:getWidth() > max_width do
            local new_size = label_widget.face.orig_size - 1
            if new_size < 8 or first and new_size < 14 then break end -- don't go too small
            label_widget:free()
            label_widget = TextWidget:new{
                text = self.label,
                face = Font:getFace(self.face.orig_font, new_size),
                bold = self.bold or false,
            }
        end
        if first and label_widget:getWidth() > max_width then -- an own key's name: two lines instead
            label_widget:free()
            for size = 13, 6, -1 do
                label_widget = require("ui/widget/verticalgroup"):new{}
                for _, line in ipairs{ first, rest } do
                    table.insert(label_widget, TextWidget:new{
                        text = line, face = Font:getFace(self.face.orig_font, size), bold = self.bold or false, padding = 0,
                    })
                end
                if label_widget:getSize().w <= max_width or size == 6 then break end
                label_widget:free()
            end
        end
    end

    if self.alt_label then
        local OverlapGroup = require("ui/widget/overlapgroup")
        local alt_label_widget = TextWidget:new{
            text = self.alt_label,
            face = Font:getFace(self.face.orig_font, math.max(5, math.min(label_font_size - 4, math.floor(0.75 * label_font_size)))),
            bold = self.bold or false,
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            padding = 0, -- no additional padding to font line height
        }
        local key_inner_dimen = Geom:new{
            w = self.width - 2*self.bordersize - 2*Size.padding.default,
            h = self.height - 2*self.bordersize - 2*Size.padding.small, -- already some padding via line height
        }
        -- a key that space made small has room for its own letter only
        if self.label_size and label_widget:getSize().w + 2 * alt_label_widget:getSize().w > key_inner_dimen.w then alt_label_widget:free()
        else label_widget = OverlapGroup:new{
            CenterContainer:new{
                dimen = key_inner_dimen,
                label_widget,
            },
            WidgetContainer:new{
                overlap_align = "right",
                dimen = Geom:new{
                    w = alt_label_widget:getSize().w,
                    h = key_inner_dimen.h,
                },
                alt_label_widget,
            },
        } end
    end
    self[1] = FrameContainer:new{
        margin = 0,
        bordersize = self.bordersize,
        background = not self.keyboard.glass and Blitbuffer.COLOR_WHITE or nil, -- glass: what is behind is blurred (apps/kos/keyblur.lua)
        radius = 0,
        padding = 0,
        allow_mirroring = false,
        CenterContainer:new{
            dimen = Geom:new{
                w = self.width - 2*self.bordersize,
                h = self.height - 2*self.bordersize,
            },
            label_widget,
        },
    }
    self.dimen = Geom:new{
        w = self.width,
        h = self.height,
    }
    --self.dimen = self[1]:getSize()
    self.ges_events = {
        TapSelect = {
            GestureRange:new{
                ges = "tap",
                range = self.dimen,
            },
        },
        HoldSelect = {
            GestureRange:new{
                ges = "hold",
                range = self.dimen,
            },
        },
        HoldReleaseKey = {
            GestureRange:new{
                ges = "hold_release",
                range = self.dimen,
            },
        },
        PanReleaseKey = {
            GestureRange:new{
                ges = "pan_release",
                range = self.dimen,
            },
        },
        SwipeKey = {
            GestureRange:new{
                ges = "swipe",
                range = self.dimen,
            },
        },
    }
    if ((self.keyboard.shiftmode_keys[self.label] ~= nil or self.keyboard.shiftmode_keys[self.key])  and self.keyboard.shiftmode) or
        (self.keyboard.umlautmode_keys[self.label] ~= nil and self.keyboard.umlautmode) or
        (self.keyboard.symbolmode_keys[self.label] ~= nil and self.keyboard.symbolmode) then
        self[1].background = Blitbuffer.COLOR_LIGHT_GRAY
    end
end

function VirtualKey:paintTo(...)
    self.lit = self[1].inner_bordersize > 0
    InputContainer.paintTo(self, ...)

    -- Fudge self.dimen to include the padding, to make sure said padding is covered by our ges_events range...
    -- Like Geom, floor coordinates & ceil dims, to fill the gaps without overlaps.
    local coords_padding = math.floor(self.keyboard.key_padding / 2)
    local dims_padding = self.keyboard.key_padding -- i.e., coords_padding + math.ceil(self.keyboard.key_padding / 2)
    self.dimen.x = self.dimen.x - coords_padding
    self.dimen.w = self[1].dimen.w + dims_padding
    self.dimen.y = self.dimen.y - coords_padding
    self.dimen.h = self[1].dimen.h + dims_padding
end

function VirtualKey:genKeyboardLayoutKeyChars()
    local positions = {
        "northeast",
        "north",
        "northwest",
        "west",
    }
    local keyboard_layouts = G_reader_settings:readSetting("keyboard_layouts", {})
    local key_chars = {
        { label = "🌐",
        },
        east = { label = "⋮", },
        south = { label = "⌨", },
        south_func = function()
            UIManager:close(self.popup)
            self.keyboard:openSystemInput()
        end,
        east_func = function ()
            UIManager:close(self.popup)
            self.keyboard_layout_dialog = KeyboardLayoutDialog:new{
                parent = self,
                keyboard_state = keyboard_state,
            }
            UIManager:show(self.keyboard_layout_dialog)
        end,
    }
    for i = 1, #keyboard_layouts do
        key_chars[positions[i]] = string.sub(keyboard_layouts[i], 1, 2)
        key_chars[positions[i] .. "_func"] = function()
            UIManager:close(self.popup)
            self.keyboard:setKeyboardLayout(keyboard_layouts[i])
        end
    end
    return key_chars
end

-- NOTE: We currently don't ever set want_flash to true (c.f., our invert method).
function VirtualKey:update_keyboard(want_flash, want_a2)
    -- NOTE: We use "a2" for the highlights.
    --       We flash the *full* keyboard when we release a hold.
    if want_flash then
        UIManager:setDirty(self.keyboard, function()
            return "flashui", self.keyboard.dimen
        end)
    else
        local refresh_type = "ui"
        if want_a2 then
            refresh_type = "a2"
        end
        if self.keyboard.glass and not self[1].background then -- no paper to paint over the highlight: turned round and back again
            local lit = self[1].inner_bordersize > 0
            if lit ~= (self.lit or false) then
                require("apps/kos/keyblur").frame(Screen.bb, self[1].dimen, self.focused_bordersize)
                self.lit = lit
                UIManager:setDirty(nil, refresh_type, self[1].dimen)
            end
            return
        end
        -- Only repaint the key itself, not the full board...
        -- NOTE: We use self[1] (i.e., FrameContainer),
        --       because we fudge self.dimen to include the padding for the gesture hitbox...
        UIManager:widgetRepaint(self[1], self[1].dimen.x, self[1].dimen.y)
        require("apps/kos/bendkeys").mark(self.keyboard, Screen.bb, 0, 0, self[1].dimen)
        logger.dbg("update key", self.key)
        UIManager:setDirty(nil, refresh_type, self[1].dimen)

        -- NOTE: On MTK, we'd have to forcibly stall a bit for the highlights to actually show.
        --[[
        UIManager:forceRePaint()
        UIManager:yieldToEPDC(3000)
        --]]
    end
end

function VirtualKey:onFocus()
    self[1].inner_bordersize = self.focused_bordersize
end

function VirtualKey:onUnfocus()
    self[1].inner_bordersize = 0
end

function VirtualKey:onTapSelect(skip_flash)
    Device:performHapticFeedback("KEYBOARD_TAP")
    -- just in case it's not flipped to false on hold release where it's supposed to
    self.keyboard.ignore_first_hold_release = false
    if self.flash_keyboard and not skip_flash and not self.skiptap then
        self:invert(true)
        UIManager:forceRePaint()
        UIManager:yieldToEPDC()

        self:invert(false)
        if self.callback then
            self.callback()
        end
        UIManager:forceRePaint()
    else
        if self.callback then
            self.callback()
        end
    end
    return true
end

function VirtualKey:onHoldSelect()
    Device:performHapticFeedback("LONG_PRESS")
    -- No visual feedback necessary if we're going to show a popup on top of the key ;).
    if self.flash_keyboard and not self.skiphold and not self.hold_cb_is_popup then
        self:invert(true)
        UIManager:forceRePaint()
        UIManager:yieldToEPDC()

        -- NOTE: We do *NOT* set hold to true here,
        --       because some mxcfb drivers apparently like to merge the flash that it would request
        --       with the following key redraw, leading to an unsightly double flash :/.
        self:invert(false)
        if self.hold_callback then
            self.hold_callback()
        end
        UIManager:forceRePaint()
    else
        if self.hold_callback then
            self.hold_callback()
        end
    end
    return true
end

function VirtualKey:onSwipeKey(arg, ges)
    if G_reader_settings:isFalse("keyboard_swipes_enabled") then
        return self:onTapSelect()
    end
    Device:performHapticFeedback("KEYBOARD_TAP")
    if self.flash_keyboard then
        self:invert(true)
        UIManager:forceRePaint()
        UIManager:yieldToEPDC()

        self:invert(false)
        if self.swipe_callback then
            self.swipe_callback(ges)
        end
        UIManager:forceRePaint()
    else
        if self.swipe_callback then
            self.swipe_callback(ges)
        end
    end
    return true
end

function VirtualKey:onHoldReleaseKey()
    if ignore_key_release then
        ignore_key_release = nil
        return true
    end
    if self.ignore_key_release then
        self.ignore_key_release = nil
        return true
    end
    Device:performHapticFeedback("LONG_PRESS")
    if self.keyboard.ignore_first_hold_release then
        self.keyboard.ignore_first_hold_release = false
        return true
    end
    self:onTapSelect()
    return true
end

function VirtualKey:onPanReleaseKey()
    if self.ignore_key_release then
        self.ignore_key_release = nil
        return true
    end
    Device:performHapticFeedback("LONG_PRESS")
    if self.keyboard.ignore_first_hold_release then
        self.keyboard.ignore_first_hold_release = false
        return true
    end
    self:onTapSelect()
    return true
end

-- NOTE: We currently don't ever set hold to true (c.f., our onHoldSelect method)
function VirtualKey:invert(invert, hold)
    if invert then
        self[1].inner_bordersize = self.focused_bordersize
    else
        self[1].inner_bordersize = 0
    end
    self:update_keyboard(hold, true)
end

VirtualKeyPopup = FocusManager:extend{
    modal = true,
    disable_double_tap = true,
    allow_concurrent_taps = true,
    inputbox = nil,
    layout = nil, -- array
}

function VirtualKeyPopup:onTapClose(arg, ges)
    if ges.pos:notIntersectWith(self.dimen) then
        UIManager:close(self)
        return true
    end
    return false
end

function VirtualKeyPopup:onClose()
    UIManager:close(self)
    return true
end

function VirtualKeyPopup:onCloseWidget()
    self:free()
    UIManager:setDirty(nil, function()
        return "ui", self.dimen
    end)
end

function VirtualKeyPopup:paintTo(bb, x, y)
    FocusManager.paintTo(self, bb == Screen.bb and Screen.full_bb or bb, x, y)
end

function VirtualKeyPopup:init()
    local parent_key = self.parent_key
    local page = Screen.full_bb or Screen -- a docked keyboard lies below the screen of the programs
    local page_w, page_h = page:getWidth(), page:getHeight()
    local key_chars = parent_key.key_chars
    local key_w, key_h = parent_key.full_w or parent_key.width, parent_key.full_h or parent_key.height -- also of a key that space made small
    local key_char_orig = key_chars[1]
    local key_char_orig_func = parent_key.callback

    self.layout = {}
    local rows = {
        extra_key_chars = {
            key_chars[2],
            key_chars[3],
            key_chars[4],
            -- _func equivalent for unnamed extra keys
            key_chars[5],
            key_chars[6],
            key_chars[7],
        },
        top_key_chars = {
            key_chars.northwest,
            key_chars.north,
            key_chars.northeast,
            key_chars.northwest_func,
            key_chars.north_func,
            key_chars.northeast_func,
        },
        middle_key_chars = {
            key_chars.west,
            key_char_orig,
            key_chars.east,
            key_chars.west_func,
            key_char_orig_func,
            key_chars.east_func,
        },
        bottom_key_chars = {
            key_chars.southwest,
            key_chars.south,
            key_chars.southeast,
            key_chars.southwest_func,
            key_chars.south_func,
            key_chars.southeast_func,
        },
    }
    if util.tableSize(rows.extra_key_chars) == 0 then rows.extra_key_chars = nil end
    if util.tableSize(rows.top_key_chars) == 0 then rows.top_key_chars = nil end
    -- we should always have a middle
    if util.tableSize(rows.bottom_key_chars) == 0 then rows.bottom_key_chars = nil end

    -- to store if a column exists
    local columns = {}
    local blank = {
        HorizontalSpan:new{width = 0},
        HorizontalSpan:new{width = key_w},
        HorizontalSpan:new{width = 0},
    }
    local h_key_padding = {
        HorizontalSpan:new{width = 0},
        HorizontalSpan:new{width = parent_key.keyboard.key_padding},
        HorizontalSpan:new{width = 0},
    }
    local v_key_padding = VerticalSpan:new{width = parent_key.keyboard.key_padding}

    local vertical_group = VerticalGroup:new{ allow_mirroring = false }
    local horizontal_group_extra = HorizontalGroup:new{ allow_mirroring = false }
    local horizontal_group_top = HorizontalGroup:new{ allow_mirroring = false }
    local horizontal_group_middle = HorizontalGroup:new{ allow_mirroring = false }
    local horizontal_group_bottom = HorizontalGroup:new{ allow_mirroring = false }

    local function horizontalRow(chars, group)
        local layout_horizontal = {}

        for i = 1,3 do
            local v = chars[i]
            local v_func = chars[i+3]

            if v then
                columns[i] = true
                blank[i].width = blank[2].width
                if i == 1 then
                    h_key_padding[i].width = h_key_padding[2].width
                end

                local key = type(v) == "table" and v.key or v
                local label = type(v) == "table" and v.label or key
                local icon = type(v) == "table" and v.icon
                local bold = type(v) == "table" and v.bold
                local virtual_key = VirtualKey:new{
                    key = key,
                    label = label,
                    icon = icon,
                    bold = bold,
                    keyboard = parent_key.keyboard,
                    key_chars = key_chars,
                    width = key_w,
                    height = key_h,
                    close_after_callback_widget = self,
                }
                -- Support any function as a callback.
                if v_func then
                    virtual_key.callback = v_func
                end
                -- don't open another popup on hold
                virtual_key.hold_callback = nil
                -- close popup on hold release
                virtual_key.onHoldReleaseKey = function()
                    -- NOTE: Check our *parent* key!
                    if parent_key.ignore_key_release then
                        parent_key.ignore_key_release = nil
                        return true
                    end
                    Device:performHapticFeedback("LONG_PRESS")
                    if virtual_key.keyboard.ignore_first_hold_release then
                        virtual_key.keyboard.ignore_first_hold_release = false
                        return true
                    end

                    virtual_key:onTapSelect(true)
                    UIManager:close(self)
                    return true
                end
                virtual_key.onPanReleaseKey = virtual_key.onHoldReleaseKey

                if v == key_char_orig then
                    virtual_key[1].background = Blitbuffer.COLOR_LIGHT_GRAY

                    -- restore ability to hold/pan release on central key after opening popup
                    virtual_key._keyOrigHoldPanHandler = function()
                        virtual_key.onHoldReleaseKey = virtual_key._onHoldReleaseKey
                        virtual_key.onPanReleaseKey = virtual_key._onPanReleaseKey
                    end
                    virtual_key._onHoldReleaseKey = virtual_key.onHoldReleaseKey
                    virtual_key.onHoldReleaseKey = virtual_key._keyOrigHoldPanHandler
                    virtual_key._onPanReleaseKey = virtual_key.onPanReleaseKey
                    virtual_key.onPanReleaseKey = virtual_key._keyOrigHoldPanHandler
                end

                table.insert(group, virtual_key)
                table.insert(layout_horizontal, virtual_key)
            else
                table.insert(group, blank[i])
            end
            table.insert(group, h_key_padding[i])
        end
        table.insert(vertical_group, group)
        table.insert(self.layout, layout_horizontal)
    end
    if rows.extra_key_chars then
        horizontalRow(rows.extra_key_chars, horizontal_group_extra)
        table.insert(vertical_group, v_key_padding)
    end
    if rows.top_key_chars then
        horizontalRow(rows.top_key_chars, horizontal_group_top)
        table.insert(vertical_group, v_key_padding)
    end
    -- always middle row
    horizontalRow(rows.middle_key_chars, horizontal_group_middle)
    if rows.bottom_key_chars then
        table.insert(vertical_group, v_key_padding)
        horizontalRow(rows.bottom_key_chars, horizontal_group_bottom)
    end

    if not columns[3] then
        h_key_padding[2].width = 0
    end

    local num_rows = util.tableSize(rows)
    local num_columns = util.tableSize(columns)

    local keyboard_frame = FrameContainer:new{
        margin = 0,
        bordersize = Size.border.default,
        background = parent_key.keyboard:_paper(),
        radius = 0,
        padding = parent_key.keyboard.padding,
        allow_mirroring = false,
        CenterContainer:new{
            dimen = Geom:new{
                w = key_w*num_columns + 2*Size.border.default + (num_columns+1)*parent_key.keyboard.key_padding,
                h = key_h*num_rows + 2*Size.border.default + (num_rows+1)*parent_key.keyboard.key_padding,
            },
            vertical_group,
        }
    }
    keyboard_frame.dimen = keyboard_frame:getSize()
    self.dimen = keyboard_frame.dimen

    self.ges_events.TapClose = {
        GestureRange:new{
            ges = "tap",
        }
    }
    self.tap_interval_override = time.ms(G_reader_settings:readSetting("ges_tap_interval_on_keyboard_ms", 0))

    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end

    local offset_x = 2*keyboard_frame.bordersize + keyboard_frame.padding + parent_key.keyboard.key_padding
    if columns[1] then
        offset_x = offset_x + key_w + parent_key.keyboard.key_padding
    end

    local offset_y = 2*keyboard_frame.bordersize + keyboard_frame.padding + parent_key.keyboard.key_padding
    if rows.extra_key_chars then
        offset_y = offset_y + key_h + parent_key.keyboard.key_padding
    end
    if rows.top_key_chars then
        offset_y = offset_y + key_h + parent_key.keyboard.key_padding
    end

    local position_container = WidgetContainer:new{
        dimen = {
            x = parent_key.dimen.x - offset_x + math.floor((parent_key.width - key_w) / 2),
            y = parent_key.dimen.y - offset_y + math.floor((parent_key.height - key_h) / 2),
            h = page_h,
            w = page_w,
        },
        keyboard_frame,
    }
    if position_container.dimen.x < 0 then
        position_container.dimen.x = 0
        -- We effectively move the popup, which means the key underneath our finger may no longer *exactly* be parent_key.
        -- Make sure we won't close the popup right away, as that would risk being a *different* key, in order to make that less confusing.
        parent_key.ignore_key_release = true
    elseif position_container.dimen.x + keyboard_frame.dimen.w > page_w then
        position_container.dimen.x = page_w - keyboard_frame.dimen.w
        parent_key.ignore_key_release = true
    end
    if position_container.dimen.y < 0 then
        position_container.dimen.y = 0
        parent_key.ignore_key_release = true
    elseif position_container.dimen.y + keyboard_frame.dimen.h > page_h then
        position_container.dimen.y = page_h - keyboard_frame.dimen.h
        parent_key.ignore_key_release = true
    end
    -- Keep popup strictly inside resting finger reach (never rising out of thumb reach above keyboard)
    local ok_tk, ThumbKbd = pcall(require, "apps/kos/thumbkbd")
    if ok_tk and ThumbKbd.clampBoxToReach and parent_key.keyboard and parent_key.keyboard.dimen then
        local clamped = ThumbKbd.clampBoxToReach({
            x = position_container.dimen.x,
            y = position_container.dimen.y,
            w = keyboard_frame.dimen.w,
            h = keyboard_frame.dimen.h,
        }, page_w, page_h, Screen:getDPI(), parent_key.keyboard.dimen.y)
        if clamped.x ~= position_container.dimen.x or clamped.y ~= position_container.dimen.y then
            position_container.dimen.x = clamped.x
            position_container.dimen.y = clamped.y
            parent_key.ignore_key_release = true
        end
    end

    self[1] = position_container

    UIManager:show(self)
    -- Ensure the post-paint refresh will be able to grab updated coordinates from keyboard_frame by using a refresh function
    UIManager:setDirty(self, function()
        return "ui", self.dimen
    end)
end

local VirtualKeyboard = FocusManager:extend{
    name = "VirtualKeyboard",
    is_keyboard = true, -- keeps a long press on its keys (apps/kos/almcorner.lua)
    visible = false,
    lock_visibility = false,
    covers_footer = true,
    modal = true,
    disable_double_tap = true,
    allow_concurrent_taps = true,
    inputbox = nil,
    KEYS = nil, -- table to store layouts
    shiftmode_keys = nil, -- table
    symbolmode_keys = nil, -- table
    utf8mode_keys = nil, -- table
    umlautmode_keys = nil, -- table
    keyboard_layer = 2,
    shiftmode = false,
    symbolmode = false,
    umlautmode = false,
    layout = nil, -- array

    height = nil,
    default_label_size = DEFAULT_LABEL_SIZE,
    bordersize = Size.border.default,
    padding = 0,
    key_padding = Size.padding.small,

    lang_to_keyboard_layout = {
        ar = "ar_keyboard",
        bg_BG = "bg_keyboard",
        bn = "bn_keyboard",
        cs = "cs_keyboard",
        da = "da_keyboard",
        de = "de_keyboard",
        el = "el_keyboard",
        en = "en_keyboard",
        es = "es_keyboard",
        fa = "fa_keyboard",
        fr = "fr_keyboard",
        he = "he_keyboard",
        hu = "hu_keyboard",
        ipa = "ipa_keyboard", -- IPA: UniOS's official script for speech (doc/phonemePipeline.md)
        ja = "ja_keyboard",
        ka = "ka_keyboard",
        ko_KR = "ko_KR_keyboard",
        ml = "ml_keyboard",
        nb_NO = "no_keyboard",
        pl = "pl_keyboard",
        pt_BR = "pt_keyboard",
        qk = "qk_keyboard", -- English letters moved to the optimized layout (keyboardlayout plugin, Q/keyboard)
        qt = "thumb_keyboard", -- 3-row jagged thumb-arc layout + Q-Script geometric writing system
        -- sound-aligned keyboards: same key = same phoneme in every script (apps/kos/phonemekeys.lua)
        ph_ipa = "ph_ipa_keyboard",
        ph_fa = "ph_fa_keyboard",
        ph_en = "ph_en_keyboard",
        ph_ar = "ph_ar_keyboard",
        ph_el = "ph_el_keyboard",
        ph_de = "ph_de_keyboard",
        ph_it = "ph_it_keyboard",
        ph_ru = "ph_ru_keyboard",
        ro = "ro_keyboard",
        ru = "ru_keyboard",
        sk = "sk_keyboard",
        sr = "sr_keyboard",
        sv = "sv_keyboard",
        th = "th_keyboard",
        tr = "tr_keyboard",
        uk = "uk_keyboard",
        vi = "vi_keyboard",
        zh = "zh_keyboard",
        zh_CN = "zh_CN_keyboard",
    },

    lang_has_submenu = {
        ja = true,
        zh = true,
        zh_CN = true,
    },
}

function VirtualKeyboard:_computeMetrics()
    local win_w = (Screen.full_bb and Screen.full_bb:getWidth()) or Screen:getWidth()
    local win_h = (Screen.full_bb and Screen.full_bb:getHeight()) or Screen:getHeight()
    local keys_height = G_reader_settings:isTrue("keyboard_key_compact") and 48 or 64
    local rows = math.max(1, #self.KEYS)
    local cols = (self.KEYS[1] and #self.KEYS[1]) or 10
    local ideal_h = Screen:scaleBySize(keys_height * rows)
    local base_font = G_reader_settings:readSetting("keyboard_key_font_size", DEFAULT_LABEL_SIZE)
    local base_pad = Size.padding.small
    local ok, Scaling = pcall(require, "apps/kos/scaling")
    if ok and Scaling.keyboardMetrics then
        local m = Scaling.keyboardMetrics(win_w, win_h, rows, cols, ideal_h, base_pad, base_font)
        self.width = m.width
        self.height = m.height
        self.key_padding = m.key_padding
        self.scaled_label_size = m.font_size
    else
        self.width = win_w
        self.height = math.min(ideal_h, math.floor(win_h * 0.42))
        self.key_padding = base_pad
        self.scaled_label_size = base_font
    end
    self:_applyPlacementMetrics(win_w, win_h)
    -- UniOS: how much room there is; the keys in it are squares of whole q (addKeys, apps/kos/ui/quantum.lua)
    local ok_kp, KbdPlace = pcall(require, "apps/kos/kbdplace")
    self.room_w = self.width
    self.room_h = ok_kp and KbdPlace.slot and self.height or math.max(rows * 20, math.floor(win_h * 0.36))
end

--- Floating keyboard or a slot from the window layout manager (apps/kos/kbdplace): smaller
-- keys, same rows. Docked and split keep the full width.
function VirtualKeyboard:_applyPlacementMetrics(win_w, win_h)
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if not ok then return end
    local w
    if KbdPlace.slot then
        w = KbdPlace.slot.w
    elseif KbdPlace.mode() == "floating" then
        local r = KbdPlace.floatRect(win_w, win_h, self.height, KbdPlace.floatFrac())
        w = r.w
    elseif KbdPlace.mode() == "docked" then
        w = KbdPlace.handWidth(win_w, Screen:getDPI(), require("apps/kos/ui/focus").hand())
        if w >= win_w then return end
        self.width = w -- the keys lie closer together and keep their height
        return
    else
        return
    end
    local ratio = math.min(1, w / math.max(1, self.width))
    local shrink = 0.6 + 0.4 * ratio -- keys get narrower faster than they get shorter
    self.width = w
    self.height = math.floor(self.height * shrink)
    if KbdPlace.slot then self.height = math.min(self.height, KbdPlace.slot.h) end
    self.scaled_label_size = math.max(10, math.floor((self.scaled_label_size or DEFAULT_LABEL_SIZE) * shrink))
end

function VirtualKeyboard:onScreenResize()
    local prev_h = self.dimen and self.dimen.h
    self:_computeMetrics()
    self:initLayer(self.keyboard_layer)
    self:_refresh(false, true)
    local ok_d, Dock = pcall(require, "ui/dock")
    if ok_d and Dock.isDocked and Dock.isDocked(self) and Dock.replan then
        UIManager:nextTick(Dock.replan)
    end
    if prev_h and self.dimen and self.dimen.h ~= prev_h then
        if self.inputbox and self.inputbox.parent and self.inputbox.parent.onKeyboardHeightChanged then
            self.inputbox.parent:onKeyboardHeightChanged()
        end
    end
end

function VirtualKeyboard:init()
    if self.uwrap_func then
        self.uwrap_func()
        self.uwrap_func = nil
    end
    local lang = self:getKeyboardLayout()
    local keyboard_layout = self.lang_to_keyboard_layout[lang] or self.lang_to_keyboard_layout["en"]
    local keyboard = require("ui/data/keyboardlayouts/" .. keyboard_layout)
    -- LaTeX and own keys (apps/kos/texkeys.lua): a page of their own, shown while ∑ is on; ⌥⇧ stays as it was
    local ok_tex, TexKeys = pcall(require, "apps/kos/texkeys")
    -- tex_page: nil (letters) or the number of the ∑ page shown; own keys can fill more than one page
    self._plain_keys, self._tex_rows, self._tex_pages = keyboard.keys or {}, nil, 0
    if ok_tex and TexKeys.on() and (keyboard.max_layer or 0) >= 3 then
        local all = TexKeys.keys()
        local ok, with = pcall(TexKeys.apply, keyboard, all, self.tex_page)
        if ok and with and with._tex_keys then
            self._tex_rows, self._tex_pages, self._tex_page_of = with.keys, with._tex_pages, function(p)
                return TexKeys.apply(keyboard, all, p).keys
            end
            if self.tex_page then self.tex_page = with._tex_page end
        end
    end
    self.has_tex_keys = self._tex_rows ~= nil
    if not self.has_tex_keys then self.tex_page = nil end
    self.KEYS = self.tex_page and self._tex_rows or self._plain_keys
    self.thumb_arc = keyboard.thumb_arc and true or false
    self.shiftmode_keys = keyboard.shiftmode_keys or {}
    self.symbolmode_keys = keyboard.symbolmode_keys or {}
    self.utf8mode_keys = keyboard.utf8mode_keys or {}
    self.umlautmode_keys = keyboard.umlautmode_keys or {}
    self:_computeMetrics()
    self.min_layer = keyboard.min_layer
    self.max_layer = keyboard.max_layer
    self:initLayer(self.keyboard_layer)
    self.tap_interval_override = time.ms(G_reader_settings:readSetting("ges_tap_interval_on_keyboard_ms", 0))
    if Device:hasKeys() then
        self.key_events.CloseWithKey = { { "Back" } }
    end
    if keyboard.wrapInputBox then
        self.uwrap_func = keyboard.wrapInputBox(self.inputbox) or self.uwrap_func
    end
    if Device:hasDPad() and Device:hasKeyboard() then
        -- Use physical keyboard for most characters
        -- For special characters not available in physical keyboard
        -- Use arrow and Press keys to select in VirtualKeyboard
        for k, seq in pairs(self.extra_key_events) do
            if self:_isTextKeyWithoutModifier(seq) then
                self.key_events[k] = nil
            end
        end
    end
end

function VirtualKeyboard:_isTextKeyWithoutModifier(seq)
    for _, oneseq in ipairs(seq) do
        if #oneseq ~= 1 then -- has modifier key combination
            return false
        end
        if #oneseq[1] ~= 1 then -- not simple text key, like Home, End
            return false
        end
    end
    return true
end

function VirtualKeyboard:getKeyboardLayout()
    if G_reader_settings:isFalse("keyboard_remember_layout") and not keyboard_state.force_current_layout then
        local lang = G_reader_settings:readSetting("keyboard_layout_default")
            or G_reader_settings:readSetting("keyboard_layout", "en")
        G_reader_settings:saveSetting("keyboard_layout", lang)
    end
    return G_reader_settings:readSetting("keyboard_layout") or G_reader_settings:readSetting("language") or "en"
end

function VirtualKeyboard:setKeyboardLayout(layout)
    keyboard_state.force_current_layout = true
    local prev_keyboard_height = self.dimen and self.dimen.h
    G_reader_settings:saveSetting("keyboard_layout", layout)
    self:init()
    if prev_keyboard_height and self.dimen.h ~= prev_keyboard_height then
        self:_refresh(true, true)
        -- Keyboard height change: notify parent (InputDialog)
        if self.inputbox and self.inputbox.parent and self.inputbox.parent.onKeyboardHeightChanged then
            self.inputbox.parent:onKeyboardHeightChanged()
        end
    else
        self:_refresh(true)
    end
    keyboard_state.force_current_layout = false
end

function VirtualKeyboard:onClose()
    UIManager:close(self)
    return true
end

-- A fullscreen dialog reserves screen space for the keyboard, so when a key closes the
-- keyboard, the dialog has to lay itself out again without it. onClose() cannot carry
-- that news: the dialog's own re-init closes the keyboard through it, and answering back
-- there would restart the re-init from inside itself.
function VirtualKeyboard:onCloseWithKey()
    local parent = self.inputbox and self.inputbox.parent
    -- Where a keyboard is always open, closing this one changes nothing to be seen: Back is for the dialog.
    if parent and parent.onCloseDialog and require("apps/kos/restkeyboard").wanted() then return parent:onCloseDialog() end
    self:onClose()
    if parent and parent.onKeyboardClosed then
        parent:onKeyboardClosed()
    end
    return true
end

function VirtualKeyboard:_refresh(want_flash, fullscreen)
    local refresh_type = "ui"
    if want_flash then
        refresh_type = "flashui"
    end
    if fullscreen then
        UIManager:setDirty("all", refresh_type)
        return
    end
    UIManager:setDirty(self, function()
        return refresh_type, self.dimen
    end)
end

function VirtualKeyboard:_announceVisibility()
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if ok then KbdPlace.visibilityChanged(self) end
end

--- Goes on typing into another InputText (the same text, laid out again).
function VirtualKeyboard:setInputBox(inputbox)
    if self.uwrap_func then
        self.uwrap_func()
        self.uwrap_func = nil
    end
    self.inputbox = inputbox
    local layout = self.lang_to_keyboard_layout[self:getKeyboardLayout()] or self.lang_to_keyboard_layout["en"]
    local keyboard = require("ui/data/keyboardlayouts/" .. layout)
    if keyboard.wrapInputBox then self.uwrap_func = keyboard.wrapInputBox(inputbox) end
end

function VirtualKeyboard:onShow()
    require("apps/kos/bendkeys").install()
    self:_refresh(true)
    self.visible = true
    self:_holdStick()
    self:_announceVisibility()
    return true
end

function VirtualKeyboard:onCloseWidget()
    self:_refresh(true)
    self.visible = false
    if self._stick_hold then
        self._stick_hold()
        self._stick_hold = nil
        self.stick:release()
    end
    local ok, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if ok then KbdPlace.forget(self) end
end

function VirtualKeyboard:lockVisibility(toggle)
    self.lock_visibility = toggle
end

function VirtualKeyboard:setVisibility(toggle)
    if self.lock_visibility then
        return
    end

    if toggle then
        UIManager:show(self)
    else
        self:onClose()
    end
end

function VirtualKeyboard:isVisible()
    return self.visible
end

function VirtualKeyboard:showKeyboard(ignore_first_hold_release)
    if not self:isVisible() then
        self.ignore_first_hold_release = ignore_first_hold_release
        self:setVisibility(true)
    end
end

function VirtualKeyboard:hideKeyboard()
    if self:isVisible() then
        self:setVisibility(false)
    end
end

function VirtualKeyboard:initLayer(layer)
    local function VKLayer(b1, b2, b3)
        local function boolnum(bool)
            return bool and 1 or 0
        end
        return 2 - boolnum(b1) + 2 * boolnum(b2) + 4 * boolnum(b3)
    end

    if layer then
        -- to be sure layer is selected properly
        layer = math.max(layer, self.min_layer)
        layer = math.min(layer, self.max_layer)
        self.keyboard_layer = layer
        -- fill the layer modes
        self.shiftmode  = (layer == 1 or layer == 3 or layer == 5 or layer == 7 or layer == 9 or layer == 11)
        self.symbolmode = (layer == 3 or layer == 4 or layer == 7 or layer == 8 or layer == 11 or layer == 12)
        self.umlautmode   = (layer == 5 or layer == 6 or layer == 7 or layer == 8)
    else -- or, without input parameter, restore layer from current layer modes
        self.keyboard_layer = VKLayer(self.shiftmode, self.symbolmode, self.umlautmode)
    end
    self:addKeys()
end

--- What lies between the keys. With the Windows look the page itself, so no strip shows behind the keyboard
-- (masih, 2026-12-26); otherwise grey, which draws the borders of the keys.
function VirtualKeyboard:_paper()
    if G_reader_settings:nilOrTrue("kos_win_look") then return Blitbuffer.COLOR_WHITE end
    return G_reader_settings:nilOrTrue("keyboard_key_border") and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_WHITE
end

function VirtualKeyboard:paintTo(bb, x, y, ...)
    FocusManager.paintTo(self, bb, x, y, ...)
    require("apps/kos/bendkeys").mark(self, bb, x, y)
end

function VirtualKeyboard:addKeys()
    self:free() -- free previous keys' TextWidgets
    self.layout = {}
    self.glass = require("apps/kos/keyblur").on()
    self.gap_rect = nil -- set again by a split layout
    self.halves_rect, self.stick_cap = nil, nil
    self.width, self.label_size = self.room_w or self.width, nil
    local Quantum = require("apps/kos/ui/quantum")
    local flat = self:_paper() == Blitbuffer.COLOR_WHITE -- nothing between the keys: a key is its whole square
    if flat then self.key_padding = 0 end
    local rows_units, cols = {}, 1 -- how many keys wide each key and the longest row is
    for i, row in ipairs(self.KEYS) do
        local units, sum = {}, 0
        for j = 1, #row do
            local kc = row[j][self.keyboard_layer]
            units[j] = type(kc) == "table" and kc.width or row[j].width or row.width or 1
            sum = sum + units[j]
        end
        rows_units[i], cols = units, math.max(cols, sum)
    end
    self.key_q = Quantum.square(self.width, cols, Quantum.px(), Quantum.padding())
    local thumb_plan
    if self.thumb_arc then
        local ok_tk, ThumbKbd = pcall(require, "apps/kos/thumbkbd")
        if ok_tk and ThumbKbd.planGeometry then
            local win_w = (Screen.full_bb and Screen.full_bb:getWidth()) or Screen:getWidth()
            local win_h = (Screen.full_bb and Screen.full_bb:getHeight()) or Screen:getHeight()
            thumb_plan = ThumbKbd.planGeometry(win_w, win_h, self.KEYS, self.key_padding, self.padding, Screen:getDPI(), self.key_q)
            self.width = thumb_plan.width
            self.height = thumb_plan.height
        end
    end
    local ok_kp, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if not ok_kp then KbdPlace = nil end
    if KbdPlace and not thumb_plan and not KbdPlace.slot and KbdPlace.mode() == "reach" then
        return self:_addReachKeys(KbdPlace)
    end
    local split_gap = 0
    local mode = KbdPlace and not thumb_plan and not KbdPlace.slot and KbdPlace.mode()
    -- the red pointing stick at the outer side of one half (apps/kos/kbdstick)
    local ok_st, KbdStick = pcall(require, "apps/kos/kbdstick")
    self.stick_side, self.stick_w = nil, 0
    if mode == "split" or mode == "apart" then
        split_gap = mode == "apart" and math.floor(self.width * KbdPlace.SPLIT_GAP) or KbdPlace.splitGap(self.width, Screen:getDPI())
        if ok_st and self:_stickOn() and (mode == "apart" or KbdPlace.isWide(self.width, Screen:getDPI())) then -- a phone needs the width for keys: there it stands in the strip above them
            self.stick_side, self.stick_w = KbdStick.side(), KbdStick.width(Screen:getDPI())
        end
    end
    -- split (apps/kos/kbdplace): two halves at the bottom corners, nothing drawn between them
    local halves = split_gap > 0
    self.edge = (flat and mode ~= "floating" and 0 or Size.border.default) + self.padding -- a line only round a keyboard that floats
    local per_key -- q in the side of a key
    self.key_q, per_key = Quantum.square(self.width - split_gap - self.stick_w - (halves and 4 or 2) * self.edge, cols, Quantum.px(), Quantum.padding())
    local q = self.key_q
    if thumb_plan then per_key = math.floor((thumb_plan.key_w + self.key_padding) / q) end
    self.stick_w = math.floor(self.stick_w / q) * q
    self.key_side = per_key * q
    local keys_w = math.floor(cols * per_key + 1e-6) * q
    local strip = self:_headerRow((halves and math.floor(cols * per_key / 2) * q + (self.stick_side == "left" and self.stick_w or 0)
        or thumb_plan and self.width - 2 * self.edge or keys_w) - 2 * self.key_padding)
    if strip and self.glass then require("apps/kos/keyblur").clear(strip) end -- before its pictures are drawn
    local strip_h = strip and math.ceil((strip:getSize().h + self.key_padding) / q) * q or 0
    if strip then
        strip = CenterContainer:new{ dimen = Geom:new{ w = strip:getSize().w, h = strip_h - self.key_padding }, strip }
    end
    -- as high as wide, lower only where the screen is not high enough
    local high = math.min(per_key, math.floor(((self.room_h or self.height) - strip_h - 2 * self.edge) / #self.KEYS / q))
    if G_reader_settings:isTrue("keyboard_key_compact") then high = math.floor(0.75 * high) end
    local base_key_height = thumb_plan and thumb_plan.key_h or math.max(1, high) * q - self.key_padding
    if not thumb_plan then
        self.height = strip_h + #self.KEYS * (base_key_height + self.key_padding) + self.key_padding + 2 * self.edge
        if not halves then self.width = keys_w + self.key_padding + 2 * self.edge end
    end
    self.key_h = base_key_height
    -- letters no larger than their key has room for, also at a large zoom
    self.label_size = math.max(6, math.min(self.scaled_label_size or DEFAULT_LABEL_SIZE,
        math.floor(0.5 * math.min(per_key * q, base_key_height) / Screen:scaleBySize(100) * 100)))
    local h_key_padding = HorizontalSpan:new{width = self.key_padding}
    local v_key_padding = VerticalSpan:new{width = self.key_padding}
    local vertical_group = VerticalGroup:new{ allow_mirroring = false, align = thumb_plan and "left" or "center" }
    if halves then vertical_group.align = "left" end -- each half hugs its own screen edge
    local right_vgroup = halves and VerticalGroup:new{ allow_mirroring = false, align = "right" } or nil
    if strip then
        table.insert(vertical_group, strip)
        table.insert(vertical_group, v_key_padding)
        -- the right half's rows start as low as the left half's, under the strip; that strip is its grip ⠿
        if right_vgroup then
            local high = math.max(1, strip_h - self.key_padding)
            local grip = CenterContainer:new{
                is_key = true,
                dimen = Geom:new{ w = Screen:scaleBySize(40), h = high },
                TextWidget:new{ text = "⠿", face = Font:getFace("cfont", 16), fgcolor = Blitbuffer.COLOR_DARK_GRAY },
            }
            if self:_stickOn() and not self.stick_side and KbdStick.side() == "right" then
                local row = HorizontalGroup:new{ allow_mirroring = false, align = "center", grip }
                for _i, w in ipairs(self:_stickPair(self.key_side, high, "right")) do table.insert(row, w) end
                if self.glass then require("apps/kos/keyblur").clear(row) end
                grip = row
            end
            table.insert(right_vgroup, grip)
            table.insert(right_vgroup, VerticalSpan:new{ width = self.key_padding })
        end
    end
    for i = 1, #self.KEYS do
        local horizontal_group = HorizontalGroup:new{ allow_mirroring = false }
        local left_group = horizontal_group
        local right_group = halves and HorizontalGroup:new{ allow_mirroring = false } or nil
        local layout_horizontal = {}
        local rplan = thumb_plan and thumb_plan.rows[i]
        if rplan and rplan.left_pad > 0 then
            table.insert(horizontal_group, HorizontalSpan:new{ width = rplan.left_pad })
        end
        local split_after
        local widths, q_widths = rows_units[i], nil
        do
            for j = 1, #widths do -- split: room is short, the space bar is the first key to give some back (masih 2026-12-23)
                local kc = self.KEYS[i][j][self.keyboard_layer]
                if halves and widths[j] > 1.5 and (type(kc) == "table" and kc[1] or kc) == " " then widths[j] = 1.5 end
            end
            q_widths = Quantum.edges(widths, per_key)
            split_after = split_gap > 0 and #widths > 1 and KbdPlace.splitIndex(widths) or nil
        end
        for j = 1, #self.KEYS[i] do
            local key
            local key_chars = self.KEYS[i][j][self.keyboard_layer]
            local label
            local alt_label
            if type(key_chars) == "table" then
                key = key_chars[1]
                label = key_chars.label
                alt_label = key_chars.alt_label
            else
                key = key_chars
                key_chars = nil
            end
            local key_width = (rplan and rplan.key_widths and rplan.key_widths[j]) or q_widths[j] * q - self.key_padding
            local key_height = base_key_height
            label = label or self.KEYS[i][j].label or key
            if label == "" and self.shiftmode and (not self.release_shift or self.symbolmode) then
                key = label
                label = "" -- capslock symbol
            end
            local virtual_key = VirtualKey:new{
                key = key,
                key_chars = key_chars,
                icon = self.KEYS[i][j].icon,
                label = label,
                alt_label = alt_label,
                bold = self.KEYS[i][j].bold,
                keyboard = self,
                row_idx = i,
                col_idx = j,
                width = key_width,
                height = key_height,
            }
            if not virtual_key.key_chars and label ~= "" then
                virtual_key.swipe_callback = nil
            end
            if right_group and split_after and j == split_after + 1 then horizontal_group = right_group end
            table.insert(horizontal_group, virtual_key)
            table.insert(layout_horizontal, virtual_key)
            if j ~= #self.KEYS[i] then
                if rplan and rplan.center_gap > 0 and j == rplan.split_after then
                    table.insert(horizontal_group, HorizontalSpan:new{ width = self.key_padding + rplan.center_gap })
                elseif split_after and j == split_after then
                    if not right_group then -- (halves: the gap is between the two frames)
                        table.insert(horizontal_group, HorizontalSpan:new{ width = self.key_padding + split_gap })
                    end
                else
                    table.insert(horizontal_group, h_key_padding)
                end
            end
        end
        if rplan and rplan.right_pad > 0 then
            table.insert(horizontal_group, HorizontalSpan:new{ width = rplan.right_pad })
        end
        if halves and self.stick_w > 0 then -- the stick's strip at the outer side of its half
            local stick_span = HorizontalSpan:new{ width = self.stick_w }
            if self.stick_side == "left" then table.insert(left_group, 1, stick_span)
            else table.insert(right_group, stick_span) end
        end
        table.insert(vertical_group, left_group)
        if right_vgroup then table.insert(right_vgroup, right_group) end
        table.insert(self.layout, layout_horizontal)
        if i ~= #self.KEYS then
            table.insert(vertical_group, v_key_padding)
            if right_vgroup then table.insert(right_vgroup, v_key_padding) end
        end
    end
    if halves then return self:_placeHalves(vertical_group, right_vgroup, KbdPlace) end

    local keyboard_frame = FrameContainer:new{
        margin = 0,
        bordersize = self.glass and 0 or self.edge - self.padding, -- glass: nothing is seen where no key is
        -- no line round the keyboard either, except when it floats
        color = self:_paper() == Blitbuffer.COLOR_WHITE and not (KbdPlace and KbdPlace.mode() == "floating") and Blitbuffer.COLOR_WHITE or nil,
        background = not self.glass and self:_paper() or nil,
        radius = 0,
        padding = self.glass and self.edge or self.padding,
        allow_mirroring = false,
        CenterContainer:new{
            dimen = Geom:new{
                w = self.width - 2*self.edge,
                h = self.height - 2*self.edge,
            },
            vertical_group,
        }
    }
    -- Point our top-level dimen to the relevant widget, keyboard_frame
    keyboard_frame.dimen = keyboard_frame:getSize()
    self.dimen = keyboard_frame.dimen
    local BendKeys = require("apps/kos/bendkeys")
    local function bend(x, y, o) -- the keys of the flat keyboard at x, y go where its bent space takes them: the box they fill, or nil
        local e, d = self.edge, self.dimen
        local keys, strip = BendKeys.rows(vertical_group, x + e, y + e, d.w - 2 * e, d.h - 2 * e)
        local r = KbdPlace and BendKeys.lay(self, { { x = x, y = y, w = d.w, h = d.h, keys = keys, strip = strip, now = o.now } }, o)
        return r and r[1]
    end
    local sw, sh = require("ui/dock").size()
    local at -- top-left corner when the keyboard is not at the bottom
    if KbdPlace and KbdPlace.slot then
        local r = KbdPlace.slot
        at = { x = r.x + math.floor((r.w - self.dimen.w) / 2), y = r.y + r.h - self.dimen.h }
    elseif KbdPlace and KbdPlace.mode() == "floating" then
        local r = self.float_live or KbdPlace.floatRect(sw, sh, self.dimen.h, KbdPlace.floatFrac())
        r.w, r.h = self.dimen.w, self.dimen.h
        self.float_rect = r
        at = { x = r.x, y = r.y }
    end
    if at then
        self[1] = WidgetContainer:new{
            dimen = Screen:getSize(),
            keyboard_frame,
        }
        self.placement_at = at
        local keyboard = self
        self[1].paintTo = function(container, bb, x, y)
            local p = keyboard.placement_at or at
            container[1]:paintTo(bb, x + p.x, y + p.y)
        end
        self.placement_rect = { x = at.x, y = at.y, w = self.dimen.w, h = self.dimen.h }
        local floats, d_w, d_h = not KbdPlace.slot, self.dimen.w, self.dimen.h
        local r = bend(at.x, at.y, { kind = "floating", moves = floats, slot = KbdPlace.slot, now = floats and function()
            local p, o = self.placement_at, self.placement_from or at
            return { x = at.x + p.x - o.x, y = at.y + p.y - o.y }
        end })
        if r then
            self.dimen = Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h }
            self.placement_rect = { x = r.x, y = r.y, w = r.w, h = r.h }
            if self.float_rect and floats then -- dragged: neither what is seen nor the flat keyboard it is measured by leaves the screen
                local x, y = math.min(r.x, at.x), math.min(r.y, at.y)
                self.float_rect = { x = x, y = y, w = math.max(r.x + r.w, at.x + d_w) - x, h = math.max(r.y + r.h, at.y + d_h) - y,
                    flat = { x = at.x - x, y = at.y - y, w = d_w, h = d_h } }
                self.placement_at, self.placement_from = { x = x, y = y }, { x = x, y = y }
            end
        end
    else
        local size = Geom:new{ w = sw, h = sh }
        if KbdPlace then size.h = size.h - KbdPlace.barHeight() end
        sh = size.h
        self[1] = BottomContainer:new{
            dimen = size,
            keyboard_frame,
        }
        local kx = math.floor((sw - self.dimen.w) / 2)
        if KbdPlace and self.dimen.w < sw then
            local hand = self.dimen.w < sw * 0.9 and require("apps/kos/ui/focus").hand() -- for one hand on a wide screen: at its side
            kx = hand == "left" and 0 or hand == "right" and sw - self.dimen.w or kx
            local keyboard = self
            self[1].paintTo = function(container, bb, x, y)
                local top = y + container.dimen.h - keyboard.dimen.h
                bb:paintRect(x, top, container.dimen.w, keyboard.dimen.h, keyboard:_paper())
                container[1]:paintTo(bb, x + kx, top)
            end
        end
        self.placement_rect = { x = kx, y = sh - self.dimen.h,
            w = self.dimen.w, h = self.dimen.h }
        local r = bend(kx, sh - self.dimen.h, { kind = "docked", docked = true })
        if r then
            self.dimen = Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h }
            self.placement_rect = r
        end
    end
    if KbdPlace then KbdPlace.announce(self, self.placement_rect) end
end

--- Reach keyboard (apps/kos/reachkeys): every key inside the area the thumb reaches, any shape,
-- none smaller than a fingertip; the least important keys wait behind "…".
local REACH_RANK = { [" "] = 1, [""] = 2, ["\n"] = 3, [""] = 4, ["⌥"] = 5, ["🌐"] = 7, ["←"] = 9, ["→"] = 9 }
function VirtualKeyboard:_addReachKeys(KbdPlace)
    local ReachKeys = require("apps/kos/reachkeys")
    local ok_sw, SwipeType = pcall(require, "apps/kos/swipetype")
    local sw, sh = require("ui/dock").size()
    local area = KbdPlace.reachArea(sw, sh, Screen:getDPI(),
        G_reader_settings:readSetting("keyboard_reach_area"), self.key_padding, KbdPlace.lift())
    local specs, list, count = {}, {}, 1
    for i = 1, #self.KEYS do
        for j = 1, #self.KEYS[i] do
            local key_chars = self.KEYS[i][j][self.keyboard_layer]
            local key, label, alt_label
            if type(key_chars) == "table" then
                key, label, alt_label = key_chars[1], key_chars.label, key_chars.alt_label
            else
                key, key_chars = key_chars, nil
            end
            label = label or self.KEYS[i][j].label or key
            local id = i .. ":" .. j
            count = count + 1
            local essential = REACH_RANK[key] or REACH_RANK[label]
            local group = (essential and essential <= 5) and "essential"
                or ((ok_sw and type(key) == "string" and #SwipeType.chars(key) == 1 and SwipeType.isLetter(key)) and "letter")
                or "other"
            specs[id] = { key = key, key_chars = key_chars, label = label, alt_label = alt_label, i = i, j = j }
            list[#list + 1] = { id = id, group = group, rank = essential or 8 }
        end
    end
    list[#list + 1] = { id = "mode", group = "essential", rank = 6 } -- the mode key: out of reach mode again
    if self:_stickOn() then
        list[#list + 1] = { id = "stick", group = "essential", rank = 6.1 }
        list[#list + 1] = { id = "close", group = "essential", rank = 6.2, beside = "stick" }
        count = count + 2
    end
    if self.has_tex_keys then list[#list + 1] = { id = "tex", group = "other", rank = 7 } end -- as in the strip of the other shapes
    local plan = ReachKeys.plan(area, list, { min_px = ReachKeys.minPx(Screen:getDPI()), gap = self.key_padding, q = self.key_q,
        count = count, page = self.reach_page }) -- every page has room for all keys, so the squares are the same on each
    self.reach_dropped, self.reach_page = plan.dropped, plan.page
    self.layout = { {} }
    local keys = {}
    local x0, y0, x1, y1 = math.huge, math.huge, 0, 0
    for _, k in ipairs(plan.keys) do
        local spec = specs[k.id]
        local vk
        if k.id == "mode" then
            vk = VirtualKey:new{ key = "", label = "◔", keyboard = self, row_idx = 1, col_idx = #keys + 1,
                width = k.w, height = k.h }
            vk.callback = function() KbdPlace.setMode(KbdPlace.nextMode("reach")) end
        elseif k.id == "stick" then
            vk = VirtualKey:new{ key = "", label = "", keyboard = self, row_idx = 1, col_idx = #keys + 1, width = k.w, height = k.h }
            vk.callback = function() self.stick:tap() end
            self:_isStick(vk)
        elseif k.id == "close" then
            vk = VirtualKey:new{ key = "", label = "✕", keyboard = self, row_idx = 1, col_idx = #keys + 1, width = k.w, height = k.h }
            vk.callback = function() self:putAway() end
        elseif k.id == "tex" then
            vk = VirtualKey:new{ key = "", label = "∑", keyboard = self, row_idx = 1, col_idx = #keys + 1, width = k.w, height = k.h }
            vk.callback = function() self:texPage(not self.tex_page) end
        elseif k.id == "more" or not spec then
            vk = VirtualKey:new{ key = "", label = plan.page > 1 and plan.page == plan.pages and not self.symbolmode and "abc" or "…", keyboard = self,
                row_idx = 1, col_idx = #keys + 1, width = k.w, height = k.h }
            vk.callback = function()
                self.reach_page = plan.page % plan.pages + 1
                self:addKeys()
                UIManager:setDirty("all", "ui")
            end
        else
            vk = VirtualKey:new{ key = spec.key, key_chars = spec.key_chars, label = spec.label,
                alt_label = spec.alt_label, icon = self.KEYS[spec.i][spec.j].icon, bold = self.KEYS[spec.i][spec.j].bold,
                keyboard = self, row_idx = spec.i, col_idx = spec.j, width = k.w, height = k.h }
            if not vk.key_chars and spec.label ~= "" then vk.swipe_callback = nil end
        end
        keys[#keys + 1] = { vk = vk, x = k.x, y = k.y }
        table.insert(self.layout[1], vk)
        x0, y0 = math.min(x0, k.x), math.min(y0, k.y)
        x1, y1 = math.max(x1, k.x + k.w), math.max(y1, k.y + k.h)
    end
    if #keys == 0 then x0, y0, x1, y1 = 0, sh, 0, sh end
    local box = plan.box -- all squares, also those that are empty on this page: the keyboard is always as big
    if box then x0, y0, x1, y1 = box.x, box.y, box.x + box.w, box.y + box.h end
    self.dimen = Geom:new{ x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
    self[1] = WidgetContainer:new{ dimen = Screen:getSize() }
    local BendKeys = require("apps/kos/bendkeys")
    local group = { x = x0, y = y0, w = x1 - x0, h = y1 - y0, keys = {} }
    for i, k in ipairs(keys) do group.keys[i] = { vk = k.vk, x = k.x, y = k.y, w = k.vk.width, h = k.vk.height } end
    local bent = BendKeys.lay(self, { group }, { kind = "reach" })
    if bent then
        local r = bent[1]
        self.dimen = Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h }
        self.placement_rect = { x = r.x, y = r.y, w = r.w, h = r.h }
        return KbdPlace.announce(self, self.placement_rect, nil)
    end
    self[1].paintTo = function(_, bb, x, y)
        for _, k in ipairs(keys) do k.vk:paintTo(bb, x + k.x, y + k.y) end
    end
    -- free() must reach the keys
    for _, k in ipairs(keys) do table.insert(self[1], k.vk) end
    self.placement_rect = { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
    KbdPlace.announce(self, self.placement_rect, nil)
end

--- Split keyboard: the two halves in frames of their own at the bottom corners. The middle is
-- not drawn at all, so what is under it stays visible (masih 2026-12-23); KbdPlace.get().gap is
-- that rectangle, for the touchpad and custom keys.
function VirtualKeyboard:_placeHalves(left_vgroup, right_vgroup, KbdPlace)
    local bg = self:_paper()
    local inner_h = self.height - 2*self.edge
    local function frame(group)
        local gs = group:getSize()
        return FrameContainer:new{
            margin = 0, bordersize = self.glass and 0 or self.edge - self.padding, background = not self.glass and bg or nil, color = bg, radius = 0,
            padding = self.glass and self.edge or self.padding, allow_mirroring = false,
            CenterContainer:new{ dimen = Geom:new{ w = gs.w, h = inner_h }, group },
        }
    end
    local left, right = frame(left_vgroup), frame(right_vgroup)
    local ls, rs = left:getSize(), right:getSize()
    local sw, full_h = require("ui/dock").size()
    local kh = math.max(ls.h, rs.h)
    local sh = full_h - (KbdPlace and KbdPlace.lift() or 0)
    local lr, rr
    if KbdPlace and KbdPlace.mode() == "apart" then -- each half where the person put it
        lr, rr = KbdPlace.apartRects(sw, full_h, { w = ls.w, h = ls.h }, { w = rs.w, h = rs.h },
            KbdPlace.apartFracSaved(), sh)
    else
        lr = { x = 0, y = sh - ls.h, w = ls.w, h = ls.h }
        rr = { x = sw - rs.w, y = sh - rs.h, w = rs.w, h = rs.h }
    end
    self.halves = { left = left, right = right }
    self.halves_rect = { left = lr, right = rr }
    self[1] = WidgetContainer:new{ dimen = Screen:getSize(), left, right }
    local groups = {}
    for i, side in ipairs{ "left", "right" } do
        local r = self.halves_rect[side]
        local keys, strip = require("apps/kos/bendkeys").rows(i == 1 and left_vgroup or right_vgroup, r.x + self.edge, r.y + self.edge, r.w - 2 * self.edge, r.h - 2 * self.edge)
        groups[i] = { x = r.x, y = r.y, w = r.w, h = r.h, keys = keys, strip = strip, now = function() return self.halves_rect[side] end }
    end
    local apart = KbdPlace and KbdPlace.mode() == "apart"
    local bent = KbdPlace and require("apps/kos/bendkeys").lay(self, groups, { kind = apart and "apart" or "split", moves = apart, stick = true })
    self.bent_halves = bent and { left = bent[1], right = bent[2] }
    if not bent then self[1].paintTo = function(_, bb, x, y)
        local hr = self.halves_rect
        left:paintTo(bb, x + hr.left.x, y + hr.left.y)
        right:paintTo(bb, x + hr.right.x, y + hr.right.y)
        self:_paintStick(bb, x, y)
    end end
    self:_halvesChanged(KbdPlace)
    local pr = self.placement_rect -- a copy: painting moves dimen
    self.dimen = Geom:new{ x = pr.x, y = pr.y, w = pr.w, h = pr.h }
    -- the touchpad with the person's own keys, unless something else took the middle
    local ok_pad, GapPad = pcall(require, "apps/kos/gappad")
    if ok_pad then GapPad.attach(self) end
    self:_layoutGapWidget()
    local paint_halves = self[1].paintTo
    self[1].paintTo = function(container, bb, x, y)
        paint_halves(container, bb, x, y)
        local g, w = self:_gapWidgetRect(), self.gap_widget
        if g and w then w:paintTo(bb, x + g.x, y + g.y) end
    end
    if KbdPlace then
        KbdPlace.announce(self, self.placement_rect, self.gap_rect, self.bent_halves or self.halves_rect, self.seam)
    end
end

--- After the halves were placed or moved: the box round both, and the free rectangle between them.
function VirtualKeyboard:_halvesChanged(KbdPlace)
    local halves = self.bent_halves or self.halves_rect -- bent: what the keys cover now
    local l, r = halves.left, halves.right
    -- the seam: an empty strip above the halves, over the whole box, where nothing is painted; the lens joins the
    -- page and the picture in the gap there (thread "Show content hidden behind the keyboard", 2026-12-27)
    self.seam = KbdPlace and KbdPlace.seamFor(math.max(l.h, r.h)) or 0
    local x, y = math.min(l.x, r.x), math.min(l.y, r.y)
    local top = math.max(0, y - self.seam)
    self.seam = y - top
    self.placement_rect = { x = x, y = top, w = math.max(l.x + l.w, r.x + r.w) - x, h = math.max(l.y + l.h, r.y + r.h) - top }
    if KbdPlace and (self.bent_halves or KbdPlace.mode() == "apart") then
        self.gap_rect = KbdPlace.apartGap(l, r)
    else
        local kh = math.max(l.h, r.h)
        self.gap_rect = KbdPlace and KbdPlace.gapRect(Screen:getWidth(), math.max(l.y + l.h, r.y + r.h), l.w, r.w, kh) or nil
    end
    if self.gap_rect and self.gap_rect.y == y then -- the gap starts at the seam's top too
        self.gap_rect = { x = self.gap_rect.x, y = top, w = self.gap_rect.w, h = self.gap_rect.h + self.seam, seam = self.seam }
    end
end

--- The red stick and the button that closes the keyboard, next to each other, in every shape of the keyboard (masih, 2027-01-01).
function VirtualKeyboard:_stickOn() return not self.no_stick and require("apps/kos/kbdstick").enabled() end

--- The two for a row above the keys: the button stands nearer to the edge of the screen.
function VirtualKeyboard:_stickPair(w, h, side)
    local cap = WidgetContainer:new{ is_key = true, dimen = Geom:new{ w = math.floor(1.5 * w / self.key_q) * self.key_q, h = h } }
    self:_isStick(cap)
    local close = require("ui/widget/button"):new{ icon = "kos.win.close", icon_width = Screen:scaleBySize(16), icon_height = Screen:scaleBySize(16),
        width = w, height = h - 2 * Size.padding.small, bordersize = 0, padding = Size.padding.small, show_parent = self,
        callback = function() self:putAway() end }
    self.close_key = close
    return side == "left" and { close, cap } or { cap, close }
end

--- `widget` is the stick from now on: where it is painted it can be touched.
function VirtualKeyboard:_isStick(widget)
    self.stick_cap = widget
    widget.paintTo = function(w, bb, x, y)
        w.dimen = Geom:new{ x = x, y = y, w = w.width or w.dimen.w, h = w.height or w.dimen.h }
        w.stands = w.dimen
        if w.width and not self.glass then bb:paintRect(x, y, w.width, w.height, self:_paper()) end -- among the keys it has their paper
        require("apps/kos/kbdstick").paintTo(bb, w.dimen)
    end
end

--- Puts the keyboard away. Where one is always open, that one goes too, or it would stand there again at once.
function VirtualKeyboard:putAway()
    local Rest = require("apps/kos/restkeyboard")
    if self.resting or Rest.wanted() then Rest.toggle() end
    if self.resting then return end
    local parent = self.inputbox.parent
    if parent and parent.onCloseKeyboard then parent:onCloseKeyboard() else self.inputbox:onCloseKeyboard() end
    if not self:isVisible() and parent and parent.onKeyboardClosed then parent:onKeyboardClosed() end
end

--- The strip beside a half: the stick, and the button below it.
function VirtualKeyboard:_paintStick(bb, x, y)
    local st, close = self:_stickRect()
    if not close then return end -- in a row or among the keys both paint themselves
    require("apps/kos/kbdstick").paintTo(bb, { x = x + st.x, y = y + st.y, w = st.w, h = st.h })
    local size = math.min(Screen:scaleBySize(16), close.w, close.h)
    if size > 0 then
        require("apps/kos/winstyle").paintIcon(bb, "resources/icons/mdlight/kos.win.close.svg",
            x + close.x + math.floor((close.w - size) / 2), y + close.y + math.floor((close.h - size) / 2), size)
    end
end

--- Where the red stick is now (screen px), or nil. Beside a half also where the button below it is.
function VirtualKeyboard:_stickRect()
    if self.stick_cap then return self.stick_cap.stands end -- nil until it is painted
    if not (self.halves_rect and self.stick_side and self.stick_w > 0) then return nil end
    local half = self.halves_rect[self.stick_side]
    local w = self.stick_w
    local inner = self.edge -- inside the half's frame
    local KbdStick = require("apps/kos/kbdstick")
    local room = { x = half.x + inner, y = half.y + inner, w = half.w - 2 * inner, h = half.h - 2 * inner }
    local st = KbdStick.rect(room, self.stick_side, self.key_h or w, w)
    return st, KbdStick.closeRect(st, room, self.key_h or w)
end

local function within(r, pos) return r and pos and pos.x >= r.x and pos.x < r.x + r.w and pos.y >= r.y and pos.y < r.y + r.h end

--- The touch of one finger on the stick goes straight to it, while nothing lies over the keyboard.
function VirtualKeyboard:_holdStick()
    if self._stick_hold or not self:_stickOn() then return end
    self.stick = self.stick or require("apps/kos/kbdstick"):new{ dpi = Screen:getDPI() }
    self._stick_hold = self.stick:hold(function(x, y)
        if not within(self:_stickRect(), { x = x, y = y }) then return false end
        for i = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[i].widget
            if w == self then return true end
            if not w.toast then return false end
        end
    end)
end

--- The stick by gestures: another finger is down too, or a program sends the touch. True when used.
function VirtualKeyboard:_stickGesture(ges)
    if not ges or not self:_stickOn() then return false end
    local kind, pos = ges.ges, ges.start_pos or ges.pos -- a pan's pos is where the finger is now
    local st, close = self:_stickRect()
    if within(close, pos) then
        if kind == "tap" then self:putAway() end
        return true
    end
    if not (self.stick_live or within(st, pos)) then return false end
    self.stick = self.stick or require("apps/kos/kbdstick"):new{ dpi = Screen:getDPI() }
    if (kind == "pan" or kind == "hold_pan") and ges.relative then
        self.stick_live = true
        self.stick:push(ges.relative.x, ges.relative.y)
    elseif kind == "pan_release" or kind == "hold_release" or kind == "swipe" then
        self.stick_live = nil
        self.stick:release()
    elseif kind == "tap" then
        self.stick:tap()
    end
    return true
end

--- Touches on the split or apart keyboard that are not typing: a half dragged by its top strip.
-- True when used.
function VirtualKeyboard:_halfGesture(ges)
    if not (ges and self.halves_rect) then return false end
    local KbdPlace = require("apps/kos/kbdplace")
    local kind, pos = ges.ges, ges.start_pos or ges.pos -- a pan's pos is where the finger is now
    -- a half's top strip: drag the half
    if self.half_drag or kind == "pan" then
        local side
        if self.half_drag then side = self.half_drag.side
        else
            for _, s in ipairs({ "left", "right" }) do
                local r = self.halves_rect[s]
                local b = self.bent and self.bent.groups[s == "left" and 1 or 2]
                if b and b.strip then r = b.strip end -- bent: it stands above the keys, wherever they are
                local top = { x = r.x, y = r.y, w = r.w, h = math.max(Screen:scaleBySize(24), (self.key_h or 0) * 0.6) }
                if within(top, pos) then side = s end
            end
        end
        if not side then return false end
        if kind == "pan" and ges.relative then
            if not self.half_drag then
                local o = self.halves_rect[side]
                self.half_drag = { side = side, origin = { x = o.x, y = o.y, w = o.w, h = o.h } }
            end
            local o = self.half_drag.origin
            local other = self.halves_rect[side == "left" and "right" or "left"]
            self.halves_rect[side] = KbdPlace.keepApart({ x = o.x + ges.relative.x, y = o.y + ges.relative.y, w = o.w, h = o.h },
                other, Screen:getWidth(), Screen:getHeight())
            self:_halvesChanged(KbdPlace)
            UIManager:setDirty("all", "fast")
            return true
        elseif kind == "pan_release" or (kind == "swipe" and self.half_drag) then
            self.half_drag = nil
            local hr = self.halves_rect
            KbdPlace.saveApart(hr.left, hr.right, Screen:getWidth(), Screen:getHeight())
            if KbdPlace.mode() ~= "apart" then
                KbdPlace.setMode("apart")
            else
                self:initLayer(self.keyboard_layer) -- rebuild once, at the saved place
                UIManager:setDirty("all", "ui")
            end
            return true
        end
        return true
    end
    return false
end

--- A widget for the split keyboard's free middle (the touchpad and custom keys, apps/kos/gappad):
-- painted in KbdPlace.get().gap, gets the touches that begin there first. nil takes it away.
-- The widget is told widget:setSize(w, h) when the gap changes and widget:setTarget(inputbox)
-- for the field the keyboard types into (both optional).
function VirtualKeyboard:setGapWidget(widget)
    self.gap_widget = widget
    if widget then
        widget.show_parent = widget.show_parent or self
        self:_layoutGapWidget()
    end
    UIManager:setDirty("all", "ui")
end

--- The gap without the seam at its top: where the widget in the gap (touchpad, own keys) goes.
function VirtualKeyboard:_gapWidgetRect()
    local g = self.gap_rect
    if not g then return nil end
    local s = g.seam or 0
    return { x = g.x, y = g.y + s, w = g.w, h = g.h - s }
end

function VirtualKeyboard:_layoutGapWidget()
    local w, g = self.gap_widget, self:_gapWidgetRect()
    if not (w and g) then return end
    if w.setSize then w:setSize(g.w, g.h) end
    if w.setTarget then w:setTarget(self.inputbox) end
    w.dimen = Geom:new{ x = g.x, y = g.y, w = g.w, h = g.h }
end

--- The phone's own keyboard (apps/kos/systeminput): opens it for this keyboard's field.
function VirtualKeyboard:openSystemInput()
    local ok, SystemInput = pcall(require, "apps/kos/systeminput")
    if not (ok and self.inputbox) then return false end
    return SystemInput.open(self.inputbox, { hint = self.inputbox.hint, keyboard = self })
end

--- The handle on top of the keys (apps/kos/kbdplace): ⠿ drag it to move or float the keyboard,
-- the phone-keyboard field, and the mode buttons ▁ docked, ⫼ split, ⧉ floating.
-- G_reader_settings "keyboard_handle" = false hides the handle (the phone strip stays).
local PHONE = "⌨"
function VirtualKeyboard:_headerButton(inner_w) -- the width of a button there, and the whole height
    local Quantum = require("apps/kos/ui/quantum")
    return self.key_q * math.floor(math.max(Screen:scaleBySize(28), math.floor((inner_w or 0) * 0.09)) / self.key_q),
        math.floor(math.min(Quantum.rows(1), self.key_side or math.huge) / self.key_q) * self.key_q
end

function VirtualKeyboard:_headerRow(inner_w)
    local ok_kp, KbdPlace = pcall(require, "apps/kos/kbdplace")
    local btn_w, btn_h = self:_headerButton(inner_w)
    local pair, side = nil, require("apps/kos/kbdstick").side()
    local right_half = ok_kp and not KbdPlace.slot and not self.thumb_arc and (KbdPlace.mode() == "split" or KbdPlace.mode() == "apart") and side == "right"
    if self:_stickOn() and not self.stick_side and not right_half then -- else they stand beside a half, or over the right one
        pair = self:_stickPair(btn_w, btn_h, side)
        inner_w = inner_w - pair[1]:getSize().w - pair[2]:getSize().w
    end
    local function with(row)
        if not pair then return row end
        local both = HorizontalGroup:new{ allow_mirroring = false, align = "center", row or HorizontalSpan:new{ width = inner_w } }
        for i, w in ipairs(pair) do table.insert(both, side == "left" and i or #both + 1, w) end
        return both
    end
    if not ok_kp or G_reader_settings:isFalse("keyboard_handle") then
        return with(self:_systemInputStrip(inner_w))
    end
    local Button = require("ui/widget/button")
    local fs = math.max(10, math.floor((self.scaled_label_size or DEFAULT_LABEL_SIZE) * 0.7))
    local current = KbdPlace.slot and "slot" or KbdPlace.mode()
    -- Windows 11 glyphs from the Windows look (resources/icons/mdlight/kos.win.kbd.*), the characters otherwise
    local win_look = G_reader_settings:nilOrTrue("kos_win_look")
    local icon_px = Screen:scaleBySize(18)
    local function iconFor(mode)
        if not (win_look and mode) then return nil end
        local name = "kos.win.kbd." .. mode
        for _, ext in ipairs({ ".svg", ".png" }) do
            if lfs.attributes("resources/icons/mdlight/" .. name .. ext, "mode") == "file" then return name end
        end
    end
    local function small(text, callback, mode, icon_mode, name)
        local icon = name or iconFor(icon_mode or mode)
        return Button:new{
            text = not icon and text or nil,
            icon = icon,
            icon_width = icon and icon_px or nil,
            icon_height = icon and icon_px or nil,
            width = btn_w,
            height = btn_h - 2 * Size.padding.small, -- as high as every row, not higher than a key
            bordersize = 0,
            padding = Size.padding.small,
            text_font_size = fs,
            text_font_bold = mode ~= nil and mode == current,
            enabled = mode == nil or (mode ~= current and current ~= "slot"),
            show_parent = self,
            callback = callback,
        }
    end
    local grip = small("⠿", function()
        if current ~= "slot" then KbdPlace.setMode(KbdPlace.nextMode(current)) end
    end)
    -- one key for the mode, a toggle that steps docked -> split -> floating (masih 2026-12-23:
    -- no three buttons for states; the room goes to the word suggestions). It shows the mode in force.
    local glyph = { docked = "▁", split = "⫼", apart = "⫴", floating = "⧉", reach = "◔", slot = "▣" }
    local mode_key = small(glyph[current] or "▁", function()
        if current ~= "slot" then KbdPlace.setMode(KbdPlace.nextMode(current)) end
    end, nil, current ~= "slot" and current or nil)
    local modes = { mode_key }
    if self.has_tex_keys then -- ∑: straight to the LaTeX and own keys, and back
        table.insert(modes, 1, small((self.tex_page and (self._tex_pages or 1) > 1)
            and ("∑" .. self.tex_page .. "/" .. self._tex_pages) or "∑", function() self:texPage(not self.tex_page) end))
    end
    local BendKeys = require("apps/kos/bendkeys")
    if BendKeys.shaped() then -- the keys were moved by hand: the last pull back; held: all of them
        local undo = small("↶", function() BendKeys.change(BendKeys.undo) end, nil, nil, win_look and "kos.key.undo")
        undo.hold_callback = function() BendKeys.change(BendKeys.flat) end
        table.insert(modes, 1, undo)
    end
    local middle_w = inner_w - (1 + #modes) * btn_w
    local middle = self:_systemInputStrip(middle_w)
    if self:_swipeOn() then -- word suggestions (apps/kos/swipetype.lua) next to the phone-keyboard strip
        local strip_w = middle and math.floor(middle_w * 0.35) or 0
        if middle then
            middle = self:_systemInputStrip(strip_w)
            if middle.text == PHONE then strip_w = btn_w middle = self:_systemInputStrip(strip_w) end -- the rest is for the words
        end
        local group = HorizontalGroup:new{ allow_mirroring = false, align = "center" }
        self._sugg = { group = group, width = middle_w - strip_w, height = grip:getSize().h, btn_fs = fs }
        self:_fillSuggestions(self._sugg_words or {})
        local both = HorizontalGroup:new{ allow_mirroring = false, align = "center" }
        if middle then table.insert(both, middle) end
        table.insert(both, group)
        middle = both
    else
        self._sugg = nil
    end
    local row = HorizontalGroup:new{ allow_mirroring = false, align = "center" }
    table.insert(row, grip)
    table.insert(row, middle or HorizontalSpan:new{ width = middle_w })
    for _, b in ipairs(modes) do table.insert(row, b) end
    local handle = InputContainer:new{ keyboard = self, row }
    -- A pan is seen only after 35 dp, and by then the finger has left this low strip: what counts is where it began.
    -- A quick one ends as a swipe.
    local function range() return Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } end
    handle.ges_events = {
        PanHandle = { GestureRange:new{ ges = "pan", range = range } },
        PanReleaseHandle = { GestureRange:new{ ges = "pan_release", range = range } },
        SwipeHandle = { GestureRange:new{ ges = "swipe", range = range } },
    }
    handle.onPanHandle = function(_, _, ges)
        local from, grip = ges.start_pos or ges.pos, self.grip
        if not grip or grip.x ~= from.x or grip.y ~= from.y then
            self.grip, self.drag = handle.dimen and handle.dimen:contains(from) and from or nil, nil
        end
        return self.grip and self:_dragTo(ges)
    end
    handle.onPanReleaseHandle = function()
        if self.grip then self.grip = nil return self:_dragEnd() end
    end
    handle.onSwipeHandle = handle.onPanReleaseHandle
    return with(handle)
end

--- Dragging the handle: up from docked/split floats the keyboard; a floating one follows the finger.
function VirtualKeyboard:_dragTo(ges)
    local KbdPlace = require("apps/kos/kbdplace")
    if KbdPlace.slot or not ges.relative then return true end
    if KbdPlace.mode() ~= "floating" then
        if ges.relative.y < -Screen:scaleBySize(40) then
            self.drag = nil
            KbdPlace.setMode("floating")
        end
        return true
    end
    if not self.drag then
        self.drag = { origin = self.float_rect }
        if not self.drag.origin then self.drag = nil return true end
    end
    local r = KbdPlace.moved(self.drag.origin, ges.relative.x, ges.relative.y,
        Screen:getWidth(), Screen:getHeight())
    self.float_live = r
    self.placement_at = { x = r.x, y = r.y } -- just moves the painted keyboard, no rebuild
    self.placement_rect = { x = r.x, y = r.y, w = r.w, h = r.h }
    UIManager:setDirty("all", "fast")
    return true
end

function VirtualKeyboard:_dragEnd()
    local KbdPlace = require("apps/kos/kbdplace")
    local live = self.float_live
    self.drag, self.float_live = nil, nil
    if not live then return true end
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local flat = self.bent and self.float_rect.flat
    if flat then live = { x = live.x + flat.x, y = live.y + flat.y, w = flat.w, h = flat.h } end
    if KbdPlace.shouldSnap(live, sh) then
        KbdPlace.setMode("docked")
    else
        KbdPlace.saveFloat(live, sw, sh)
        self:initLayer(self.keyboard_layer) -- rebuild once, at the saved place
        UIManager:setDirty("all", "ui")
    end
    return true
end

--- A field-like strip on top of the keys: tap it to type with the phone's keyboard.
-- Only where the launcher has the bridge, and unless turned off (keyboard_system_ime_strip).
function VirtualKeyboard:_systemInputStrip(width)
    local ok, SystemInput = pcall(require, "apps/kos/systeminput")
    if not (ok and SystemInput.showStrip() and SystemInput.available()) then return nil end
    local Button = require("ui/widget/button")
    local _ = require("gettext")
    local function strip(text) return Button:new{
        text = text,
        align = text == PHONE and "center" or "left",
        width = width,
        bordersize = text == PHONE and 0 or Size.border.thin,
        radius = Size.radius.button,
        padding = Size.padding.small,
        text_font_size = math.max(12, math.floor((self.scaled_label_size or DEFAULT_LABEL_SIZE) * 0.7)),
        avoid_text_truncation = false,
        text_font_bold = false,
        show_parent = self,
        callback = function() self:openSystemInput() end,
    } end
    local whole = strip(PHONE .. "  " .. _("Phone keyboard…"))
    if not whole.label_widget:isTruncated() then return whole end
    whole:free()
    return strip(PHONE) -- the sign alone where the words have no room
end

function VirtualKeyboard:activateInlineAlternates(origin_key)
    local ok_tk, ThumbKbd = pcall(require, "apps/kos/thumbkbd")
    if not ok_tk or not ThumbKbd.inlineAlternates or not self.layout then
        return false
    end
    local r0, c0 = origin_key.row_idx, origin_key.col_idx
    if not r0 or not c0 then return false end
    local boxes = {}
    for r = 1, #self.layout do
        boxes[r] = {}
        for c = 1, #self.layout[r] do
            local vk = self.layout[r][c]
            local d = (vk and vk.dimen) or { x = 0, y = 0, w = vk and vk.width or 40, h = vk and vk.height or 40 }
            boxes[r][c] = { x = d.x or 0, y = d.y or 0, w = d.w or 40, h = d.h or 40 }
        end
    end
    local plan = ThumbKbd.inlineAlternates(
        boxes, r0, c0, origin_key.key_chars,
        Screen:getWidth(), Screen:getHeight(), Screen:getDPI()
    )
    if not plan or not plan.slots or #plan.slots == 0 then
        return false
    end
    local function restore()
        self._inline_alt_active = nil
        self:initLayer(self.keyboard_layer)
        self:_refresh(false)
    end
    self._inline_alt_active = true
    -- Morph origin key into an in-reach cancel/original tap target
    origin_key.label = "✕ " .. tostring(origin_key.label or origin_key.key or "")
    origin_key.alt_label = nil
    origin_key.icon = nil
    origin_key:init()
    origin_key[1].background = Blitbuffer.COLOR_LIGHT_GRAY
    origin_key.callback = restore
    origin_key.hold_callback = restore

    for _i, slot in ipairs(plan.slots) do
        local vk = self.layout[slot.row] and self.layout[slot.row][slot.col]
        if vk then
            vk.key = slot.key
            vk.label = tostring(slot.label or slot.key)
            vk.alt_label = "·"
            vk.icon = nil
            vk.bold = true
            vk:init()
            vk[1].background = Blitbuffer.COLOR_GRAY_E
            vk.callback = function()
                if slot.func then
                    slot.func()
                elseif slot.key then
                    self:addChar(tostring(slot.key))
                end
                restore()
            end
            vk.hold_callback = restore
        end
    end
    self:_refresh(false)
    return true
end

function VirtualKeyboard:setLayer(key)
    if key == "Shift" then
        self.shiftmode = not self.shiftmode
    elseif key == "Sym" or key == "ABC" then
        self.symbolmode = not self.symbolmode
        self.reach_page = nil -- other keys: from their first page
    elseif key == "Äéß" then
        self.umlautmode = not self.umlautmode
    end
    if self.tex_page and key == "Shift" and (self._tex_pages or 1) > 1 then -- ⇧ turns the ∑ page
        return self:texPage(self.tex_page % self._tex_pages + 1)
    end
    self:initLayer()
    if self.tex_page then -- ⌥ (or ⇧ with one page) leaves the LaTeX page for the letters
        self.tex_page = nil
        self.KEYS = self._plain_keys
        self:initLayer(2)
    end
    self:_refresh(false)
end

--- ∑ on (true = page 1, or a page number): the LaTeX and own keys; off: the keyboard as it was (letters).
function VirtualKeyboard:texPage(on)
    local page = on and self.has_tex_keys and math.max(1, math.min(tonumber(on) or 1, self._tex_pages or 1)) or nil
    if page and page ~= self.tex_page then self._tex_rows = self._tex_page_of(page) end
    self.tex_page, self.reach_page = page, nil
    self.KEYS = self.tex_page and self._tex_rows or self._plain_keys
    self:initLayer(self.tex_page and 3 or 2)
    self:_refresh(false)
end

--- The editor of an own key (apps/kos/texkeys.lua): `vkey` nil = a new key, else an own key to change or remove.
-- Returns false when `vkey` is not an own key.
function VirtualKeyboard:texKeyEdit(vkey)
    local TexKeys = require("apps/kos/texkeys")
    local index = vkey and TexKeys.ownIndex(vkey.label, vkey.key)
    if vkey and not index then return false end
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local _ = require("gettext")
    local dialog
    local function done(label, text)
        local own = TexKeys.own()
        TexKeys.save(TexKeys.edit(own, index, label, text))
        UIManager:close(dialog)
    end
    local buttons = { {
        { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
        { text = "‸ " .. _("cursor"), callback = function()
            local field = dialog.input_fields and dialog.input_fields[2]
            if field then field:addChars(TexKeys.CURSOR) end
        end },
    } }
    if index then
        table.insert(buttons[1], { text = _("Remove"), callback = function() done(nil, nil) end })
    end
    table.insert(buttons[1], { text = _("Save"), is_enter_default = true, callback = function()
        local f = dialog:getFields()
        if f[1] ~= "" and f[2] ~= "" then done(f[1], f[2]) end
    end })
    dialog = MultiInputDialog:new{
        title = index and _("Change own key") or _("New own key"),
        fields = {
            { text = vkey and vkey.label or "", hint = _("Name on the key, e.g. lim t→∞") },
            { text = vkey and vkey.key or "", hint = _("Text it types; ‸ is where the cursor goes") },
        },
        buttons = buttons,
    }
    -- This keyboard makes room for the dialog's own. The field may be laid out again meanwhile, so the
    -- keyboard that comes back when the dialog is gone, however it closed, is the one the field has then.
    local input, page = self.inputbox, self.tex_page
    self:hideKeyboard()
    local closed = dialog.onCloseWidget
    dialog.onCloseWidget = function(d)
        UIManager:nextTick(function()
            local field = input and input.parent and input.parent._input_widget or input
            local kb = field and field.keyboard
            if not kb then return end
            kb:init()
            kb:texPage(page)
            field:onShowKeyboard()
        end)
        return closed(d)
    end
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return true
end

function VirtualKeyboard:addChar(key)
    logger.dbg("add char", key)
    if self.tex_page and key == "\1texkey+" then return self:texKeyEdit(nil) end -- + : a new own key
    -- a LaTeX or own key: its text, then the cursor goes back to where typing goes on (apps/kos/texkeys.lua)
    if type(key) == "string" and (key:find("‸", 1, true) or (self.tex_page and self.keyboard_layer == 3 and #key > 1)) then
        local text, back = require("apps/kos/texkeys").split(key)
        self._forms_after = nil
        if self._sw_last or (self._sw_typed and self._sw_typed ~= "") then self:_wordFinish() end -- the word ends here
        self.inputbox:addChars(text)
        for _ = 1, back do self.inputbox:leftChar() end
        return
    end
    self:_wordAddChar(key)
    self.inputbox:addChars(key)
end

function VirtualKeyboard:delChar()
    logger.dbg("delete char")
    if self:_wordDelChar() then return end
    -- one Backspace deletes a whole emoji, also one made of several characters (skin tone, family, flag)
    local ib = self.inputbox
    local ok, WordForms = pcall(require, "apps/kos/wordforms")
    local n = (ok and ib.charlist and ib.charpos) and WordForms.lastCluster(ib.charlist, ib.charpos) or 1
    self._forms_after = nil
    for _ = 1, math.max(1, n) do ib:delChar() end
end

---------------------------------------------------------------- swipe typing and suggestions

--- On unless switched off, and only for layouts with a word list (en, fa, de, it).
function VirtualKeyboard:_swipeOn()
    if G_reader_settings:isFalse("keyboard_swipe_typing") then return false end
    -- what is written is learnt and synced with Q, so never a password: not when it is shown either
    -- (text_type is "text" then), and not in the terminal, where a prompt can ask for one.
    -- The terminal is told apart by min_buffer_size (as InputText does): strike_callback is set by
    -- every InputDialog, so it would switch swipe typing off everywhere.
    local ib = self.inputbox
    if ib and (ib.text_type == "password" or ib.is_password_type or ib.min_buffer_size ~= nil) then return false end
    local ok, SwipeType = pcall(require, "apps/kos/swipetype")
    if not ok then return false end
    local lang = tostring(self:getKeyboardLayout() or ""):sub(1, 2)
    return SwipeType.LANGS[lang] == true
end

--- Other forms of a word (apps/kos/wordforms.lua: emojis, masih's own forms): the maps, or nil where they don't belong.
-- Never in passwords or the terminal (as swipe typing) nor in a monospace field, where code is written.
function VirtualKeyboard:_formMaps()
    if not self._sugg then return nil end
    local ok, WordForms = pcall(require, "apps/kos/wordforms")
    if not ok or not WordForms.suggestOn() then return nil end
    local ib = self.inputbox
    if not ib or ib.no_word_forms then return nil end
    local face = ib.face and tostring(ib.face.realname or ib.face.orig_font or "")
    if face and face:lower():find("mono") then return nil end
    local maps, lang = WordForms.maps(self:getKeyboardLayout())
    return maps, lang, WordForms
end

--- The letters just before the cursor: a keyboard that is new to a field (Search opens again for each result) goes on with its word.
local function lettersBefore(ib, isLetter)
    local chars, from = ib.charlist, ib.charpos
    if type(chars) ~= "table" or type(from) ~= "number" then return "" end
    local till = from - 1
    while from > 1 and chars[from - 1] and isLetter(chars[from - 1]) do from = from - 1 end
    return table.concat(chars, "", from, till)
end

--- The text just before the cursor, as code points: does it end with `chars`?
local function endsWith(ib, chars)
    local p = ib.charpos or 1
    if p - 1 < #chars then return false end
    for k = 1, #chars do
        if ib.charlist[p - 1 - #chars + k] ~= chars[k] then return false end
    end
    return true
end

local function replaceBefore(ib, count, with)
    for _ = 1, count do ib:delChar() end
    if with ~= "" then ib:addChars(with) end
end

--- The swaps made in this text field, for the eye.
local function swapsOf(ib)
    ib._word_forms = ib._word_forms or { swaps = {}, words_shown = false }
    return ib._word_forms
end

function VirtualKeyboard:_wordModel()
    if not self:_swipeOn() then return nil end
    return require("apps/kos/swipetype").model(self:getKeyboardLayout())
end

--- Letter keys of the current layer: char -> centre and width (screen coordinates).
function VirtualKeyboard:_letterKeys()
    local SwipeType = require("apps/kos/swipetype")
    local keys = {}
    for _, row in ipairs(self.layout or {}) do
        for _, k in ipairs(row) do
            local d = k.dimen
            local c = k.key
            if d and d.x and type(c) == "string" and #SwipeType.chars(c) == 1 and SwipeType.isLetter(c) then
                local lc = SwipeType.lower(c)
                if not keys[lc] then keys[lc] = { x = d.x + d.w / 2, y = d.y + d.h / 2, w = d.w } end
            end
        end
    end
    return keys
end

-- words = word suggestions; forms = other forms of the word (emojis …) beside them; restore = words[1] is the word
-- that a form replaced (a tap brings it back). The eye 👁 shows when this field holds replaced words.
function VirtualKeyboard:_fillSuggestions(words, forms, restore)
    self._sugg_words, self._sugg_forms, self._sugg_restore = words, forms and #forms > 0 and forms or nil, restore
    local sg = self._sugg
    if not sg then return end
    local Button = require("ui/widget/button")
    local group = sg.group
    for i = #group, 1, -1 do group[i] = nil end
    local book = self.inputbox and self.inputbox._word_forms
    local eye = book and #book.swaps > 0
    local nf = (self._sugg_forms and #self._sugg_forms or 0) + (eye and 1 or 0)
    local q = self.key_q or 1 -- whole q, as the keys
    local fw = nf > 0 and math.floor(math.min(math.floor(sg.width / 8), Screen:scaleBySize(44)) / q) * q or 0
    local w = math.floor((sg.width - nf * fw) / 3 / q) * q
    for i = 1, 3 do
        local word = words[i]
        -- always a button of the same size, so the row never changes height or shifts
        table.insert(group, Button:new{
            text = word or " ", width = w, height = sg.height - 2 * Size.padding.small, bordersize = 0, padding = Size.padding.small,
            text_font_size = sg.btn_fs, text_font_bold = i == 1 and (self._sw_last ~= nil or restore == true),
            enabled = word ~= nil, show_parent = self,
            callback = function() self:_pickSuggestion(i) end,
        })
    end
    for i, f in ipairs(self._sugg_forms or {}) do
        local label = f.form:gsub("\n.*", "…"):gsub("\n", " ")
        if #label > 12 then label = label:sub(1, 10):gsub("[\128-\191]*$", "") .. "…" end
        table.insert(group, Button:new{
            text = label, width = fw, height = sg.height, bordersize = 0, padding = 0, text_font_size = sg.btn_fs + 2,
            show_parent = self, callback = function() self:_pickForm(i) end,
        })
    end
    if eye then
        table.insert(group, Button:new{
            text = book.words_shown and "🙈" or "👁", width = fw, height = sg.height, bordersize = 0, padding = 0,
            text_font_size = sg.btn_fs + 2, show_parent = self, callback = function() self:_toggleForms() end,
        })
    end
    group:resetLayout()
end

function VirtualKeyboard:_showSuggestions(words, forms, restore)
    if self.resting then words, forms, restore = {}, nil, nil end
    self:_fillSuggestions(words or {}, forms, restore)
    UIManager:setDirty(self, "ui")
end

local function utf8len(s) return #require("apps/kos/swipetype").chars(s) end

--- A word ends: the composing word (tapped) or the swiped one is kept, so it is learnt as used.
--- A word is finished: tell apps/kos/wordfeed.lua (the Characters program draws its glide line). Only called where
-- words are learnt (swipe typing on: never passwords, the terminal; nor monospace fields).
function VirtualKeyboard:_announceWord(word, swiped)
    local ib = self.inputbox
    local face = ib and ib.face and tostring(ib.face.realname or ib.face.orig_font or "") or ""
    if face:lower():find("mono") or (ib and ib.no_word_forms) then return end
    local ok, WordFeed = pcall(require, "apps/kos/wordfeed")
    if not ok then return end
    local SwipeType = require("apps/kos/swipetype")
    local layout = tostring(self:getKeyboardLayout() or "")
    local keys, aspect, path = WordFeed.shape(word, self:_letterKeys(), SwipeType.lower)
    WordFeed.emit{ word = word, lang = layout:sub(1, 2), layout = layout, source = "uniOS", swiped = swiped,
        at = os.time(), aspect = aspect, keys = keys, path = path }
end

-- ender = the key that ends it (nil: a swipe or a pick ends it); the word is still just before the cursor.
function VirtualKeyboard:_wordFinish(ender)
    local m = self._sw_model
    local word
    if self._sw_last then
        word = self._sw_last.word
        if m then m:used(word) end
    elseif self._sw_typed and self._sw_typed ~= "" then
        word = self._sw_typed
        if m then m:used(word) end
    end
    local swiped = self._sw_last ~= nil
    self._sw_last, self._sw_typed = nil, ""
    if word then self:_announceWord(word, swiped) end
    if word and ender and self:_wordForms(word, ender) then return end
    if (self._sugg_words and #self._sugg_words > 0) or self._sugg_forms then self:_showSuggestions({}) end
end

--- A word ended with `ender` (not yet typed): replace it by its one sure form, or offer its forms. True when shown.
function VirtualKeyboard:_wordForms(word, ender)
    local maps, lang, WordForms = self:_formMaps()
    if not maps then return false end
    local ib = self.inputbox
    local wchars = WordForms.chars(word)
    if not endsWith(ib, wchars) then return false end
    local forms, sure = WordForms.find(maps, lang, word, WordForms.MAX, WordForms.keepList())
    if #forms == 0 then return false end
    local before = ib.charlist[(ib.charpos or 1) - 1 - #wchars]
    local after = ender == " " -- suggestions after the word only after a space (Enter may have sent the text)
    if sure and WordForms.replaceOn() and WordForms.mayReplace(before, ender) then
        local book = swapsOf(ib)
        table.insert(book.swaps, { word = word, form = sure })
        if not book.words_shown then replaceBefore(ib, #wchars, sure) end
        if after then
            self._forms_after = { word = word, form = sure, replaced = not book.words_shown }
            local rest = {}
            for _, f in ipairs(forms) do if f.form ~= sure then rest[#rest + 1] = f end end
            if book.words_shown then self:_showSuggestions({}, rest) else self:_showSuggestions({ word }, rest, true) end
        else
            self:_showSuggestions({})
        end
        return true
    end
    if not after then return false end
    self._forms_after = { word = word }
    self:_showSuggestions({}, forms)
    return true
end

--- A form was tapped: it takes the place of the word being typed or of the one just ended.
function VirtualKeyboard:_pickForm(i)
    local f = self._sugg_forms and self._sugg_forms[i]
    if not f then return end
    local _, lang, WordForms = self:_formMaps()
    if not WordForms then return end
    local ib = self.inputbox
    local book = swapsOf(ib)
    local fa = self._forms_after
    if fa then
        local shown = fa.replaced and fa.form or fa.word
        local chars = WordForms.chars(shown .. " ")
        if not endsWith(ib, chars) then self:_showSuggestions({}) self._forms_after = nil return end
        local last = book.swaps[#book.swaps]
        if fa.replaced and last and last.word == fa.word then last.form = f.form
        else table.insert(book.swaps, { word = fa.word, form = f.form }) end
        if book.words_shown then self:_showSuggestions({}) self._forms_after = nil return end
        replaceBefore(ib, #chars, f.form .. " ")
    else
        local word = self._sw_last and self._sw_last.word or self._sw_typed
        if not word or word == "" then return end
        local chars = WordForms.chars(word)
        if not endsWith(ib, chars) then return end
        table.insert(book.swaps, { word = word, form = f.form })
        local m = self._sw_model
        if m then m:used(word) end
        replaceBefore(ib, #chars, f.form .. " ")
        local swiped = self._sw_last ~= nil
        self._sw_last, self._sw_typed = nil, ""
        self:_announceWord(word, swiped)
    end
    self._forms_after = nil
    self:_showSuggestions({})
    UIManager:setDirty(self, "ui")
end

--- The word came back in place of its form (tap on the word after a replacement); it is no longer replaced.
function VirtualKeyboard:_restoreWord()
    local fa = self._forms_after
    self._forms_after = nil
    local _, lang, WordForms = self:_formMaps()
    if not (fa and fa.replaced and WordForms) then self:_showSuggestions({}) return end
    local ib = self.inputbox
    local chars = WordForms.chars(fa.form .. " ")
    if endsWith(ib, chars) then
        replaceBefore(ib, #chars, fa.word .. " ")
        local book = swapsOf(ib)
        if book.swaps[#book.swaps] and book.swaps[#book.swaps].word == fa.word then table.remove(book.swaps) end
        WordForms.keepWord(lang, fa.word)
    end
    self:_showSuggestions({})
end

--- The eye: the whole text shows the forms or the words they stand for; what is sent is what is shown.
function VirtualKeyboard:_toggleForms()
    local ok, WordForms = pcall(require, "apps/kos/wordforms")
    local ib = self.inputbox
    local book = ib and ib._word_forms
    if not (ok and book and #book.swaps > 0) then return end
    local to_words = not book.words_shown
    local out, cur, kept = WordForms.swap(ib.charlist, ib.charpos, book.swaps, to_words)
    book.swaps, book.words_shown = kept, to_words
    ib.charlist, ib.charpos = out, cur
    ib.is_text_edited = true
    ib:initTextBox(nil, true)
    self._forms_after = nil
    self:_showSuggestions(self._sugg_words or {}, self._sugg_forms, self._sugg_restore)
end

function VirtualKeyboard:_wordAddChar(key)
    if self.resting then return end -- no field, so no word to complete (apps/kos/restkeyboard.lua)
    self._forms_after = nil
    local m = self:_wordModel()
    self._sw_model = m
    if not m then return end
    local SwipeType = require("apps/kos/swipetype")
    if not self._sw_typed and not self._sw_last then self._sw_typed = lettersBefore(self.inputbox, SwipeType.isLetter) end
    if type(key) == "string" and #SwipeType.chars(key) == 1 and SwipeType.isLetter(key) and not self._sw_last then
        self._sw_typed = (self._sw_typed or "") .. key
        self:_showSuggestions(m:complete(self._sw_typed), self:_formsFor(self._sw_typed))
    else
        self:_wordFinish(key)
    end
end

--- Forms of the word being typed (only for a whole word), shown beside its completions.
function VirtualKeyboard:_formsFor(word)
    local maps, lang, WordForms = self:_formMaps()
    if not maps or not word or word == "" then return nil end
    local forms = WordForms.find(maps, lang, word, WordForms.MAX)
    return #forms > 0 and forms or nil
end

--- Backspace: a swiped word goes as a whole, as it came. True when handled.
function VirtualKeyboard:_wordDelChar()
    if self._sw_last then
        for _ = 1, utf8len(self._sw_last.word) do self.inputbox:delChar() end
        self._sw_last = nil
        self:_showSuggestions({})
        return true
    end
    if self._sw_typed and self._sw_typed ~= "" then
        local cs = require("apps/kos/swipetype").chars(self._sw_typed)
        cs[#cs] = nil
        self._sw_typed = table.concat(cs)
        local m = self._sw_model
        self:_showSuggestions(m and m:complete(self._sw_typed) or {})
    end
    return false
end

function VirtualKeyboard:_pickSuggestion(i)
    local word = self._sugg_words and self._sugg_words[i]
    if not word then return end
    if self._sugg_restore and i == 1 then return self:_restoreWord() end
    self._forms_after = nil
    local m = self._sw_model
    if self._sw_last then
        if word ~= self._sw_last.word then
            for _ = 1, utf8len(self._sw_last.word) do self.inputbox:delChar() end
            self.inputbox:addChars(word)
            if m then m:corrected(self._sw_last.word, word) end
        elseif m then
            m:used(word)
        end
    else
        for _ = 1, utf8len(self._sw_typed or "") do self.inputbox:delChar() end
        self.inputbox:addChars(word)
        if m then m:used(word) end
    end
    self.inputbox:addChars(" ")
    local swiped = self._sw_last ~= nil
    self._sw_last, self._sw_typed = nil, ""
    self:_announceWord(word, swiped)
    self:_showSuggestions({})
end

--- Collects a finger's path across the letters; at the end, writes the word it spelled.
-- True when the gesture was swipe typing (then the keys don't see it).
function VirtualKeyboard:_swipeGesture(ges)
    if not ges or not ges.ges then return false end
    local kind = ges.ges
    if kind == "multiswipe" then kind = "swipe" end -- a quick stroke with corners, as most words are
    if kind ~= "pan" and kind ~= "swipe" and kind ~= "pan_release" then
        self._sw_path = nil
        return false
    end
    if not self:_swipeOn() then return false end
    local SwipeType = require("apps/kos/swipetype")
    -- a word begins on a letter; any other movement is for the page or a function key
    local function onLetter(keys, start)
        for _, k in pairs(keys) do
            if math.abs(start.x - k.x) <= k.w / 2 and math.abs(start.y - k.y) <= k.w then return true end
        end
    end
    if kind == "pan" then
        if not self._sw_path then
            local start = ges.start_pos or ges.pos
            local keys = self:_letterKeys()
            if not onLetter(keys, start) then return false end
            self._sw_keys = keys
            self._sw_path = { { x = start.x, y = start.y } }
        end
        table.insert(self._sw_path, { x = ges.pos.x, y = ges.pos.y })
        return true
    end
    -- the finger lifted
    local path, keys = self._sw_path, self._sw_keys
    self._sw_path = nil
    if kind == "swipe" then
        if not path then
            keys = self:_letterKeys()
            if not onLetter(keys, ges.pos) then return false end
            path = { { x = ges.pos.x, y = ges.pos.y } }
        end
        if ges.end_pos then table.insert(path, { x = ges.end_pos.x, y = ges.end_pos.y }) end
    end
    if not (path and keys and #path >= 2 and SwipeType.isSwipe(keys, path)) then return false end
    local m = self:_wordModel()
    if not m then return false end
    local words = SwipeType.decode(keys, path, m, 3)
    if #words == 0 then return true end
    self:_wordFinish()
    self._sw_model = m
    local before = self.inputbox.charpos and self.inputbox.charlist and self.inputbox.charlist[self.inputbox.charpos - 1]
    if before and not tostring(before):match("^%s$") and not tostring(before):match("^[%(%[{«\"']$") then
        self.inputbox:addChars(" ")
    end
    local word = words[1]
    if self.shiftmode and not self.symbolmode then -- shift on: Capitalised
        local cs = SwipeType.chars(word)
        cs[1] = cs[1]:upper()
        word = table.concat(cs)
        words[1] = word
    end
    self.inputbox:addChars(word)
    self._sw_last = { word = word }
    self:_showSuggestions(words)
    Device:performHapticFeedback("KEYBOARD_TAP")
    return true
end

function VirtualKeyboard:handleEvent(event)
    -- where no key is, a touch is for what lies under the keyboard (masih, 2027-01-01)
    if event.handler == "onGesture" and require("apps/kos/keyblur").passes(self, event.args and event.args[1]) then return false end
    if self.bent and event.handler == "onGesture" and event.args and event.args[1] then event.args[1] = require("apps/kos/bendkeys").near(self, event.args[1]) end
    if event.handler == "onGesture" and self:_stickGesture(event.args and event.args[1]) then return true end
    if event.handler == "onGesture" and self.halves_rect and self:_halfGesture(event.args and event.args[1]) then return true end
    -- touches that begin in the split keyboard's free middle go to the widget there first
    if event.handler == "onGesture" and self.gap_widget and self.gap_rect then
        local ges = event.args and event.args[1]
        local p = ges and (ges.start_pos or ges.pos)
        local g = self:_gapWidgetRect()
        if g and p and p.x >= g.x and p.x < g.x + g.w and p.y >= g.y and p.y < g.y + g.h then
            if self.gap_widget:handleEvent(event) then return true end
        end
    end
    if event.handler == "onGesture" and self:_swipeGesture(event.args and event.args[1]) then return true end
    return FocusManager.handleEvent(self, event)
end

function VirtualKeyboard:delWord(left_to_cursor)
    logger.dbg("delete word")
    self.inputbox:delWord(left_to_cursor)
end

function VirtualKeyboard:delToStartOfLine()
    logger.dbg("delete to start of line")
    self.inputbox:delToStartOfLine()
end

function VirtualKeyboard:leftChar()
    self.inputbox:leftChar()
end

function VirtualKeyboard:rightChar()
    self.inputbox:rightChar()
end

function VirtualKeyboard:goToStartOfLine()
    self.inputbox:goToStartOfLine()
end

-- Some keyboard with intermediate state (ie. zh) may need to be notified
function VirtualKeyboard:onSwitchingKeyboardLayout()
    if self.inputbox.onSwitchingKeyboardLayout then self.inputbox:onSwitchingKeyboardLayout() end
end

function VirtualKeyboard:goToEndOfLine()
    self.inputbox:goToEndOfLine()
end

function VirtualKeyboard:upLine()
    self.inputbox:upLine()
end

function VirtualKeyboard:scrollUp()
    self.inputbox:scrollUp()
end

function VirtualKeyboard:downLine()
    self.inputbox:downLine()
end

function VirtualKeyboard:scrollDown()
    self.inputbox:scrollDown()
end

return VirtualKeyboard
