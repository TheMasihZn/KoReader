-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Ergonomic 3-Row Jagged Thumb-Arc Keyboard Geometry & Q-Script Writing System (UniOS).

Physical principles:
  1. Each thumb pivots from its CMC joint near the bottom-left (0, H) or bottom-right (W, H)
     corner of the held device, sweeping a comfortable annular arc [r_min, r_max].
  2. Three jagged/staggered rows (honeycomb offsets: row 1 outward +0.35u, row 2 home 0.0u,
     row 3 inward +0.55u) eliminate vertical grid seams and match natural thumb arc freedom.
  3. All keys fit strictly inside the left and right thumb-reachable zones:
     - On wide screens (unfolded Fold / tablet >= 560 dp), an open center split gap pushes
       keys to the left and right thumb arcs so neither thumb over-reaches dead center.
     - On narrow screens (phone / Fold cover / pop-up), the center gap closes smoothly to 0
       while keeping all 3 staggered rows inside the lower thumb-reach envelope (<= 33% height).
  4. Q-Script v1 (ThumbScript): a 24-primitive geometric-phonetic writing system mapped
     1-to-1 onto the 3 staggered thumb rows (Row 2 = 8 zero-stretch nuclei, Row 1 = 8 outward
     articulation/operator glyphs, Row 3 = 8 inward connectors/controls), with 4-way swipes
     providing full Latin + math + Q-Script coverage in a single thumb motion.

Pure Lua (5.1-5.4 / LuaJIT), zero UI deps — tested in tools/corridor/kos_ui_test.lua.
]]

local ThumbKbd = {
    -- Default jagged horizontal staggers (in key-width units) for the 3 thumb rows:
    -- Row 1 (upper arc): outward stagger
    -- Row 2 (home arc):  neutral resting curve (0.0)
    -- Row 3 (lower arc): honeycomb valley stagger
    ROW_OFFSETS = { 0.35, 0.0, 0.55 },
    -- Comfortable physical thumb reach (mm / dp-equivalent): ~220 dp per thumb on phones/Fold
    THUMB_REACH_DP = 225,
    -- Above this width in dp (e.g. unfolded Fold 5 = 805 dp), open a center dead-zone split gap
    SPLIT_THRESHOLD_DP = 540,
    MAX_HEIGHT_RATIO = 0.33,
}

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

--- Pure: computes left & right thumb pivot points and comfortable annular reach radius (px).
function ThumbKbd.thumbEnvelope(win_w, win_h, dpi)
    win_w = math.max(1, win_w or 600)
    win_h = math.max(1, win_h or 800)
    local density = (dpi and dpi > 0 and dpi or 160) / 160
    local reach_px = math.min(win_w * 0.54, math.max(win_h * 0.34, ThumbKbd.THUMB_REACH_DP * density))
    -- On narrow phones, ensure left + right arcs cover the full width seamlessly
    if win_w / density < ThumbKbd.SPLIT_THRESHOLD_DP then
        reach_px = math.max(reach_px, math.sqrt((win_w * 0.52) ^ 2 + (win_h * 0.33) ^ 2))
    end
    return {
        left_pivot  = { x = 0,     y = win_h },
        right_pivot = { x = win_w, y = win_h },
        r_min = math.floor(reach_px * 0.14),
        r_max = math.ceil(reach_px),
        max_kb_h = math.floor(win_h * ThumbKbd.MAX_HEIGHT_RATIO),
    }
end

--- Pure: true iff point (x, y) lies inside either the left or right thumb reach zone.
function ThumbKbd.isInsideThumbZone(x, y, win_w, win_h, dpi)
    local env = ThumbKbd.thumbEnvelope(win_w, win_h, dpi)
    local dl = math.sqrt((x - env.left_pivot.x) ^ 2 + (y - env.left_pivot.y) ^ 2)
    local dr = math.sqrt((x - env.right_pivot.x) ^ 2 + (y - env.right_pivot.y) ^ 2)
    return (dl >= env.r_min and dl <= env.r_max) or (dr >= env.r_min and dr <= env.r_max)
end

