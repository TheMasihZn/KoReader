--[[--
A layout widget that puts objects under each other.
--]]

local BD = require("ui/bidi")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local VerticalGroup = WidgetContainer:extend{
    align = "center",
    allow_mirroring = true,
    grid = nil, -- UniOS: true = each part begins on a line of the grid (apps/kos/ui/grid.lua), a single line of text in the middle of its row
    _size = nil,
    _offsets = {},
}

function VerticalGroup:getSize()
    if not self._size then
        self._size = { w = 0, h = 0 }
        self._offsets = { }
        for i, widget in ipairs(self) do
            local w_size = widget:getSize()
            self._offsets[i] = {
                x = w_size.w,
                y = self._size.h,
            }
            if self.grid then
                self._offsets[i].y, self._size.h = require("apps/kos/ui/grid").row(self._size.h, w_size.h, w_size.w == 0)
            else
                self._size.h = self._size.h + w_size.h
            end
            if w_size.w > self._size.w then
                self._size.w = w_size.w
            end
        end
    end
    return self._size
end

function VerticalGroup:paintTo(bb, x, y)
    local size = self:getSize()
    local align = self.align
    if BD.mirroredUILayout() and self.allow_mirroring then
        if align == "left" then
            align = "right"
        elseif align == "right" then
            align = "left"
        end
    end

    for i, widget in ipairs(self) do
        if align == "center" then
            widget:paintTo(bb,
                x + math.floor((size.w - self._offsets[i].x) / 2),
                y + self._offsets[i].y)
        elseif align == "left" then
            widget:paintTo(bb, x, y + self._offsets[i].y)
        elseif align == "right" then
            widget:paintTo(bb,
                x + size.w - self._offsets[i].x,
                y + self._offsets[i].y)
        end
    end
end

function VerticalGroup:clear()
    self:free()
    -- Skip WidgetContainer:clear's free call, we just did that in our own free ;)
    WidgetContainer.clear(self, true)
end

function VerticalGroup:resetLayout()
    self._size = nil
    self._offsets = {}
end

function VerticalGroup:free()
    --print("VerticalGroup:free on", self)
    self:resetLayout()
    WidgetContainer.free(self)
end

return VerticalGroup
