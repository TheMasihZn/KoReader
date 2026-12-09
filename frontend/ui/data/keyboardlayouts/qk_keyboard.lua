--[[--
"qk": KOReader's English keyboard with the letters moved to an optimized (finger travel) layout.

Which layout: the setting "keyboard_qk_layout" (set from Tools > Keyboard layout optimizer), else the
newest layout report in <Q>/keyboard (written by the Q app or the optimizer plugin), else
KeyInject.DEFAULT. Symbols, numbers and the bottom row stay where they are on the English keyboard.

VirtualKeyboard requires layouts once; the optimizer plugin drops this module from package.loaded
when the layout changes, so the next keyboard picks it up.
]]

local KeyInject = require("ui/data/keyinject")

-- a fresh copy of the English layout: dofile, not require, so the shared "en" table stays untouched
local en = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
local en_popup = dofile("frontend/ui/data/keyboardlayouts/keypopup/en_popup.lua")

local function qRoot()
    local root = G_reader_settings and G_reader_settings:readSetting("q_root")
    if root then return root end
    local ok, android = pcall(require, "android")
    if ok and android and android.getExternalStoragePath then return android.getExternalStoragePath() .. "/Q" end
    return (os.getenv("HOME") or ".") .. "/Q"
end

local function currentLayout()
    local s = G_reader_settings and G_reader_settings:readSetting("keyboard_qk_layout")
    if KeyInject.valid(s) then return s end
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if ok then
        local _, layout = KeyInject.newestInDir(qRoot() .. "/keyboard", lfs)
        if layout then return layout end
    end
    return KeyInject.DEFAULT
end

local map = KeyInject.letterMap(currentLayout()) or KeyInject.letterMap(KeyInject.DEFAULT)

-- en_keyboard.lua loads its own copy of en_popup, so a letter key is recognised by its content:
-- layer 1 is the popup of an upper-case letter, layer 2 the popup of the same letter in lower case
local function letterOf(key)
    local upper, lower = key[1], key[2]
    if type(upper) ~= "table" or type(lower) ~= "table" then return nil end
    local c = lower[1]
    if type(c) == "string" and c:match("^%l$") and upper[1] == c:upper() then return c end
end

for _, row in ipairs(en.keys) do
    for _, key in ipairs(row) do
        local c = letterOf(key)
        if c and map[c] then
            local n = map[c]
            key[1] = en_popup["_" .. n:upper() .. "_"]
            key[2] = en_popup["_" .. n .. "_"]
        end
    end
end

return en
