-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Builds what an app shows in a window of a given size, for full-screen windows and panes alike.

* The app's `build(window, width, height)` runs with the window as its screen (apps/kos/subscreen.lua), and finds
  what suits this size in `window.config` (apps/kos/resources.lua).
* `max_content_dp` keeps content at a readable width, centred (Android's "expanded" layouts).
* `build` may return where things go instead of a widget: { y = { [1] = …, [-1] = … } } (apps/kos/ui/place.lua).
* Content that is taller than the window gets pages instead of being cut off.
* Nothing starts at the very edge: the content has a margin, except where a program says `edge = true` because it
  brings lines or a picture that go from side to side.
* Buttons are as wide as what they say, not as wide as the window (ButtonTable.natural).
]]

local Quantum = require("apps/kos/ui/quantum")
local Geom = require("ui/geometry")
local Resources = require("apps/kos/resources")
local Screen = require("device").screen
local SubScreen = require("apps/kos/subscreen")
local logger = require("logger")

local WindowContent = {}

local function run(win, width, height)
    win.placed = nil
    win.config = Resources.config(width, height)
    local ButtonTable = require("ui/widget/buttontable")
    local natural = ButtonTable.natural
    ButtonTable.natural = true
    local Menu = require("ui/widget/menu")
    local side = Menu.side
    Menu.side = not win.edge and 0 or nil -- the window's own margin is there already
    local ok, result = pcall(SubScreen.run, width, height, win.build, win, width, height)
    ButtonTable.natural = natural
    local Place = require("apps/kos/ui/place")
    if not (ok and Place.is(result)) then Menu.side = side end
    if ok then
        if not Place.is(result) then
            if type(result) == "table" and result._offsets and result.align and result.grid == nil and not win.edge then result.grid = true end
            return result
        end
        win.place_state = win.place_state or {}
        height = math.max(height, result.height or 0) -- a program may ask for more than there is: then it is scrolled
        local placed, widget = pcall(SubScreen.run, width, height, Place.new, {
            x = result.x, y = result.y, gap = result.gap, over = result.over, width = width, height = height, state = win.place_state, show_parent = win })
        Menu.side = side
        if placed then
            win.placed = widget
            return widget
        end
        result = widget
    end
    logger.err("Window: build failed for", win.title, result)
end

local function heightOf(content)
    local ok, size = pcall(content.getSize, content)
    return ok and size and size.h or 0
end

--- How high a window's content is by itself, or nil when it fills what it was given (apps/kos/ui/fit.lua).
function WindowContent.natural(win, content, height)
    if not content or win._scroller then return nil end
    local _, above = WindowContent.margin(win, win.content_width or 0)
    local needs = win.placed and win.placed.needs
    local h = needs and needs + above or heightOf(content)
    if h <= 0 or h >= height - Quantum.scale(2) then return nil end
    return h + above -- below it as much as above
end

--- The empty strip beside and above the content.
function WindowContent.margin(win, width)
    -- An Android screen on the board has the margins it brings; ours would cut it off when it is larger than its place.
    if win.edge or win.blueprint and win.blueprint.native then return 0, 0 end
    -- What is in it begins where every word and icon begins in its cell of the grid (apps/kos/ui/grid.lua), its rows on the lines.
    return math.min(require("apps/kos/ui/grid").inset(), math.floor(width / 16)), 0
end

--- @return the widget to show in width x height, or nil
function WindowContent.build(win, full_width, full_height)
    local side, above = WindowContent.margin(win, full_width)
    local width, height = full_width - 2 * side, math.max(0, full_height - above)
    local content_w = win.max_content_dp and math.min(width, Quantum.scale(win.max_content_dp)) or width
    win.content_width, win.content_height = content_w, height
    if win._scroller and win.cropping_widget == win._scroller then win.cropping_widget = nil end
    local before = win._scroller
    win._scroller = nil
    if not win.build then return end
    -- A program that counts its heights itself doesn't know that each part takes whole cells: it gets as much less as it was too high,
    -- when that is what it lacks; else its last buttons would lie on a second page.
    local short = win._short and win._short[height] or 0
    local content = run(win, content_w, height - short)
    if not content then return end
    local more = heightOf(content) - height
    if short == 0 and more > Quantum.scale(2) and more <= Quantum.rows(3) and more < height / 4 then
        local tried = run(win, content_w, height - more)
        if tried and heightOf(tried) <= height then
            content, win._short = tried, { [height] = more }
        end
    end
    -- On a blueprint the sheet is as long as the content (apps/kos/blueprint.lua); only beyond that it gets pages.
    local Blueprint = require("apps/kos/blueprint")
    local longest = win.blueprint and height * Blueprint.LONGEST or height
    if height > 0 and heightOf(content) > longest + Quantum.scale(2) then
        local scroller = require("ui/widget/container/scrollablecontainer"):new{
            dimen = Geom:new{ x = 0, y = 0, w = content_w, h = longest },
            show_parent = win,
            content,
        }
        scroller:initState()
        if before then -- built again: stay where the user was
            local y = before:getScrolledOffset().y
            -- the last page may begin lower than the lowest offset, with room below it: only another length moves it
            if before._max_scroll_offset_y ~= scroller._max_scroll_offset_y then y = math.min(y, scroller._max_scroll_offset_y) end
            scroller:setScrolledOffset(Geom:new{ x = 0, y = y })
            scroller:_hideTruncatedGridItemsIfRequested()
        end
        win._scroller, win.cropping_widget = scroller, scroller
        content = scroller
    end
    if side == 0 and content_w >= width then return content end
    local aside = require("apps/kos/ui/grid").down((width - content_w) / 2) -- narrower content in the middle: on the nearest line
    return require("ui/widget/container/framecontainer"):new{
        bordersize = 0, margin = 0, padding = 0,
        padding_left = side + aside, padding_right = side + aside, -- both: right to left
        padding_top = above,
        width = full_width,
        content,
    }
end

--- The title bar with the content below it, or above it (`low`) with the bar pinned to the bottom edge.
-- What the content leaves free gets UniOS's programs, or the button for them (apps/kos/appdrawer.lua).
function WindowContent.withBar(bar, content, height, low, win)
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local used = content and heightOf(content) or 0
    local free = win and not win.blueprint and win.in_switcher ~= false
        and require("apps/kos/appdrawer").part(bar.width, height - used, win, used == 0)
        or VerticalSpan:new{ width = height - used }
    local group = VerticalGroup:new{ align = "left" }
    if not low then table.insert(group, bar) end
    if content then table.insert(group, content) end
    table.insert(group, free)
    if low then table.insert(group, bar) end
    return group
end

return WindowContent
