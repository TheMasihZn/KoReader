-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Markdown to blocks for the page of UniOS's documentation (apps/kos/docpage.lua). Pure; test: tests/kos/markdowntest.lua.

    Markdown.blocks(text) -> { { html = "<h1>…", anchor = "title", title = "Title", level = 1 },   text, in pieces that begin at a heading
                               { code = { "line as html", … }, lang = "lua" },                     a block of code, coloured
                               { animation = "text", options = { heat = "5" } } }                  ```animation: see below
    Markdown.css(colour)                                                                            its look; colour(name) gives "#rrggbb"

An animated text is written in the .md itself. Other viewers show the same block as the plain text that it is:

    ```animation heat=5 outline=3 formula=fire
    UniOS
    ```
]]
local Markdown = {}

local KEYWORDS = {
    lua = "and break do else elseif end false for function goto if in local nil not or repeat return then true until while self",
    kotlin = "as break by class companion const continue data do else false final for fun if import in interface internal is lateinit null object open override package private public return sealed super suspend this throw true try typealias val var when while",
    java = "abstract boolean break byte case catch char class continue default do double else enum extends false final finally float for if implements import instanceof int interface long native new null package private protected public return short static super switch synchronized this throw throws true try void volatile while var",
    python = "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return True try while with yield self",
    rust = "as break const continue crate else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while",
    javascript = "async await break case catch class const continue default delete do else export extends false finally for function if import in instanceof let new null of return static super switch this throw true try typeof undefined var void while yield",
    bash = "case do done elif else esac exit export fi for function if in local return set then while",
}
local SAME = { kt = "kotlin", kts = "kotlin", py = "python", rs = "rust", js = "javascript", ts = "javascript", sh = "bash", typescript = "javascript" }
for name, text in pairs(KEYWORDS) do
    local set = {}
    for word in text:gmatch("%S+") do set[word] = true end
    KEYWORDS[name] = set
end

local ESCAPE = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }
local function esc(s) return (s:gsub('[&<>"]', ESCAPE)) end

--- "Source code" -> "source-code", the way GitHub and IntelliJ name a heading.
function Markdown.slug(title)
    return (title:lower():gsub("[%p]", function(c) return (c == "-" or c == "_") and c or "" end):gsub("%s+", "-"))
end

--- Whether a text is read from the right: a third of its letters are Arabic, Persian or Hebrew. (Names of programs are often
-- in it, also at its beginning; links and code do not count.)
function Markdown.rtl(text)
    local right, left, plain = 0, 0, text:gsub("<code>.-</code>", ""):gsub("<a .-</a>", "")
    if not plain:gsub("<[^>]*>", ""):find("[%a\128-\255]") then plain = text end
    for c in plain:gsub("<[^>]*>", ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b = c:byte()
        if b >= 0xD6 and b <= 0xDB or c:find("^\239[\172-\187]") then right = right + 1
        elseif c:find("^%a") or b >= 0xC3 and b < 0xD6 then left = left + 1 end
    end
    return right * 2 > left
end

local function dir(html) return Markdown.rtl(html) and ' dir="rtl"' or "" end

---------------------------------------------------------------- inside a line

function Markdown.inline(text)
    local kept = {}
    local function keep(html) -- finished parts are taken out, so that nothing inside them is read again
        kept[#kept + 1] = html
        return "\1" .. #kept .. "\2"
    end
    text = text:gsub("[\1\2]", "")
    text = text:gsub("%f[`](`+)([^`].-)%1%f[^`]", function(_t, code) return keep("<code>" .. esc(code:match("^ (.*) $") or code) .. "</code>") end)
    text = text:gsub("\\(%p)", function(c) return keep(esc(c)) end)
    text = text:gsub("!%[([^%]]*)%]%(([^%s)]+)[^)]*%)", function(alt, src) return keep('<img src="' .. esc(src) .. '" alt="' .. esc(alt) .. '"/>') end)
    text = text:gsub("%[([^%]]+)%]%(<?([^%s)>]+)>?[^)]*%)", function(label, to) 
        local open, close = keep('<a href="' .. esc(to) .. '">'), keep("</a>")
        if label:find("[\216-\219][\128-\191]") then label = label:gsub("%s+", close .. " " .. open) end -- MuPDF loses the place of a link with several words from the right
        return open .. label .. close
    end)
    text = text:gsub("<(https?://[^>%s]+)>", function(to) return keep('<a href="' .. esc(to) .. '">' .. esc(to) .. "</a>") end)
    text = esc(text)
    text = text:gsub("%*%*(%S.-)%*%*", "<b>%1</b>"):gsub("%f[%w_]__(%S.-)__%f[^%w_]", "<b>%1</b>")
    text = text:gsub("%*(%S[^*]*)%*", function(s) return s:find("%s$") and "*" .. s .. "*" or "<i>" .. s .. "</i>" end)
    text = text:gsub("%f[%w_]_([^%s_][^_]*)_%f[^%w_]", "<i>%1</i>"):gsub("~~(%S.-)~~", "<s>%1</s>")
    for _i = 1, 3 do text = text:gsub("\1(%d+)\2", function(n) return kept[tonumber(n)] end) end
    return text
end

---------------------------------------------------------------- code

--- The lines of a code block as html, coloured: comments, strings, numbers and the words of the language.
function Markdown.code(text, lang)
    lang = SAME[lang] or lang
    local words = KEYWORDS[lang]
    local out, line = {}, {}
    local function put(class, s) -- a piece that goes over several lines is coloured in each of them
        for part, eol in (s .. "\0"):gmatch("([^\n%z]*)([\n%z])") do
            if part ~= "" then line[#line + 1] = class and '<span class="' .. class .. '">' .. esc(part) .. "</span>" or esc(part) end
            if eol == "\n" then out[#out + 1], line = table.concat(line), {} end
        end
    end
    local dash, hash = lang == "lua", lang == "python" or lang == "bash"
    local slash = words and not dash and not hash
    local i, n = 1, words and #text or 0
    local function upto(e) -- where a piece ends; one without an end goes to the end of the text
        return e or #text
    end
    while i <= n do
        local c, two = text:sub(i, i), text:sub(i, i + 1)
        local e, class
        if dash and (text:match("^%-%-%[=*%[", i) or text:match("^%[=*%[", i)) then
            local eq = text:match("^%-?%-?%[(=*)%[", i)
            e, class = upto(select(2, text:find("]" .. eq .. "]", i, true))), two == "--" and "c" or "s"
        elseif dash and two == "--" or slash and two == "//" or hash and c == "#" and (i == 1 or text:find("^%s", i - 1)) then
            e, class = (text:find("\n", i, true) or #text + 1) - 1, "c"
        elseif slash and two == "/*" then
            e, class = upto(select(2, text:find("*/", i + 2, true))), "c"
        elseif (lang == "python" or lang == "kotlin") and text:sub(i, i + 2) == '"""' then
            e, class = upto(select(2, text:find('"""', i + 3, true))), "s"
        elseif c == '"' or c == "'" and lang ~= "rust" or c == "`" and lang == "javascript" then
            local j = i + 1
            while j <= n do
                local d = text:sub(j, j)
                if d == "\\" then j = j + 1 elseif d == c or d == "\n" and c ~= "`" then break end
                j = j + 1
            end
            if text:sub(j, j) == "\n" then j = j - 1 end
            e, class = math.min(j, n), "s"
        elseif c:find("[%a_]") then
            e = select(2, text:find("^[%w_]+", i))
            class = words[text:sub(i, e)] and "k" or nil
        elseif c:find("%d") then
            e, class = select(2, text:find("^[%w.]+", i)), "n"
        else
            e = select(2, text:find("^[^%w_\"'`#/%-%[]+", i)) or i
        end
        put(class, text:sub(i, e))
        i = e + 1
    end
    if n == 0 then put(nil, text) end
    if #line > 0 or #out == 0 then out[#out + 1] = table.concat(line) end
    return out
end

---------------------------------------------------------------- lines to blocks

local function indent(l) return #l:match("^ *") end
local function rule(l)
    l = l:gsub("%s", "")
    return #l >= 3 and l:find("^[-*_]") ~= nil and l == l:sub(1, 1):rep(#l)
end
local function bullet(l)
    local space, mark, gap, rest = l:match("^( *)([-*+])( +)(.*)$")
    if not mark then space, mark, gap, rest = l:match("^( *)(%d+[.)])( +)(.*)$") end
    if mark and not rule(l) then return #space, mark, #space + #mark + #gap, rest end
end
local function fence(l) return l:match("^ *(```+)%s*(.-)%s*$") end
local function cells(l)
    local out = {}
    l = l:gsub("^%s*|", ""):gsub("|%s*$", ""):gsub("\\|", "\3")
    for c in (l .. "|"):gmatch("([^|]*)|") do out[#out + 1] = (c:gsub("\3", "|"):match("^%s*(.-)%s*$")) end
    return out
end
local function isTable(lines, i) return lines[i]:find("|", 1, true) and lines[i + 1] and lines[i + 1]:find("%-") and lines[i + 1]:find("|", 1, true) and lines[i + 1]:find("^[%s|:%-]+$") ~= nil end

--- What stands in lines from..to, as html. special(kind, …) takes headings, code and animations at the outermost level.
local function render(lines, special)
    local out, i = {}, 1
    local function starts(l, k) return l:find("^%s*$") or l:find("^#+ ") or fence(l) or bullet(l) or l:find("^ *>") or rule(l) or isTable(lines, k) end
    while i <= #lines do
        local l = lines[i]
        local ticks, info = fence(l)
        local level, title = l:match("^(#+) +(.-)%s*#*$")
        if l:find("^%s*$") then i = i + 1
        elseif ticks then
            local body, drop = {}, indent(l)
            i = i + 1
            while lines[i] and not (lines[i]:match("^ *(```+)%s*$") or ""):find("^" .. ticks) do
                body[#body + 1] = lines[i]:gsub("^" .. (" ?"):rep(drop), "")
                i = i + 1
            end
            i = i + 1
            local text = table.concat(body, "\n")
            if not (special and special("code", text, info)) then
                out[#out + 1] = "<pre>" .. table.concat(Markdown.code(text, info:match("^%S*")), "\n") .. "</pre>"
            end
        elseif level and #level <= 6 then
            local html = Markdown.inline(title)
            local h = ("<h%d%s>%s</h%d>"):format(#level, dir(html), html, #level)
            if special then special("heading", title, #level) end
            out[#out + 1] = h
            i = i + 1
        elseif rule(l) then
            out[#out + 1] = "<hr/>"
            i = i + 1
        elseif l:find("^ *>") then
            local inner = {}
            while lines[i] and lines[i]:find("^ *>") do inner[#inner + 1] = lines[i]:gsub("^ *> ?", "") i = i + 1 end
            out[#out + 1] = "<blockquote>" .. render(inner) .. "</blockquote>"
        elseif isTable(lines, i) then
            local rows, turned = { "<table>" }, Markdown.rtl(Markdown.inline(l))
            local function row(tag, text)
                local r = {}
                for k, c in ipairs(cells(text)) do local html = Markdown.inline(c) r[k] = ("<%s%s>%s</%s>"):format(tag, dir(html), html, tag) end
                for k = 1, turned and math.floor(#r / 2) or 0 do r[k], r[#r + 1 - k] = r[#r + 1 - k], r[k] end
                rows[#rows + 1] = "<tr>" .. table.concat(r) .. "</tr>"
            end
            row("th", l)
            i = i + 2
            while lines[i] and lines[i]:find("|", 1, true) do row("td", lines[i]) i = i + 1 end
            out[#out + 1] = table.concat(rows) .. "</table>"
        elseif bullet(l) then
            local first, mark = bullet(l)
            local tag = mark:find("%d") and "ol" or "ul"
            local items, number = {}, tonumber(mark:match("%d+"))
            while lines[i] do
                local at, m, deep, rest = bullet(lines[i])
                if at ~= first or (m:find("%d") and "ol" or "ul") ~= tag then break end
                local inner = { rest }
                i = i + 1
                while lines[i] do
                    local empty = lines[i]:find("^%s*$")
                    local after = empty and lines[i + 1] or lines[i]
                    if not after or indent(after) < (empty and deep or first + 1) and (empty or starts(after, i)) then break end
                    inner[#inner + 1] = lines[i]:gsub("^" .. (" ?"):rep(deep), "")
                    i = i + 1
                end
                local box = inner[1]:match("^%[([ xX~])%] ")
                if box then inner[1] = (box == " " and "☐ " or box == "~" and "◐ " or "☑ ") .. inner[1]:sub(5) end
                local html = render(inner):gsub("^<p([^>]*)>(.-)</p>", "<span%1>%2</span>", 1)
                items[#items + 1] = html
                if lines[i] and lines[i]:find("^%s*$") and lines[i + 1] and bullet(lines[i + 1]) == first then i = i + 1 end
            end
            if Markdown.rtl(table.concat(items)) then -- MuPDF puts its own marks at the left
                for k, html in ipairs(items) do items[k] = '<div dir="rtl" class="r">' .. (number and number + k - 1 .. ". " or "• ") .. html .. "</div>" end
                out[#out + 1] = table.concat(items)
            else
                out[#out + 1] = "<" .. tag .. (number and number ~= 1 and ' start="' .. number .. '"' or "") .. "><li>" .. table.concat(items, "</li><li>") .. "</li></" .. tag .. ">"
            end
        else
            local text = { l }
            i = i + 1
            while lines[i] and not starts(lines[i], i) do text[#text + 1] = lines[i] i = i + 1 end
            local html = Markdown.inline(table.concat(text, "\n"):gsub("^%s+", "")):gsub("  +\n", "<br/>")
            out[#out + 1] = "<p" .. dir(html) .. ">" .. html .. "</p>"
        end
        if special then special("after", out) end
    end
    return table.concat(out, "\n")
end

local PIECE = 2500 -- bytes of html after which the next paragraph begins a new block: only blocks on the screen are drawn

function Markdown.blocks(text)
    local lines, blocks, now = {}, {}, nil
    for l in (text:gsub("^\239\187\191", ""):gsub("\r\n?", "\n"):gsub("\t", "    ") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
    if lines[1] == "---" then -- a header of key: value lines
        for i = 2, #lines do if lines[i] == "---" then for _j = 1, i do table.remove(lines, 1) end break end end
    end
    render(lines, function(kind, a, b)
        if kind == "code" then
            now = nil
            local what, rest = b:match("^(%S*)%s*(.*)$")
            if what == "animation" then
                local options = {}
                for k, v in rest:gmatch("(%w+)=(%S+)") do options[k] = v end
                blocks[#blocks + 1] = { animation = a, options = options }
            else
                blocks[#blocks + 1] = { code = Markdown.code(a, what), lang = what }
            end
            return true
        elseif kind == "heading" then
            now = { html = "", anchor = Markdown.slug(a), title = a, level = b }
            blocks[#blocks + 1] = now
        elseif kind == "after" and #a > 0 then
            if not now or #now.html > PIECE then
                now = { html = "" }
                blocks[#blocks + 1] = now
            end
            now.html = now.html .. table.concat(a, "\n") .. "\n"
            for i = #a, 1, -1 do a[i] = nil end
        end
    end)
    return blocks
end

function Markdown.css(colour)
    return (([[
@page { margin: 0; }
html, body { margin: 0; padding: 0; color: @text; line-height: 1.45; }
h1, h2, h3, h4, h5, h6 { font-weight: bold; line-height: 1.25; margin: 0.7em 0 0.3em 0; text-align: left; }
h1 { font-size: 1.7em; } h2 { font-size: 1.35em; } h3 { font-size: 1.15em; } h4, h5, h6 { font-size: 1em; }
p { margin: 0.45em 0; text-align: left; } ul, ol { margin: 0.4em 0; padding-left: 1.4em; } li { margin: 0.15em 0; }
[dir=rtl] { text-align: right; direction: rtl; } .r { margin: 0.2em 0.6em 0.2em 0; }
a[href], a:link { color: @accent; text-decoration: none; }
code { font-family: monospace; font-size: 0.9em; background-color: @ground; }
pre { font-family: monospace; font-size: 0.8em; line-height: 1.35; margin: 0; padding: 0.3em 0.6em; background-color: @ground; white-space: pre-wrap; text-align: left; }
blockquote { margin: 0.5em 0; padding-left: 0.8em; border-left: 3px solid @accent; color: @text2; }
hr { border-top: 1px solid @stroke; margin: 0.8em 0; }
table { border-collapse: collapse; margin: 0.5em 0; } td, th { border: 1px solid @stroke; padding: 0.25em 0.5em; text-align: left; vertical-align: top; }
.k { color: @keyword; font-weight: bold; } .s { color: @string; } .c { color: @comment; font-style: italic; } .n { color: @number; }
]]):gsub("@(%l+%d?)", function(name) return name == "page" and "@page" or colour(name) end))
end

return Markdown
