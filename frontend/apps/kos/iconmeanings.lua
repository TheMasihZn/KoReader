-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Every icon, what it is called in each language, what that means, and its character: apps/kos/icons.data.csv (functions/iconMeanings.function).

    icon,text,embedding,font        play,"FA:پخش|اجرا,EN:play,IT:riproduci|suonare","FA:base64|base64,EN:base64,IT:base64|base64",U+10023F

1. icon: one row for each. "play" is resources/icons/mdlight/kos.menu.play.svg, other names see apps/kos/iconfont.lua.
2. text: <language>:<word>, one for each language, with commas between. Several words of one language: | between them. A new language
   is one more entry, nothing else changes. 3. embedding: the same places, each word as the 51 numbers of UniOS's word vectors
   (apps/kos/gemmavectors.lua), times 127, as int8 in base64; only for the icons of lines and buttons (names without a dot), the only
   ones that are looked for by their meaning. tools/iconMeanings.lua writes it.
4. font: the icon's character in the font of all icons. tools/iconFont.lua writes it, and a row for every new icon. An address never changes.

A button that is written in a language the table does not know gets the icon with the nearest meaning, when Gemma's file is on
the device. Below NEAR the answer is no icon rather than a wrong one. masih's own rows: <data folder>/icons/icons.csv, they come first;
a word without a language there counts for all of them.
]]

local Meanings = {}

Meanings.NEAR = 0.5 -- the cosine. Of 70 French, German and Spanish words, which are not in the table, 43 are right then, 23 get no answer, 4 a wrong one (tools/corridor/iconmeanings_test.lua)
Meanings.FILE = "frontend/apps/kos/icons.data.csv"

---------------------------------------------------------------- pure

