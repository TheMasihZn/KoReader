local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local Device = require("device")
local UIManager = require("ui/uimanager")
local FocusManager = require("ui/widget/focusmanager")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LineWidget = require("ui/widget/linewidget")
local Grid = require("apps/kos/ui/grid")
local Quantum = require("apps/kos/ui/quantum")
local Size = require("ui/size")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Geom = require("ui/geometry")
local Screen = Device.screen

local ButtonTable = FocusManager:extend{
    width = nil,
    -- If requested, allow ButtonTable to shrink itself if 'width' can
    -- be reduced without any truncation or font size getting smaller.
    shrink_unneeded_width = false,
    -- But we won't go below this: buttons are tapable, we want some
    -- minimal width so they are easy to tap (this is mostly needed
    -- for CJK languages where button text can be one or two glyphs).
    shrink_min_width = Screen:scaleBySize(100),

    buttons = {
        {
            {text="OK", enabled=true, callback=nil},
            {text="Cancel", enabled=false, callback=nil},
        },
    },
    sep_width = Size.line.medium,
    zero_sep = false,
    natural = nil, -- rows of several buttons: only as wide as what they say (what programs show in their windows)
    windows_look = nil, -- set to false to keep the plain table while the Windows look is on
}

--- The Windows look: rows of one button are like the entries of a Windows menu (left aligned, no lines),
-- rows of several are words side by side, and the one Enter presses is bold.
function ButtonTable:_rowStyle(row, row_cnt)
    if not self.windows_look or #row == 0 then return nil end
    if #row == 1 and row_cnt > 1 then return "list" end
    return "buttons"
end

-- What a button needs for its words, and for its icon before them when it has one. Nothing for a width or a picture that somebody chose.
local function needed(b)
    local text = b.text or b.text_func and b.text_func()
    if not text or b.width or b.icon then return 0 end
    local face = require("ui/font"):getFace(b.font_face or "cfont", b.font_size or 17)
    local bold = b.font_bold or b.is_enter_default
    local t = require("ui/widget/textwidget"):new{ text = text, face = face, bold = bold }
    local w = t:getSize().w
    t:free()
    return w + (b.means and Button.iconRoom(face, b.font_bold) or 0)
end

ButtonTable.needed = needed

