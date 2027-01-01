local CheckButton = require("ui/widget/checkbutton")
local CheckMark = require("ui/widget/checkmark")
local Device = require("device")
local FFIUtil = require("ffi/util")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local Language = require("ui/language")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VirtualKeyboard = require("ui/widget/virtualkeyboard")
local Screen = Device.screen
local T = FFIUtil.template
local util = require("util")
local _ = require("gettext")

local input_dialog, check_button_bold, check_button_border, check_button_compact

local function getOrderedActivatedKeyboardLayouts()
    local keyboard_layouts = G_reader_settings:readSetting("keyboard_layouts", {})
    local activated_keyboards = {}
    for _, lang in ipairs(keyboard_layouts) do
        if VirtualKeyboard.lang_to_keyboard_layout[lang] then
            table.insert(activated_keyboards, lang)
        end
    end
    if #activated_keyboards == 0 then -- use default keyboard
        table.insert(activated_keyboards, VirtualKeyboard:getKeyboardLayout())
    elseif #activated_keyboards > 1 then
        table.sort(activated_keyboards)
    end
    return activated_keyboards
end

-- Returns a string with all selected keyboard layouts (comma separated) and
-- the count of the selectecd layouts.
-- If compact is set, only the abbreviations and the count are returned.
local function getActivatedKeyboardsStringCount(compact)
    local activated_keyboards = getOrderedActivatedKeyboardLayouts()
    if not compact then
        for i, lang in ipairs(activated_keyboards) do
            activated_keyboards[i] = Language:getLanguageName(lang)
        end
    end
    return table.concat(activated_keyboards, ", "), #activated_keyboards
end

local function genKeyboardLayoutsSubmenu()
    local item_table = {}
    for lang, keyboard_layout in FFIUtil.orderedPairs(VirtualKeyboard.lang_to_keyboard_layout) do
        table.insert(item_table, {
            text_func = function()
                local text = T("%1 (%2)", Language:getLanguageName(lang), lang:sub(1, 2))
                if G_reader_settings:readSetting("keyboard_layout_default") == lang then
                    text = text .. "   ★"
                end
                return text
            end,
            checked_func = function()
                local keyboard_layouts = G_reader_settings:readSetting("keyboard_layouts", {})
                return util.arrayContains(keyboard_layouts, lang)
            end,
            callback = function()
                local keyboard_layouts = G_reader_settings:readSetting("keyboard_layouts", {})
                local layout_index = util.arrayContains(keyboard_layouts, lang)
                if layout_index then
                    table.remove(keyboard_layouts, layout_index)
                else
                    if #keyboard_layouts < 4 then
                        table.insert(keyboard_layouts, lang)
                    else -- no more space in the 'globe' popup
                        UIManager:show(InfoMessage:new{
                            text = _("Up to four layouts can be enabled."),
                            timeout = 2,
                        })
                    end
                end
            end,
            hold_callback = function(touchmenu_instance)
                G_reader_settings:saveSetting("keyboard_layout_default", lang)
                touchmenu_instance:updateItems()
            end,
        })
    end
    return item_table
end

-- Generate the language specific settings menu on demand, and only for active layouts,
-- to avoid loading potentially complex/large data when the layout isn't enabled.
local function genLayoutSpecificSubmenu()
    local item_table = {}

    local activated_keyboards = getOrderedActivatedKeyboardLayouts()
    for _, lang in ipairs(activated_keyboards) do
        if VirtualKeyboard.lang_has_submenu[lang] then
            local keyboard_layout = VirtualKeyboard.lang_to_keyboard_layout[lang]
            local kb_pkg = "ui/data/keyboardlayouts/" .. keyboard_layout
            table.insert(item_table, {
                text = T("%1 (%2)", Language:getLanguageName(lang), lang),
                sub_item_table_func = function()
                    local keyboard = require(kb_pkg)
                    if keyboard.genMenuItems ~= nil then
                        return keyboard:genMenuItems()
                    else
                        return {
                            text = _("Not implemented"),
                        }
                    end
                end,
            })
        end
    end

    -- Be a little more user-friendly than an empty menu ;).
    if #item_table == 0 then
        table.insert(item_table, {
            text = _("Not available for any of your active layouts"),
        })
    end

    return item_table
end

