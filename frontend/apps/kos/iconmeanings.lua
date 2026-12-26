--[[--
Which icon a word stands for: one table, apps/kos/icons.data.csv (functions/iconMeanings.function).

    icon,text,embedding        play,play,"base64"       play,پخش,"base64"

1. icon: resources/icons/mdlight/kos.menu.<icon>.svg   2. what it says, in any language   3. what it means: the 51 numbers of
UniOS's word vectors (apps/kos/gemmavectors.lua), times 127, as int8 in base64. tools/iconMeanings.lua writes column 3.

A button that is written in a language the table does not know gets the icon with the nearest meaning, when Gemma's file is on
the device. Below NEAR the answer is no icon rather than a wrong one. masih's own rows: <data folder>/icons/icons.csv, they come first.
]]

local Meanings = {}

Meanings.NEAR = 0.5 -- the cosine. Of 40 translated words outside the table 24 are right then, 14 get no answer, 2 a wrong one (tools/corridor/iconmeanings_test.lua)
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

function Meanings.parse(text)
    local rows = {}
    for line in text:gmatch("[^\r\n]+") do
        local f = Meanings.fields(line)
        if f[1] ~= "" and (f[2] or "") ~= "" and not (f[1] == "icon" and f[2] == "text") then
            rows[#rows + 1] = { icon = f[1], text = f[2]:lower(), packed = f[3] }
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

--- The row with the nearest meaning, and how near (1 = the same).
function Meanings.nearest(rows, vector)
    local best, most = nil, -2
    for _, r in ipairs(rows) do
        if r.vector == nil then r.vector = Meanings.unpack(r.packed) or false end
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
    for _, r in ipairs(Meanings.parse(read(Meanings.FILE))) do rows[#rows + 1] = r end
    return rows
end

--- { { text, icon }, … } in the order of the table.
function Meanings.words()
    local out = {}
    for i, r in ipairs(Meanings.rows()) do out[i] = { r.text, r.icon } end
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
            return require("apps/kos/gemmavectors").find(G_reader_settings and G_reader_settings:readSetting("q_root") or "/sdcard/Q")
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
