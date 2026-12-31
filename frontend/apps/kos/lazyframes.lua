-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Lazy frames: store raw values now, give them labels later (lazy evaluation; every value ends up as a
value–label pair). Example from 30 Nov 2026: "5, 1.5, 10, 10, 10" was typed first; later 5 became
"intake (s)", 1.5 "vacuum (s)", and the three tens one phase of 30.

    local f = LazyFrames.new("5, 1.5, 10 10 10")      -- { t = os.time(), values = {5,1.5,10,10,10}, labels = {} }
    LazyFrames.label(f, 1, "intake (s)")
    LazyFrames.pairs(f)    -> { {value=5,label="intake (s)"}, {value=1.5,label=nil}, ... }
    LazyFrames.runs(f.values)  -> { {value=5,count=1,sum=5}, {value=1.5,count=1,sum=1.5}, {value=10,count=3,sum=30} }
    LazyFrames.stutter(f.values) -> steps, frequency      (2, 0.5)

Stutter: a step that repeats the value before it (Lamport's "stuttering step"). Stutter frequency here is a
WORKING definition for Masih's "stutter frequency" concept, which he has not defined yet:

    stutter_frequency = stutter_steps · 1/(number_of_steps)        number_of_steps = values − 1

Effectively zero: a run's sum counts as 0 when |sum| < epsilon (the setting; default 1e-9).

File format (.record, YAML-like, one frame per block, append-only):

    - t: 1764500000
      values: [5, 1.5, 10, 10, 10]
      labels: {1: "intake (s)", 2: "vacuum (s)"}
]]

local LazyFrames = {}

function LazyFrames.parse(text)
    local t = {}
    for n in tostring(text or ""):gmatch("[-+]?%d*%.?%d+[eE]?[-+]?%d*") do
        local v = tonumber(n)
        if v then t[#t + 1] = v end
    end
    return t
end

function LazyFrames.new(text, t)
    return { t = t or os.time(), values = LazyFrames.parse(text), labels = {} }
end

function LazyFrames.label(frame, i, label)
    if not frame.values[i] then return false end
    if label == nil or label == "" then frame.labels[i] = nil else frame.labels[i] = tostring(label) end
    return true
end

function LazyFrames.pairs(frame)
    local out = {}
    for i, v in ipairs(frame.values) do out[i] = { value = v, label = frame.labels[i] } end
    return out
end

function LazyFrames.unlabelled(frame)
    local n = 0
    for i = 1, #frame.values do if not frame.labels[i] then n = n + 1 end end
    return n
end

function LazyFrames.runs(values)
    local out = {}
    for _, v in ipairs(values or {}) do
        local last = out[#out]
        if last and last.value == v then
            last.count = last.count + 1
            last.sum = last.sum + v
        else
            out[#out + 1] = { value = v, count = 1, sum = v }
        end
    end
    return out
end

function LazyFrames.stutter(values)
    local n = #(values or {})
    if n < 2 then return 0, 0 end
    local s = 0
    for i = 2, n do if values[i] == values[i - 1] then s = s + 1 end end
    return s, s * (1 / (n - 1))
end

function LazyFrames.effective(sum, eps)
    eps = tonumber(eps) or 1e-9
    if math.abs(sum) < eps then return 0, true end
    return sum, false
end

local function num(v)
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.10g", v)
end

local function quote(s) return '"' .. tostring(s):gsub('[\\"]', "\\%0"):gsub("\n", " ") .. '"' end

function LazyFrames.toRecord(frames)
    local out = {}
    for _, f in ipairs(frames) do
        local vs = {}
        for i, v in ipairs(f.values) do vs[i] = num(v) end
        local ls, keys = {}, {}
        for k in pairs(f.labels) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do ls[#ls + 1] = k .. ": " .. quote(f.labels[k]) end
        out[#out + 1] = "- t: " .. tostring(f.t)
        out[#out + 1] = "  values: [" .. table.concat(vs, ", ") .. "]"
        out[#out + 1] = "  labels: {" .. table.concat(ls, ", ") .. "}"
    end
    return table.concat(out, "\n") .. (#out > 0 and "\n" or "")
end

local function unquote(s)
    return (s:gsub('\\(.)', "%1"))
end

function LazyFrames.parseRecord(text)
    local frames, cur = {}, nil
    for line in (tostring(text or "") .. "\n"):gmatch("([^\n]*)\n") do
        local t = line:match("^%- t:%s*(%d+)")
        if t then
            cur = { t = tonumber(t), values = {}, labels = {} }
            frames[#frames + 1] = cur
        elseif cur then
            local vs = line:match("^%s+values:%s*%[(.*)%]%s*$")
            local ls = line:match("^%s+labels:%s*{(.*)}%s*$")
            if vs then cur.values = LazyFrames.parse(vs) end
            if ls then
                for k, v in ls:gmatch('(%d+):%s*"(.-[^\\])"') do cur.labels[tonumber(k)] = unquote(v) end
            end
        end
    end
    return frames
end

return LazyFrames