local sub_item_table = {
    {
        text_func = function()
            local activated_keyboards, nb_keyboards = getActivatedKeyboardsStringCount()
            local item_text = T(_("Keyboard layouts: %1"), activated_keyboards)

            -- get width of text
            local tmp = TextWidget:new{
                text = item_text,
                face = Font:getFace("cfont"),
            }
            local item_text_w = tmp:getSize().w
            tmp:free()
            local checked_widget = CheckMark:new{ -- for layout, to :getSize()
                checked = true,
            }
            if item_text_w >= Screen:getWidth() - 2*Size.padding.default - checked_widget:getSize().w then
                item_text = T(_("Keyboard layouts (%1)"), nb_keyboards)
            end

            return item_text
        end,
        sub_item_table_func = genKeyboardLayoutsSubmenu,
    },
    {
        text = _("Layout-specific keyboard settings"),
        -- Lazy-loaded to avoid pinning potentially unnecessary data
        sub_item_table_func = genLayoutSpecificSubmenu,
    },
    {
        text = _("Remember last layout"),
        checked_func = function()
            return G_reader_settings:nilOrTrue("keyboard_remember_layout")
        end,
        callback = function()
            G_reader_settings:flipNilOrTrue("keyboard_remember_layout")
        end,
        separator = true,
    },
    {
        text = _("Keyboard appearance settings"),
        keep_menu_open = true,
        enabled_func = function()
            return G_reader_settings:isTrue("virtual_keyboard_enabled") or (Device:isTouchDevice() and not Device:hasKeyboard())
        end,
        callback = function(touchmenu_instance)
            local InputDialog = require("ui/widget/inputdialog")
            input_dialog = InputDialog:new{
                title = _("Keyboard font size"),
                -- do not use input_type = "number" to see letters on the keyboard
                input = tostring(G_reader_settings:readSetting("keyboard_key_font_size", VirtualKeyboard.default_label_size)),
                input_hint = "(16 - 30)",
                buttons = {
                    {
                        {
                            text = _("Close"),
                            id = "close",
                            callback = function()
                                UIManager:close(input_dialog)
                            end,
                        },
                        {
                            text = _("Apply"),
                            is_enter_default = true,
                            callback = function()
                                local font_size = tonumber(input_dialog:getInputText())
                                if font_size and font_size >= 16 and font_size <= 30 then
                                    G_reader_settings:saveSetting("keyboard_key_font_size", font_size)
                                    G_reader_settings:saveSetting("keyboard_key_bold", check_button_bold.checked)
                                    G_reader_settings:saveSetting("keyboard_key_border", check_button_border.checked)
                                    G_reader_settings:saveSetting("keyboard_key_compact", check_button_compact.checked)
                                    input_dialog._input_widget:onCloseKeyboard()
                                    input_dialog._input_widget:initKeyboard()
                                    input_dialog:onShowKeyboard()
                                    if touchmenu_instance then touchmenu_instance:updateItems() end
                                end
                            end,
                        },
                    },
                },
            }

            check_button_bold = CheckButton:new{
                text = _("in bold"),
                checked = G_reader_settings:isTrue("keyboard_key_bold"),
                parent = input_dialog,
            }
            input_dialog:addWidget(check_button_bold)
            check_button_border = CheckButton:new{
                text = _("with border"),
                checked = G_reader_settings:nilOrTrue("keyboard_key_border"),
                parent = input_dialog,
            }
            input_dialog:addWidget(check_button_border)
            check_button_compact = CheckButton:new{
                text = _("compact"),
                checked = G_reader_settings:isTrue("keyboard_key_compact"),
                parent = input_dialog,
            }
            input_dialog:addWidget(check_button_compact)

            UIManager:show(input_dialog)
            input_dialog:onShowKeyboard()
        end,
    },
}
if Device:hasKeyboard() or Device:hasScreenKB() then
    -- we use same pos. 4 as below so we are always above "keyboard appearance settings"
    -- The shortcut that temporarily toggles the keyboard while a field is focused: a
    -- lone Sym/ScreenKB press on devices that have such a key, otherwise Shift + Home.
    local vk_shortcut
    if Device:hasScreenKB() then
        vk_shortcut = _("'ScreenKB'")
    elseif Device:hasSymKey() then
        vk_shortcut = _("'Sym'")
    else
        vk_shortcut = _("'Shift' + 'Home'")
    end
    table.insert(sub_item_table, 4, {
        text = _("Show virtual keyboard"),
        help_text = T(_("Enable this setting to always display the virtual keyboard within a text input field. When a field is selected (in focus), you can temporarily toggle the keyboard on/off by pressing %1."), vk_shortcut),
        checked_func = function()
            return G_reader_settings:isTrue("virtual_keyboard_enabled")
        end,
        callback = function()
            G_reader_settings:flipNilOrFalse("virtual_keyboard_enabled")
            if G_reader_settings:nilOrFalse("virtual_keyboard_enabled") then
                UIManager:show(InfoMessage:new{
                    text = T(_("When a text field is selected (in focus), you can temporarily bring up the virtual keyboard by pressing %1."), vk_shortcut),
                })
            end
        end,
    })
