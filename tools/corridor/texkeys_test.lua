-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/texkeys_test.lua  (from KoReader's root)
package.path = "frontend/?.lua;" .. package.path
local T = require("apps/kos/texkeys")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. what) end end

-- the cursor mark
local text, back = T.split("\\lim_{t \\to \\infty}({cursor})")
check(text == "\\lim_{t \\to \\infty}()" and back == 1, "masih's example: cursor one back, inside the brackets")
text, back = T.split("\\frac{‸}{}")
check(text == "\\frac{}{}" and back == 3, "fraction: cursor in the numerator")
text, back = T.split("\\alpha ")
check(text == "\\alpha " and back == 0, "no mark: cursor after the text")
text, back = T.split("√(‸)²")
check(back == 2, "characters, not bytes, are counted back")

-- the file
local keys = T.parse(T.EXAMPLE .. "sig\tmasih\\nUniOS\nbroken line\n")
check(#keys == 2, "comment and broken line left out")
check(keys[1][1] == "lim t→∞" and keys[1][2] == "\\lim_{t \\to \\infty}(‸)", "example key read")
check(keys[2][2] == "masih\nUniOS", "new line in a text")

-- on a layout: layer 3 of letter and digit keys, in reading order; the rest untouched
local en = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
local all = {}
for _, k in ipairs(keys) do all[#all + 1] = k end
for _, k in ipairs(T.DEFAULT) do all[#all + 1] = k end
local tex = T.apply(en, all)
check(tex ~= en and tex._tex_keys and not en._tex_keys, "a copy; the shared layout untouched")
local first = tex.keys[1][1][3]
check(type(first) == "table" and first.label == "lim t→∞" and first[1]:find("‸"), "first place: masih's own key")
check(tex.keys[1][1][2] == en.keys[1][1][2], "other layers stay")
check(en.keys[1][1][3] == "`", "the original's layer 3 stays")
local shift = tex.keys[4][1]
check(shift == en.keys[4][1], "shift key untouched")
local n = 0
for _, row in ipairs(tex.keys) do for _, c in ipairs(row) do if type(c[3]) == "table" and c[3].label then n = n + 1 end end end
check(n >= 36, "about 37 places filled (" .. n .. ")")
local fa = dofile("frontend/ui/data/keyboardlayouts/fa_keyboard.lua")
local tfa = T.apply(fa, all)
check(tfa._tex_keys, "Persian layout too")

-- the + key on the last place
local last
for _, row in ipairs(tex.keys) do for _, c in ipairs(row) do if type(c[3]) == "table" and c[3].label then last = c[3] end end end
check(last and last.label == "+" and last[1] == T.ADD, "+ (a new own key) on the last place")

-- nothing typeable before is lost: every layout file stays as it was after apply (the LaTeX page is a copy, shown
-- only while ∑ is on; ⌥ and ⌥⇧ keep their signs)
local function dump(t, seen)
    if type(t) ~= "table" then return tostring(t) end
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        local v = t[k] ~= nil and t[k] or t[tonumber(k)]
        out[#out + 1] = k .. "=" .. (type(v) == "function" and "fn" or dump(v))
    end
    return "{" .. table.concat(out, ",") .. "}"
end
local lfs_ok, files = pcall(function()
    local p = io.popen("ls frontend/ui/data/keyboardlayouts/*_keyboard.lua")
    local l = {}
    for f in p:lines() do l[#l + 1] = f end
    p:close()
    return l
end)
local whole = 0
for _, f in ipairs(lfs_ok and files or {}) do
    local ok, layout = pcall(dofile, f)
    if ok and type(layout) == "table" and type(layout.keys) == "table" then
        local before = dump(layout.keys)
        pcall(T.apply, layout, all)
        if dump(layout.keys) == before then whole = whole + 1 else check(false, "layout changed by apply: " .. f) end
    end
end
check(whole >= 10, "layouts left whole (" .. whole .. ")")

-- own keys: change, add, remove, written back
local own = T.parse(T.EXAMPLE)
own = T.edit(own, nil, "sig", "masih\nUniOS‸")
check(#own == 2 and own[2][1] == "sig", "added at the end")
own = T.edit(own, 1, "lim", "\\lim_{‸}")
check(own[1][1] == "lim" and #own == 2, "changed in its place")
local file = T.serialize(own, T.EXAMPLE)
check(file:match("^# ") and file:find("sig\tmasih\\nUniOS{cursor}\n", 1, true), "written with {cursor} and \\n, comment kept")
local back_ = T.parse(file)
check(#back_ == 2 and back_[2][2] == "masih\nUniOS‸", "read back the same")
own = T.edit(own, 1, nil, nil)
check(#own == 1 and own[1][1] == "sig", "removed")
check(#T.parse(T.serialize({ { "a\tb", "x" } })) == 1, "a tab in a name does not break the file")

-- own keys never push a sign off: the keys fill as many pages as they need, each with + last
local many = {}
for n = 1, 30 do many[#many + 1] = { "k" .. n, "own" .. n } end
for _, k in ipairs(T.DEFAULT) do many[#many + 1] = k end
local p1 = T.apply(en, many)
check(p1._tex_pages >= 2, "more keys than places: more pages (" .. p1._tex_pages .. ")")
local seen, pluses = {}, 0
for p = 1, p1._tex_pages do
    local page = T.apply(en, many, p)
    check(page._tex_page == p, "page " .. p)
    for _, row in ipairs(page.keys) do for _, c in ipairs(row) do
        local k = type(c[3]) == "table" and c[3]
        if k and k[1] == T.ADD then pluses = pluses + 1 elseif k and k.label then seen[k.label] = true end
    end end
end
local lost = {}
for _, k in ipairs(many) do if not seen[k[1]] then lost[#lost + 1] = k[1] end end
check(#lost == 0, "no key lost over the pages (" .. table.concat(lost, " ") .. ")")
check(seen["Δ"] and seen["⇒"], "Δ and ⇒ still there")
check(pluses == p1._tex_pages, "+ on every page")
check(T.apply(en, all)._tex_pages == 2 or T.apply(en, all)._tex_pages == 1, "the default keys: one or two pages")
check(T.apply(en, many, 99)._tex_page == p1._tex_pages, "a page past the end is the last")

print(string.format("texkeys: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
