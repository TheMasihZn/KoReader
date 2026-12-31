-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Runs the examples of functions/uniIcon.function on apps/kos/appicons.lua, from the repository root:
    luajit tests/kos/uniicontest.lua            compare with uniIcon.output
    luajit tests/kos/uniicontest.lua --print    print the answers
]]
package.path = "frontend/?.lua;common/?.lua;" .. package.path

local there = {} -- the files that exist in this step
local function short(path)
    local suit = path:match("^data/cache/kos%-icons/(%d+)%-none%-000000%.svg$")
    if suit then return ("suit/%d"):format(tonumber(suit)) end
    local name = path:match("^data/icons/(.+)%.svg$")
    if name then return "user/" .. name end
    name = path:match("^resources/icons/mdlight/(.+)%.svg$")
    return name and "built/" .. name or path
end
package.loaded["datastorage"] = { getDataDir = function() return "data" end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path)
    local s = short(path)
    return (there[s] or s:match("^suit/")) and "file" or nil
end }

local Icons
local function fresh(files) -- the module remembers what exists, so each step gets a new one
    there = {}
    for _, f in ipairs(files or {}) do there[f] = true end
    Icons = dofile("frontend/apps/kos/appicons.lua")
end
local LONG = { user = "data/icons/", built = "resources/icons/mdlight/" }
local function id(text) return text ~= "" and text or nil end

local STEPS = {
    stem = function(text) return Icons.stem(text) end,
    hash = function(text) return Icons.hash(text) end,
    name = function(i, text) return Icons.lineName(id(i), text) end,
    words = function(text) return Icons.words(text) end,
    svg = function(suit, look) return Icons.suitSVG(suit, look) end,
    clear = function(svg) return Icons.withoutTile(svg) or "" end,
    colour = function(svg) return Icons.hasColour(svg) end,
    app = function(i, files) fresh(files); return short(Icons.app{ id = i }) end,
    line = function(i, text, files, used)
        fresh(files)
        local set, after = {}, {}
        for _, f in ipairs(used) do set[f:gsub("^(%a+)/", LONG) .. ".svg"] = true end
        local file = short((Icons.line(id(i), text, set)))
        for f in pairs(set) do after[#after + 1] = short(f) end
        table.sort(after)
        return { file, after }
    end,
}

-- a small JSON, enough for the examples
local function decode(s)
    local at = 1
    local value
    local function skip() at = s:find("[^ ]", at) or #s + 1 end
    local function text()
        local out = {}
        at = at + 1
        while true do
            local c = s:sub(at, at)
            if c == '"' then at = at + 1; return table.concat(out) end
            assert(c ~= "", "text without an end")
            if c == "\\" then
                c = s:sub(at + 1, at + 1)
                out[#out + 1] = assert(({ n = "\n", t = "\t", ['"'] = '"', ["\\"] = "\\" })[c], "escape")
                at = at + 2
            else out[#out + 1] = c; at = at + 1 end
        end
    end
    function value()
        skip()
        local c = s:sub(at, at)
        if c == '"' then return text() end
        if c == "[" or c == "{" then
            local out, close = {}, c == "[" and "]" or "}"
            at = at + 1; skip()
            while s:sub(at, at) ~= close do
                local key = #out + 1
                if c == "{" then key = text(); skip(); assert(s:sub(at, at) == ":"); at = at + 1 end
                out[key] = value(); skip()
                if s:sub(at, at) == "," then at = at + 1; skip() else assert(s:sub(at, at) == close, "list") end
            end
            at = at + 1
            return out
        end
        local word = s:match("^[%w%.%-]+", at)
        at = at + #word
        if word == "true" then return true elseif word == "false" then return false end
        return assert(tonumber(word))
    end
    return value()
end
local function encode(v)
    if type(v) == "table" then
        local out = {}
        for i, x in ipairs(v) do out[i] = encode(x) end
        return "[" .. table.concat(out, ",") .. "]"
    elseif type(v) == "string" then
        return '"' .. v:gsub('[\\"]', "\\%0"):gsub("\n", "\\n"):gsub("\t", "\\t") .. '"'
    elseif type(v) == "number" then return ("%.0f"):format(v) end
    return tostring(v)
end

local base = "functions/uniIcon.function/uniIcon"
local answers = arg[1] ~= "--print" and io.lines(base .. ".output")
local n, bad = 0, 0
for line in io.lines(base .. ".input") do
    n = n + 1
    local got = {}
    for i, step in ipairs(decode(line)) do
        fresh()
        got[i] = STEPS[step[1]](unpack(step, 2, 5))
    end
    got = encode(got)
    if not answers then print(got) else
        local want = answers()
        if got ~= want then bad = bad + 1; print(("line %d\n  want %s\n  got  %s"):format(n, tostring(want), got)) end
    end
end
if answers then
    if answers() then bad = bad + 1; print("more answers than examples") end
    print(("uniIcon: %d examples, %d wrong"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
