--[[--
A button dialog widget that shows a grid of buttons.

    @usage
    local button_dialog = ButtonDialog:new{
        buttons = {
            {
                {
                    text = "First row, left side",
                    callback = function() end,
                    hold_callback = function() end
                },
                {
                    text = "First row, middle",
                    callback = function() end
                },
                {
                    text = "First row, right side",
                    callback = function() end
                }
            },
            {
                {
                    text = "Second row, full span",
                    callback = function() end
                }
            },
            {
                {
                    text = "Third row, left side",
                    callback = function() end
                },
                {
                    text = "Third row, right side",
                    callback = function() end
                }
            }
        }
    }
--]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FocusManager = require("ui/widget/focusmanager")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local LineWidget = require("ui/widget/linewidget")
local MovableContainer = require("ui/widget/container/movablecontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen
local Grid = require("apps/kos/ui/grid")
local util = require("util")

local ButtonDialog = FocusManager:extend{
    buttons = nil,
    width = nil,
    width_factor = nil, -- number between 0 and 1, factor to the smallest of screen width and height
    shrink_unneeded_width = false, -- have 'width' meaning 'max_width'
    shrink_min_width = nil, -- default to ButtonTable's default
    tap_close_callback = nil,
    colorful = false, -- should be set to true if any of the buttons' text is colorful
    alpha = nil, -- passed to MovableContainer
    -- If scrolling, prefers using this/these numbers of buttons rows per page
    -- (depending on what the screen height allows) to compute the height.
    rows_per_page = nil, -- number or array of numbers

    title = nil,
    title_align = "left",
    title_face = Font:getFace("x_smalltfont", 17),
    title_padding = Size.padding.large,
    title_margin = Size.margin.title,
    use_info_style = true, -- set to false to have bold font style of the title
    info_face = Font:getFace("infofont", 17), -- not larger than the lines and icons below it
    info_padding = Size.padding.default,
    info_margin = Size.margin.default,
    dismissable = true, -- set to false if any button callback is required
    -- UniOS (apps/kos/ui/motion.lua): the rest of the screen darkens, except behind the menu of a selection in a book
    stage_focus = function(self) return not self.anchor end,
}

--- UniOS: a menu (one choice in each row) opens beside the thing it belongs to: the finger is there already.
function ButtonDialog:_besideFinger()
    if self.anchor or #(self.buttons or {}) < 2 then return end
    for _, row in ipairs(self.buttons) do if #row ~= 1 then return end end
    local Motion = package.loaded["apps/kos/ui/motion"]
    return Motion and Motion.touched()
end

-- UniOS: a long menu shows its first lines, the line that is chosen now, and "More": few choices are quicker to
-- decide on. The order never changes. Lists in pages and menus whose buttons others reach by id stay whole.
local MENU_MOST, MENU_FIRST = 7, 5
function ButtonDialog.fold(rows)
    if #rows <= MENU_MOST then return end
    local first, left = {}, 0
    for i, row in ipairs(rows) do
        local chosen = false
        for _, b in ipairs(row) do
            if b.id then return end
            chosen = chosen or b.checked_func ~= nil and b.checked_func()
        end
        if i <= MENU_FIRST or chosen then first[#first + 1] = row else left = left + 1 end
    end
    if left > 1 then return first, left end
end

function ButtonDialog:_foldMenu()
    if self.all_choices or self.anchor or self.rows_per_page or self._added_widgets or not self.buttons then return end
    if not package.loaded["apps/kos/ui/motion"] then return end
    local rows, all = 0, self.buttons
    for _, row in ipairs(all) do if #row == 1 then rows = rows + 1 end end
    if rows * 2 < #all then return end -- a pad of buttons, not a menu
    local first, left = ButtonDialog.fold(all)
    if not first then return end
    first[#first + 1] = {{ text = require("ffi/util").template(require("gettext")("More (%1)"), left), align = all[1][1].align, callback = function()
        local Motion = require("apps/kos/ui/motion")
        local from = self.movable.dimen
        self.buttons, self.all_choices = all, true
        Motion.open(function() return self.movable.dimen end, from:copy())
        self:reinit()
        UIManager:setDirty(self, "ui")
    end }}
    self.buttons = first
end

function ButtonDialog:init()
    self:_foldMenu()
    -- If the device doesn't support Kaleido wfm, or color is disabled, don't bother tweaking the wfm
    if self.colorful and not (Screen:isColorEnabled() and Device:hasKaleidoWfm()) then
        self.colorful = false
    end
    if self._own_width == nil then self._own_width = self.width ~= nil or self.width_factor ~= nil end -- what the program asked for
    if not self.width then
        if not self.width_factor then
            self.width_factor = 0.9 -- default if no width specified
        end
        self.width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * self.width_factor)
        if self.width_factor >= 0.9 then self.width = math.min(Screen:getWidth(), Screen:getHeight()) end
    end
    if self.dismissable then
        if Device:hasKeys() then
            local back_group = util.tableDeepCopy(Device.input.group.Back)
            if Device:hasFewKeys() then
                table.insert(back_group, "Left")
                self.key_events.Close = { { back_group } }
            else
                table.insert(back_group, "Menu")
                self.key_events.Close = { { back_group } }
            end
        end
        if Device:isTouchDevice() then
            self.ges_events.TapClose = {
                GestureRange:new{
                    ges = "tap",
                    range = Geom:new{
                        x = 0, y = 0,
                        w = Screen:getWidth(),
                        h = Screen:getHeight(),
                    }
                }
            }
        end
    end

    local WinStyle = require("apps/kos/winstyle")
    if WinStyle.enabled() and not self._own_width and not self._added_widgets then -- UniOS: no wider than its title and its lines
        self.shrink_unneeded_width = true
        local info = self.use_info_style
        self.shrink_min_width = math.min(self.width - 2 * Grid.inset(), math.max(self.shrink_min_width or 0,
            self.title and WinStyle.textWidth(self.title, info and self.info_face or self.title_face) or 0))
    end
    local on_grid, side = WinStyle.enabled(), Size.padding.button -- UniOS: the frame and everything in it stands on the grid (apps/kos/ui/grid.lua)
    if on_grid then
        side = Grid.inset()
        self.info_padding, self.info_margin, self.title_padding, self.title_margin = 0, 0, 0, 0
    end
    self.buttontable = ButtonTable:new{
        buttons = self.buttons,
        width = on_grid and Grid.content(self.width - 2 * side, Screen:getWidth()) or self.width - 2*Size.border.window - 2*Size.padding.button,
        shrink_unneeded_width = self.shrink_unneeded_width,
        shrink_min_width = self.shrink_min_width,
        show_parent = self,
    }
    local buttontable_width = self.buttontable:getSize().w -- may be shrunk

    local title_padding, title_margin, title_group_height
    if self.use_info_style then
        title_padding = self.info_padding
        title_margin  = self.info_margin
    else
        title_padding = self.title_padding
        title_margin  = self.title_margin
    end
    self.title_group_width = buttontable_width - 2 * (title_padding + title_margin)
    if self.title or self._added_widgets then
        local title_group = VerticalGroup:new{ grid = on_grid }
        if self.title then
            title_group[1] = TextBoxWidget:new{
                text = self.title,
                width = self.title_group_width,
                face = self.use_info_style and self.info_face or self.title_face,
                alignment = self.title_align,
            }
        end
        if self._added_widgets then
            if self.title then
                table.insert(title_group, VerticalSpan:new{ width = Size.padding.default })
            end
            self.layout = {}
            for i, widget in ipairs(self._added_widgets) do
                table.insert(title_group, widget)
                if widget.separator then
                    table.insert(title_group, LineWidget:new{
                        background = self.buttontable.windows_look and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY,
                        dimen = Geom:new{
                            w = self.title_group_width,
                            h = Size.line.medium,
                        },
                    })
                end
                if not widget.not_focusable then
                    self.layout[i] = { widget }
                end
            end
            self:mergeLayoutInVertical(self.buttontable)
        end
        self.title_group = FrameContainer:new{
            padding = title_padding,
            margin = title_margin,
            bordersize = 0,
            title_group,
        }
        title_group_height = self.title_group:getSize().h + Size.line.medium
    else
        self.title_group = VerticalSpan:new{}
        title_group_height = 0
    end
    self.top_to_content_offset = Size.padding.buttontable + Size.margin.default + title_group_height

    -- If the ButtonTable ends up being taller than the screen, wrap it inside a ScrollableContainer.
    -- Ensure some small top and bottom padding, so the scrollbar stand out, and some outer margin
    -- so the this dialog does not take the full height and stand as a popup.
    local max_height = Screen:getHeight() - 2*Size.padding.buttontable - 2*Size.margin.default - title_group_height
    local height = self.buttontable:getSize().h
    local scontainer, scrollbar_width
    if height > max_height then
        -- Adjust the ScrollableContainer to an integer multiple of the row height
        -- (assuming all rows get the same height), so when scrolling per page,
        -- we always end up seeing full rows.
        self.buttontable:setupGridScrollBehaviour()
        local step_scroll_grid = self.buttontable:getStepScrollGrid()
        local row_height = step_scroll_grid[1].bottom + 1 - step_scroll_grid[1].top
        local fit_rows = math.floor(max_height / row_height)
        if self.rows_per_page then
            if type(self.rows_per_page) == "number" then
                if fit_rows > self.rows_per_page then
                    fit_rows = self.rows_per_page
                end
            else
                for _, nb in ipairs(self.rows_per_page) do
                    if fit_rows >= nb then
                        fit_rows = nb
                        break
                    end
                end
            end
        end
        -- (Comment the next line to test ScrollableContainer behaviour when things do not fit)
        local line = require("apps/kos/ui/quantum").rows(1) -- the quiet line below the rows, which says where we are
        if row_height * fit_rows + line > max_height then fit_rows = math.max(1, math.floor((max_height - line) / row_height)) end
        max_height = row_height * fit_rows + line
        scrollbar_width = ScrollableContainer:getScrollbarWidth()
        self.cropping_widget = ScrollableContainer:new{
            dimen = Geom:new{
                -- We'll be exceeding the provided width in this case (let's not bother
                -- ensuring it, we'd need to re-setup the ButtonTable...)
                w = buttontable_width + scrollbar_width,
                h = max_height,
            },
            show_parent = self,
            step_scroll_grid = step_scroll_grid,
            self.buttontable,
        }
        scontainer = VerticalGroup:new{
            VerticalSpan:new{ width=Size.padding.buttontable },
            self.cropping_widget,
            VerticalSpan:new{ width=Size.padding.buttontable },
        }
    end
    local separator
    if self.title or self._added_widgets then
        separator = LineWidget:new{
            background = self.buttontable.windows_look and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY,
            dimen = Geom:new{
                w = buttontable_width + (scrollbar_width or 0),
                h = Size.line.medium,
            },
        }
    else
        separator = VerticalSpan:new{}
    end
    self.movable = MovableContainer:new{
        alpha = self.alpha,
        anchor = self.anchor or self:_besideFinger(),
        FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Size.border.window,
            radius = Size.radius.window,
            padding = side,
            -- No padding at top or bottom to make all buttons
            -- look the same size
            padding_top = 0,
            padding_bottom = 0,
            VerticalGroup:new{
                grid = on_grid,
                self.title_group,
                separator,
                scontainer or self.buttontable,
            },
        }
    }

    -- No need to reinvent the wheel, ButtonTable's layout is perfect as-is
    self.layout = self.layout or self.buttontable.layout
    -- But we'll want to control focus in its place, though
    self.buttontable.layout = nil

    self[1] = CenterContainer:new{
        dimen = Screen:getSize(),
        self.movable,
    }
