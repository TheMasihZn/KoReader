-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A .formulas file as an animation: each definition is computed in every cell of an n by n tensor, frame by frame (functions/formulaField.function).

masih, 2026-12-30: animations are formulas of mathematics, and anybody can develop them in IntelliJ. The language is the one of all .formulas files
(apps/kos/mathc.lua). It has no loops and reaches nothing outside, so a formula from anywhere can be opened. IntelliJ's preview runs this same file.

    # Waves
    speed = 2                                              a number alone is an input: a control in the program
    light = 0.5 + 0.5·sin(2·π·(3·x + speed·t))             what is seen, 0 … 1; a system with `light` is an animation

    x, y          the middle of the cell, 0 … 1, from the left and from the top       n   cells in a row
    t             time in the circle, 0 … 1        k   number of the frame, from 1    heat   the control Heat of the program, 1 … 9
    last(u)       u in the same cell one frame earlier; 0 before the first            frames = 64   length of the circle; 2·n when it isn't said
    near(u, a, b)     u in the cell a to the right and b below; all sides are joined. Also near(last(u), a, b)
    laplace(u)    how much the cells around are above this one: the second derivative, d²u/dx² + d²u/dy². Also laplace(last(u))
    noise(1)      a random number, 0 … 1, another one in each cell and frame; noise(2) … noise(9) are others
    grain(1)      a random number for each cell that stays the same in all frames
    a < b, a > b  1 or 0; if(a < b, this, otherwise)

    local formulas, errors = Field.read(text)      formulas: nil when there is no `light`; errors: { { line =, text = } … }, empty when all is well
    formulas.id, .title, .tex, .inputs             inputs: { { name =, default =, min =, max =, step = } … }
    formulas.usesHeat
    formulas:with(values)                          the same with other inputs; what Animator.fire takes
Plain Lua; test: tests/kos/formulafieldtest.lua.
]]
local Mathc = require("apps/kos/mathc")

local Field = { MOST = 600, SECONDS = 8, ROUNDS = 12 }

local floor, max, min = math.floor, math.max, math.min
local GIVEN = { x = true, y = true, t = true, k = true, n = true, heat = true }

--- Where a control of a number goes: from 0 to twice the number, in about a hundred steps.
function Field.range(name, v)
    if name == "frames" then return 2, Field.MOST, 1 end
    if v == 0 then return -1, 1, 0.01 end
    local step = 10 ^ floor(math.log(math.abs(v)) / math.log(10) - 1)
    if v == floor(v) and math.abs(v) >= 5 then step = max(1, step) end
    return min(0, 2 * v), max(0, 2 * v), step
end

local function fail(text) error({ text = text }, 0) end

--- The numbers of the built-in fire's sparks (apps/kos/animator.lua), so that a formula can make exactly that fire.
local function random(seed, count)
    local s, out = 7919 * seed, {}
    for i = 1, count do
        s = s * 16807 % 2147483647
        out[i] = floor(s / 2048) % 1000 / 1000
    end
    return out
end

