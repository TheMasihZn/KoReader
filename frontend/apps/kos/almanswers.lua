-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The answers of the first ALM (masih's own alm.koplugin / rand.sh): no server, no model, no network.

`plugins/alm.koplugin/source.csv` has one row per odd page 1..603 of the Quran:
`<n>.html,<value>,<verse>,<verdict>,<advice>`, value 2 (very good), 1 (good), 0 (in between), -1 (bad).
An answer is one row drawn at random. rand.sh itself needs bash, which Android's own sh is not, so the
draw is done here, on the same table.

    local answers = AlmAnswers.load(path)       -- nil, err when the table can't be read
    local a = answers:draw()                    -- { index, value, verse, verdict, advice }
    answers:at(a.index); answers:step(a.index, 1)  -- this one; the next one (nil at the end)

Pure Lua, tested by tools/corridor/alm_test.lua.
]]

local AlmAnswers = {}
AlmAnswers.__index = AlmAnswers

--- Rows never hold quoted fields (checked by the test), so a comma always separates.
local function split(line)
    local out = {}
    for field in (line .. ","):gmatch("(.-),") do out[#out + 1] = (field:gsub("^%s+", ""):gsub("%s+$", "")) end
    return out
end

function AlmAnswers.load(path)
    local f, err = io.open(path, "rb")
    if not f then return nil, err end
    local self = setmetatable({ rows = {}, order = {}, position = {} }, AlmAnswers)
    for line in f:lines() do
        local c = split((line:gsub("\r$", "")))
        local n = tonumber(c[1]:match("^(%d+)%.html$"))
        if n and #c == 5 then
            self.rows[n] = { index = n, value = tonumber(c[2]), verse = c[3], verdict = c[4], advice = c[5] }
            self.order[#self.order + 1] = n
        end
    end
    f:close()
    if #self.order == 0 then return nil, "no answers in " .. path end
    table.sort(self.order)
    for i, n in ipairs(self.order) do self.position[n] = i end
    return self
end

--- A random whole number from 0 to 2^32-1, from the system (os.time would repeat within a second).
local function systemRandom()
    local f = io.open("/dev/urandom", "rb")
    local bytes = f and f:read(4)
    if f then f:close() end
    if bytes and #bytes == 4 then
        local a, b, c, d = bytes:byte(1, 4)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    return math.random(0, 2 ^ 31 - 1)
end

--- `random` (optional, for tests) returns a whole number >= 0.
function AlmAnswers:draw(random)
    return self.rows[self.order[(random or systemRandom)() % #self.order + 1]]
end

function AlmAnswers:at(index) return self.rows[index] end

function AlmAnswers:step(index, by)
    local i = self.position[index]
    return i and self.rows[self.order[i + by]]
end

return AlmAnswers
