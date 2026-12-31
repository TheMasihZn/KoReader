-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit, from the repository root: tests/kos/windowlayouttest.lua
-- Runs functions/windowLayout.function: each input line is [name, argument, …] for a function of docklayout.lua.
-- WRITE=1 in the environment writes the answers instead of comparing them.
package.path = "frontend/?.lua;" .. package.path
local D = dofile("frontend/apps/kos/docklayout.lua")
local decode = dofile("frontend/apps/kos/qstate.lua").decode
local base = "functions/windowLayout.function/windowLayout"

local function encode(v)
    if type(v) == "number" then
        return v == math.floor(v) and ("%d"):format(v) or (("%.4f"):format(v):gsub("0+$", ""))
    elseif type(v) ~= "table" then
        return type(v) == "string" and '"' .. v .. '"' or v == nil and "null" or tostring(v)
    end
    local out, keys = {}, {}
    if #v > 0 then
        for i, x in ipairs(v) do out[i] = encode(x) end
        return "[" .. table.concat(out, ",") .. "]"
    end
    for k in pairs(v) do keys[#keys + 1] = k end
    if #keys == 0 then return "[]" end
    table.sort(keys)
    for i, k in ipairs(keys) do out[i] = '"' .. k .. '":' .. encode(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

local answers = {}
for line in io.lines(base .. ".input") do
    local case = assert(decode(line))
    local a, b = D[case[1]]((table.unpack or unpack)(case, 2))
    answers[#answers + 1] = encode((case[1] == "grid" or case[1] == "makeRoom" and a) and { a, b } or a)
end
if os.getenv("WRITE") then
    local f = assert(io.open(base .. ".output", "w"))
    f:write(table.concat(answers, "\n"), "\n")
    f:close()
    return
end
local n = 0
for line in io.lines(base .. ".output") do
    n = n + 1
    assert(answers[n] == line, "line " .. n .. "\n got " .. tostring(answers[n]) .. "\nwant " .. line)
end
assert(n == #answers and n > 0)
print("windowlayouttest: " .. n .. " cases ok")
