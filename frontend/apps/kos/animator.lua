--[[--
Animator: any text becomes an animation (functions/animator.function).

masih, 2026-12-30: what is written stays only a text; a small tensor, n by n, computes a burning fire; the fire is laid over the text
as a mask, bit by bit, on the frames instead of on the time; kept are only the changes from frame to frame.

    local fire = Animator.fire(n, height)   all frames of a fire, as changes; n = 16, 32, 48 …, height = how high it burns, 1 to 9
    fire[k]                                 the change that makes frame k out of frame k - 1 (frame 0 is dark), see `pack`
    fire.from, fire.back                    after the last frame comes frame `from` again, by the change `back`: no seam is seen
    Animator.play(fire)                     a player: .k, .level[1 .. n*n] (0 = no fire … 3), .seen (where the fire has been), :step()
    Animator.show(player, w, h, size, put)  the mask over w by h pixels: put(x, y, width, height, heat 0 … 12) for each piece of the text that is seen
    Animator.add(record, fire, text)        what has to be written at the end of a .record so that it shows `text` in `fire`
    Animator.read(record)                   the newest text and fire in it

The network has one layer. Cell x of row y in frame k; rows count downwards, the sides are joined, below the last row are the embers (255):

    F(k; y, x) = relu( ( 4 F(k-1; y+1, x-1) + 8 F(k-1; y+1, x) + 4 F(k-1; y+1, x+1) ) / 16 - b(k; y, x) )

Heat only rises, so a frame depends on the biases b of the last n frames and on nothing older. The biases repeat every 2n frames.
Therefore the fire repeats too, exactly, from frame 2n on. Whole numbers only: every language and device gets the same fire.
Plain Lua; test: tests/kos/animatortest.lua. The boot animation of UniOS (Fire.kt) plays a file that this writes.
]]

local Animator = { SHADES = 12, HEAD = "---record\ntype: animator\n---\n" }

local floor, max = math.floor, math.max

--- `count` numbers from 0 to 255, the same on every device.
local function noise(seed, count)
    local out, s = {}, seed
    for i = 1, count do
        s = s * 16807 % 2147483647 -- below 2^46: exact in a double
        out[i] = floor(s / 2048) % 256
    end
    return out
end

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

--- Soft noise, 0 to 255, on a sheet of w by h that is closed at all four edges; a hill is about dx wide and dy high.
local function sheet(seed, w, h, dx, dy)
    local across, down = w / dx, h / dy
    local dot, out = noise(seed, across * down), {}
    for y = 0, h - 1 do
        local r, v = floor(y / dy), y % dy
        for x = 0, w - 1 do
            local c, u = floor(x / dx), x % dx
            local function at(i, j) return dot[(j % down) * across + i % across + 1] end
            out[y * w + x + 1] = floor(((at(c, r) * (dx - u) + at(c + 1, r) * u) * (dy - v) + (at(c, r + 1) * (dx - u) + at(c + 1, r + 1) * u) * v) / (dx * dy))
        end
    end
    return out
end

--- The frames themselves: heat 0 to 255. `show(k, F)` is called for each, F[(y - 1) * n + x]. n is a multiple of 16.
function Animator.burn(n, height, show)
    local P = 2 * n
    local slow, quick = sheet(7919, n, P, n / 8, n / 2), sheet(104729, n, P, n / 16, n / 8) -- clouds of cold air, which rise with the heat and faster
    local F, last = {}, 2 * n + P - 1
    for i = 1, n * n do F[i] = 0 end
    for k = 1, last do
        local G = {}
        for y = 1, n do
            local a, b = (y + k) % P * n, (y + 2 * k) % P * n
            for x = 1, n do
                local heat = 255 -- the embers
                if y < n then
                    local below = y * n
                    heat = floor((4 * F[below + (x - 2) % n + 1] + 8 * F[below + x] + 4 * F[below + x % n + 1]) / 16)
                end
                -- between the clouds the heat rises freely: these are the tongues
                local cold = max(0, slow[a + x] * 2 + quick[b + x] - 330)
                if k <= n then cold = floor(cold / 8) end -- while it catches fire, the first flame reaches the top
                cold = floor(cold * 16 / (n * height) + 32 / n)
                G[(y - 1) * n + x] = max(0, heat - cold)
            end
        end
        F = G
        show(k, F)
    end
end

