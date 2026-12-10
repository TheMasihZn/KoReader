--[[--
Stand-alone tests for the pure-Lua CSS engine (frontend/apps/kos/css.lua).
Runs on stock Lua 5.1-5.4 or LuaJIT without KOReader:

    lua tools/corridor/css_test.lua    (from D:\koreader-kos)
]]

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local CSS = dofile("frontend/apps/kos/css.lua")

-- 1. Color parsing (#rgb, #rrggbb, rgb/rgba, named) ----------------------------
do
    local c1 = CSS.parseColor("#fff")
    check(c1 and c1.r == 255 and c1.g == 255 and c1.b == 255 and c1.gray8 == 255, "#fff")
    local c2 = CSS.parseColor("#141418")
    check(c2 and c2.r == 0x14 and c2.g == 0x14 and c2.b == 0x18, "#141418")
    local c3 = CSS.parseColor("rgba(0, 0, 0, 0.5)")
    check(c3 and c3.gray8 >= 126 and c3.gray8 <= 129, "rgba(0,0,0,0.5) blends to ~128 gray, got " .. tostring(c3 and c3.gray8))
    local c4 = CSS.parseColor("transparent")
    check(c4 and c4.transparent == true, "transparent")
end

-- 2. Selectors, specificity, !important, CSS variables, descendant -------------
do
    local sheet = CSS.parse([[
        :root {
            --bg: #f0f0f0;
            --fg: #111111;
        }
        div { padding: 4dp; color: #999999; }
        .card { padding: 8dp 12dp; background: var(--bg); color: var(--fg); }
        #hero { padding-top: 20dp; }
        #hero .title { font-weight: bold; font-size: 18sp; }
        .card:active { background: #222222; }
        .override { color: #ff0000 !important; }
    ]])

    local el = { tag = "div", id = "hero", class = "card override" }
    local st = CSS.compute(sheet, el, nil, { color = "#00ff00" })
    check(st["padding-top"] == "20dp", "#id beats .class (padding-top=20dp, got " .. tostring(st["padding-top"]) .. ")")
    check(st["padding-right"] == "12dp", "2-value padding shorthand right=12dp")
    check(st["background-color"] == "#f0f0f0", "var(--bg) resolved to #f0f0f0")
    check(st.color == "#ff0000", "!important beats inline style")

    local active_el = { tag = "div", class = "card", state = { active = true } }
    local ast = CSS.compute(sheet, active_el)
    check(ast["background-color"] == "#222222", ":active pseudo-class matched")

    local child = { tag = "span", class = "title" }
    local cst = CSS.compute(sheet, child, { el })
    check(cst["font-weight"] == "bold" and cst["font-size"] == "18sp", "descendant selector #hero .title matched")
end

-- 3. Default KOReader OS stylesheet: Search bar & dialog sizing ----------------
do
    local sheet = CSS.parse(CSS.DEFAULT_STYLESHEET)
    local scale2x = function(dp) return dp * 2 end

    -- Unfolded Fold (1812 px wide): .search-bar MUST cap at max-width 440dp = 880px, NOT stretch 1812px!
    local sb_style = CSS.compute(sheet, { tag = "div", id = "home-search", class = "search-bar" })
    local sb_box = CSS.box(sb_style, { scale = scale2x, parent_w = 1812, parent_h = 2176 })
    check(sb_box.width == 880, ".search-bar caps at 440dp (880px) on 1812px Fold, got " .. tostring(sb_box.width))
    check(sb_box.height == 76, ".search-bar compact height 38dp (76px), got " .. tostring(sb_box.height))
    check(sb_box.border_radius == 40, ".search-bar pill radius 20dp (40px), got " .. tostring(sb_box.border_radius))
    check(sb_box.border_width == 2, ".search-bar hairline border 1dp (2px)")
    check(sb_box.display == "flex" and sb_box.flex_direction == "row", ".search-bar flex row")

    -- Narrow pop-up (600 px wide): .search-bar width: 100% shrinks cleanly to 600px
    local sb_narrow = CSS.box(sb_style, { scale = scale2x, parent_w = 600, parent_h = 800 })
    check(sb_narrow.width == 600, ".search-bar fits narrow 600px pop-up, got " .. tostring(sb_narrow.width))

    -- #search-dialog on unfolded Fold: max-width 460dp = 920px (< 1812px, never cut off)
    local dlg_style = CSS.compute(sheet, { tag = "dialog", id = "search-dialog", class = "dialog" })
    local dlg_box = CSS.box(dlg_style, { scale = scale2x, parent_w = 1812, parent_h = 2176 })
    check(dlg_box.width == 920, "#search-dialog caps at 460dp (920px), got " .. tostring(dlg_box.width))

    -- User stylesheet layering overrides CSS variables cleanly
    local user_sheet = CSS.parse(":root { --radius-pill: 12dp; --surface: #e0e0e8; }", sheet)
    local ust = CSS.compute(user_sheet, { tag = "div", class = "search-bar" })
    local ubox = CSS.box(ust, { scale = scale2x, parent_w = 1812, parent_h = 2176 })
    check(ubox.border_radius == 24, "user.css overrides --radius-pill cleanly (24px)")
    check(ubox.bg and ubox.bg.r == 0xe0 and ubox.bg.b == 0xe8, "user.css overrides --surface color")
end

print(string.format("css_test: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
