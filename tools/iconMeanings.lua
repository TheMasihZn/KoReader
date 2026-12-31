-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Writes the third column (embedding) of frontend/apps/kos/icons.data.csv.
    luajit tools/iconMeanings.lua <gemma-3-1b-it-Q4_K_M.gguf>
For a new word: write it into the cell of its icon (FA:…,EN:…,IT:…|…), run this, done.
]]
package.path = "frontend/?.lua;" .. package.path
local Meanings = require("apps/kos/iconmeanings")
local gemma, why = require("apps/kos/gemmavectors").open(arg[1] or "")
if not gemma then error("no word vectors: " .. tostring(why)) end
local f = assert(io.open(Meanings.FILE, "rb"))
local text = f:read("*a")
f:close()
local out = { "icon,text,embedding,font" }
local function field(s) return s:find('[",]') and '"' .. s:gsub('"', '""') .. '"' or s end
for line in text:gmatch("[^\r\n]+") do
    local r = Meanings.fields(line)
    if r[1] ~= "" and not (r[1] == "icon" and r[2] == "text") then
        local vectors = r[1]:find(".", 1, true) and {} or Meanings.values(r[2])
        for _, v in ipairs(vectors) do
            for i, words in ipairs(v[2]) do
                local vector = Meanings.vector(words, function(w) return gemma:word(w) end)
                v[2][i] = vector and Meanings.pack(vector) or "-" -- a word Gemma does not know keeps its place
            end
        end
        out[#out + 1] = field(r[1]) .. "," .. field(r[2] or "") .. "," .. field(Meanings.cell(vectors)) .. "," .. (r[4] or "")
    end
end
f = assert(io.open(Meanings.FILE, "wb"))
f:write(table.concat(out, "\n"), "\n")
f:close()
print(#out - 1 .. " rows")