function Animator.fire(n, height)
    local fire, before = { n = n, height = height, from = 2 * n }, {}
    for i = 1, n * n do before[i] = 0 end
    local start
    Animator.burn(n, height, function(k, F)
        local now = {}
        for i = 1, #F do now[i] = floor(F[i] / 64) end
        fire[k] = Animator.pack(before, now)
        if k == fire.from then start = now end
        before = now
    end)
    fire.back = Animator.pack(before, start) -- from the last frame to frame `from`
    return fire
end

local Player = {}
Player.__index = Player

function Animator.play(fire)
    local p = setmetatable({ fire = fire, k = 0, level = {}, seen = {} }, Player)
    for i = 1, fire.n * fire.n do p.level[i], p.seen[i] = 0, false end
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
    self.change = change
    Animator.apply(self.level, change)
    for i, v in ipairs(self.level) do self.seen[i] = self.seen[i] or v > 0 or self.k >= self.fire.from end -- when it goes round, all of the text is there
end

--- How many cells have each of the four levels: the state whose entropy is the frame's.
function Player:state()
    local count = { 0, 0, 0, 0 }
    for _i, v in ipairs(self.level) do count[v + 1] = count[v + 1] + 1 end
    return count
end

--- Between the middles of the cells the heat goes over evenly. Pieces are `size` pixels high; neighbours of the same heat are one piece.
function Animator.show(player, w, h, size, put)
    local n, level, seen = player.fire.n, player.level, player.seen
    local shades = Animator.SHADES / 3
    for y = 0, h - 1, size do
        local v = (y + size / 2) / h * n
        local row = math.min(n - 1, floor(v)) * n
        v = math.min(n - 1, max(0, v - 0.5))
        local up = floor(v)
        local down = math.min(n - 1, up + 1)
        v, up, down = v - up, up * n, down * n
        local from, heat = 0, nil
        for x = 0, w - 1, size do
            local u = (x + size / 2) / w * n
            local now
            if seen[row + math.min(n - 1, floor(u)) + 1] then
                u = math.min(n - 1, max(0, u - 0.5))
                local left = floor(u)
                local right = math.min(n - 1, left + 1)
                u = u - left
                now = floor(((level[up + left + 1] * (1 - u) + level[up + right + 1] * u) * (1 - v)
                    + (level[down + left + 1] * (1 - u) + level[down + right + 1] * u) * v) * shades + 0.5)
            end
            if now ~= heat then
                if heat then put(from, y, x - from, math.min(size, h - y), heat) end
                from, heat = x, now
            end
        end
        if heat then put(from, y, w - from, math.min(size, h - y), heat) end
    end
end

---------------------------------------------------------------- the .record, to which lines are only added

local function name(fire) return ("n=%d height=%d"):format(fire.n, fire.height) end

--- "" when the record already ends with this text in this fire. A fire that is in it is not written again: another text costs one line.
function Animator.add(record, fire, text)
    local out = {}
    if record == "" then out[1] = Animator.HEAD end
    if not record:find("\nfire " .. name(fire) .. " ", 1, true) then
        out[#out + 1] = ("fire %s from=%d\n"):format(name(fire), fire.from)
        for k = 1, #fire do out[#out + 1] = "+" .. fire[k] .. "\n" end
        out[#out + 1] = "back " .. fire.back .. "\n"
    end
    local line = ("text %s %s\n"):format(name(fire), (text:gsub("\\", "\\\\"):gsub("\n", "\\n")))
    if #out == 0 and record:sub(-#line - 1) == "\n" .. line then return "" end
    out[#out + 1] = line
    return table.concat(out)
end

--- fire, text; nil when there is none.
function Animator.read(record)
    local fires, fire, text = {}, nil, nil
    local making
    for line in record:gmatch("[^\r\n]+") do
        local key, n, height, rest = line:match("^(%l+) n=(%d+) height=(%d+) ?(.*)$")
        if key == "fire" then
            making = { n = tonumber(n), height = tonumber(height), from = tonumber(rest:match("from=(%d+)")) }
        elseif key == "text" then
            local known = fires[n .. " " .. height]
            if known then
                fire = known
                text = rest:gsub("\\(.)", function(c) return c == "n" and "\n" or c end)
            end
        elseif making and line:sub(1, 1) == "+" then making[#making + 1] = line:sub(2)
        elseif making and line:sub(1, 4) == "back" then -- only a whole fire counts
            making.back = line:sub(6)
            fires[making.n .. " " .. making.height] = making
            making = nil
        end
    end
    return fire, text
end

return Animator
