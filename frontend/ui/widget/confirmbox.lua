--[[--
Widget that shows a confirmation alert with a message and Cancel/OK buttons.

Example:

    UIManager:show(ConfirmBox:new{
        text = _("Save the document?"),
        ok_text = _("Save"),  -- ok_text defaults to _("OK")
        ok_callback = function()
            -- save document
        end,
    })

It is strongly recommended to set a custom `ok_text` describing the action to be
confirmed, as demonstrated in the example above. No ok_text should be specified
if the resulting phrase would be longer than three words.

]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local MovableContainer = require("ui/widget/container/movablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local Input = Device.input
local Screen = Device.screen

local ConfirmBox = InputContainer:extend{
    modal = true,
    stage_focus = true, -- UniOS: the rest of the screen darkens (apps/kos/ui/motion.lua)
    keep_dialog_open = false,
    text = _("no text"),
    face = Font:getFace("infofont"),
    icon = "notice-question",
    ok_text = _("OK"),
    cancel_text = _("Cancel"),
    ok_callback = function() end,
    cancel_callback = function() end,
    other_buttons = nil,
    other_buttons_first = false, -- set to true to place other buttons above Cancel-OK row
    no_ok_button = false,
    margin = Size.margin.default,
    padding = Size.padding.default,
    dismissable = true, -- set to false if any button callback is required
    flush_events_on_show = false, -- set to true when it might be displayed after
                                  -- some processing, to avoid accidental dismissal
}

--- UniOS: no wider than the text or the buttons.
function ConfirmBox:_needed(most)
    local Style = require("apps/kos/winstyle")
    if not Style.enabled() then return most end
    local gap, widest = 2 * require("apps/kos/ui/quantum").scale(8), 0
    local rows = { { self.cancel_text, not self.no_ok_button and self.ok_text or nil } }
    for _, row in ipairs(self.other_buttons or {}) do
        rows[#rows + 1] = {}
        for _, b in ipairs(row) do table.insert(rows[#rows], b.text) end
    end
    local face = require("ui/font"):getFace("cfont", 17)
    for _, row in ipairs(rows) do
        for _, text in ipairs(row) do widest = math.max(widest, #row * (Style.textWidth(text, face) + gap)) end
    end
    local size, space = Style.beside(self.face)
    return math.min(most, math.max(Style.textWidth(self.text, self.face), widest - size - space, 1))
end

function ConfirmBox:init()
    if self.dismissable then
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
        if Device:hasKeys() then
            self.key_events.Close = { { Device.input.group.Back } }
        end
    end

    local WinStyle, Grid = require("apps/kos/winstyle"), require("apps/kos/ui/grid")
    local on_grid = WinStyle.enabled() -- UniOS: the frame and everything in it stands on the grid
    self.text_widget_width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2/3)
    if not self._added_widgets then self.text_widget_width = self:_needed(self.text_widget_width) end
    if on_grid then
        local icon, gap = WinStyle.beside(self.face)
        self.text_widget_width = Grid.content(self.text_widget_width + icon + gap, math.min(Screen:getWidth(), Screen:getHeight())) - icon - gap
    end
    local text_widget = TextBoxWidget:new{
        text = self.text,
        face = self.face,
        width = self.text_widget_width,
    }
    self.text_group = VerticalGroup:new{
        align = "left",
        text_widget,
    }
    if self._added_widgets then
        table.insert(self.text_group, VerticalSpan:new{ width = Size.padding.large })
        for _, widget in ipairs(self._added_widgets) do
            table.insert(self.text_group, widget)
        end
    end
    local content = HorizontalGroup:new{
        align = "center",
        IconWidget:new{
            icon = self.icon,
            alpha = true,
            width = (require("apps/kos/winstyle").beside(self.face)),
            height = (require("apps/kos/winstyle").beside(self.face)),
        },
        HorizontalSpan:new{ width = select(2, require("apps/kos/winstyle").beside(self.face)) },
        self.text_group,
    }

    local buttons = {{ -- single row
        {
            text = self.cancel_text,
            callback = function()
                self.cancel_callback()
                UIManager:close(self)
            end,
        },
        {
            text = self.ok_text,
            is_enter_default = true,
            callback = function()
                self.ok_callback()
                if self.keep_dialog_open then return end
                UIManager:close(self)
            end,
        },
    }}
    if self.no_ok_button then
        table.remove(buttons[1], 2)
    end

    if self.other_buttons then -- additional rows
        local rownum = self.other_buttons_first and 0 or 1
        for i, buttons_row in ipairs(self.other_buttons) do
            local row = {}
            for _, button in ipairs(buttons_row) do
                table.insert(row, {
                    text = button.text,
                    callback = function()
                        if button.callback then
                            button.callback()
                        end
                        if self.keep_dialog_open then return end
                        UIManager:close(self)
                    end,
                })
            end
            table.insert(buttons, rownum + i, row)
        end
    end

    local button_table = ButtonTable:new{
        width = content:getSize().w,
        buttons = buttons,
        zero_sep = true,
        show_parent = self,
    }

    local frame = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        radius = Size.radius.window,
        padding = on_grid and Grid.inset() or self.padding,
        padding_top = on_grid and 0 or nil,
        padding_bottom = 0, -- no padding below buttontable
        VerticalGroup:new{
            align = "left",
            grid = on_grid,
            content,
            -- Add same vertical space after than before content
            VerticalSpan:new{ width = on_grid and 0 or self.margin + self.padding },
            button_table,
        }
    }
    self.movable = MovableContainer:new{
        frame,
        unmovable = self.unmovable,
    }
    self[1] = CenterContainer:new{
        dimen = Screen:getSize(),
        self.movable,
    }

    -- Reduce font size until widget fit screen height if needed
    local cur_size = frame:getSize()
    if cur_size and cur_size.h > 0.95 * Screen:getHeight() then
        local orig_font = text_widget.face.orig_font
        local orig_size = text_widget.face.orig_size
        local real_size = text_widget.face.size
        if orig_size > 10 then -- don't go too small
            while true do
                orig_size = orig_size - 1
                self.face = Font:getFace(orig_font, orig_size)
                -- scaleBySize() in Font:getFace() may give the same
                -- real font size even if we decreased orig_size,
                -- so check we really got a smaller real font size
                if self.face.size < real_size then
                    break
                end
            end
            -- re-init this widget
            if self._added_widgets then
                self:_preserveAddedWidgets()
            end
            self:free()
            self:init()
        end
    end
end

function ConfirmBox:addWidget(widget)
    if self._added_widgets then
        self:_preserveAddedWidgets()
    else
        self._added_widgets = {}
    end
    table.insert(self._added_widgets, widget)
    self:free()
    self:init()
end

function ConfirmBox:_preserveAddedWidgets()
    -- remove added widgets to preserve their subwidgets from being free'ed
    for i = 1, #self._added_widgets do
        table.remove(self.text_group)
    end
end

function ConfirmBox:getAddedWidgetAvailableWidth()
    return self.text_widget_width
end

function ConfirmBox:onShow()
    UIManager:setDirty(self, function()
        return "ui", self.movable.dimen
    end)
    if self.flush_events_on_show then
        -- Discard queued and upcoming input events to avoid accidental dismissal
        Input:inhibitInputUntil(true)
    end
end

function ConfirmBox:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "ui", self.movable.dimen
    end)
end

function ConfirmBox:onClose()
    -- Call cancel_callback, parent may expect a choice
    self.cancel_callback()
    UIManager:close(self)
    return true
end

function ConfirmBox:onTapClose(arg, ges)
    if ges.pos:notIntersectWith(self.movable.dimen) then
        self:onClose()
    end
    -- Don't let it propagate to underlying widgets
    return true
end

return ConfirmBox
