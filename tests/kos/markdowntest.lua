-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Markdown to blocks (apps/kos/markdown.lua), without a screen.
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/markdown")
local n = 0
local function is(got, want) n = n + 1; assert(got == want, "\n got " .. tostring(got) .. "\nwant " .. tostring(want)) end
local function html(text) local o = {} for _i, b in ipairs(M.blocks(text)) do o[#o + 1] = b.html or b.code and "[" .. b.lang .. " " .. #b.code .. "]" or "{" .. b.animation .. "}" end return (table.concat(o, "|"):gsub("\n", "")) end

is(M.inline("a **b** *c* `x < *y*` [l](m.md)"), 'a <b>b</b> <i>c</i> <code>x &lt; *y*</code> <a href="m.md">l</a>')
is(M.inline("snake_case_name and _this_, 2 * 3 * 4, \\*no\\*"), "snake_case_name and <i>this</i>, 2 * 3 * 4, *no*")
is(M.inline("[`code` **b**](a.md#x) <https://a.b/c>"), '<a href="a.md#x"><code>code</code> <b>b</b></a> <a href="https://a.b/c">https://a.b/c</a>')
is(html("# T\ntext\nmore\n\n## U\n- a\n  b\n  - c\n- [x] d\n"), "<h1>T</h1><p>textmore</p>|<h2>U</h2><ul><li><span>ab</span><ul><li><span>c</span></li></ul></li><li><span>☑ d</span></li></ul>")
is(html("1. a\n2. b\n\n> q\n\n---\n"), "<ol><li><span>a</span></li><li><span>b</span></li></ol><blockquote><p>q</p></blockquote><hr/>")
is(html("| a | b |\n|---|:-:|\n| 1 | `x\\|y` |\n\nend"), "<table><tr><th>a</th><th>b</th></tr><tr><td>1</td><td><code>x|y</code></td></tr></table><p>end</p>")
is(html("````lua\n```\nx\n````\ny"), "[lua 2]|<p>y</p>")
is(html("a\n```lua\nnever closed"), "<p>a</p>|[lua 1]")
is(html("```animation heat=7\nUniOS\n```"), "{UniOS}")
is(M.blocks("```animation heat=7 outline=2\nU\n```")[1].options.heat, "7")
is(html("سلام *دنیا*"), '<p dir="rtl">سلام <i>دنیا</i></p>')
is(html("- [UniOS](a.md) این\n- دو"), '<div dir="rtl" class="r">• <span dir="rtl"><a href="a.md">UniOS</a> این</span></div><div dir="rtl" class="r">• <span dir="rtl">دو</span></div>')
is(html("| نام | b |\n|--|--|\n| 1 | 2 |"), '<table><tr><th>b</th><th dir="rtl">نام</th></tr><tr><td>2</td><td>1</td></tr></table>')
is(M.inline("not inside ``` ) and ``a`b``"), "not inside ``` ) and <code>a`b</code>")
is(M.inline("[همه صفحه](a.md)"), '<a href="a.md">همه</a> <a href="a.md">صفحه</a>')
is(M.rtl("the system UniOS سلام"), false) is(M.rtl("- «سلام"), true)
is(M.slug("How it works, 2"), "how-it-works-2")
is(table.concat(M.code('local a = "x--" -- c\n--[[ d\ne ]] return 1', "lua"), "~"),
    '<span class="k">local</span> a = <span class="s">&quot;x--&quot;</span> <span class="c">-- c</span>~<span class="c">--[[ d</span>~<span class="c">e ]]</span> <span class="k">return</span> <span class="n">1</span>')
-- no language, no end and odd bytes: nothing is lost and nothing hangs
for _i, s in ipairs{ '"', "/*", "--[[", "a\n\nb\n", "\255\0x", "```", "- ", "| |", "* * *", "#", "[](", "`" } do
    for _j, lang in ipairs{ "lua", "java", "python", "bash", "" } do is(#M.code(s, lang) > 0, true) end
    M.blocks(s)
end
-- every line of real source comes out again
for _i, f in ipairs{ "frontend/apps/kos/markdown.lua", "tools/docs.py", "frontend/apps/kos/workspace.lua", "kernel/qcore/src/sky.rs", "tools/windowTests/run.sh" } do
    local file = assert(io.open(f)) local text = file:read("*a"):gsub("\n$", "") file:close()
    local back = table.concat(M.code(text, f:match("%w+$")), "\n"):gsub("<[^>]*>", ""):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&amp;", "&")
    is(back == text, true)
end
print(n .. " checks, all right")