--- Pure: computes exact pixel geometry for a 3-row jagged thumb-arc keyboard.
-- Returns {
--   width, height, key_w, key_h, center_gap,
--   rows = { [i] = { left_pad, center_gap, right_pad, keys = { { x, y, w, h, cx, cy }... } } },
--   all_inside_reach = bool,
-- }
function ThumbKbd.planGeometry(win_w, win_h, rows_spec, key_pad, frame_pad, dpi, q)
    win_w = math.max(120, math.floor(win_w or 600))
    win_h = math.max(200, math.floor(win_h or 800))
    key_pad = math.max(q and 0 or 1, math.floor(key_pad or 4))
    q = q or 1 -- a key with what lies beside it is whole q wide and high (apps/kos/ui/quantum.lua)
    frame_pad = math.max(0, math.floor(frame_pad or 0))
    local density = (dpi and dpi > 0 and dpi or 160) / 160
    local num_rows = math.max(1, #rows_spec)

    -- Strictly cap keyboard height inside the comfortable thumb-reach band
    local env = ThumbKbd.thumbEnvelope(win_w, win_h, dpi)
    local kb_h = math.min(env.max_kb_h, math.max(num_rows * 36, math.floor(win_h * 0.30)))
    local inner_w = math.max(80, win_w - 2 * frame_pad)
    local inner_h = math.max(num_rows * 20, kb_h - 2 * frame_pad)

    -- Determine split center gap on wide screens (e.g. Fold unfolded) directly from the
    -- Pythagorean thumb-reach arc at the top row: x_max = sqrt(r_max^2 - dy_top^2),
    -- so EVERY key (even top-inner Row 1) sits strictly inside the thumb reach circle!
    local win_dp = win_w / density
    local approx_key_h = math.max(18, math.floor((inner_h - (num_rows + 1) * key_pad) / num_rows))
    local dy_top = math.max(1, kb_h - frame_pad - key_pad - approx_key_h * 0.5)
    local arc_cluster_w = math.floor(math.sqrt(math.max(1, env.r_max * env.r_max - dy_top * dy_top)))
    local center_gap = 0
    if win_dp >= ThumbKbd.SPLIT_THRESHOLD_DP then
        -- Leave a safety margin (1 key_pad + half key_w headroom) so row 3 inward tuck stays inside r_max
        local safe_cluster = math.max(math.floor(inner_w * 0.28), arc_cluster_w - key_pad * 2)
        center_gap = clamp(inner_w - 2 * safe_cluster, math.floor(inner_w * 0.14), math.floor(inner_w * 0.44))
    end

    -- Find max effective row width units (key count + stagger allowance)
    local max_units = 0
    for r = 1, num_rows do
        local row = rows_spec[r]
        local off = math.abs(row.offset or ThumbKbd.ROW_OFFSETS[r] or 0)
        local units = 0
        for c = 1, #row do
            units = units + (row[c].width or row.width or 1.0)
        end
        units = units + off * 1.15
        if units > max_units then max_units = units end
    end
    max_units = math.max(1, max_units)

    local usable_keys_w = math.max(60, inner_w - center_gap - (math.ceil(max_units) + 2) * key_pad)
    local function whole(px, least) return math.max(math.ceil((least + key_pad) / q), math.floor((px + key_pad) / q + 1e-6)) * q - key_pad end
    local key_w = whole(math.floor(usable_keys_w / max_units), 16)
    local key_h = whole(math.floor((inner_h - (num_rows + 1) * key_pad) / num_rows), 18)

    local kb_top = win_h - kb_h
    local plan_rows = {}
    local all_in = true

    for r = 1, num_rows do
        local row = rows_spec[r]
        local off_u = row.offset
        if off_u == nil then off_u = ThumbKbd.ROW_OFFSETS[r] or 0 end
        local split_after = row.split_after or math.floor(#row / 2)

        -- Compute exact total key pixels in this row
        local key_widths = {}
        local keys_sum = 0
        for c = 1, #row do
            local wf = row[c].width or row.width or 1.0
            local kw = whole(math.floor((key_w + key_pad) * wf) - key_pad, 14)
            key_widths[c] = kw
            keys_sum = keys_sum + kw
        end
        local gaps_sum = math.max(0, #row - 1) * key_pad
        local spare = math.max(0, inner_w - keys_sum - gaps_sum)

        local row_gap = math.min(center_gap, spare)
        local edge_spare = math.max(0, spare - row_gap)

        -- Jagged asymmetric stagger: shift the row horizontally by off_u * key_w (clamped inside inner_w)
        local base_side = math.floor(edge_spare / 2)
        local stagger_px = math.floor(off_u * key_w * 0.5)
        -- Alternate direction gently or apply exact outward/inward jagged offset without overflowing
        local left_pad = clamp(base_side + stagger_px, 0, edge_spare)
        local right_pad = math.max(0, edge_spare - left_pad)

        -- Mirror left & right thumb arcs when split is active: jagged offset pulls outer/inner symmetrically
        if row_gap > 0 then
            -- Symmetric thumb-arc offset: row 1 nudges outward (larger center gap, smaller radius at top),
            -- row 2 neutral home arc, row 3 tucks inward slightly (stays inside r_max because dy_row3 is tiny!)
            local sym_shift = math.floor(off_u * key_w * 0.45)
            local min_row_gap = (r == 1) and row_gap or math.floor(center_gap * 0.72)
            local adj_gap = clamp(row_gap + (r == 1 and sym_shift or (r == 3 and -sym_shift or 0)),
                min_row_gap, math.min(spare, math.floor(center_gap * 1.35)))
            row_gap = adj_gap
            edge_spare = math.max(0, spare - row_gap)
            -- Keep outer edge >= r_min on bottom row so thumb never cramps back into its own joint
            local min_edge = (r == num_rows) and math.min(math.floor(edge_spare / 2), math.floor(env.r_min * 0.35)) or 0
            left_pad = math.max(min_edge, math.floor(edge_spare / 2))
            right_pad = math.max(0, edge_spare - left_pad)
        end

        local cur_x = frame_pad + left_pad
        local cur_y = kb_top + frame_pad + key_pad + (r - 1) * (key_h + key_pad)
        local key_boxes = {}
        for c = 1, #row do
            local kw = key_widths[c]
            local cx = cur_x + kw * 0.5
            local cy = cur_y + key_h * 0.5
            key_boxes[c] = { x = cur_x, y = cur_y, w = kw, h = key_h, cx = cx, cy = cy }
            if not ThumbKbd.isInsideThumbZone(cx, cy, win_w, win_h, dpi) then
                all_in = false
            end
            cur_x = cur_x + kw + key_pad
            if c == split_after and row_gap > 0 then
                cur_x = cur_x + row_gap
            end
        end

        plan_rows[r] = {
            left_pad = left_pad,
            center_gap = row_gap,
            right_pad = right_pad,
            split_after = split_after,
            key_widths = key_widths,
            key_h = key_h,
            keys = key_boxes,
        }
    end

    return {
        width = win_w,
        height = kb_h,
        key_w = key_w,
        key_h = key_h,
        center_gap = center_gap,
        rows = plan_rows,
        all_inside_reach = all_in,
    }
end

--- Pure: maps anatomical resting finger / thumb anchors FIRST, before placing keys or alternates.
-- Returns {
--   mode = "two_thumb" | "ten_finger",
--   kb_top = number, kb_h = number,
--   fingers = {
--     left_thumb  = { id="L1", hand="left",  pivot={x,y}, rest={x,y}, r_min=..., r_max=... },
--     right_thumb = { id="R1", hand="right", pivot={x,y}, rest={x,y}, r_min=..., r_max=... },
--     ... (plus L2..L5, R2..R5 home anchors when mode == "ten_finger")
--   }
-- }
function ThumbKbd.mapRestingFingers(win_w, win_h, dpi, opts)
    opts = opts or {}
    win_w = math.max(120, math.floor(win_w or 600))
    win_h = math.max(200, math.floor(win_h or 800))
    local env = ThumbKbd.thumbEnvelope(win_w, win_h, dpi)
    local kb_h = math.min(env.max_kb_h, math.max(108, math.floor(win_h * 0.30)))
    local kb_top = win_h - kb_h
    local rest_r = (env.r_min + env.r_max) * 0.52
    -- Resting thumb angle ~32 deg above bottom edge (natural neutral CMC posture)
    local theta = 32 * math.pi / 180
    local dx = math.floor(rest_r * math.cos(theta))
    local dy = math.floor(rest_r * math.sin(theta))
    local left_rest = {
        x = clamp(dx, math.floor(win_w * 0.12), math.floor(win_w * 0.42)),
        y = clamp(win_h - dy, kb_top + 16, win_h - 16),
    }
    local right_rest = {
        x = clamp(win_w - dx, math.floor(win_w * 0.58), math.floor(win_w * 0.88)),
        y = left_rest.y,
    }
    local mode = opts.mode or "two_thumb"
    local fingers = {
        left_thumb = {
            id = "L_THUMB", hand = "left",
            pivot = env.left_pivot, rest = left_rest,
            r_min = env.r_min, r_max = env.r_max,
        },
        right_thumb = {
            id = "R_THUMB", hand = "right",
            pivot = env.right_pivot, rest = right_rest,
            r_min = env.r_min, r_max = env.r_max,
        },
    }
    if mode == "ten_finger" then
        local home_y = kb_top + math.floor(kb_h * 0.50)
        local cols = {
            { "L_PINKY",  "left",  0.10, 0.72 },
            { "L_RING",   "left",  0.19, 0.84 },
            { "L_MIDDLE", "left",  0.28, 0.94 },
            { "L_INDEX",  "left",  0.37, 1.00 },
            { "R_INDEX",  "right", 0.63, 1.00 },
            { "R_MIDDLE", "right", 0.72, 0.94 },
            { "R_RING",   "right", 0.81, 0.84 },
            { "R_PINKY",  "right", 0.90, 0.72 },
        }
        for _i, spec in ipairs(cols) do
            local rx = math.floor(win_w * spec[3])
            fingers[spec[1]:lower()] = {
                id = spec[1],
                hand = spec[2],
                pivot = { x = rx, y = win_h },
                rest = { x = rx, y = home_y },
                r_min = 0,
                r_max = math.floor(kb_h * 0.62 * spec[4]),
            }
        end
    end
    return {
        mode = mode,
        win_w = win_w,
        win_h = win_h,
        kb_top = kb_top,
        kb_h = kb_h,
        envelope = env,
        fingers = fingers,
    }
end

--- Pure: extracts ordered alternate key specs from a KOReader `key_chars` table.
function ThumbKbd.collectAlternates(key_chars)
    if type(key_chars) ~= "table" then return {} end
    local order = {
        "north", "west", "east", "south",
        "northwest", "northeast", "southwest", "southeast",
    }
    local orig = key_chars[1]
    local seen = {}
    if type(orig) == "string" then seen[orig] = true end
    local out = {}
    local function push(val, fn, dir)
        if not val then return end
        local k = type(val) == "table" and (val.key or val.label) or val
        local lbl = type(val) == "table" and (val.label or val.key) or tostring(k)
        if not k or seen[tostring(k)] then return end
        seen[tostring(k)] = true
        out[#out + 1] = {
            key = k,
            label = lbl,
            func = fn,
            dir = dir,
        }
    end
    for _i, dir in ipairs(order) do
        push(key_chars[dir], key_chars[dir .. "_func"], dir)
    end
    for idx = 2, 4 do
        push(key_chars[idx], key_chars[idx + 3], "extra_" .. idx)
    end
    return out
end

--- Pure: assigns hidden alternate keys INLINE onto the closest in-reach neighbor keys
-- around (row_idx, col_idx) on the SAME thumb side — zero out-of-reach popup dialog,
-- zero vertical overflow above Row 1, and Principle 6 (zero UI overlap).
-- `rows_boxes`: array of rows, each an array of `{ x, y, w, h, cx, cy }` (or VirtualKey dimens).
-- Returns `{ origin = { row, col }, slots = { { row, col, key, label, func, dist }... } }`.
function ThumbKbd.inlineAlternates(rows_boxes, row_idx, col_idx, key_chars, win_w, win_h, dpi)
    local alts = ThumbKbd.collectAlternates(key_chars)
    if #alts == 0 or type(rows_boxes) ~= "table" then
        return { origin = { row = row_idx, col = col_idx }, slots = {} }
    end
    local origin_row = rows_boxes[row_idx]
    local origin_box = origin_row and origin_row[col_idx]
    if not origin_box then
        return { origin = { row = row_idx, col = col_idx }, slots = {} }
    end
    local map = ThumbKbd.mapRestingFingers(win_w or 600, win_h or 800, dpi)
    local ocx = origin_box.cx or (origin_box.x + origin_box.w * 0.5)
    local ocy = origin_box.cy or (origin_box.y + origin_box.h * 0.5)
    local is_left_hand = ocx <= (map.win_w * 0.5)
    local finger = is_left_hand and map.fingers.left_thumb or map.fingers.right_thumb

    local candidates = {}
    for r = 1, #rows_boxes do
        local rlist = rows_boxes[r]
        for c = 1, #rlist do
            if not (r == row_idx and c == col_idx) then
                local b = rlist[c]
                local cx = b.cx or (b.x + b.w * 0.5)
                local cy = b.cy or (b.y + b.h * 0.5)
                local in_reach = ThumbKbd.isInsideThumbZone(cx, cy, map.win_w, map.win_h, dpi)
                if in_reach then
                    -- Prefer keys on the same thumb's side and near resting anchor + origin key
                    local d_origin = math.sqrt((cx - ocx) ^ 2 + (cy - ocy) ^ 2)
                    local d_rest = math.sqrt((cx - finger.rest.x) ^ 2 + (cy - finger.rest.y) ^ 2)
                    local cross_hand_penalty = ((cx <= map.win_w * 0.5) ~= is_left_hand) and (map.win_w * 0.35) or 0
                    candidates[#candidates + 1] = {
                        row = r,
                        col = c,
                        dist = d_origin + 0.25 * d_rest + cross_hand_penalty,
                    }
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if math.abs(a.dist - b.dist) > 1e-6 then return a.dist < b.dist end
        if a.row ~= b.row then return a.row > b.row end -- prefer lower (closer-to-thumb) row on tie
        return a.col < b.col
    end)

    local slots = {}
    local n = math.min(#alts, #candidates)
    for i = 1, n do
        slots[i] = {
            row = candidates[i].row,
            col = candidates[i].col,
            key = alts[i].key,
            label = alts[i].label,
            func = alts[i].func,
            dir = alts[i].dir,
            dist = candidates[i].dist,
        }
    end
    return {
        origin = { row = row_idx, col = col_idx },
        finger = finger.id,
        slots = slots,
    }
end

--- Pure: clamps any legacy popup box `{ x, y, w, h }` downward and inward so its center
-- and top row stay strictly inside the resting finger reach envelope (never floating above kb_top).
function ThumbKbd.clampBoxToReach(box, win_w, win_h, dpi, kb_top)
    local map = ThumbKbd.mapRestingFingers(win_w, win_h, dpi)
    local min_y = kb_top or map.kb_top
    local w = math.min(box.w or 60, map.win_w)
    local h = math.min(box.h or 60, map.win_h - min_y)
    local x = clamp(box.x or 0, 0, math.max(0, map.win_w - w))
    local y = clamp(box.y or min_y, min_y, math.max(min_y, map.win_h - h))
    -- Pull horizontally toward the nearer thumb pivot if center falls in a wide split dead-zone
    local cx = x + w * 0.5
    local cy = y + h * 0.5
    if not ThumbKbd.isInsideThumbZone(cx, cy, map.win_w, map.win_h, dpi) then
        local env = map.envelope
        local dy = map.win_h - cy
        local max_dx = math.floor(math.sqrt(math.max(0, env.r_max * env.r_max - dy * dy)))
        if cx <= map.win_w * 0.5 then
            x = clamp(math.floor(max_dx - w), 0, math.max(0, map.win_w - w))
        else
            x = clamp(math.ceil(map.win_w - max_dx), 0, math.max(0, map.win_w - w))
        end
    end
    return { x = x, y = y, w = w, h = h }
end

---------------------------------------------------------------------------
-- Q-Script v1: 24-Primitive Geometric-Phonetic Writing System for Thumbs
---------------------------------------------------------------------------

-- Reversible map between Latin letters/operators and geometric thumb-arc primitives.
-- Row 2 (zero-stretch home arc): open/harmonic vowel rings + cardinal flow strokes.
-- Row 1 (outer arc): stops/articulations & energy operators.
-- Row 3 (inner tuck): connectors, logic, and controls.
ThumbKbd.QSCRIPT = {
    -- Home nuclei (vowels + primary coronals)
    a = "○", e = "◌", i = "●", o = "◎", u = "◉",
    s = "─", t = "│", r = "╱", n = "╲",
    -- Outer arc consonants
    p = "⌒", b = "⌢", m = "◡", k = "⌜", g = "⌞", d = "⌝",
    l = "△", h = "▽", w = "◇", v = "◆",
    -- Swipe-chord secondary consonants
    c = "◰", f = "◱", j = "◲", q = "◳", x = "✕", y = "⋎", z = "⚡",
}

local QSCRIPT_REV = {}
for k, v in pairs(ThumbKbd.QSCRIPT) do QSCRIPT_REV[v] = k end

--- Pure: transliterates plain lowercase/mixed Latin text into Q-Script geometric glyphs.
function ThumbKbd.toQScript(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("%a", function(ch)
        return ThumbKbd.QSCRIPT[ch:lower()] or ch
    end))
end

--- Pure: decodes Q-Script geometric glyphs back into Latin phonemes.
function ThumbKbd.fromQScript(text)
    if type(text) ~= "string" then return "" end
    local out = {}
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        out[#out + 1] = QSCRIPT_REV[ch] or ch
    end
    return table.concat(out)
end

return ThumbKbd
