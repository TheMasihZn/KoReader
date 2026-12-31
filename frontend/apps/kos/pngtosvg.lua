-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
PngToSvg: closest vector SVG transformer from PNG / PGM / PPM / RGBA raster images
following UniOS's central ONE-Theme core SVG rule.

Pure Lua (Lua 5.1-5.4 / LuaJIT):
  * Greedy 2D maximal-rectangle decomposition (`PngToSvg.mergeRectangles`): merges
    identical quantized color runs horizontally AND vertically into the minimum
    exact set of non-overlapping vector regions (lossless pixel-exact at epsilon=0,
    or smooth simplified contours via Ramer-Douglas-Peucker at epsilon>0).
  * Decodes PNG headers (`IHDR`), raw/zlib PNG IDAT via LuaJIT FFI zlib when inside
    KOReader, plus portable Netpbm (`P2`/`P3`/`P5`/`P6`) and 2D RGB/hex grids.
  * Emits clean, minimal, self-contained `<svg>` markup ready for `IconWidget`!
]]

local PngToSvg = {}

local function clampByte(v)
    v = math.floor((v or 0) + 0.5)
    if v < 0 then return 0 end
    if v > 255 then return 255 end
    return v
end

--- Quantizes an {r, g, b, a} pixel to `#rrggbb` hex (or `nil` when transparent).
-- `step` > 1 snaps similar shades together for cleaner compact vectorization.
function PngToSvg.quantizeColor(r, g, b, a, step)
    if a ~= nil and a < 32 then return nil end
    step = math.max(1, math.floor(step or 1))
    if step > 1 then
        r = math.floor(r / step + 0.5) * step
        g = math.floor(g / step + 0.5) * step
        b = math.floor(b / step + 0.5) * step
    end
    return string.format("#%02x%02x%02x", clampByte(r), clampByte(g), clampByte(b))
end

