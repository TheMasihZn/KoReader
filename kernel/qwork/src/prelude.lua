-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What a job sees: Lua without files, system, C and compiled code. Values travel as JSON; an empty table is written as [].
local recv, send = recv, send
local type, pairs, tostring, tonumber, pcall, setfenv, loadstring = type, pairs, tostring, tonumber, pcall, setfenv, loadstring
local byte, char, find, sub, gsub, format, concat, floor = string.byte, string.char, string.find, string.sub, string.gsub, string.format, table.concat, math.floor
local tensor = tensor
local null = setmetatable({}, { __tostring = function() return "null" end })

---------------------------------------------------------------- JSON
local ESC = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }

local function utf8char(c)
    if c < 0x80 then return char(c) end
    if c < 0x800 then return char(0xC0 + floor(c / 64), 0x80 + c % 64) end
    if c < 0x10000 then return char(0xE0 + floor(c / 4096), 0x80 + floor(c / 64) % 64, 0x80 + c % 64) end
    return char(0xF0 + floor(c / 262144), 0x80 + floor(c / 4096) % 64, 0x80 + floor(c / 64) % 64, 0x80 + c % 64)
end

local function readString(s, at) -- at: after the quote
    local out, n = {}, 0
    while true do
        local e = find(s, '["\\]', at) or error("JSON: a text without its end", 0)
        n = n + 1
        out[n] = sub(s, at, e - 1)
        if byte(s, e) == 34 then return concat(out), e + 1 end
        local k = sub(s, e + 1, e + 1)
        at = e + 2
        n = n + 1
        if k == "u" then
            local c = tonumber(sub(s, at, at + 3), 16) or error("JSON: \\u", 0)
            at = at + 4
            if c >= 0xD800 and c < 0xDC00 and sub(s, at, at + 1) == "\\u" then
                local low = tonumber(sub(s, at + 2, at + 5), 16)
                if low and low >= 0xDC00 and low < 0xE000 then c, at = 0x10000 + (c - 0xD800) * 1024 + low - 0xDC00, at + 6 end
            end
            out[n] = utf8char(c)
        else
            out[n] = ESC[k] or error("JSON: \\" .. k, 0)
        end
    end
end

local WORDS = { ["true"] = true, ["false"] = false, null = null }
local value
local function skip(s, at) return find(s, "[^ \t\r\n]", at) or #s + 1 end

function value(s, at, depth)
    if depth > 200 then error("JSON: too deep", 0) end
    at = skip(s, at)
    local c = byte(s, at)
    if c == 34 then return readString(s, at + 1) end
    if c == 91 then
        local out, n = {}, 0
        at = skip(s, at + 1)
        if byte(s, at) == 93 then return out, at + 1 end
        while true do
            n = n + 1
            out[n], at = value(s, at, depth + 1)
            at = skip(s, at)
            local d = byte(s, at)
            at = at + 1
            if d == 93 then return out, at end
            if d ~= 44 then error("JSON: a list without its end", 0) end
        end
    end
    if c == 123 then
        local out = {}
        at = skip(s, at + 1)
        if byte(s, at) == 125 then return out, at + 1 end
        while true do
            local k
            at = skip(s, at)
            if byte(s, at) ~= 34 then error("JSON: a name is missing", 0) end
            k, at = readString(s, at + 1)
            at = skip(s, at)
            if byte(s, at) ~= 58 then error("JSON: : is missing", 0) end
            out[k], at = value(s, at + 1, depth + 1)
            at = skip(s, at)
            local d = byte(s, at)
            at = at + 1
            if d == 125 then return out, at end
            if d ~= 44 then error("JSON: an object without its end", 0) end
        end
    end
    local _, e, word = find(s, "^([%w%.%+%-]+)", at)
    if not e then error("JSON: nothing at " .. at, 0) end
    local v = WORDS[word]
    if v == nil then v = tonumber(word) end
    if v == nil then error("JSON: " .. word, 0) end
    return v, e + 1
end

local function decode(s)
    local v, at = value(s, 1, 0)
    if skip(s, at) <= #s then error("JSON: more than one value", 0) end
    return v
end

local QUOTE = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function quote(s) return '"' .. gsub(s, '[%z\1-\31"\\]', function(c) return QUOTE[c] or format("\\u%04x", byte(c)) end) .. '"' end

