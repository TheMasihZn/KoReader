-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q emoji: short emoji strings that let a person see at a glance that two things are the same,
like the emoji Telegram shows during a call.

One fixed list of 256 emoji (emoji256.tsv: emoji \t English name \t Persian name), the same file
in the Q plugin, in the keyscan module (QEmoji.kt) and in Q/.q/emoji256.tsv. Byte i of a hash
picks entry i, so 4 emoji carry 32 bits.

  * node emoji   3 emoji  hash of the node's id or public key, shown above each node
  * pairing      4 emoji  hash of the shared pairing secret, the same on both phones
  * Q state      4 emoji  hash of every path and its content; equal emoji = equal Q

The names are there so the emoji can be read aloud (TTS) and heard back (STT), and so a screen
whose font has no emoji still shows something comparable. Pure Lua (5.1-5.4, LuaJIT).
]]

local QEmoji = {}

QEmoji.STATE_COUNT = 4
QEmoji.NODE_COUNT = 3

--- Parses emoji256.tsv text into { { emoji, en, fa }, ... } (index 1..256 = byte 0..255).
function QEmoji.parse(text)
    local list = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local e, en, fa = line:match("^([^\t]+)\t([^\t]+)\t([^\t]+)$")
        if e then list[#list + 1] = { emoji = e, en = en, fa = fa } end
    end
    return list
end

--- Entries picked by the first n bytes of a hex string. Returns nil when the hex is too short
--- or the list does not have 256 entries.
function QEmoji.fromHex(list, hex, n)
    n = n or QEmoji.STATE_COUNT
    if #list ~= 256 or type(hex) ~= "string" or #hex < 2 * n then return nil end
    local out = {}
    for i = 1, n do
        local b = tonumber(hex:sub(2 * i - 1, 2 * i), 16)
        if not b then return nil end
        out[i] = list[b + 1]
    end
    return out
end

--- "🐱🦊🍎⚓" (emoji only).
function QEmoji.emojiText(entries)
    if not entries then return "?" end
    local parts = {}
    for i, e in ipairs(entries) do parts[i] = e.emoji end
    return table.concat(parts)
end

--- Names joined, for reading aloud or for a font without emoji: lang "fa" or "en".
function QEmoji.names(entries, lang)
    if not entries then return "?" end
    local parts = {}
    for i, e in ipairs(entries) do parts[i] = (lang == "en") and e.en or e.fa end
    return table.concat(parts, lang == "en" and ", " or "، ")
end

--- "🐱🦊🍎⚓ (گربه، روباه، سیب، لنگر)".
function QEmoji.label(entries, lang)
    return QEmoji.emojiText(entries) .. " (" .. QEmoji.names(entries, lang) .. ")"
end

--- Entries whose names were heard in `text` (STT result), in the order they were heard.
--- Lets two people confirm by saying the names: equal lists = confirmed.
function QEmoji.heard(list, text)
    -- every occurrence of every name; the longest wins where names overlap ("سیب" in "سیب‌زمینی")
    local found = {}
    local low = (text or ""):lower()
    for _, e in ipairs(list) do
        for _, name in ipairs({ e.en, e.fa }) do
            local n = name:lower()
            local from = 1
            while true do
                local at = low:find(n, from, true)
                if not at then break end
                found[#found + 1] = { at = at, len = #n, entry = e }
                from = at + 1
            end
        end
    end
    table.sort(found, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.len > b.len
    end)
    local out, upto = {}, 0
    for _, f in ipairs(found) do
        if f.at > upto then
            out[#out + 1] = f.entry
            upto = f.at + f.len - 1
        end
    end
    return out
end

--- True when two entry lists are the same emoji in the same order.
function QEmoji.same(a, b)
    if not a or not b or #a ~= #b then return false end
    for i = 1, #a do
        if a[i].emoji ~= b[i].emoji then return false end
    end
    return true
end

return QEmoji
