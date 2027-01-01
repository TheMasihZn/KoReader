-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The book of UniOS as a program (apps/kos/book.lua): read it, or say something to it.
]]
local Book = require("apps/kos/book")
local Docs = require("apps/kos/docs")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "book", is_doc_only = false }

function App:init()
    self.ui.menu:registerToMainMenu(self)
    for _i, zip in ipairs(Docs.PAGES) do if zip == Book.PAGES then return end end
    table.insert(Docs.PAGES, Book.PAGES) -- before the docs are unpacked, a second after the start
end

function App:addToMainMenu(menu_items)
    menu_items.book = { text = _("Book of UniOS"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function App:say()
    local dialog
    dialog = require("ui/widget/inputdialog"):new{
        title = _("Say something to the book"), input_hint = _("It becomes the next line of the book."), allow_newline = true,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Write"), callback = function()
                local ok, why = Book.say(dialog:getInputText())
                if not ok then
                    if why ~= "" then UIManager:show(InfoMessage:new{ text = _("It could not be written:") .. "\n" .. tostring(why) }) end
                    return -- the text stays where it is
                end
                UIManager:close(dialog)
                Book.open("book-here.md")
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function App:launchApp()
    local dialog
    dialog = require("ui/widget/buttondialog"):new{ title = _("Book of UniOS"), buttons = {
        { { text = _("Read"), callback = function() UIManager:close(dialog) Book.open() end } },
        { { text = _("Say something to the book"), callback = function() UIManager:close(dialog) self:say() end } },
    } }
    UIManager:show(dialog)
end

return App
