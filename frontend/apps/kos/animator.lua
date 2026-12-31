-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Animator: any text becomes an animation (functions/animator.function).

masih, 2026-12-30: what is written stays only a text; a small tensor, n by n, computes the fire: random noise that spreads in two dimensions by
Fourier's equation of heat. It is a mask over everything, bit by bit, on the frames instead of on the time, and is seen only on the line around the
letters, so the letters themselves can always be read. Kept are only the changes from frame to frame. It is the only animation there is.

    local fire = Animator.fire(n, heat, formula)   all frames, as changes; heat 1 to 9; formula: apps/kos/animations.lua, the first when left out
    fire[k]                                 the change that makes frame k out of frame k - 1 (frame 0 is dark), see `pack`
    fire.jump                               of a formula from a file: so many cells don't go on by themselves from the last frame to the first
    fire.from, fire.back                    after the last frame comes frame `from` again, by the change `back`: no seam is seen
    Animator.play(fire)                     a player: .k, .level[1 .. n*n] (0 = no fire … 3), :step(), :go(k)
    player:between(part)                    0 … 1: the picture on the way to the next frame, for a screen that shows more pictures than the fire has frames
    Animator.show(player, w, h, size, put)  the mask over w by h pixels: put(x, y, width, height, heat 0 … 12) for each piece
    Animator.add(record, fire, text, kind)  what has to be written at the end of a .record so that it shows `text` in `fire`
    Animator.read(record)                   fire, text, kind: the newest in it

Whole numbers only: every language and device gets the same fire. Plain Lua; test: tests/kos/animatortest.lua.
The start of UniOS (Fire.kt) plays a file that this writes.
]]

local Animator = { SHADES = 12, ROUNDS = 12, HEAD = "---record\ntype: animator\n---\n" }

local floor, max = math.floor, math.max

local function xor(a, b) -- of two numbers from 0 to 3
    return (a + b) % 2 + 2 * ((floor(a / 2) + floor(b / 2)) % 2)
end

