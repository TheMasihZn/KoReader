--[[--
The pixel work of apps/kos/lens.lua on the processor, for screens that KOReader draws itself (LuaJIT).
Android views and films use the same mapping as a shader on the graphics chip: doc/keyboardLens.

    LensWarp.new(map, w, h, quick)   prepares a mapping for a target of w x h pixels. quick: one
                                     sample per pixel, for a keyboard that is being dragged.
    plan:draw(dst, src, bw)          dst: the whole target. src: the untouched picture of map.source.
                                     Both {p = uint32_t* (or uint8_t* when bw), stride = pixels}.

Preparing happens when the keyboard moves; draw() happens when the picture changes and only adds up
pixels through tables. Colours are averaged over the part of the picture that each pixel shows, so
squeezed text stays grey and readable instead of falling to pieces.
]]

local ffi = require("ffi")
local bit = require("bit")
local band, rshift, bor = bit.band, bit.rshift, bit.bor
local floor, max, min = math.floor, math.max, math.min

local LensWarp = {}
LensWarp.__index = LensWarp

LensWarp.STEP = 8 -- the ring is computed at every 8th pixel and interpolated between (the loops rely on 8)

function LensWarp.new(map, w, h, quick)
    local self = setmetatable({ map = map, w = w, h = h }, LensWarp)
    if map.kind == "gap" then self:_prepareGap() else self:_prepareHole(quick) end
    return self
end

function LensWarp:draw(dst, src, bw)
    if self.map.kind == "gap" then
        self:_gap(dst, src, bw)
    else
        self:_hole(dst, src, bw)
    end
end

---------------------------------------------------------------- free space of any shape

-- For a row with `len` free pixels: which 4 pixels across the picture pixel j shows, evenly spread
-- over its share. (Always 4, so the loop below stays one straight run for the compiler.)
local function across(len, width)
    local at = ffi.new("int32_t[?]", len * 4)
    for j = 0, len - 1 do
        for t = 0, 3 do at[j * 4 + t] = min(width - 1, floor((j + (t + 0.5) / 4) * width / len)) end
    end
    return at
end

