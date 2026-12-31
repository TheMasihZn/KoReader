-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Exports UniOS's keyboard layouts (frontend/ui/data/keyboardlayouts) as JSON for the Android
-- system keyboard (IntellijCommunityAndroid app/src/main/assets/keyboard/unios_layouts.json),
-- so the phone-wide keyboard has the same layouts as UniOS's own keyboard.
--   luajit tools/corridor/export_ime_layouts.lua [out.json]     (from the repository root)
-- Layouts that need an input engine of their own (ja, ko_KR, zh, zh_CN, vi) are left out.
package.path = "frontend/?.lua;" .. package.path
G_reader_settings = setmetatable({}, { __index = function() return function() return nil end end })
package.loaded["gettext"] = setmetatable({}, { __call = function(_, s) return s end })

local SKIP = { ja = true, ko_KR = true, zh = true, zh_CN = true, vi = true }
local NAMES = {
    ar = "العربية", bg = "Български", bn = "বাংলা", cs = "Čeština", da = "Dansk", de = "Deutsch",
    el = "Ελληνικά", en = "English", es = "Español", fa = "فارسی", fr = "Français", he = "עברית",
    hu = "Magyar", ipa = "IPA", ka = "ქართული", ml = "മലയാളം", nb_NO = "Norsk", pl = "Polski",
    pt_BR = "Português", qk = "Q optimized", qt = "Q thumb", ro = "Română", ru = "Русский",
    sk = "Slovenčina", sr = "Српски", sv = "Svenska", th = "ไทย", tr = "Türkçe", uk = "Українська",
}
-- same table as VirtualKeyboard.lang_to_keyboard_layout
local FILES = {
    ar = "ar_keyboard", bg = "bg_keyboard", bn = "bn_keyboard", cs = "cs_keyboard", da = "da_keyboard",
    de = "de_keyboard", el = "el_keyboard", en = "en_keyboard", es = "es_keyboard", fa = "fa_keyboard",
    fr = "fr_keyboard", he = "he_keyboard", hu = "hu_keyboard", ipa = "ipa_keyboard", ka = "ka_keyboard",
    ml = "ml_keyboard", nb_NO = "no_keyboard", pl = "pl_keyboard", pt_BR = "pt_keyboard", qk = "qk_keyboard",
    qt = "thumb_keyboard", ro = "ro_keyboard", ru = "ru_keyboard", sk = "sk_keyboard", sr = "sr_keyboard",
    sv = "sv_keyboard", th = "th_keyboard", tr = "tr_keyboard", uk = "uk_keyboard",
}
local BACKSPACE = "\238\157\173" -- U+E76D, the label VirtualKey treats as backspace
local MOVES = { ["←"] = "left", ["→"] = "right", ["↑"] = "up", ["↓"] = "down" }
local DIRS = { "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" }

local function json(v)
    local t = type(v)
    if t == "string" then
        return '"' .. v:gsub('[%c"\\]', function(c)
            local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t" }
            return m[c] or string.format("\\u%04x", c:byte())
        end) .. '"'
    elseif t == "number" or t == "boolean" then
        return tostring(v)
    elseif t == "table" then
        if #v > 0 or next(v) == nil then
            local out = {}
            for i = 1, #v do out[i] = json(v[i]) end
            return "[" .. table.concat(out, ",") .. "]"
        end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys)
        local out = {}
        for _, k in ipairs(keys) do out[#out + 1] = json(tostring(k)) .. ":" .. json(v[k]) end
        return "{" .. table.concat(out, ",") .. "}"
    end
    return "null"
end

local function text(v)
    if type(v) == "string" then return v end
    if type(v) == "table" and type(v[1]) == "string" then return v[1] end
end

--- One key on one layer: {k = kind, t = text, l = label, a = alternates}
local function cell(kbd, key, layer)
    local entry = key[layer]
    local t = text(entry)
    local label = (type(entry) == "table" and entry.label) or key.label or t
    if label == nil and t == nil then return nil end
    local c = { l = label }
    local probe = label or t
    if kbd.shiftmode_keys[probe] or (t and kbd.shiftmode_keys[t]) then c.k = "shift"
        if label == "" then c.l = "⇧" end -- a sign of KOReader's own font; Android's fonts don't have it
    elseif kbd.symbolmode_keys[probe] then c.k = "sym"
    elseif kbd.utf8mode_keys[probe] then c.k = "globe"
    elseif kbd.umlautmode_keys[probe] then c.k = "umlaut"
    elseif probe == BACKSPACE then c.k = "backspace"; c.l = "⌫"
    elseif MOVES[probe] then c.k = MOVES[probe]
    elseif t == "\n" then c.k = "enter"; c.l = "⏎"
    elseif t then c.k = "char"; c.t = t
    else return nil end
    if c.k == "char" and t == " " then c.l = (label and label ~= "_" and label) or "␣" end
    if type(entry) == "table" then
        local alts = {}
        for _, d in ipairs(DIRS) do
            local a = text(entry[d])
            if a and a ~= t then alts[#alts + 1] = a end
        end
        if #alts > 0 then c.a = alts end
    end
    return c
end

local out = {}
local order = {}
for id in pairs(FILES) do order[#order + 1] = id end
table.sort(order)
for _, id in ipairs(order) do
    if not SKIP[id] then
        local ok, kbd = pcall(require, "ui/data/keyboardlayouts/" .. FILES[id])
        if ok and type(kbd) == "table" and kbd.keys then
            kbd.shiftmode_keys = kbd.shiftmode_keys or {}
            kbd.symbolmode_keys = kbd.symbolmode_keys or {}
            kbd.utf8mode_keys = kbd.utf8mode_keys or {}
            kbd.umlautmode_keys = kbd.umlautmode_keys or {}
            local layers = {}
            for layer = kbd.min_layer or 1, kbd.max_layer or 4 do
                local rows = {}
                for r, row in ipairs(kbd.keys) do
                    local cells = {}
                    for _, key in ipairs(row) do
                        local entry = key[layer]
                        local w = (type(entry) == "table" and entry.width) or key.width or row.width or 1
                        local c = cell(kbd, key, layer)
                        if c then c.w = w; cells[#cells + 1] = c end
                    end
                    rows[r] = cells
                end
                layers[tostring(layer)] = rows
            end
            out[#out + 1] = { id = id, name = NAMES[id] or id, min = kbd.min_layer or 1,
                max = kbd.max_layer or 4, layers = layers }
            io.stderr:write("ok   ", id, "\n")
        else
            io.stderr:write("skip ", id, " ", tostring(kbd):sub(1, 120), "\n")
        end
    end
end
local path = arg[1] or "unios_layouts.json"
local f = assert(io.open(path, "w"))
f:write(json({ version = 1, source = "KoReader frontend/ui/data/keyboardlayouts", layouts = out }), "\n")
f:close()
io.stderr:write(#out, " layouts -> ", path, "\n")
