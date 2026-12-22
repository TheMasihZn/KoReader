--[[--
Builds what an app shows in a window of a given size, for full-screen windows and panes alike.

* The app's `build(window, width, height)` runs with the window as its screen (apps/kos/subscreen.lua), and finds
  what suits this size in `window.config` (apps/kos/resources.lua).
* `max_content_dp` keeps content at a readable width, centred (Android's "expanded" layouts).
* Content that is taller than the window scrolls instead of being cut off.
]]

local Geom = require("ui/geometry")
local Resources = require("apps/kos/resources")
local Screen = require("device").screen
local SubScreen = require("apps/kos/subscreen")
local logger = require("logger")

local WindowContent = {}

local function run(win, width, height)
    win.config = Resources.config(width, height)
    local ok, result = pcall(SubScreen.run, width, height, win.build, win, width, height)
    if ok then return result end
    logger.err("Window: build failed for", win.title, result)
end

local function heightOf(content)
    local ok, size = pcall(content.getSize, content)
    return ok and size and size.h or 0
end

--- @return the widget to show in width x height, or nil
function WindowContent.build(win, width, height)
    local content_w = win.max_content_dp and math.min(width, Screen:scaleBySize(win.max_content_dp)) or width
    win.content_width, win.content_height = content_w, height
    if win._scroller and win.cropping_widget == win._scroller then win.cropping_widget = nil end
    local before = win._scroller
    win._scroller = nil
    if not win.build then return end
    local content = run(win, content_w, height)
    if not content then return end
    if height > 0 and heightOf(content) > height + Screen:scaleBySize(2) then
        local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
        local bar = ScrollableContainer:getScrollbarWidth()
        if content_w + bar > width then -- once more, with room for the scroll bar
            content_w = width - bar
            win.content_width = content_w
            content = run(win, content_w, height)
            if not content then return end
        end
        local scroller = ScrollableContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = math.min(width, content_w + bar), h = height },
            show_parent = win,
            swipe_full_view = false,
            content,
        }
        scroller:initState()
        if before then -- built again: stay where the user was
            local y = math.min(before:getScrolledOffset().y, scroller._max_scroll_offset_y)
            scroller:setScrolledOffset(Geom:new{ x = 0, y = y })
            scroller:_updateScrollBars()
        end
        win._scroller, win.cropping_widget = scroller, scroller
        content, content_w = scroller, scroller.dimen.w
    end
    if content_w >= width then return content end
    return require("ui/widget/container/centercontainer"):new{
        dimen = Geom:new{ w = width, h = height }, ignore_if_over = "height", content,
    }
end

--- The title bar with the content below it, or above it (`low`) with the bar pinned to the bottom edge.
function WindowContent.withBar(bar, content, height, low)
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    if not low then
        return VerticalGroup:new{ align = "left", bar, content or VerticalSpan:new{ width = height } }
    end
    local group = VerticalGroup:new{ align = "left" }
    if content then table.insert(group, content) end
    table.insert(group, VerticalSpan:new{ width = height - (content and heightOf(content) or 0) })
    table.insert(group, bar)
    return group
end

return WindowContent
