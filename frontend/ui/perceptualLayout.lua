--[[--
Perceptual layout: list sizes come from what is shown and how far away the eye is,
not from "divide the screen by N items".

Formulas (Masih notation):

    Scale          = Viewing_distance · (1 / Reference_distance)
    Font_size      = Base_font_size · Scale
    Line_height    = 1.3 · Pixels(Font_size)
    Item_height    = max( Line_height + 2 · Item_padding , Touch_minimum )
    Items_per_page = floor( Available_height · (1 / Item_height) )
    Required_width = Text_width(name) + Gap + Text_width(mandatory) + 2 · Item_padding
                     (the width at which name and mandatory just touch, before they cross)
    Minimum_width  = max over every item ever shown in a layout of Required_width

Every layout also feeds a heat map: a grid of where its text actually lands on screen.
The heat map and each layout's Minimum_width (in px and in cm, so another screen or the
launcher can use it) are kept in <settings dir>/layoutHeatmap.lua.
--]]

local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local LuaSettings = require("luasettings")
local RenderText = require("ui/rendertext")
local Size = require("ui/size")
local Screen = Device.screen

local PerceptualLayout = {
    referenceDistanceCm = 30, -- a phone held in the hand
    baseFontSize = 20,        -- item font size on that phone at that distance
    touchMinimumMm = 7,       -- smallest comfortable finger target
    maxItemsMeasured = 1000,  -- cap so huge folders stay fast
    gridColumns = 50,
    gridRows = 20,
}

local heatmap -- LuaSettings, opened lazily
local dirty = false

function PerceptualLayout.isEnabled()
    return G_reader_settings:readSetting("layoutMode") ~= "fixed"
end

function PerceptualLayout.viewingDistanceCm()
    return G_reader_settings:readSetting("viewingDistanceCm") or PerceptualLayout.referenceDistanceCm
end

function PerceptualLayout.scale()
    return PerceptualLayout.viewingDistanceCm() / PerceptualLayout.referenceDistanceCm
end

function PerceptualLayout.pxToCm(px)
    return px / Screen:getDPI() * 2.54
end

function PerceptualLayout.mmToPx(mm)
    return math.floor(mm / 25.4 * Screen:getDPI() + 0.5)
end

function PerceptualLayout.fontSize()
    return math.floor(PerceptualLayout.baseFontSize * PerceptualLayout.scale() + 0.5)
end

function PerceptualLayout.itemPadding()
    return math.floor(Size.padding.large * PerceptualLayout.scale() + 0.5)
end

function PerceptualLayout.itemHeight(font_size)
    local line_height = math.floor(1.3 * Screen:scaleBySize(font_size) + 0.5)
    return math.max(line_height + 2 * PerceptualLayout.itemPadding(),
                    PerceptualLayout.mmToPx(PerceptualLayout.touchMinimumMm))
end

function PerceptualLayout.itemsPerPage(available_height, font_size)
    return math.max(1, math.floor(available_height / PerceptualLayout.itemHeight(font_size)))
end

local function textWidth(face, text)
    if type(text) ~= "string" or text == "" then return 0 end
    return RenderText:sizeUtf8Text(0, Screen:getWidth() * 100, face, text, true, false).x
end

--- Width at which an item's name and its right-side text (size, date, count…) just touch.
function PerceptualLayout.requiredWidth(name, mandatory, font_name, font_size, infont_name, infont_size)
    local name_w = textWidth(Font:getFace(font_name, font_size), name)
    local mandatory_w = textWidth(Font:getFace(infont_name, infont_size), mandatory)
    local gap = mandatory_w > 0 and Size.span.horizontal_default or 0
    return name_w + gap + mandatory_w + 2 * PerceptualLayout.itemPadding()
end

local function open()
    if not heatmap then
        heatmap = LuaSettings:open(DataStorage:getSettingsDir() .. "/layoutHeatmap.lua")
    end
    return heatmap
end

--- Records one rendered page of a layout into the heat map.
-- @param layout_id string name of the layout (e.g. "filemanager")
-- @param rows list of { x = , y = , name_w = , mandatory_w = , w = , h = } in screen px
-- @param required_w widest Required_width among all items of this layout right now
function PerceptualLayout.record(layout_id, rows, required_w)
    local store = open()
    local entry = store:readSetting(layout_id) or {}
    local cols, nrows = PerceptualLayout.gridColumns, PerceptualLayout.gridRows
    local grid = entry.grid or {}
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local function mark(x0, x1, y0, y1)
        local c0 = math.max(1, math.floor(x0 / sw * cols) + 1)
        local c1 = math.min(cols, math.floor(x1 / sw * cols) + 1)
        local r0 = math.max(1, math.floor(y0 / sh * nrows) + 1)
        local r1 = math.min(nrows, math.floor(y1 / sh * nrows) + 1)
        for r = r0, r1 do
            grid[r] = grid[r] or {}
            for c = c0, c1 do
                grid[r][c] = (grid[r][c] or 0) + 1
            end
        end
    end
    for _, row in ipairs(rows) do
        if row.name_w > 0 then
            mark(row.x, row.x + row.name_w, row.y, row.y + row.h)
        end
        if row.mandatory_w > 0 then
            mark(row.x + row.w - row.mandatory_w, row.x + row.w, row.y, row.y + row.h)
        end
    end
    entry.grid = grid
    entry.gridColumns, entry.gridRows = cols, nrows
    if required_w > (entry.minimumWidthPx or 0) then
        entry.minimumWidthPx = required_w
        entry.minimumWidthCm = PerceptualLayout.pxToCm(required_w)
    end
    entry.viewingDistanceCm = PerceptualLayout.viewingDistanceCm()
    entry.screenDpi = Screen:getDPI()
    entry.updated = os.time()
    store:saveSetting(layout_id, entry)
    dirty = true
end

--- Smallest width (px on this screen) a layout needs, deduced from everything it has shown.
function PerceptualLayout.minimumWidth(layout_id)
    local entry = open():readSetting(layout_id)
    if not entry or not entry.minimumWidthCm then return nil end
    return math.floor(entry.minimumWidthCm / 2.54 * Screen:getDPI() + 0.5)
end

function PerceptualLayout.flush()
    if dirty and heatmap then
        heatmap:flush()
        dirty = false
    end
end

return PerceptualLayout