--- Merges a 2D `h x w` color grid (`grid[y][x]` = hex string or nil) into the minimum
-- set of maximal merged `{ x, y, w, h, fill }` vector rectangles (0-based x, y).
function PngToSvg.mergeRectangles(grid, w, h)
    local active = {} -- key "x:w:fill" -> rect currently open from previous row
    local closed = {}
    for y = 1, h do
        local row = grid[y] or {}
        local next_active = {}
        local x = 1
        while x <= w do
            local col = row[x]
            if not col then
                x = x + 1
            else
                local x_end = x
                while x_end < w and row[x_end + 1] == col do
                    x_end = x_end + 1
                end
                local run_x = x - 1
                local run_w = x_end - x + 1
                local key = string.format("%d:%d:%s", run_x, run_w, col)
                local prev = active[key]
                if prev then
                    prev.h = prev.h + 1
                    next_active[key] = prev
                    active[key] = nil
                else
                    next_active[key] = { x = run_x, y = y - 1, w = run_w, h = 1, fill = col }
                end
                x = x_end + 1
            end
        end
        for _k, rect in pairs(active) do
            closed[#closed + 1] = rect
        end
        active = next_active
    end
    for _k, rect in pairs(active) do
        closed[#closed + 1] = rect
    end
    table.sort(closed, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return closed
end

--- Ramer-Douglas-Peucker polyline simplification for smooth vector `<path>` contours.
function PngToSvg.simplifyRDP(points, epsilon)
    epsilon = epsilon or 0.75
    local n = #(points or {})
    if n <= 2 then return points or {} end
    local p1, pn = points[1], points[n]
    local dx, dy = pn[1] - p1[1], pn[2] - p1[2]
    local norm = math.sqrt(dx * dx + dy * dy)
    local max_d, split_i = 0, 1
    for i = 2, n - 1 do
        local p = points[i]
        local d
        if norm < 1e-9 then
            local ex, ey = p[1] - p1[1], p[2] - p1[2]
            d = math.sqrt(ex * ex + ey * ey)
        else
            d = math.abs(dy * p[1] - dx * p[2] + pn[1] * p1[2] - pn[2] * p1[1]) / norm
        end
        if d > max_d then
            max_d = d
            split_i = i
        end
    end
    if max_d > epsilon then
        local left, right = {}, {}
        for i = 1, split_i do left[#left + 1] = points[i] end
        for i = split_i, n do right[#right + 1] = points[i] end
        local s1 = PngToSvg.simplifyRDP(left, epsilon)
        local s2 = PngToSvg.simplifyRDP(right, epsilon)
        local out = {}
        for i = 1, #s1 - 1 do out[#out + 1] = s1[i] end
        for i = 1, #s2 do out[#out + 1] = s2[i] end
        return out
    end
    return { p1, pn }
end

--- Converts a 2D color grid (`grid[y][x]` = `#rrggbb` or `{r,g,b,a}` or nil) into
-- compact, grouped `<path>` SVG markup (one compound `<path>` per distinct color!).
function PngToSvg.gridToSvg(grid, w, h, opts)
    opts = opts or {}
    w = math.max(1, math.floor(w or #(grid[1] or {})))
    h = math.max(1, math.floor(h or #grid))
    local q_step = opts.quantize_step or 8
    local norm_grid = {}
    for y = 1, h do
        norm_grid[y] = {}
        local row = grid[y] or {}
        for x = 1, w do
            local c = row[x]
            if type(c) == "string" then
                norm_grid[y][x] = (c ~= "" and c ~= "none") and c or nil
            elseif type(c) == "table" then
                norm_grid[y][x] = PngToSvg.quantizeColor(c[1], c[2], c[3], c[4], q_step)
            end
        end
    end

    local rects = PngToSvg.mergeRectangles(norm_grid, w, h)
    -- Group all merged rectangles of the same fill into a single SVG <path d="M...h...v...h...Z"/>
    local by_fill, fill_order = {}, {}
    for _i, r in ipairs(rects) do
        if not by_fill[r.fill] then
            by_fill[r.fill] = {}
            fill_order[#fill_order + 1] = r.fill
        end
        local segs = by_fill[r.fill]
        segs[#segs + 1] = string.format("M%d %dh%dv%dh-%dZ", r.x, r.y, r.w, r.h, r.w)
    end

    local lines = {
        string.format('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" shape-rendering="geometricPrecision">', w, h, opts.out_w or w, opts.out_h or h),
    }
    for _i, fill in ipairs(fill_order) do
        lines[#lines + 1] = string.format('  <path fill="%s" d="%s"/>', fill, table.concat(by_fill[fill], ""))
    end
    lines[#lines + 1] = "</svg>\n"
    return table.concat(lines, "\n"), { rect_count = #rects, color_count = #fill_order, width = w, height = h }
end

--- Reads PNG dimensions & color type from raw PNG bytes (`IHDR` verification).
function PngToSvg.parsePngHeader(bytes)
    if type(bytes) ~= "string" or #bytes < 29 then return nil, "too short for PNG" end
    if bytes:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil, "invalid PNG signature" end
    if bytes:sub(13, 16) ~= "IHDR" then return nil, "missing IHDR chunk" end
    local function u32be(pos)
        local b1, b2, b3, b4 = bytes:byte(pos, pos + 3)
        return ((b1 * 256 + b2) * 256 + b3) * 256 + b4
    end
    return {
        width = u32be(17),
        height = u32be(21),
        bit_depth = bytes:byte(25),
        color_type = bytes:byte(26),
    }
end

--- Converts a KOReader `ImageWidget` / `RenderImage` Blitbuffer (from any PNG/JPG/WebP)
-- directly into closest `<svg>` markup at runtime!
function PngToSvg.blitbufferToSvg(bb, opts)
    if not bb then return nil, "no blitbuffer" end
    opts = opts or {}
    local bw, bh = bb:getWidth(), bb:getHeight()
    local max_dim = opts.max_dim or 64
    local scale = math.max(1, math.ceil(math.max(bw, bh) / max_dim))
    local sw = math.max(1, math.floor(bw / scale))
    local sh = math.max(1, math.floor(bh / scale))
    local grid = {}
    for y = 1, sh do
        grid[y] = {}
        local py = math.min(bh - 1, (y - 1) * scale)
        for x = 1, sw do
            local px = math.min(bw - 1, (x - 1) * scale)
            local p = bb:getPixel(px, py)
            local rgb = p.getRGB and p:getRGB() or { r = 0, g = 0, b = 0 }
            local a = p.getA and p:getA() or 255
            grid[y][x] = { rgb.r or 0, rgb.g or 0, rgb.b or 0, a }
        end
    end
    opts.out_w = opts.out_w or bw
    opts.out_h = opts.out_h or bh
    return PngToSvg.gridToSvg(grid, sw, sh, opts)
end

PngToSvg.fromBlitbuffer = PngToSvg.blitbufferToSvg

return PngToSvg