end

function ButtonDialog:reinit()
    local title_group = self.title_group[1]
    if title_group then
        -- preserve added widgets' subwidgets from being free'ed
        for i = #title_group, 1, -1 do
            if title_group[i].parent then -- only added widgets have parent
                table.remove(title_group, i)
            end
        end
    end
    self:free()
    self:init()
end

function ButtonDialog:addWidget(widget)
    self._added_widgets = self._added_widgets or {}
    table.insert(self._added_widgets, widget)
    self:reinit()
end

function ButtonDialog:getAddedWidgetAvailableWidth()
    return self.title_group_width
end

function ButtonDialog:getContentSize()
    return self.movable.dimen
end

function ButtonDialog:getButtonById(id)
    return self.buttontable:getButtonById(id)
end

function ButtonDialog:getScrolledOffset()
    if self.cropping_widget then
        return self.cropping_widget:getScrolledOffset()
    end
end

function ButtonDialog:setScrolledOffset(offset_point)
    if offset_point and self.cropping_widget then
        return self.cropping_widget:setScrolledOffset(offset_point)
    end
end

function ButtonDialog:setTitle(title)
    self.title = title
    self:reinit()
    UIManager:setDirty("all", "ui")
end

function ButtonDialog:onShow()
    UIManager:setDirty(self, function()
        return self.colorful and "full" or "ui", self.movable.dimen
    end)
