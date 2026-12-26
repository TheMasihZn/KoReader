--[[--
Writes the third column (embedding) of frontend/apps/kos/icons.data.csv.
    luajit tools/iconMeanings.lua <gemma-3-1b-it-Q4_K_M.gguf>
Add a line "icon,text," to the table, run this, done.
]]
package.path = "frontend/?.lua;" .. package.path
local Meanings = require("apps/kos/iconmeanings")
local gemma, why = require("apps/kos/gemmavectors").open(arg[1] or "")
if not gemma then error("no word vectors: " .. tostring(why)) end
local f = assert(io.open(Meanings.FILE, "rb"))
local text = f:read("*a")
f:close()
local out = { "icon,text,embedding" }
local function field(s) return s:find('[",]') and '"' .. s:gsub('"', '""') .. '"' or s end
for _, r in ipairs(Meanings.parse(text)) do
    local v = Meanings.vector(r.text, function(w) return gemma:word(w) end)
    out[#out + 1] = field(r.icon) .. "," .. field(r.text) .. "," .. (v and Meanings.pack(v) or "")
end
f = assert(io.open(Meanings.FILE, "wb"))
f:write(table.concat(out, "\n"), "\n")
f:close()
print(#out - 1 .. " rows")