--- Changes as a text: runs of cells, row by row. "12." = 12 cells stay, "3a" = three cells change by 1 (b by 2, c by 3; xor).
-- A single one has no number; what stays at the end is left out.
function Animator.pack(before, now)
    local out, sign, count = {}, nil, 0
    local function put() if sign then out[#out + 1] = (count > 1 and count or "") .. sign end end
    for i = 1, #now do
        local d = xor(before[i], now[i])
        local c = d == 0 and "." or string.char(96 + d)
        if c == sign then count = count + 1
        else
            put()
            sign, count = c, 1
        end
    end
    if sign ~= "." then put() end
    return table.concat(out)
end

--- Lays a change over the levels. The same change once more takes it back.
function Animator.apply(level, change)
    local i = 0
    for count, sign in change:gmatch("(%d*)([.a-c])") do
        count = tonumber(count) or 1
        if sign ~= "." then
            for j = i + 1, i + count do level[j] = xor(level[j], sign:byte() - 96) end
        end
        i = i + count
    end
end

--- A formula from a file (apps/kos/formulafield.lua) computes its frames itself: formula.burn(n, heat, show), the same u.
--- The frames themselves, heat 0 to 255: `show(k, u)` for frame 1 .. the last one, u[(y - 1) * n + x]; u is only good until show returns.
-- The sparks repeat after `frames` * n frames. Heat is lost all the time, so what was before is forgotten and the fire repeats with them.
function Animator.burn(n, heat, formula, show)
    local all, W, period = n * n, formula.weights, formula.frames * n
    local sum, near = 0, {} -- for each cell: the cells the heat comes from
    for j = 1, 9 do sum = sum + W[j] end
    for y = 0, n - 1 do
        for x = 0, n - 1 do
            for j = -1, 1 do
                for i = -1, 1 do near[#near + 1] = (y + formula.up + j) % n * n + (x + i) % n + 1 end
            end
        end
    end
    local sparks, s, few = {}, 7919, formula.sparks * heat
    for i = 1, all * period do
        s = s * 16807 % 2147483647 -- below 2^46: exact in a double
        if floor(s / 2048) % 1000 < few then sparks[i] = formula.spark end
    end
    local u, under = {}, sum * 256
    for i = 1, all do u[i] = 0 end
    local function turn(k)
        local v, at = {}, (k - 1) % period * all
        for i = 1, all do if sparks[at + i] then u[i] = math.min(255, u[i] + sparks[at + i]) end end
        for i = 1, all do
            local c, h = (i - 1) * 9, 0
            for j = 1, 9 do if W[j] ~= 0 then h = h + W[j] * u[near[c + j]] end end
            v[i] = floor(h * formula.keep / under)
        end
        u = v
    end
    for round = 1, Animator.ROUNDS do -- until it goes in a circle
        local before = {}
        for i = 1, all do before[i] = u[i] end
        for k = 1, period do turn(k) end
        local same = round > 1
        for i = 1, all do if before[i] ~= u[i] then same = false break end end
        if same then break end
    end
    for k = 1, period do
        turn(k)
        show(k, u)
    end
end

function Animator.fire(n, heat, formula)
    formula = formula or require("apps/kos/animations")[1]
    local fire, dark = { n = n, heat = heat, id = formula.id, from = 1 }, {}
    for i = 1, n * n do dark[i] = 0 end
    local before, start = dark, nil
    local function show(k, u)
        local now = {}
        for i = 1, #u do now[i] = math.min(3, floor(u[i] * formula.bright / 256)) end
        fire[k] = Animator.pack(before, now)
        start = start or now
        before = now
    end
    if formula.burn then fire.jump = formula.burn(n, heat, show) else Animator.burn(n, heat, formula, show) end
    fire.back = Animator.pack(before, start) -- from the last frame to the first
    return fire
end

local Player = {}
Player.__index = Player

function Animator.play(fire)
    local p = setmetatable({ fire = fire, k = 0, level = {} }, Player)
    for i = 1, fire.n * fire.n do p.level[i] = 0 end
    return p
end

function Player:step()
    local change
    if self.k == #self.fire then
        self.k, change = self.fire.from, self.fire.back
    else
        self.k = self.k + 1
        change = self.fire[self.k]
    end
    self.change, self.seen = change, nil
    Animator.apply(self.level, change)
end

--- To frame k (0 = dark), forward or back: a change laid once more takes itself back.
function Player:go(k)
    k = max(0, math.min(#self.fire, k))
    while self.k < k do self:step() end
    while self.k > k do
        Animator.apply(self.level, self.fire[self.k])
        self.k = self.k - 1
    end
    self.change, self.seen = self.fire[k] or "", nil
end

--- The heat of each cell goes over evenly to the next frame. The frame itself stays; a step takes it back.
function Player:between(part)
    if part <= 0 then self.seen = nil return end
    if self.after ~= self.k then
        local next_one = {}
        for i, v in ipairs(self.level) do next_one[i] = v end
        Animator.apply(next_one, self.k == #self.fire and self.fire.back or self.fire[self.k + 1])
        self.after, self.next = self.k, next_one
    end
    local seen = self.seen or {}
    for i, v in ipairs(self.level) do seen[i] = v + (self.next[i] - v) * part end
    self.seen = seen
end

--- How many cells have each of the four levels: the state whose entropy is the frame's.
function Player:state()
    local count = { 0, 0, 0, 0 }
    for _i, v in ipairs(self.level) do count[v + 1] = count[v + 1] + 1 end
    return count
end

--- Between the middles of the cells the heat goes over evenly. Pieces are `size` pixels high; neighbours of the same heat are one piece.
function Animator.show(player, w, h, size, put)
    local n, level = player.fire.n, player.seen or player.level
    local shades = Animator.SHADES / 3
    for y = 0, h - 1, size do
        local v = math.min(n - 1, max(0, (y + size / 2) / h * n - 0.5))
        local up = floor(v)
        local down = math.min(n - 1, up + 1)
        v, up, down = v - up, up * n, down * n
        local from, heat = 0, nil
        for x = 0, w - 1, size do
            local u = math.min(n - 1, max(0, (x + size / 2) / w * n - 0.5))
            local left = floor(u)
            local right = math.min(n - 1, left + 1)
            u = u - left
            local now = floor(((level[up + left + 1] * (1 - u) + level[up + right + 1] * u) * (1 - v)
                + (level[down + left + 1] * (1 - u) + level[down + right + 1] * u) * v) * shades + 0.5)
            if now ~= heat then
                if heat then put(from, y, x - from, math.min(size, h - y), heat) end
                from, heat = x, now
            end
        end
        put(from, y, w - from, math.min(size, h - y), heat)
    end
end

---------------------------------------------------------------- the .record, to which lines are only added

local function name(fire) return ("%s n=%d heat=%d"):format(fire.id, fire.n, fire.heat) end

--- "" when the record already ends with this text in this fire. A fire that is in it is not written again: another text costs one line.
-- kind "letters": text is not typed text but what apps/kos/letters.lua writes, because letters were stretched.
function Animator.add(record, fire, text, kind)
    local out = {}
    if record == "" then out[1] = Animator.HEAD end
    if not record:find("\nfire " .. name(fire) .. " ", 1, true) then
        out[#out + 1] = ("fire %s from=%d\n"):format(name(fire), fire.from)
        for k = 1, #fire do out[#out + 1] = "+" .. fire[k] .. "\n" end
        out[#out + 1] = "back " .. fire.back .. "\n"
    end
    local line = ("%s %s %s\n"):format(kind or "text", name(fire), (text:gsub("\\", "\\\\"):gsub("\n", "\\n")))
    if #out == 0 and record:sub(-#line - 1) == "\n" .. line then return "" end
    out[#out + 1] = line
    return table.concat(out)
end

--- fire, text, kind; nil when there is none.
function Animator.read(record)
    local fires, fire, text, kind = {}, nil, nil, nil
    local making
    for line in record:gmatch("[^\r\n]+") do
        local key, id, n, heat, rest = line:match("^(%l+) (%w+) n=(%d+) heat=(%d+) ?(.*)$")
        if key == "fire" then
            making = { id = id, n = tonumber(n), heat = tonumber(heat), from = tonumber(rest:match("from=(%d+)")) }
        elseif key == "text" or key == "letters" then
            local known = fires[("%s n=%d heat=%d"):format(id, n, heat)]
            if known then
                fire, kind = known, key
                text = rest:gsub("\\(.)", function(c) return c == "n" and "\n" or c end)
            end
        elseif making and line:sub(1, 1) == "+" then making[#making + 1] = line:sub(2)
        elseif making and line:sub(1, 4) == "back" then -- only a whole fire counts
            making.back = line:sub(6)
            fires[name(making)] = making
            making = nil
        end
    end
    return fire, text, kind
end

return Animator