--- One line of a CSV file as its fields ("" inside quotes is a quote).
function Meanings.fields(line)
    local out, at = {}, 1
    while at <= #line + 1 do
        if line:sub(at, at) == '"' then
            local text, to = "", at + 1
            while true do
                local stop = line:find('"', to, true) or #line + 1
                text = text .. line:sub(to, stop - 1)
                if line:sub(stop + 1, stop + 1) ~= '"' then to = stop + 1 break end
                text, to = text .. '"', stop + 2
            end
            out[#out + 1], at = text, (line:find(",", to, true) or #line + 1) + 1
        else
            local stop = line:find(",", at, true) or #line + 1
            out[#out + 1], at = line:sub(at, stop - 1), stop + 1
        end
    end
    return out
end

local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

--- 51 numbers of length 1 as text, and back.
function Meanings.pack(vector)
    local bytes, out = {}, {}
    for i, v in ipairs(vector) do bytes[i] = math.floor(v * 127 + 0.5) % 256 end
    for i = 1, #bytes, 3 do
        local n = bytes[i] * 65536 + (bytes[i + 1] or 0) * 256 + (bytes[i + 2] or 0)
        for k = 3, 0, -1 do
            local d = math.floor(n / 64 ^ k) % 64 + 1
            out[#out + 1] = DIGITS:sub(d, d)
        end
    end
    return table.concat(out)
end

function Meanings.unpack(text)
    if not text or #text ~= 68 then return nil end
    local out = {}
    for i = 1, #text, 4 do
        local n = 0
        for k = 0, 3 do
            local d = DIGITS:find(text:sub(i + k, i + k), 1, true)
            if not d then return nil end
            n = n * 64 + d - 1
        end
        for k = 2, 0, -1 do
            local b = math.floor(n / 256 ^ k) % 256
            out[#out + 1] = (b > 127 and b - 256 or b) / 127
        end
    end
    return out
end

--- "FA:پخش|اجرا,EN:play" as { { "FA", { "پخش", "اجرا" } }, { "EN", { "play" } } }. Without a language in front: one word, language "".
function Meanings.values(cell)
    local out = {}
    if not (cell or ""):match("^%u%u:") then return (cell or "") ~= "" and { { "", { cell } } } or out end
    for part in cell:gmatch("[^,]+") do
        local language, words = part:match("^%s*(%u%u):(.*)$")
        if language then
            local list = {}
            for word in words:gmatch("[^|]+") do list[#list + 1] = word end
            out[#out + 1] = { language, list }
        elseif #out > 0 then -- a comma inside a word
            local list = out[#out][2]
            list[#list] = (list[#list] or "") .. "," .. part
        end
    end
    return out
end

--- And back to the text of a cell.
function Meanings.cell(values)
    local out = {}
    for i, v in ipairs(values) do out[i] = v[1] == "" and v[2][1] or v[1] .. ":" .. table.concat(v[2], "|") end
    return table.concat(out, ",")
end

--- What an icon is called in a language ("fa", "it_IT"), else in English, else in the first one there is.
function Meanings.word(cell, language)
    local values, want = Meanings.values(cell), (language or "en"):sub(1, 2):upper()
    for _, l in ipairs{ want, "EN" } do
        for _, v in ipairs(values) do if v[1] == l then return v[2][1] end end
    end
    return values[1] and values[1][2][1]
end

--- One entry for each word of the icons of lines and buttons: { icon, text, language, packed }.
function Meanings.parse(text)
    local rows = {}
    for line in text:gmatch("[^\r\n]+") do
        local f = Meanings.fields(line)
        if f[1] ~= "" and not f[1]:find(".", 1, true) and not (f[1] == "icon" and f[2] == "text") then
            local packed = Meanings.values(f[3])
            for i, v in ipairs(Meanings.values(f[2])) do
                for k, word in ipairs(v[2]) do
                    rows[#rows + 1] = { icon = f[1], text = word:lower(), language = v[1], packed = packed[i] and packed[i][2][k] }
                end
            end
        end
    end
    return rows
end

--- The vector of a text of one or more words: the sum of the words, of length 1. word(w) gives the vector of one word.
function Meanings.vector(text, word)
    local sum, len = nil, 0
    for w in text:lower():gmatch("%S+") do
        local v = word(w)
        if v then
            sum = sum or {}
            for i, x in ipairs(v) do sum[i] = (sum[i] or 0) + x end
        end
    end
    if not sum then return nil end
    for _, x in ipairs(sum) do len = len + x * x end
    if len == 0 then return nil end
    for i, x in ipairs(sum) do sum[i] = x / math.sqrt(len) end
    return sum
end

--- The row with the nearest meaning, and how near (1 = the same). Single words only: the sum of a phrase is near to too much.
function Meanings.nearest(rows, vector)
    local best, most = nil, -2
    for _, r in ipairs(rows) do
        if r.vector == nil then r.vector = not (r.text or ""):find(" ", 1, true) and Meanings.unpack(r.packed) or false end
        if r.vector then
            local d = 0
            for i, x in ipairs(r.vector) do d = d + x * vector[i] end
            if d > most then best, most = r, d end
        end
    end
    return best, most
end

---------------------------------------------------------------- on the device

local function read(path)
    local f = path and io.open(path, "rb")
    if not f then return "" end
    local text = f:read("*a")
    f:close()
    return text
end

local rows
function Meanings.rows()
    if rows then return rows end
    local ok, storage = pcall(require, "datastorage")
    rows = ok and type(storage) == "table" and storage.getDataDir and Meanings.parse(read(storage:getDataDir() .. "/icons/icons.csv")) or {}
    for _, r in ipairs(rows) do r.own = true end
    for _, r in ipairs(Meanings.parse(read(Meanings.FILE))) do rows[#rows + 1] = r end
    return rows
end

--- The table is read again: a row or an address was added.
function Meanings.forget() rows = nil end

--- { { text, icon }, … }: the user's own rows, then English, in which most lines are written, then the other languages. So a word
-- that begins the same in two languages ("nota", "note") does not take the icon of an English line. Else in the order of the table.
function Meanings.words()
    local out = {}
    for round = 1, 3 do
        for _, r in ipairs(Meanings.rows()) do
            if round == (r.own and 1 or r.language == "EN" and 2 or 3) then out[#out + 1] = { r.text, r.icon } end
        end
    end
    return out
end

function Meanings.exact(text)
    text = text:lower()
    for _, r in ipairs(Meanings.rows()) do if r.text == text then return r.icon end end
end

local gemma, known = nil, {}
--- The icon with the nearest meaning, or nil. Only for short texts: a sentence means too many things.
function Meanings.near(text)
    if not text or text == "" then return nil end
    if known[text] ~= nil then return known[text] or nil end
    local _, spaces = text:gsub("%s+", "")
    if spaces > 2 then return nil end
    if gemma == nil then
        local ok, found = pcall(function()
            return require("apps/kos/gemmavectors").find(require("apps/kos/qfractal").here())
        end)
        gemma = ok and found or false
    end
    if not gemma then return nil end
    local vector = Meanings.vector(text, function(w) return gemma:word(w) end)
    local row, d = nil, 0
    if vector then row, d = Meanings.nearest(Meanings.rows(), vector) end
    known[text] = row and d >= Meanings.NEAR and row.icon or false
    return known[text] or nil
end

return Meanings