end
if Device:isTouchDevice() then
    -- same pos. 4 as above so if both conditions are met we are above "Show virtual keyboard"
    table.insert(sub_item_table, 4, {
        text = _("Swipe to input additional characters"),
        checked_func = function()
            return G_reader_settings:nilOrTrue("keyboard_swipes_enabled")
        end,
        callback = function()
            G_reader_settings:flipNilOrTrue("keyboard_swipes_enabled")
        end,
    })
end

-- Where the keyboard sits: docked, split or floating (apps/kos/kbdplace)
do
    local ok_kp, KbdPlace = pcall(require, "apps/kos/kbdplace")
    if ok_kp then
        local function modeItem(mode, text)
            return {
                text = text,
                radio = true,
                checked_func = function() return KbdPlace.mode() == mode end,
                callback = function() KbdPlace.setMode(mode) end,
            }
        end
        table.insert(sub_item_table, {
            text_func = function()
                local names = { docked = _("docked"), split = _("split"), floating = _("floating") }
                return T(_("Keyboard position: %1"), names[KbdPlace.mode()])
            end,
            help_text = _("Docked: full width at the bottom, everything else moves up. Split: the keys in two halves for your thumbs. Floating: a smaller keyboard over the windows; drag ⠿ to move it, drop it at the bottom to dock it again. The buttons ▁ ⫼ ⧉ on the keyboard switch too."),
            sub_item_table = {
                modeItem("docked", _("Docked")),
                modeItem("split", _("Split")),
                modeItem("floating", _("Floating")),
                {
                    text_func = function() return T(_("Blur behind the keys: %1 %"), string.format("%.4g", require("apps/kos/keyblur").strength())) end,
                    help_text = _("A keyboard that stands over the windows is like frosted glass: 0 % is clear, 100 % is the strongest blur. Any number in between works, also 12.5."),
                    enabled_func = function() local KeyBlur = require("apps/kos/keyblur") return KeyBlur.on() and KeyBlur.allowed() end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        local KeyBlur, SpinWidget = require("apps/kos/keyblur"), require("ui/widget/spinwidget")
                        UIManager:show(SpinWidget:new{
                            title_text = _("Blur behind the keys"), unit = "%", precision = "%.4g",
                            value = KeyBlur.strength(), value_min = 0, value_max = 100, value_step = 1, value_hold_step = 10,
                            default_value = KeyBlur.DEFAULT,
                            callback = function(spin)
                                KeyBlur.set(spin.value)
                                if touchmenu_instance then touchmenu_instance:updateItems() end
                            end,
                        })
                    end,
                },
                {
                    text = _("All keys back to their places"),
                    help_text = _("Two fingers on the keys are a lens: open or close them. One finger that rests a moment and then pulls takes the keys along. ↶ on the keyboard takes the last of it back, this takes all of it back."),
                    enabled_func = function() return require("apps/kos/bendkeys").shaped() end,
                    callback = function() require("apps/kos/bendkeys").change(require("apps/kos/bendkeys").flat) end,
                },
                {
                    text_func = function() return T(_("Reach of a pull: %1 dp"), string.format("%.4g", require("apps/kos/bendkeys").reach())) end,
                    help_text = _("How far around the finger the keys go along when you bend the space of the keyboard."),
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        local BendKeys = require("apps/kos/bendkeys")
                        UIManager:show(require("ui/widget/spinwidget"):new{
                            title_text = _("Reach of a pull"), unit = "dp",
                            value = math.floor(BendKeys.reach() + 0.5), value_min = BendKeys.FINGER / 2, value_max = math.floor(math.max(Device.screen:getWidth(), Device.screen:getHeight()) * 160 / Device.screen:getDPI()),
                            value_step = 5, value_hold_step = 50, default_value = BendKeys.REACH,
                            callback = function(spin)
                                G_reader_settings:saveSetting("keyboard_bend_reach", spin.value)
                                if touchmenu_instance then touchmenu_instance:updateItems() end
                            end,
                        })
                    end,
                },
                {
                    text = _("Show what the keyboard covers"),
                    help_text = _("It covers the free places, which are transparent otherwise. Split keyboard: everything under the keys is squeezed into the free middle. Floating keyboard: it stands small beside the keys. You can touch it there as usual."),
                    checked_func = function() return require("apps/kos/lensview").enabled() end,
                    callback = function() require("apps/kos/lensview").setEnabled(not require("apps/kos/lensview").enabled()) end,
                },
                {
                    text = _("Bend it around a floating keyboard"),
                    help_text = _("What a floating keyboard covers bends around it, like light around a black hole, instead of standing straight beside it. Letters become slanted."),
                    enabled_func = function() return require("apps/kos/lensview").enabled() end,
                    checked_func = function() return require("apps/kos/lensview").bends() end,
                    callback = function() require("apps/kos/lensview").setBends(not require("apps/kos/lensview").bends()) end,
                },
                {
                    text = _("Show the handle on the keyboard"),
                    checked_func = function() return G_reader_settings:nilOrTrue("keyboard_handle") end,
                    callback = function() G_reader_settings:flipNilOrTrue("keyboard_handle") end,
                },
                {
                    text = _("Touchpad with your keys in the middle of the split keyboard"),
                    help_text = _("Slide a finger there to move the text cursor; tap, then tap and drag to select. The keys are the ones of IntelliJ's touchpad that mean something in a text field; they are in settings/touchpad.keys."),
                    checked_func = function() return G_reader_settings:nilOrTrue("keyboard_gap_pad") end,
                    callback = function() G_reader_settings:flipNilOrTrue("keyboard_gap_pad") end,
                },
            },
        })
    end