function LensWarp:_prepareGap()
    local map, tables = self.map, {}
    self.rows = {}
    for i = 1, map.band.h do
        local pieces = {} -- whole pixels, on the target
        local len = 0
        for _, p in ipairs(map.rows[i]) do
            local a, b = max(0, floor(p[1] + 0.5)), min(self.w, floor(p[2] + 0.5))
            if b > a then pieces[#pieces + 1] = { a, b - a, len } len = len + b - a end
        end
        local y = map.band.y + i - 1
        if len > 0 and y >= 0 and y < self.h then
            local t0 = map.above[i] / map.total * map.band.h
            local t1 = map.above[i + 1] / map.total * map.band.h
            tables[len] = tables[len] or across(len, map.band.w)
            local row = { y = y, pieces = pieces, at = tables[len] }
            for t = 0, 3 do -- the 4 samples also spread over the picture rows that this row shows
                row[t + 1] = max(0, min(map.band.h - 1, floor(t0 + (t1 - t0) * (t + 0.5) / 4)))
            end
            self.rows[#self.rows + 1] = row
        end
    end
end

local function mixColor(p, q, u, v)
    local rb = band(p, 0xFF00FF) + band(q, 0xFF00FF) + band(u, 0xFF00FF) + band(v, 0xFF00FF)
    local g = band(p, 0xFF00) + band(q, 0xFF00) + band(u, 0xFF00) + band(v, 0xFF00)
    return bor(0xFF000000, band(rshift(rb, 2), 0xFF00FF), band(rshift(g, 2), 0xFF00))
end

local function mixGrey(p, q, u, v) return rshift(p + q + u + v, 2) end

function LensWarp:_gap(dst, src, bw)
    local mix = bw and mixGrey or mixColor
    for _, r in ipairs(self.rows) do
        local at = r.at
        local s0, s1 = src.p + src.stride * r[1], src.p + src.stride * r[2]
        local s2, s3 = src.p + src.stride * r[3], src.p + src.stride * r[4]
        for _, p in ipairs(r.pieces) do
            local out, off = dst.p + dst.stride * r.y + p[1], p[3]
            for j = 0, p[2] - 1 do
                local i = (off + j) * 4
                out[j] = mix(s0[at[i]], s1[at[i + 1]], s2[at[i + 2]], s3[at[i + 3]])
            end
        end
    end
end

---------------------------------------------------------------- the ring around a floating shape

local TAPS = { { 0.25, 0.25 }, { 0.75, 0.75 }, { 0.75, 0.25 }, { 0.25, 0.75 } }

function LensWarp:_prepareHole(quick)
    local map, S = self.map, LensWarp.STEP
    local o, k = map.bounds, map.shape
    local gw, gh = math.ceil(o.w / S) + 1, math.ceil(o.h / S) + 1
    local gx, gy = ffi.new("double[?]", gw * gh), ffi.new("double[?]", gw * gh)
    for j = 0, gh - 1 do
        for i = 0, gw - 1 do
            local f, dx, dy = map:_factor(o.x + i * S, o.y + j * S)
            gx[j * gw + i] = map.cx - o.x + (map.bend_x and dx * f or dx)
            gy[j * gw + i] = map.cy - o.y + (map.bend_y and dy * f or dy)
        end
    end
    self.taps = {}
    self.runs = {}
    for y = 0, o.h - 1 do
        local sy = o.y + y
        if sy >= k.y and sy < k.y + k.h then
            if k.x > o.x then self.runs[#self.runs + 1] = { y, 0, k.x - o.x } end
            if k.x + k.w < o.x + o.w then self.runs[#self.runs + 1] = { y, k.x + k.w - o.x, o.w } end
        else
            self.runs[#self.runs + 1] = { y, 0, o.w }
        end
    end
    -- Fixed point (1/4096 pixel). The nodes are kept inside the picture, so all between them are too.
    local w, h, F = o.w, o.h, 4096
    for i = 0, gw * gh - 1 do
        gx[i] = max(0, min(w - 1, gx[i])) * F
        gy[i] = max(0, min(h - 1, gy[i])) * F
    end
    local x0, xd, y0, yd = ffi.new("int32_t[?]", gw), ffi.new("int32_t[?]", gw), ffi.new("int32_t[?]", gw), ffi.new("int32_t[?]", gw)
    for t = 1, quick and 1 or #TAPS do
        local tx, ty = TAPS[t][1], TAPS[t][2]
        if quick then tx, ty = 0.5, 0.5 end
        local at = ffi.new("int32_t[?]", w * h)
        for _, r in ipairs(self.runs) do
            local g = floor((r[1] + ty) / S)
            local fy = (r[1] + ty) / S - g
            local a = g * gw
            for i = floor(r[2] / S), floor((r[3] - 1) / S) do -- this pixel row, at the nodes
                local p, q = a + i, a + i + 1
                local lx, rx = gx[p] + (gx[p + gw] - gx[p]) * fy, gx[q] + (gx[q + gw] - gx[q]) * fy
                local ly, ry = gy[p] + (gy[p + gw] - gy[p]) * fy, gy[q] + (gy[q + gw] - gy[q]) * fy
                xd[i], yd[i] = (rx - lx) / S, (ry - ly) / S
                x0[i], y0[i] = lx + (rx - lx) * tx / S, ly + (ry - ly) * tx / S
            end
            local row = at + r[1] * w
            for x = r[2], r[3] - 1 do
                local i, k7 = rshift(x, 3), band(x, 7)
                row[x] = rshift(y0[i] + yd[i] * k7, 12) * w + rshift(x0[i] + xd[i] * k7, 12)
            end
        end
        self.taps[t] = at
    end
end

-- src must be packed: stride == width of the ring's rectangle
function LensWarp:_hole(dst, src, bw)
    local o, mix = self.map.bounds, bw and mixGrey or mixColor
    local s, a, b, c, d = src.p, self.taps[1], self.taps[2], self.taps[3], self.taps[4]
    for _, r in ipairs(self.runs) do
        local row = r[1] * o.w
        local out = dst.p + dst.stride * (o.y + r[1]) + o.x
        if not b then
            for x = r[2], r[3] - 1 do out[x] = s[a[row + x]] end
        else
            for x = r[2], r[3] - 1 do
                local i = row + x
                out[x] = mix(s[a[i]], s[b[i]], s[c[i]], s[d[i]])
            end
        end
    end
end

return LensWarp