--- One definition as Lua. Only what stands here gets into it: no name of the file does.
local function code(def, sys, values)
    local numbers, arrays, list, needs = {}, {}, {}, {}
    local function number(v) numbers[#numbers + 1] = v return "V[" .. #numbers .. "]" end
    local function array(kind, name)
        local key = kind .. " " .. name
        if not arrays[key] then
            list[#list + 1] = { kind = kind, name = name }
            arrays[key] = "a" .. #list
        end
        return arrays[key]
    end
    local function field(node, what) -- u or last(u)
        local past = node and node.kind == "call" and node.name == "last"
        if past then node = #node.args == 1 and node.args[1] or nil end
        if not node or node.kind ~= "var" or not sys.by_name[node.name] then fail(what .. " needs the name of a definition") end
        needs[node.name] = true
        return array(past and "last" or "now", node.name)
    end
    local put
    local function call(node)
        local name, args = node.name, node.args
        if name == "last" then return field(node, "last(…)") .. "[c]" end
        if name == "near" then
            if #args ~= 3 then fail("near(u, a, b) needs three things") end
            return ("%s[(cy + floor(%s + 0.5)) %% n * n + (cx + floor(%s + 0.5)) %% n + 1]"):format(field(args[1], "near(…)"), put(args[3]), put(args[2]))
        end
        if name == "laplace" then
            if #args ~= 1 then fail("laplace(u) needs one thing") end
            return "laplace(" .. field(args[1], "laplace(…)") .. ", c)"
        end
        if name == "noise" or name == "grain" then
            local seed = Mathc.plainNumber(args[1])
            if #args ~= 1 or not seed or seed ~= floor(seed) or seed < 1 or seed > 9 then fail(name .. "(…) needs a whole number from 1 to 9") end
            return array(name, ("%d"):format(seed)) .. (name == "noise" and "[at + c]" or "[c]")
        end
        local spec = Mathc.FUNCTIONS[name]
        if not spec then fail("there is no function " .. name) end
        if spec.arity > 0 and #args ~= spec.arity or #args == 0 then fail(("%s needs %d"):format(name, max(1, spec.arity))) end
        local out = {}
        for i, a in ipairs(args) do out[i] = put(a) end
        return array("function", name) .. "(" .. table.concat(out, ", ") .. ")"
    end
    function put(node)
        if node.kind == "num" then return number(node.value) end
        if node.kind == "paren" then return "(" .. put(node.expr) .. ")" end
        if node.kind == "unary" then return "(" .. (node.op == "-" and "-" or "") .. put(node.expr) .. ")" end
        if node.kind == "call" then return call(node) end
        if node.kind == "binop" then
            local text = "(" .. put(node.left) .. " " .. node.op .. " " .. put(node.right) .. ")"
            return (node.op == "<" or node.op == ">") and "(" .. text .. " and 1 or 0)" or text
        end
        local name = node.name
        local d = sys.by_name[name]
        if d and d.default ~= nil then return number(values[name] or d.default) end
        if d then
            needs[name] = true
            return array("now", name) .. "[c]"
        end
        if GIVEN[name] then return name end
        if Mathc.CONSTANTS[name] then return number(Mathc.CONSTANTS[name].value) end
        fail(name .. " is not defined")
    end
    local value = put(def.ast)
    local lines = { "local V, given, floor, laplace, n, heat = ...", "return function(out, k, t, at)" }
    for i = 1, #list do lines[#lines + 1] = ("local a%d = given(%d)"):format(i, i) end
    lines[#lines + 1] = "local c = 0 for cy = 0, n - 1 do local y = (cy + 0.5) / n for cx = 0, n - 1 do local x = (cx + 0.5) / n c = c + 1"
    lines[#lines + 1] = "local v = " .. value .. " out[c] = v == v and v or 0 end end end"
    local make = (loadstring or load)(table.concat(lines, "\n"), "=" .. def.name)
    if not make then fail("this formula is too long") end
    return { make = make, numbers = numbers, list = list, needs = needs, name = def.name }
end

--- What `light` needs, in the order in which it is computed.
local function parts(sys, values)
    local all, order, seen = {}, {}, {}
    for _i, def in ipairs(Mathc.outputs(sys)) do
        local ok, part = pcall(code, def, sys, values)
        if not ok then return nil, { line = def.line, text = type(part) == "table" and part.text or tostring(part) } end
        all[def.name] = part
    end
    local todo = { "light" }
    while #todo > 0 do
        local name = table.remove(todo)
        if all[name] and not seen[name] then
            seen[name] = true
            for need in pairs(all[name].needs) do todo[#todo + 1] = need end
        end
    end
    for _i, def in ipairs(Mathc.outputs(sys)) do if seen[def.name] and def.name ~= "frames" then order[#order + 1] = all[def.name] end end
    return order
end

--- show(k, u) for each frame, as Animator.burn does it. Gives back how many cells jump at the seam.
local function burn(f, n, heat, show)
    local all, order = n * n, f.order
    local period = 2 * n
    if f.sys.by_name.frames then
        local v = Mathc.compile(Mathc.subsystem(f.sys, "frames")):eval{ n = n, heat = heat, frames = f.values.frames }
        period = max(2, min(Field.MOST, floor(v.frames or period)))
    end
    local now, before, streams, memory = {}, {}, {}, false
    local around = {}
    for y = 0, n - 1 do
        for x = 0, n - 1 do
            local up, down, left, right = (y - 1) % n * n, (y + 1) % n * n, (x - 1) % n + 1, (x + 1) % n + 1
            for _i, v in ipairs{ up + left, up + right, down + left, down + right, up + x + 1, down + x + 1, y * n + left, y * n + right } do around[#around + 1] = v end
        end
    end
    local function laplace(u, c) -- 1 2 1  2 -12 2  1 2 1, by 4: the same to all sides, also slantwise
        local a = (c - 1) * 8
        return (u[around[a + 1]] + u[around[a + 2]] + u[around[a + 3]] + u[around[a + 4]]
            + 2 * (u[around[a + 5]] + u[around[a + 6]] + u[around[a + 7]] + u[around[a + 8]]) - 12 * u[c]) / 4
    end
    local steps = {}
    for i, part in ipairs(order) do
        now[part.name], before[part.name] = {}, {}
        for c = 1, all do now[part.name][c], before[part.name][c] = 0, 0 end
        local list = part.list
        for _i, a in ipairs(list) do
            if a.kind == "last" then memory = true end
            if a.kind == "noise" or a.kind == "grain" then
                local key = a.kind .. a.name
                streams[key] = streams[key] or random(tonumber(a.name) + (a.kind == "grain" and 9 or 0), a.kind == "noise" and all * period or all)
            end
        end
        local function given(j)
            local a = list[j]
            if a.kind == "now" then return now[a.name] end
            if a.kind == "last" then return before[a.name] end
            if a.kind == "function" then return Mathc.FUNCTIONS[a.name].fn end
            return streams[a.kind .. a.name]
        end
        steps[i] = { name = part.name, run = part.make(part.numbers, given, floor, laplace, n, heat) }
    end
    -- `last` of an input is the input
    for name, d in pairs(f.sys.by_name) do
        if d.default ~= nil then
            local v, same = f.values[name] or d.default, {}
            for c = 1, all do same[c] = v end
            now[name], before[name] = same, same
        end
    end
    local clock = os and os.clock or function() return 0 end
    local till = clock() + Field.SECONDS
    local function turn(k)
        if f.stop and f.stop() then fail("stopped") end
        if clock() > till then fail(("too much to compute: more than %d seconds"):format(Field.SECONDS)) end
        for _i, s in ipairs(steps) do before[s.name], now[s.name] = now[s.name], before[s.name] end
        for _i, s in ipairs(steps) do s.run(now[s.name], k, (k - 1) / period, (k - 1) % period * all) end
        return now.light
    end
    local function copy(u) local out = {} for c = 1, all do out[c] = u[c] end return out end
    if memory then -- until it goes in a circle
        for round = 1, Field.ROUNDS do
            local kept = {}
            for _i, s in ipairs(steps) do kept[s.name] = copy(now[s.name]) end
            for k = 1, period do turn(k) end
            local same = round > 1
            for _i, s in ipairs(steps) do
                local a, b = kept[s.name], now[s.name]
                for c = 1, all do if a[c] ~= b[c] and not (math.abs(a[c] - b[c]) < 1e-6) then same = false break end end
                if not same then break end
            end
            if same then break end
        end
    end
    local u, first = {}, nil
    local function seen(light) for c = 1, all do u[c] = 256 * max(0, min(1, light[c])) end return u end
    for k = 1, period do
        seen(turn(k))
        first = first or copy(u)
        show(k, u)
    end
    seen(turn(memory and 1 or period + 1)) -- without memory: is t = 1 the same as t = 0?
    local jump = 0
    for c = 1, all do if min(3, floor(u[c] / 64)) ~= min(3, floor(first[c] / 64)) then jump = jump + 1 end end
    return jump
end

local Formula = {}
Formula.__index = Formula

function Formula:with(values)
    local f = setmetatable({}, Formula)
    for k, v in pairs(self) do f[k] = v end
    f.values = {}
    local s = self.text
    for _i, input in ipairs(self.inputs) do
        local v = values and tonumber(values[input.name])
        if v and v == v and math.abs(v) < math.huge and v ~= input.default then
            f.values[input.name] = v
            s = s .. "\n" .. input.name .. "=" .. v
        end
    end
    f.order = assert(parts(self.sys, f.values))
    -- a fire is known in a .record by this name: another formula or other inputs, another name
    local sum = 0
    for i = 1, #s do sum = (sum * 131 + s:byte(i)) % 2147483647 end
    f.id = "f" .. ("%d"):format(sum)
    f.burn = function(n, heat, show) return burn(f, n, heat, show) end
    return f
end

local function errorsOf(list)
    local out = {}
    for i, text in ipairs(list) do out[i] = { line = tonumber(text:match("^line (%d+)")) or 1, text = (text:gsub("^line %d+:? ?", "")) } end
    return out
end

function Field.read(text)
    local fine, sys = pcall(Mathc.parse, text)
    if not fine then return nil, { { line = 1, text = "this can't be read" } } end
    local found
    for _i, s in ipairs(sys.sections) do if s.by_name.light then found = s break end end
    if not found then return nil, errorsOf(sys.errors) end
    if #found.errors > 0 then return nil, errorsOf(found.errors) end
    for name, d in pairs(found.by_name) do
        if GIVEN[name] then return nil, { { line = d.line, text = name .. " is given; take another name" } } end
    end
    local compiled, why = Mathc.compile(found)
    if not compiled then return nil, { { line = found.by_name.light.line, text = why } } end
    compiled.sections = nil
    local f = setmetatable({ sys = compiled, text = text, title = found.title, inputs = {}, frames = 0, bright = 4, usesHeat = false }, Formula)
    for _i, input in ipairs(Mathc.inputs(compiled)) do
        if input.free then
            if input.name == "heat" then f.usesHeat = true end
        else
            local from, to, step = Field.range(input.name, input.default)
            f.inputs[#f.inputs + 1] = { name = input.name, default = input.default, min = from, max = to, step = step }
        end
    end
    local order, wrong = parts(compiled, {})
    if not order then return nil, { wrong } end
    local tex = {}
    for _i, d in ipairs(Mathc.outputs(compiled)) do tex[#tex + 1] = Mathc.latex({ kind = "var", name = d.name }) .. " = " .. Mathc.latex(d.ast) end
    f.tex, f.formula = tex, table.concat(tex, " \\quad ")
    return f:with(), {}
end

return Field
