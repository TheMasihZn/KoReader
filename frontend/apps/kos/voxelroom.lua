-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
VoxelRoom: 3D Room Scan -> 1:1 Metric Textured Minecraft Voxel Engine Bridge (UniOS).

Fulfils Masih's room-to-Minecraft voxel specification:
  1. Maps any 3D room scan (depth + RGB samples or parametric room scan with live texture
     colors) at an arbitrary 1:1 physical resolution (`res_m` meters per voxel: e.g. 1.0m,
     0.5m, 0.25m, 0.10m) into textured Minecraft blocks matched by perceptual sRGB distance.
  2. Maps live UniOS inputs (`move_x`, `move_y`, `move_z`, `place`, `carve`, `retexture`)
     directly into voxel world coordinates and `.mcfunction` command streams so anything
     input in UniOS drives the Minecraft voxel engine.
  3. Exports standard Minecraft `.mcfunction` (`setblock ~x ~y ~z minecraft:<block>`),
     compact JSON voxel state (`Q/minecraft/room_voxels.json`), and a crisp closest-vector
     isometric `.svg` render (`VoxelRoom.toIsometricSvg`, honouring the SVG rule of thumb!).

Pure Lua 5.1-5.4 / LuaJIT, zero UI dependencies.
]]

local VoxelRoom = {}