--- UniOS (masih, 2027-01-01): an icon and a word stand for each other. Where a row has room, each button is an icon with its word; where it has
-- not, the whole row is icons alone: no cut words, no button left out. Rows of icons that follow each other become as few rows as
-- their quanta allow (functions/iconOrWord.function). Gives back the rows, and which button (its entry) has which icon alone.
function ButtonTable:_iconsOrWords(natural)
    local AppIcons = require("apps/kos/appicons")
    local rows, icons, q, inset = {}, {}, Quantum.rows(1), Grid.inset()
    local most = math.max(1, math.floor((self.width + 2 * inset) / q))
    local open -- the row of icons that still has room
    for _, row in ipairs(self.buttons) do
        local n, files = #row, {}
        local buttons = self:_rowStyle(row, #self.buttons) == "buttons" or n == 1 and row[1].means ~= nil -- one that is left over in the last row
        if buttons then
            local cell = n > 1 and natural or Grid.down((self.width + 2 * inset) / n)
            local fits, all = true, true
            for j, b in ipairs(row) do
                local need = needed(b)
                fits = fits and need <= (j < n and cell - inset or self.width - (n - 1) * cell)
                -- a digit or another short word without an icon stays what it is
                files[j] = type(b.means) == "string" and AppIcons.meaning(b.means) or b.means == true and AppIcons.line(nil, b.text or "", nil)
                    or b.means == nil and not b.icon and not b.width and b.text and AppIcons.telling(b.text) or nil
                all = all and files[j] ~= nil
            end
            buttons = not fits and all
        end
        if buttons then
            for j, b in ipairs(row) do
                if not open or #open >= most then open = {} rows[#rows + 1] = open end
                open[#open + 1], icons[b] = b, files[j]
            end
        else
            open = nil
            rows[#rows + 1] = row
        end
    end
    return rows, icons
end

-- How wide the buttons of a natural table are: as the longest text in it, all the same, so that they stand below each other.
function ButtonTable:_naturalWidth(icons)
    local most, columns = 0, 1
    for _, row in ipairs(self.buttons) do
        if self:_rowStyle(row, #self.buttons) == "buttons" and not (row[1] and icons and icons[row[1]]) then
            columns = math.max(columns, #row)
            for _, b in ipairs(row) do most = math.max(most, needed(b)) end
        end
    end
    most = most + 2 * Quantum.scale(8)
    most = Grid.up(most)
    -- they do not fit beside each other at that width: then they share the row, as in a dialog
    return most * columns <= self.width + Grid.inset() and most or nil
end

--- UniOS: the words of one row have one size: the smallest that one of them needed to fit. Returns it.
function ButtonTable:_oneSize(group, row)
    for _, b in ipairs(row) do if b.font_size then return end end -- sizes somebody chose
    local shown, least = {}, nil
    for _, button in ipairs(group) do
        local face = button.label_widget and button.text and button.told_by ~= "icon" and button.label_widget.face
        if face then
            shown[#shown + 1] = button
            least = math.min(least or face.orig_size, face.orig_size)
        end
    end
    for _, button in ipairs(shown) do
        if button.label_widget.face.orig_size > least then button:setTextSize(least) end
    end
    return least
end

--- UniOS: a long press on a button that has none of its own opens the page about it (apps/kos/docs.lua). A menu goes away first.
function ButtonTable:_docs(entry)
    local open = require("apps/kos/docs").hold(entry.callback)
    return open and function()
        local menu = self.show_parent
        if menu and menu.buttontable == self and menu.dismissable and not menu._added_widgets then UIManager:close(menu) end
        open()
    end
end

function ButtonTable:init()
    self.width = self.width or math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.9)
    if self.windows_look == nil then self.windows_look = require("apps/kos/winstyle").enabled() end
    self.buttons_layout = {}
    self.button_by_id = {}
    local used_icons = {}
    local natural = self.natural and self.windows_look and self:_naturalWidth()
    local icons = {}
    if self.windows_look then
        self.asked = self.asked or self.buttons
        self.buttons = self.asked
        self.buttons, icons = self:_iconsOrWords(natural)
        if next(icons) then natural = self.natural and self:_naturalWidth(icons) end
    end
    self.container = VerticalGroup:new{ width = self.width, align = (self.natural or next(icons)) and "left" or "center" }
    self[1] = self.container
    if self.zero_sep then
        -- If we're asked to add a first line, don't add a vspan before: caller
        -- must do its own padding before.
        self:addVerticalSeparator()
    end
    local row_cnt = #self.buttons
    local table_min_needed_width = -1
    for i = 1, row_cnt do
        self:addVerticalSpan(self.windows_look)
        local buttons_layout_line = {}
        local horizontal_group = HorizontalGroup:new{}
        local row = self.buttons[i]
        local column_cnt = #row
        local style = row[1] and icons[row[1]] and "buttons" or self:_rowStyle(row, row_cnt)
        local sep_width = style and 0 or self.sep_width -- no lines in the Windows look
        local available_width = self.width - sep_width * (column_cnt - 1)
        local unspecified_width_buttons = 0
        for j = 1, column_cnt do
            local btn_entry = row[j]
            if btn_entry.width then
                available_width = available_width - btn_entry.width
            else
                unspecified_width_buttons = unspecified_width_buttons + 1
            end
        end
        local default_button_width = math.floor(available_width / unspecified_width_buttons)
        if natural and style == "buttons" then default_button_width = math.min(default_button_width, natural) end
        local last_width = default_button_width
        if style == "list" then default_button_width, last_width = available_width, available_width
        elseif style and unspecified_width_buttons == column_cnt then -- UniOS: each one begins on a line of the grid (apps/kos/ui/grid.lua)
            local cell = natural and math.min(natural, default_button_width) or Grid.down((self.width + 2 * Grid.inset()) / column_cnt)
            if cell < Quantum.rows(1) then cell = math.max(1, math.floor(default_button_width / Quantum.px())) * Quantum.px() end
            default_button_width = cell
            last_width = math.min(self.width + (self.natural and Grid.inset() or 0) - (column_cnt - 1) * cell, natural and cell or self.width)
        elseif style then default_button_width = math.max(1, math.floor(default_button_width / Quantum.px())) * Quantum.px() end
        local alone = row[1] and icons[row[1]] -- a row of icons: one quantum for each
        if alone then
            default_button_width = math.min(Quantum.rows(1), Grid.down((self.width + 2 * Grid.inset()) / column_cnt))
            last_width = math.min(default_button_width, math.max(1, self.width + Grid.inset() - (column_cnt - 1) * default_button_width)) -- its touch ends with the window
        end
        local min_needed_button_width = -1
        for j = 1, column_cnt do
            local btn_entry = row[j]
            local bold, align, border, margin = btn_entry.font_bold, btn_entry.align, 0, 0
            local font_size, high = btn_entry.font_size or style and 17 or nil, btn_entry.height
            if style then
                if bold == nil then bold = btn_entry.is_enter_default == true end -- flat: the button Enter presses is bold, not filled
                align = "left" -- a word begins where the words above and below it begin
                -- UniOS: with everything around it a button is a whole number of quanta high (apps/kos/ui/quantum.lua)
                high = Quantum.around(high and high - 2 * margin
                    or btn_entry.icon and (btn_entry.icon_height or Quantum.size(24)) or 1.3 * Screen:scaleBySize(font_size)) - 2 * (margin + border)
            end
            local button = Button:new{
                text = btn_entry.text,
                text_func = btn_entry.text_func,
                checked_func = btn_entry.checked_func,
                focusable = btn_entry.focusable,
                no_refresh_checkmark = btn_entry.no_refresh_checkmark,
                lang = btn_entry.lang,
                icon = btn_entry.icon,
                alpha = btn_entry.alpha,
                icon_width = btn_entry.icon_width or style and Quantum.size(24) or nil,
                icon_height = btn_entry.icon_height or style and Quantum.size(24) or nil,
                align = align,
                line_icon = style == "list" and align == "left" and btn_entry.text ~= nil and btn_entry.line_icon ~= false and used_icons
                    or (btn_entry.means or icons[btn_entry]) and btn_entry.text ~= nil and used_icons or nil,
                only_icon = icons[btn_entry] ~= nil,
                -- what the button does, in the words of icons.data.csv: its icon in every language (true: go by the text)
                icon_file = icons[btn_entry] or type(btn_entry.means) == "string" and require("apps/kos/appicons").meaning(btn_entry.means) or nil,
                enabled = btn_entry.enabled,
                enabled_func = btn_entry.enabled_func,
                callback = function()
                    if self.show_parent and self.show_parent.movable then
                        self.show_parent.movable:resetEventState()
                    end
                    btn_entry.callback()
                end,
                hold_callback = btn_entry.hold_callback or style and not icons[btn_entry] and self:_docs(btn_entry) or nil,
                key_bindings = btn_entry.key_bindings,
                hold_key_bindings = btn_entry.hold_key_bindings,
                allow_hold_when_disabled = btn_entry.allow_hold_when_disabled,
                vsync = btn_entry.vsync,
                width = btn_entry.width or j == column_cnt and last_width or default_button_width,
                max_width = style == "buttons" and not alone and not btn_entry.width and j < column_cnt and math.max(1, default_button_width - Grid.inset()) or nil, -- its words end before the next one begins
                height = high,
                bordersize = border,
                margin = margin,
                radius = style and Quantum.size(4) or nil,
                windows_look = style ~= nil and not btn_entry.background,
                padding = style and 0 or Size.padding.buttontable, -- a bit taller than standalone buttons, for easier tap
                padding_h = style and 0 or align == "left" and Size.padding.large or Size.padding.button,
                    -- allow text to take more of the horizontal space if centered
                avoid_text_truncation = btn_entry.avoid_text_truncation,
                text_font_face = btn_entry.font_face,
                text_font_size = font_size,
                text_font_bold = bold,
                background = btn_entry.background,
                menu_style = btn_entry.menu_style,
                show_parent = self.show_parent,
            }
            if self.shrink_unneeded_width and not btn_entry.width and min_needed_button_width ~= false then
                -- We gather the largest min width of all buttons without a specified width,
                -- and will see how it does when this largest min width is applied to all
                -- buttons (without a specified width): we still want to keep them the same
                -- size and balanced.
                local min_width = button:getMinNeededWidth()
                if min_width then
                    if min_needed_button_width < min_width then
                        min_needed_button_width = min_width
                    end
                else
                    -- If any one button in this row can't be made smaller, give up
                    min_needed_button_width = false
                end
            end
            if btn_entry.id then
                self.button_by_id[btn_entry.id] = button
            end
            local button_dim = button:getSize()
            local vertical_sep = LineWidget:new{
                background = (btn_entry.no_vertical_sep or style) and (self.sep_color or Blitbuffer.COLOR_WHITE) or Blitbuffer.COLOR_GRAY,
                dimen = Geom:new{
                    w = sep_width,
                    h = button_dim.h,
                }
            }
            if button.focusable then
                buttons_layout_line[j] = button
            end
            table.insert(horizontal_group, button)
            if j < column_cnt then
                table.insert(horizontal_group, vertical_sep)
            end
        end -- end for each button
        local least = style == "buttons" and not alone and self:_oneSize(horizontal_group, row)
        if least and column_cnt > 2 and least < require("apps/kos/infospace").READABLE then
            -- too small to read: the row becomes two, and everything is laid out again
            local rows, half = { unpack(self.buttons, 1, i - 1) }, math.ceil(column_cnt / 2)
            rows[i], rows[i + 1] = { unpack(row, 1, half) }, { unpack(row, half + 1) }
            for k = i + 1, row_cnt do rows[k + 1] = self.buttons[k] end
            self.buttons, self.asked = rows, rows
            self:free()
            return self:init()
        end
        table.insert(self.container, horizontal_group)
        self:addVerticalSpan(self.windows_look)
        if i < row_cnt then
            -- no lines in the Windows look, except for an empty row, which is there to separate
            self:addVerticalSeparator(false, style ~= nil)
        end
        if column_cnt > 0 then
            -- Only add lines that are not separator to the focusmanager
            table.insert(self.buttons_layout, buttons_layout_line)
        end
        if self.shrink_unneeded_width and table_min_needed_width ~= false then
            if min_needed_button_width then
                if min_needed_button_width >= 0 and min_needed_button_width < default_button_width then
                    local row_min_width = self.width - (default_button_width - min_needed_button_width)*unspecified_width_buttons
                    if table_min_needed_width < row_min_width then
                        table_min_needed_width = row_min_width
                    end
                end
            else
                -- If any one row can't be made smaller, give up
                table_min_needed_width = false
            end
        end
    end -- end for each button line
    -- the touch of the last button reaches into the edge of the window: that must not move the table when somebody centres it
    if self.natural or next(icons) then local size = self.container:getSize() size.w = math.min(size.w, self.width) end
    if Device:hasDPad() then
        self.layout = self.buttons_layout
        self:refocusWidget()
    else
        self.key_events = {}  -- deregister all key press event listeners
    end
    if self.shrink_unneeded_width and table_min_needed_width ~= false
            and table_min_needed_width > 0 and table_min_needed_width < self.width then
        local most = self.width
        self.width = table_min_needed_width > self.shrink_min_width and table_min_needed_width or self.shrink_min_width
        if self.windows_look then self.width = math.min(most, Grid.content(self.width, most + 2 * Grid.inset())) end
        self.shrink_unneeded_width = false
        self:free()
        self:init()
    end
end

function ButtonTable:addVerticalSpan(none)
    table.insert(self.container, VerticalSpan:new{
        width = none and 0 or Size.span.vertical_default,
    })
end

function ButtonTable:addVerticalSeparator(black_line, blank)
    table.insert(self.container, LineWidget:new{
        background = black_line and Blitbuffer.COLOR_BLACK or blank and (self.sep_color or Blitbuffer.COLOR_WHITE)
            or self.windows_look and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY,
        dimen = Geom:new{
            w = self.width,
            h = blank and 0 or self.sep_width,
        },
    })
end

function ButtonTable:setupGridScrollBehaviour()
    -- So that the last row get the same height as all others,
    -- we add an invisible separator below it
    self.container:resetLayout()
    table.insert(self.container, VerticalSpan:new{
        width = self.sep_width,
    })
    self.container:getSize() -- have it recompute its offsets and size

    -- Generate self.step_scroll_grid (so that what we add next is not part of it)
    self:getStepScrollGrid()
end


function ButtonTable:getStepScrollGrid()
    if not self.step_scroll_grid then
        local step_rows = {}
        local offsets = self.container._offsets
        local idx = self.zero_sep and 2 or 1
        local row_num = 1
        while idx <= #self.container do
            local row = {
                row_num = row_num, -- (used by ScrollableContainer, and generally helpful for debugging)
                top = offsets[idx].y, -- top of our vspan above text
                content_top = offsets[idx+1].y, -- top of our text widget
                content_bottom = offsets[idx+2].y - 1, -- bottom of our text widget
                bottom = idx+4 <= #self.container and offsets[idx+4].y -1 or self.container:getSize().h -1
                                                      -- bottom of our vspan + separator below text
                -- To implement when needed:
                -- columns = { array of similar info about each button in that row's HorizontalGroup }
                -- Its absence means free scrolling on the x-axis (if scroll ends up being needed)
            }
            table.insert(step_rows, row)
            idx = idx + 4
            row_num = row_num + 1
        end
        self.step_scroll_grid = step_rows
    end
    return self.step_scroll_grid
end

function ButtonTable:getButtonById(id)
    return self.button_by_id[id] -- nil if not found
end

return ButtonTable
