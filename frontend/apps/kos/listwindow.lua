-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Ready-made contents for app windows: a list, a text with buttons, or a set of buttons.

Apps that used KOReader's full-screen Menu, TextViewer or ButtonDialog as their main screen could not be
docked or floated. With these they are ordinary AppWindows (apps/kos/windows.lua).

    ListWindow.list{ title, subtitle, items = function() return item_table end }
        items: Menu items { text, mandatory, dim, callback, hold_callback }. The window stays open after a tap
        and lists the items again, so a changed state shows. win:reload() does it by hand.
        head = function(win, width, height) return widget end: a picture above the list.
    ListWindow.buttons{ title, buttons = function() return rows end }
        rows as for ButtonDialog, shown as a list (an entry with enabled = false is a heading).
    ListWindow.text{ title, text = string or function, buttons = rows, monospace = bool }

All three take on_close and return the window.
]]

local AppWindow = require("apps/kos/appwindow")

local ListWindow = {}

--- ButtonDialog rows -> Menu items, in reading order. Pure.
function ListWindow.fromButtons(rows)
    local items = {}
    for _, row in ipairs(rows) do
        for _, b in ipairs(row) do
            items[#items + 1] = {
                text = b.text,
                bold = b.enabled == false or nil,
                select_enabled = b.enabled,
                callback = b.callback,
                hold_callback = b.hold_callback,
            }
        end
    end
    return items
end

function ListWindow.list(o)
    local last_menu
    local window
    local function current() return window and (window.moved_to or window) end
    window = AppWindow:open{
        title = o.title,
        edge = true, -- a list has a margin of its own
        subtitle = type(o.subtitle) == "function" and o.subtitle() or o.subtitle,
        on_close = function(w)
            if window then window.list_closed = true end
            w.list_closed = true
            if o.on_close then o.on_close(w) end
        end,
        build = function(win, width, height)
            local Menu = require("ui/widget/menu")
            local page = last_menu and last_menu.page or 1
            local head = o.head and o.head(win, width, height)
            local menu = Menu:new{
                width = width, height = height - (head and head:getSize().h or 0),
                no_title = true, is_borderless = true, is_popout = false, fit_content = win.fit,
                item_table = o.items(),
                show_parent = win,
                onMenuSelect = function(_self, item)
                    if item.select_enabled == false or not item.callback then return true end
                    item.callback()
                    local w = current()
                    if w and not w.list_closed then w:refresh() end
                    return true
                end,
                onMenuHold = function(_self, item)
                    if item.hold_callback then item.hold_callback() else require("apps/kos/docs").openFor(item.callback) end
                    return true
                end,
            }
            -- Stay on the same page when the list is built again.
            if page > 1 and page <= (menu.page_num or 1) then menu:onGotoPage(page) end
            last_menu = menu
            win.natural_width = menu.fit_rows and menu:naturalWidth() or nil
            return head and require("ui/widget/verticalgroup"):new{ align = "left", head, menu } or menu
        end,
    }
    window.reload = function()
        local w = current()
        if w and not w.list_closed then w:refresh() end
    end
    return window
end

function ListWindow.buttons(o)
    return ListWindow.list{
        title = o.title, subtitle = o.subtitle, on_close = o.on_close,
        items = function() return ListWindow.fromButtons(o.buttons()) end,
    }
end

function ListWindow.text(o)
    return AppWindow:open{
        title = o.title,
        subtitle = o.subtitle,
        on_close = o.on_close,
        build = function(win, width, height)
            local Font = require("ui/font")
            local ScrollTextWidget = require("ui/widget/scrolltextwidget")
            local Size = require("ui/size")
            local FrameContainer = require("ui/widget/container/framecontainer")
            local VerticalGroup = require("ui/widget/verticalgroup")
            local buttons
            if o.buttons then
                buttons = require("ui/widget/buttontable"):new{
                    width = width, buttons = type(o.buttons) == "function" and o.buttons() or o.buttons, show_parent = win,
                }
            end
            local pad = 0 -- the window has a margin
            local text = type(o.text) == "function" and o.text() or o.text
            text = text ~= "" and text or " "
            local face = Font:getFace(o.monospace and "smallinfont" or "x_smallinfofont")
            local room = math.max(1, height - 2 * pad - (buttons and buttons:getSize().h or 0))
            if win.fit then -- no higher than the text
                local measure = require("ui/widget/textboxwidget"):new{ text = text, face = face, width = width - 2 * pad }
                room = math.min(room, measure:getSize().h)
                measure:free()
            end
            return VerticalGroup:new{
                align = "left",
                FrameContainer:new{
                    bordersize = 0, margin = 0, padding = pad,
                    ScrollTextWidget:new{
                        text = text,
                        face = face,
                        width = width - 2 * pad,
                        height = room,
                        dialog = win,
                    },
                },
                buttons,
            }
        end,
    }
end

return ListWindow
