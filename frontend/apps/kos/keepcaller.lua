-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Plugins stay on the call stack, so that filegate.lua knows who writes.

`return io.open(p, "wb")` is a tail call: Lua forgets the function it stands in, and the file would count as UniOS's own. A plugin's
source is therefore read with every such return as `return KEEP_CALLER(io.open(p, "wb"))`: the same values, the caller still there.
Lines stay where they are, so an error names the right one. Behaviour and cases: functions/filePermission.function.
]]
local KeepCaller = {}

local OPENS = { ["function"] = true, ["if"] = true, ["do"] = true, ["repeat"] = true }
local CLOSES = { ["end"] = true, ["until"] = true }

--- Pure: the source of a Lua file -> the same without tail calls.
function KeepCaller.rewrite(source)
    local out, copied = {}, 1
    local depth, returns = 0, {} -- returns: the ones still open, { from, last, depth, braces, call }
    local braces = 0
    local i, n = 1, #source
    if source:sub(1, 1) == "#" then i = source:find("\n", 1, true) or n + 1 end
    local puts = {} -- { place, text }
    local function finish()
        local r = returns[#returns]
        returns[#returns] = nil
        if r.call and r.first ~= "{" then
            puts[#puts + 1] = { r.from, " KEEP_CALLER(" }
            puts[#puts + 1] = { r.last + 1, ")" }
        end
    end
    while true do
        i = source:find("[^%s]", i)
        if not i then break end
        local c, stop, call = source:sub(i, i), i, false
        local word = source:match("^[%a_][%w_]*", i)
        if word then
            stop = i + #word - 1
        elseif c == "-" and source:sub(i + 1, i + 1) == "-" then
            local level = source:match("^%-%-%[(=*)%[", i)
            if level then
                local _, e = source:find("]" .. level .. "]", i, true)
                i = (e or n) + 1
            else
                i = source:find("\n", i, true) or n + 1
            end
            word = false -- a comment is nothing
        elseif c == '"' or c == "'" then
            stop = i + 1
            while true do
                stop = source:find("[\\" .. c .. "]", stop)
                if not stop then return source end
                if source:sub(stop, stop) == c then break end
                stop = stop + 2
            end
            call = true
        elseif c == "[" and source:find("^%[=*%[", i) then
            local _, e = source:find("]" .. source:match("^%[(=*)%[", i) .. "]", i, true)
            if not e then return source end
            stop, call = e, true
        elseif c:find("%d") then
            stop = select(2, source:find("^[%w%.]+", i))
        elseif c == "{" or c == "(" then
            braces = braces + 1
        elseif c == "}" or c == ")" then
            braces = braces - 1
            call = true
        end
        if word ~= false then
            local r = returns[#returns]
            if r and r.depth == depth and r.braces == braces and (c == ";" or CLOSES[word] or word == "else" or word == "elseif") then
                finish()
                r = returns[#returns]
            end
            if CLOSES[word] then depth = depth - 1 elseif OPENS[word] then depth = depth + 1 end
            if r then
                r.first = r.first or c
                r.last, r.call = stop, call
            end
            if word == "return" then returns[#returns + 1] = { from = stop + 1, depth = depth, braces = braces } end
            i = stop + 1
        end
    end
    while returns[1] do finish() end
    if #puts == 0 then return source end
    for k, p in ipairs(puts) do p[3] = k end
    table.sort(puts, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[3] < b[3] end)
    for _, p in ipairs(puts) do
        out[#out + 1] = source:sub(copied, p[1] - 1)
        out[#out + 1] = p[2]
        copied = p[1]
    end
    out[#out + 1] = source:sub(copied)
    return table.concat(out)
end

--- loadfile for a plugin's file.
function KeepCaller.loadfile(path)
    local f = io.open(path, "rb")
    local source = f and f:read("*a")
    if f then f:close() end
    if not source then return loadfile(path) end
    rawset(_G, "KEEP_CALLER", rawget(_G, "KEEP_CALLER") or function(...) return ... end)
    -- what doesn't load like this is loaded as it was
    return loadstring(KeepCaller.rewrite(source), "@" .. path) or loadfile(path)
end

function KeepCaller.dofile(path)
    local chunk, err = KeepCaller.loadfile(path)
    if not chunk then error(err, 0) end
    return chunk()
end

--- The files that a plugin takes in with require are read like that too.
function KeepCaller.install()
    if KeepCaller.installed then return end
    KeepCaller.installed = true
    table.insert(package.loaders, #package.loaders - 2, function(name) -- just before Lua's own search
        local path = package.searchpath(name, package.path)
        if path and path:find(".koplugin/", 1, true) then return (KeepCaller.loadfile(path)) end
    end)
end

return KeepCaller
