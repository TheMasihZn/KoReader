--[[--
To IPA: text → IPA, so that what is copied in UniOS is IPA (Masih, 2026-12-19:
"IPA becomes our official language … everything I copy, I copy only as IPA").

Words are looked up in the pronunciation lexicons in Q/lexicons/<language>.lexicon.tsv
(word<TAB>/ipa/, e.g. open-dict-data/ipa-dict; tools/phonemePipeline/ipaWords.py --fetch),
in his language order. A word with no entry is kept as it is, inside ⟨ ⟩, so nothing is lost.

"Copy as IPA" is a switch (every service is a switch): App installer → Copy as IPA.
]]

local ToIpa = { cache = nil }

ToIpa.ORDER = { "pes", "eng", "ita", "arb", "tur" }

function ToIpa.load(qRoot, order)
    local lex = {}
    for _, lang in ipairs(order or ToIpa.ORDER) do
        local f = io.open(qRoot .. "/lexicons/" .. lang .. ".lexicon.tsv", "rb")
        if f then
            for line in f:lines() do
                local word, ipa = line:match("^([^\t]+)\t/?([^/,]+)")
                if word and ipa then
                    word = word:lower()
                    if not lex[word] then lex[word] = ipa end      -- the first language in his order wins
                end
            end
            f:close()
        end
    end
    return lex
end

local PUNCT = { "،", "؟", "؛", "«", "»", "…", "“", "”", "‘", "’" }

local function peel(token)
    local head, tail = "", ""
    local changed = true
    while changed and token ~= "" do
        changed = false
        for _, p in ipairs(PUNCT) do
            if token:sub(1, #p) == p then head, token, changed = head .. p, token:sub(#p + 1), true end
            if token ~= "" and token:sub(-#p) == p then tail, token, changed = p .. tail, token:sub(1, -#p - 1), true end
        end
        local a = token:match("^%p+")
        if a then head, token, changed = head .. a, token:sub(#a + 1), true end
        local b = token:match("%p+$")
        if b and token ~= "" then tail, token, changed = b .. tail, token:sub(1, -#b - 1), true end
    end
    return head, token, tail
end

--- Converts text word by word; punctuation (Latin and Persian) and spaces stay.
function ToIpa.convert(text, lex)
    return (tostring(text or ""):gsub("[^%s]+", function(token)
        local head, word, tail = peel(token)
        if word == "" then return token end
        local ipa = lex[word:lower()]
        return head .. (ipa or ("⟨" .. word .. "⟩")) .. tail
    end))
end

local function qRoot()
    local saved = G_reader_settings and G_reader_settings:readSetting("q_root")
    return (type(saved) == "string" and saved ~= "") and saved or "/sdcard/Q"
end

function ToIpa.enabled()
    return G_reader_settings and G_reader_settings:isTrue("kos_copy_as_ipa")
end

--- Wraps the clipboard once: while the switch is on, copied text becomes IPA.
function ToIpa.installClipboardHook()
    local ok, Device = pcall(require, "device")
    if not ok or not Device.input or ToIpa._hooked or type(Device.input.setClipboardText) ~= "function" then return end
    ToIpa._hooked = true
    local original = Device.input.setClipboardText
    Device.input.setClipboardText = function(text, ...)
        if ToIpa.enabled() and type(text) == "string" then
            ToIpa.cache = ToIpa.cache or ToIpa.load(qRoot())
            text = ToIpa.convert(text, ToIpa.cache)
        end
        return original(text, ...)
    end
end

return ToIpa