end

-- The phone's own keyboard (Gboard, Samsung Keyboard, voice typing...): apps/kos/systeminput
if Device:isAndroid() then
    local ok_si, SystemInput = pcall(require, "apps/kos/systeminput")
    local ok_sw, SwipeType = pcall(require, "apps/kos/swipetype")
    if ok_sw then
        table.insert(sub_item_table, {
            text = _("Swipe typing and word suggestions"),
            help_text = _("Slide a finger across the letters to write a whole word; the row above the keys shows the likeliest words, or the rest of the word while you tap. English, Persian, German and Italian. What you write is learnt (Q/keyboard/words-<language>.events), shared with the phone keyboard; never in password fields."),
            checked_func = function() return G_reader_settings:nilOrTrue("keyboard_swipe_typing") end,
            callback = function() G_reader_settings:flipNilOrTrue("keyboard_swipe_typing") end,
        })
        table.insert(sub_item_table, {
            text = _("Also learn words from what I say"),
            help_text = _("Words in Q/voice/transcript.jsonl (speech to text) count too. Off by default: that file also holds what other people near the phone said. Applies to this keyboard and the phone keyboard the next time their words load."),
            checked_func = function() return SwipeType.learnFromSpeech() end,
            callback = function() SwipeType.setLearnFromSpeech(not SwipeType.learnFromSpeech()) end,
            separator = true,
        })
    end
    if ok_si then
        table.insert(sub_item_table, {
            text = _("Use phone keyboard"),
            help_text = _("Text fields open your phone's own keyboard (with its voice typing, swipe and languages) instead of this one. What you type there appears in the field as you type. Tap ✓ or Back to close it."),
            enabled_func = function() return SystemInput.available() end,
            checked_func = function() return SystemInput.isAlways() end,
            callback = function()
                G_reader_settings:flipNilOrFalse(SystemInput.SETTING_ALWAYS)
            end,
        })
        table.insert(sub_item_table, {
            text = _("Phone keyboard strip on this keyboard"),
            help_text = _("Shows a \"⌨ Phone keyboard…\" strip on top of this keyboard. Tapping it opens your phone's keyboard once. Swiping down on 🌐 does the same."),
            enabled_func = function() return SystemInput.available() end,
            checked_func = function() return SystemInput.showStrip() end,
            callback = function()
                G_reader_settings:flipNilOrTrue(SystemInput.SETTING_STRIP)
            end,
        })
    end
end

return sub_item_table