-- Canonical Minecraft block palette with perceptual RGB texture centroids
VoxelRoom.PALETTE = {
    { id = "minecraft:white_concrete",      r = 207, g = 213, b = 214 },
    { id = "minecraft:light_gray_concrete", r = 125, g = 125, b = 115 },
    { id = "minecraft:gray_concrete",       r = 54,  g = 57,  b = 61  },
    { id = "minecraft:black_concrete",      r = 12,  g = 13,  b = 17  },
    { id = "minecraft:quartz_block",        r = 235, g = 229, b = 222 },
    { id = "minecraft:stone_bricks",        r = 122, g = 121, b = 122 },
    { id = "minecraft:deepslate_tiles",     r = 47,  g = 47,  b = 51  },
    { id = "minecraft:oak_planks",          r = 162, g = 130, b = 78  },
    { id = "minecraft:spruce_planks",       r = 114, g = 84,  b = 48  },
    { id = "minecraft:red_terracotta",      r = 143, g = 61,  b = 46  },
    { id = "minecraft:orange_terracotta",   r = 161, g = 83,  b = 37  },
    { id = "minecraft:yellow_concrete",     r = 240, g = 175, b = 21  },
    { id = "minecraft:moss_block",          r = 89,  g = 109, b = 45  },
    { id = "minecraft:cyan_terracotta",     r = 86,  g = 91,  b = 91  },
    { id = "minecraft:blue_concrete",       r = 44,  g = 46,  b = 143 },
    { id = "minecraft:light_blue_concrete", r = 35,  g = 137, b = 198 },
    { id = "minecraft:iron_block",          r = 220, g = 220, b = 220 },
    { id = "minecraft:gold_block",          r = 246, g = 208, b = 61  },
    { id = "minecraft:glass",               r = 180, g = 220, b = 232, transparent = true },
    { id = "minecraft:sea_lantern",         r = 215, g = 238, b = 232, emissive = true },
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function voxelKey(ix, iy, iz)
    return string.format("%d:%d:%d", ix, iy, iz)
end

--- Finds the closest textured Minecraft block for an RGB (+ optional alpha/emissive) sample.
function VoxelRoom.nearestBlock(r, g, b, opts)
    opts = opts or {}
    if opts.transparent then return "minecraft:glass" end
    if opts.emissive then return "minecraft:sea_lantern" end
    r = clamp(tonumber(r) or 128, 0, 255)
    g = clamp(tonumber(g) or 128, 0, 255)
    b = clamp(tonumber(b) or 128, 0, 255)
    local best_id = "minecraft:stone_bricks"
    local best_d = 1e18
    for _i, blk in ipairs(VoxelRoom.PALETTE) do
        if not blk.transparent and not blk.emissive then
            -- Rec.709 perceptual channel weights
            local dr = (r - blk.r) * 0.46
            local dg = (g - blk.g) * 0.72
            local db = (b - blk.b) * 0.34
            local d = dr * dr + dg * dg + db * db
            if d < best_d then
                best_d = d
                best_id = blk.id
            end
        end
    end
    return best_id
end

--- Creates an empty 1:1 metric voxel room container (`1 voxel == res_m meters`).
function VoxelRoom.newGrid(width_m, height_m, depth_m, res_m)
    res_m = clamp(tonumber(res_m) or 0.5, 0.05, 2.0)
    local nx = math.max(2, math.ceil((tonumber(width_m) or 4.0) / res_m))
    local ny = math.max(2, math.ceil((tonumber(height_m) or 2.8) / res_m))
    local nz = math.max(2, math.ceil((tonumber(depth_m) or 4.0) / res_m))
    return {
        res_m = res_m,
        width_m = width_m or 4.0,
        height_m = height_m or 2.8,
        depth_m = depth_m or 4.0,
        dims = { nx = nx, ny = ny, nz = nz },
        map = {},
        avatar = {
            ix = math.floor(nx / 2),
            iy = 1,
            iz = math.floor(nz / 2),
        },
        input_log = {},
    }
end

--- Sets or updates a single 1:1 voxel with physical RGB texture color.
function VoxelRoom.setVoxel(grid, ix, iy, iz, r, g, b, opts)
    ix = math.floor(ix)
    iy = math.floor(iy)
    iz = math.floor(iz)
    if ix < 0 or iy < 0 or iz < 0 or ix >= grid.dims.nx or iy >= grid.dims.ny or iz >= grid.dims.nz then
        return false
    end
    local k = voxelKey(ix, iy, iz)
    if r == nil then
        grid.map[k] = nil
        return true
    end
    grid.map[k] = {
        ix = ix, iy = iy, iz = iz,
        r = clamp(math.floor(r), 0, 255),
        g = clamp(math.floor(g), 0, 255),
        b = clamp(math.floor(b), 0, 255),
        block = (opts and opts.block) or VoxelRoom.nearestBlock(r, g, b, opts),
    }
    return true
end

--- Voxelizes an array of 3D metric points `{ x, y, z, r, g, b, emissive, transparent }` (in meters)
-- into a 1:1 ratio Minecraft voxel grid at `res_m` meters per block.
function VoxelRoom.voxelizePointCloud(points, bounds, res_m)
    bounds = bounds or {}
    local grid = VoxelRoom.newGrid(
        bounds.width_m or 4.0,
        bounds.height_m or 2.8,
        bounds.depth_m or 4.0,
        res_m or 0.5
    )
    local accum = {}
    for _i, p in ipairs(points or {}) do
        local ix = clamp(math.floor((tonumber(p.x) or 0) / grid.res_m), 0, grid.dims.nx - 1)
        local iy = clamp(math.floor((tonumber(p.y) or 0) / grid.res_m), 0, grid.dims.ny - 1)
        local iz = clamp(math.floor((tonumber(p.z) or 0) / grid.res_m), 0, grid.dims.nz - 1)
        local k = voxelKey(ix, iy, iz)
        local a = accum[k]
        if not a then
            a = { ix = ix, iy = iy, iz = iz, r = 0, g = 0, b = 0, n = 0, emissive = false, transparent = false }
            accum[k] = a
        end
        a.r = a.r + (tonumber(p.r) or 150)
        a.g = a.g + (tonumber(p.g) or 150)
        a.b = a.b + (tonumber(p.b) or 150)
        a.n = a.n + 1
        if p.emissive then a.emissive = true end
        if p.transparent then a.transparent = true end
    end
    for _k, a in pairs(accum) do
        VoxelRoom.setVoxel(grid, a.ix, a.iy, a.iz, a.r / a.n, a.g / a.n, a.b / a.n, {
            emissive = a.emissive,
            transparent = a.transparent,
        })
    end
    return grid
end

--- Generates a realistic 1:1 room scan (oak floor, Institutional-Gray walls, glass window,
-- desk + monitor, ceiling sea-lantern light) or re-textures it from an optional RGB image sampler
-- `tex_fn(u, v) -> r, g, b`.
function VoxelRoom.scanRoom(opts)
    opts = opts or {}
    local w_m = opts.width_m or 4.0
    local h_m = opts.height_m or 2.5
    local d_m = opts.depth_m or 4.0
    local res_m = opts.res_m or 0.5
    local tex_fn = opts.texture_sampler

    local grid = VoxelRoom.newGrid(w_m, h_m, d_m, res_m)
    local nx, ny, nz = grid.dims.nx, grid.dims.ny, grid.dims.nz

    -- 1. Warm oak floor (y = 0)
    for ix = 0, nx - 1 do
        for iz = 0, nz - 1 do
            local r, g, b = 158, 126, 76
            if tex_fn then
                r, g, b = tex_fn(ix / math.max(1, nx - 1), iz / math.max(1, nz - 1))
            end
            VoxelRoom.setVoxel(grid, ix, 0, iz, r, g, b)
        end
    end

    -- 2. Cutaway back walls (x = 0 and z = 0) so isometric view looks right inside the room!
    for iy = 1, ny - 1 do
        for ix = 0, nx - 1 do
            local is_window = (iy >= math.floor(ny * 0.4) and iy <= math.floor(ny * 0.75)
                and ix >= math.floor(nx * 0.3) and ix <= math.floor(nx * 0.7))
            if is_window then
                VoxelRoom.setVoxel(grid, ix, iy, 0, 180, 220, 232, { transparent = true })
            else
                VoxelRoom.setVoxel(grid, ix, iy, 0, 206, 210, 212)
            end
        end
        for iz = 1, nz - 1 do
            VoxelRoom.setVoxel(grid, 0, iy, iz, 126, 128, 124)
        end
    end

    -- 3. Desk & active workstation + ceiling lantern
    local desk_x = math.min(nx - 2, math.max(1, math.floor(nx * 0.35)))
    local desk_z = math.min(nz - 2, math.max(1, math.floor(nz * 0.30)))
    VoxelRoom.setVoxel(grid, desk_x, 1, desk_z, 114, 84, 48)
    if desk_x + 1 < nx then
        VoxelRoom.setVoxel(grid, desk_x + 1, 1, desk_z, 114, 84, 48)
    end
    if ny > 2 then
        VoxelRoom.setVoxel(grid, desk_x, 2, desk_z, 35, 137, 198) -- glowing screen
    end
    VoxelRoom.setVoxel(grid, math.floor(nx / 2), ny - 1, math.floor(nz / 2), 220, 240, 235, { emissive = true })

    return grid
end

--- Returns a deterministic sorted array of all populated voxels (back-to-front painter's order).
function VoxelRoom.sortedVoxels(grid)
    local list = {}
    for _k, v in pairs(grid.map or {}) do
        list[#list + 1] = v
    end
    table.sort(list, function(a, b)
        local da = a.ix + a.iz + a.iy * 0.01
        local db = b.ix + b.iz + b.iy * 0.01
        if math.abs(da - db) > 1e-6 then return da < db end
        if a.iy ~= b.iy then return a.iy < b.iy end
        if a.ix ~= b.ix then return a.ix < b.ix end
        return a.iz < b.iz
    end)
    return list
end

--- Maps a UniOS input command directly into Minecraft voxel movement / block edits.
-- `action`: `{ kind = "move"|"place"|"carve"|"retexture", dx, dy, dz, r, g, b }`
function VoxelRoom.applyInputAction(grid, action)
    action = action or {}
    local kind = action.kind or "move"
    local av = grid.avatar
    if kind == "move" then
        av.ix = clamp(av.ix + (tonumber(action.dx) or 0), 0, grid.dims.nx - 1)
        av.iy = clamp(av.iy + (tonumber(action.dy) or 0), 1, grid.dims.ny - 1)
        av.iz = clamp(av.iz + (tonumber(action.dz) or 0), 0, grid.dims.nz - 1)
    elseif kind == "place" then
        VoxelRoom.setVoxel(grid, av.ix, av.iy, av.iz, action.r or 240, action.g or 175, action.b or 21)
    elseif kind == "carve" then
        VoxelRoom.setVoxel(grid, av.ix, av.iy, av.iz, nil)
    elseif kind == "retexture" then
        for _k, v in pairs(grid.map) do
            if v.iy == 0 then
                v.r = clamp(action.r or 89, 0, 255)
                v.g = clamp(action.g or 109, 0, 255)
                v.b = clamp(action.b or 45, 0, 255)
                v.block = VoxelRoom.nearestBlock(v.r, v.g, v.b)
            end
        end
    end
    grid.input_log[#grid.input_log + 1] = {
        kind = kind,
        ix = av.ix, iy = av.iy, iz = av.iz,
    }
    return av
end

--- Exports the 1:1 room scan + avatar marker as a runnable Minecraft `.mcfunction` script.
function VoxelRoom.exportMcFunction(grid, origin)
    origin = origin or { x = 0, y = 0, z = 0 }
    local voxels = VoxelRoom.sortedVoxels(grid)
    local lines = {
        string.format("# UniOS 1:1 Room Voxel Scan (res=%.2fm, dims=%dx%dx%d, blocks=%d)",
            grid.res_m, grid.dims.nx, grid.dims.ny, grid.dims.nz, #voxels),
        string.format("fill ~%d ~%d ~%d ~%d ~%d ~%d minecraft:air",
            origin.x, origin.y, origin.z,
            origin.x + grid.dims.nx - 1, origin.y + grid.dims.ny - 1, origin.z + grid.dims.nz - 1),
    }
    for _i, v in ipairs(voxels) do
        lines[#lines + 1] = string.format(
            "setblock ~%d ~%d ~%d %s",
            origin.x + v.ix, origin.y + v.iy, origin.z + v.iz, v.block
        )
    end
    if grid.avatar then
        lines[#lines + 1] = string.format(
            "tp @s ~%d ~%d ~%d",
            origin.x + grid.avatar.ix, origin.y + grid.avatar.iy, origin.z + grid.avatar.iz
        )
    end
    return table.concat(lines, "\n") .. "\n"
end

--- Exports compact JSON representation of the voxel room for Minecraft launcher bridges & Q sync.
function VoxelRoom.exportJson(grid)
    local voxels = VoxelRoom.sortedVoxels(grid)
    local items = {}
    for i, v in ipairs(voxels) do
        items[i] = string.format(
            '{"x":%d,"y":%d,"z":%d,"r":%d,"g":%d,"b":%d,"block":%q}',
            v.ix, v.iy, v.iz, v.r, v.g, v.b, v.block
        )
    end
    return string.format(
        '{"res_m":%.3f,"dims":[%d,%d,%d],"avatar":[%d,%d,%d],"count":%d,"voxels":[%s]}\n',
        grid.res_m,
        grid.dims.nx, grid.dims.ny, grid.dims.nz,
        grid.avatar.ix, grid.avatar.iy, grid.avatar.iz,
        #voxels,
        table.concat(items, ",")
    )
end

--- Renders the 3D voxel room to a crisp isometric vector `.svg` (SVG Rule of Thumb!).
-- KOReader's `ImageWidget` renders SVG natively via NanoSVG/MuPDF at arbitrary DPI with zero blur!
function VoxelRoom.toIsometricSvg(grid, svg_w, svg_h)
    svg_w = math.max(160, math.floor(tonumber(svg_w) or 480))
    svg_h = math.max(140, math.floor(tonumber(svg_h) or 340))
    local span = math.max(4, grid.dims.nx + grid.dims.nz)
    local tile_w = math.max(8, math.floor((svg_w * 0.82) / span))
    local tile_h = math.max(4, math.floor(tile_w * 0.5))
    local cube_h = math.max(6, math.floor(tile_w * 0.62))
    local cx0 = math.floor(svg_w * 0.5 + (grid.dims.nz - grid.dims.nx) * tile_w * 0.25)
    local cy0 = math.floor(svg_h * 0.62)

    local function iso(ix, iy, iz)
        local sx = cx0 + (ix - iz) * math.floor(tile_w * 0.5)
        local sy = cy0 + (ix + iz) * math.floor(tile_h * 0.5) - iy * cube_h
        return sx, sy
    end

    local parts = {
        string.format('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">', svg_w, svg_h, svg_w, svg_h),
        string.format('<rect width="%d" height="%d" fill="#181a1d"/>', svg_w, svg_h),
    }

    local voxels = VoxelRoom.sortedVoxels(grid)
    local hw = math.floor(tile_w * 0.5)
    local hh = math.floor(tile_h * 0.5)

    local function drawCube(ix, iy, iz, r, g, b, is_avatar)
        local sx, sy = iso(ix, iy, iz)
        local top = string.format("#%02x%02x%02x",
            clamp(math.floor(r * 1.08), 0, 255),
            clamp(math.floor(g * 1.08), 0, 255),
            clamp(math.floor(b * 1.08), 0, 255))
        local left = string.format("#%02x%02x%02x",
            clamp(math.floor(r * 0.82), 0, 255),
            clamp(math.floor(g * 0.82), 0, 255),
            clamp(math.floor(b * 0.82), 0, 255))
        local right = string.format("#%02x%02x%02x",
            clamp(math.floor(r * 0.64), 0, 255),
            clamp(math.floor(g * 0.64), 0, 255),
            clamp(math.floor(b * 0.64), 0, 255))
        local stroke = is_avatar and "#ffffff" or "#101214"
        local sw = is_avatar and "1.4" or "0.5"
        -- Top diamond
        parts[#parts + 1] = string.format(
            '<polygon points="%d,%d %d,%d %d,%d %d,%d" fill="%s" stroke="%s" stroke-width="%s"/>',
            sx, sy - hh, sx + hw, sy, sx, sy + hh, sx - hw, sy, top, stroke, sw
        )
        -- Left face
        parts[#parts + 1] = string.format(
            '<polygon points="%d,%d %d,%d %d,%d %d,%d" fill="%s" stroke="%s" stroke-width="%s"/>',
            sx - hw, sy, sx, sy + hh, sx, sy + hh + cube_h, sx - hw, sy + cube_h, left, stroke, sw
        )
        -- Right face
        parts[#parts + 1] = string.format(
            '<polygon points="%d,%d %d,%d %d,%d %d,%d" fill="%s" stroke="%s" stroke-width="%s"/>',
            sx, sy + hh, sx + hw, sy, sx + hw, sy + cube_h, sx, sy + hh + cube_h, right, stroke, sw
        )
    end

    for _i, v in ipairs(voxels) do
        drawCube(v.ix, v.iy, v.iz, v.r, v.g, v.b, false)
    end
    if grid.avatar then
        drawCube(grid.avatar.ix, grid.avatar.iy, grid.avatar.iz, 246, 208, 61, true)
    end

    parts[#parts + 1] = "</svg>\n"
    return table.concat(parts, "\n")
end

return VoxelRoom
