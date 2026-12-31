-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What a program was left as: plain data out of a running simulation and back into a fresh one.

    local data = Kept.pack(sim)        -- a copy without functions; nil when the simulation can't be described by plain data
    Kept.unpack(sim, data)             -- puts it into a simulation that was made with the same settings
    Kept.values(specs, values, saved)  -- takes over the saved settings that the controls could have given (true: something was taken)
    Kept.text(data), Kept.read(text)   -- as text and back; the text is never run as a program
    Kept.leave(o, sim)                 -- all that is kept of a simulation; o is what SimWindow.open got
    Kept.start(o, record)              -- a simulation as it was left, or a fresh one (record nil or not fitting)
    Kept.load(id), Kept.save(id, record) -- the shared store: one file for each simulation in <settings>/simulations

Functions and metatables stay those of the fresh simulation, so a newer version of a program goes on with old data.
Lists of numbers only (measured values) are the most of it, so there is a limit on how much is kept.
]]

local Kept = {}

local MOST = 60000 -- values in one simulation

function Kept.pack(sim)
    local count, seen = 0, {}
    local function copy(v)
        local kind = type(v)
        if kind == "number" or kind == "string" or kind == "boolean" then
            count = count + 1
            if count > MOST then error("too much") end
            return v
        elseif kind == "table" then
            if seen[v] then error("a table is in two places") end -- it would come back as two tables
            seen[v] = true
            local out = {}
            for k, x in pairs(v) do
                if type(k) ~= "number" and type(k) ~= "string" then error("a key that is no text") end
                if type(x) ~= "function" then out[k] = copy(x) end
            end
            return out
        end
        error("not plain data: " .. kind)
    end
    local ok, data = pcall(copy, sim)
    return ok and type(data) == "table" and data or nil
end

function Kept.unpack(sim, data)
    for k, v in pairs(sim) do
        if data[k] == nil and type(v) ~= "function" then sim[k] = nil end
    end
    for k, v in pairs(data) do
        if type(v) == "table" and type(sim[k]) == "table" then Kept.unpack(sim[k], v) else sim[k] = v end
    end
    return sim
end

local function known(option) if type(option) == "table" then return option.value or option[2] end return option end

--- Could the control of this value have given v?
function Kept.fits(spec, v)
    if spec.type == "bool" then return type(v) == "boolean" end
    if spec.options then
        for _i, option in ipairs(spec.options) do if known(option) == v then return true end end
        return false
    end
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return false end
    if spec.type == "angle" then return math.abs(v) <= (spec.max or 360) end
    if (spec.open or spec.presets) and not spec.min and v <= 0 then return false end
    return v >= (spec.min or -math.huge) and v <= (spec.max or math.huge)
end

function Kept.values(specs, values, saved)
    local taken = false
    for _i, spec in ipairs(specs or {}) do
        local v = type(saved) == "table" and saved[spec.key]
        if v ~= nil and saved[spec.key] ~= nil and values[spec.key] ~= v and Kept.fits(spec, v) then
            values[spec.key] = v
            taken = true
        end
    end
    return taken
end

---------------------------------------------------------------- text: n1.5; s5:hello b1 {key value … }

function Kept.text(data)
    local out = {}
    local function put(v)
        local kind = type(v)
        if kind == "number" then
            out[#out + 1] = v ~= v and "nnan;" or v == math.huge and "ninf;" or v == -math.huge and "n-inf;" or ("n%.17g;"):format(v)
        elseif kind == "string" then
            out[#out + 1] = "s" .. ("%d"):format(#v) .. ":" .. v
        elseif kind == "boolean" then
            out[#out + 1] = v and "t" or "f"
        else
            out[#out + 1] = "{"
            for k, x in pairs(v) do put(k) put(x) end
            out[#out + 1] = "}"
        end
    end
    put(data)
    return table.concat(out)
end

local SPECIAL = { nan = 0 / 0, inf = math.huge, ["-inf"] = -math.huge }

--- nil when the text is damaged.
function Kept.read(text)
    local at = 1
    local function take(depth)
        local kind = text:sub(at, at)
        at = at + 1
        if kind == "t" or kind == "f" then return kind == "t" end
        if kind == "n" then
            local stop = assert(text:find(";", at, true))
            local word = text:sub(at, stop - 1)
            at = stop + 1
            local v = SPECIAL[word]
            if v == nil then v = assert(tonumber(word)) end
            return v
        elseif kind == "s" then
            local stop = assert(text:find(":", at, true))
            local size = assert(tonumber(text:sub(at, stop - 1)))
            at = stop + 1 + size
            assert(at <= #text + 1)
            return text:sub(stop + 1, stop + size)
        end
        assert(kind == "{" and depth < 50)
        local out = {}
        while text:sub(at, at) ~= "}" do
            local k = take(depth + 1)
            assert(k == k and type(k) ~= "table")
            out[k] = take(depth + 1)
        end
        at = at + 1
        return out
    end
    if type(text) ~= "string" then return nil end
    local ok, data = pcall(take, 0)
    return ok and at == #text + 1 and data or nil
end

---------------------------------------------------------------- a simulation of apps/kos/simwindow.lua

--- The settings as one text: a moment belongs to the settings it was reached with.
local function sign(o)
    local out = {}
    for i, spec in ipairs(o.params or {}) do
        local v = o.values[spec.key]
        out[i] = spec.key .. "=" .. (type(v) == "number" and ("%.17g"):format(v) or tostring(v))
    end
    return table.concat(out, "\n")
end

function Kept.leave(o, sim)
    local values = {}
    for _i, spec in ipairs(o.params or {}) do values[spec.key] = o.values[spec.key] end
    local data
    if o.keep then data = o.keep(sim) else data = Kept.pack(sim) end
    return { values = values, sign = sign(o), data = data }
end

function Kept.start(o, record)
    if type(record) ~= "table" then return o.make() end
    if o.before then pcall(o.before, record) end
    if o.params then Kept.values(o.params, o.values, record.values) end
    local ok, sim = pcall(o.make)
    if not ok then sim = o.make() end
    if type(record.data) == "table" and record.sign == sign(o) then
        local fits = pcall(o.again or Kept.unpack, sim, record.data) and pcall(o.scene, sim)
            and (not o.formulas or pcall(o.formulas, sim))
        if not fits then sim = o.make() end
    end
    return sim
end

local function place(id) return require("datastorage"):getDataDir() .. "/settings/simulations", id .. ".kept" end

function Kept.load(id)
    local folder, name = place(id)
    local f = io.open(folder .. "/" .. name, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return Kept.read(text)
end

--- Whole or not at all: a file half written is never read.
function Kept.save(id, record)
    local folder, name = place(id)
    local path = folder .. "/" .. name
    local f = io.open(path .. ".new", "wb")
    if not f then
        require("util").makePath(folder)
        f = io.open(path .. ".new", "wb")
        if not f then return false end
    end
    local ok = f:write(Kept.text(record))
    f:close()
    return ok and os.rename(path .. ".new", path) and true or false
end

return Kept