end

function ButtonDialog:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "flashui", self.movable.dimen
    end)
end

function ButtonDialog:onClose()
    if self.tap_close_callback then
        self.tap_close_callback()
    end
    UIManager:close(self)
    return true
end

function ButtonDialog:onTapClose(arg, ges)
    if ges.pos:notIntersectWith(self.movable.dimen) then
        self:onClose()
    end
    return true
end

function ButtonDialog:paintTo(...)
    FocusManager.paintTo(self, ...)
    self.dimen = self.movable.dimen
end

function ButtonDialog:onFocusMove(args)
    local ret = FocusManager.onFocusMove(self, args)

    -- If we're using a ScrollableContainer, ask it to scroll to the focused item
    if self.cropping_widget then
        local focus = self:getFocusItem()
        if self.dimen and focus and focus.dimen then
            local button_y_offset = focus.dimen.y - self.dimen.y - self.top_to_content_offset
            -- NOTE: The final argument ensures we'll always keep the neighboring item visible.
            --       (i.e., the top/bottom of the scrolled view is actually the previous/next item).
            self.cropping_widget:_scrollBy(0, button_y_offset, true)
        end
    end

    return ret
end

function ButtonDialog:_onPageScrollToRow(row)
    -- ScrollableContainer will pass us the row number of the top widget at the current scroll offset
    self:moveFocusTo(1, row)
end

return ButtonDialog