local function encode(v, out, depth)
    local t = type(v)
    if v == null or v == nil then out[#out + 1] = "null"
    elseif t == "boolean" then out[#out + 1] = tostring(v)
    elseif t == "string" then out[#out + 1] = quote(v)
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then error("a result is not a number JSON can hold: " .. tostring(v), 0) end
        out[#out + 1] = floor(v) == v and v > -1e15 and v < 1e15 and format("%d", v)
            or tonumber(format("%.15g", v)) == v and format("%.15g", v) or format("%.17g", v)
    elseif t == "table" and tensor.is(v) then
        out[#out + 1] = '{"data":['
        for i = 1, v.size do
            if i > 1 then out[#out + 1] = "," end
            encode(v[i], out, depth + 1)
        end
        out[#out + 1] = '],"shape":[' .. concat(v.shape, ",") .. "]}"
    elseif t == "table" then
        if depth > 100 then error("a result refers to itself or is too deep", 0) end
        local count = 0
        for _ in pairs(v) do count = count + 1 end
        if count == #v then
            out[#out + 1] = "["
            for i = 1, count do
                if i > 1 then out[#out + 1] = "," end
                encode(v[i], out, depth + 1)
            end
            out[#out + 1] = "]"
        else
            local names = {}
            for k in pairs(v) do
                if type(k) ~= "string" then error("a table of a result has gaps or mixes numbers and names", 0) end
                names[#names + 1] = k
            end
            table.sort(names) -- the same result is the same text on every device
            for i, k in ipairs(names) do
                out[#out + 1] = (i > 1 and "," or "{") .. quote(k) .. ":"
                encode(v[k], out, depth + 1)
            end
            out[#out + 1] = "}"
        end
    else error("a result can't be a " .. t, 0) end
    return out
end

---------------------------------------------------------------- the job
string.dump = nil
local function copy(t) local out = {} for k, v in pairs(t) do out[k] = v end return out end

local env = { null = null, tensor = tensor, os = { clock = os.clock, time = os.time }, string = string, table = copy(table), math = copy(math),
    bit = copy(require("bit")), coroutine = copy(coroutine), json = { decode = decode, encode = function(v) return concat(encode(v, {}, 0)) end } }
for _, name in ipairs{ "assert", "error", "ipairs", "next", "pairs", "pcall", "rawequal", "rawget", "rawset", "select", "setmetatable",
    "getmetatable", "tonumber", "tostring", "type", "unpack", "xpcall", "_VERSION" } do env[name] = _G[name] end
env._G = env

local function compile(text, name)
    if type(text) ~= "string" or byte(text) == 27 then return nil, "only Lua written as text" end
    local chunk, why = loadstring(text, name or "=job")
    return chunk and setfenv(chunk, env), why
end
env.loadstring = compile

local function answer(ok, v)
    if ok then
        local fine, text = pcall(encode, v, {}, 0)
        if fine then return send("+" .. concat(text)) end
        v = text
    end
    send("-" .. (type(v) == "string" and v or type(v) == "table" and "error" or tostring(v)))
end

local first = recv()
if not first then return end
local shared, run, program
local ok, why = pcall(function()
    local job = decode(first)
    shared = job.shared
    if shared == null then shared = nil end
    local chunk, wrong = compile(job.code)
    if not chunk then error(wrong, 0) end
    program = chunk()
    run = type(program) == "table" and program.run or program
    if type(run) ~= "function" then error("the code of a job must return a function, or a table with the function run", 0) end
    if type(program) == "table" and shared == nil then shared = program.shared end
end)
answer(ok, ok or why)
if not ok then return end

-- What is not JSON is a question about the job itself. JSON never begins with an exclamation mark.
local function ask(text)
    if text == "!cpu" then return os.clock() end -- seconds of processor this process has used
    if text == "!inputs" then
        local list = type(program) == "table" and program.inputs
        if type(list) == "function" then list = list(shared) end
        if type(list) ~= "table" then error("the job names no inputs", 0) end
        return list
    end
    local results = text:match("^!finish(.*)$")
    if results then
        local finish = type(program) == "table" and program.finish
        if not finish then return null end
        return finish(decode(results), shared)
    end
    error("unknown question", 0)
end
for text in recv do
    answer(pcall(function()
        if byte(text) == 33 then return ask(text) end
        return run(decode(text), shared)
    end))
end
