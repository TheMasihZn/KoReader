-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Models: models from Hugging Face as abilities of the whole system. The program itself is an Android screen of UniOS
(module models of the Android repository, zn.masih.models.ModelsActivity); this opens it, and puts "Models" into the menu of
selected text in the reader, because Android's own menu of selected text does not reach a page that KOReader draws.
]]
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "models", is_doc_only = false }

--- What Android's interface for Lua can carry: no zero byte, and no letter of four bytes (emoji); not longer than an Intent can take.
function App.carry(text)
    text = text:gsub("%z", ""):gsub("[\240-\247][\128-\191][\128-\191][\128-\191]", "")
    if #text > 100000 then
        text = text:sub(1, 100000):gsub("[\192-\255][\128-\191]*$", "")
    end
    return text
end

local function open(class, extras)
    if not require("apps/kos/claudeprograms").screen(class, extras) then
        UIManager:show(InfoMessage:new{ text = _("Models is not in this version. Update UniOS and try again.") })
    end
end

function App:init()
    if self.ui and self.ui.highlight then
        self.ui.highlight:addToHighlightDialog("14_models", function(this)
            return {
                text = _("Models"),
                enabled = this.selected_text ~= nil and (this.selected_text.text or "") ~= "",
                callback = function()
                    local text = App.carry(this.selected_text.text)
                    this:onClose()
                    open("zn.masih.models.TextActivity", { ["android.intent.extra.TEXT"] = text })
                end,
            }
        end)
    end
end

function App:launchApp()
    open("zn.masih.models.ModelsActivity", {})
end

return App
