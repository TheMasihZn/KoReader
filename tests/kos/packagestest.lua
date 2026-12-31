-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What our own file types look like from the inside (apps/kos/packages.lua), without a screen.
package.path = "frontend/?.lua;" .. package.path
local P = require("apps/kos/packages")
local function show(parts)
    if not parts then return "none" end
    local out = {}
    for _, p in ipairs(parts) do out[#out + 1] = p.path .. "=" .. p.text:gsub("\n", "~") end
    return table.concat(out, " | ")
end
local n = 0
local function is(got, want) n = n + 1; assert(got == want, "\n got " .. tostring(got) .. "\nwant " .. tostring(want)) end

is(show(P.parts("---record\ntype: record\na: 1\n---\nhello\n", "record")), "header.yaml=type: record~a: 1~ | body.txt=hello~")
is(show(P.parts("---record\ntype: record\n---", "record")), "header.yaml=type: record~")
is(show(P.parts("---record\r\na: 1\r\n---\r\nx", "record")), "header.yaml=a: 1\r~ | body.txt=x")
is(show(P.parts("---record\nopen", "record")), "none")
is(show(P.parts("---record\ntype: music\n---\nney: G4\n", "music", "yaml")), "header.yaml=type: music~ | body.yaml=ney: G4~")
is(show(P.parts("---record\ntype: formulas\n---\n# A\nx = 1\n", "record")), "header.yaml=type: formulas~ | body/01 A.formulas=# A~x = 1~")
is(show(P.parts("#!q 1 Q2\n@prompt\nread\n@csv index\na,b\n@@x\n", "qnote")), "00 start.txt=#!q 1 Q2~ | 01 prompt.md=read~ | 02 index.csv=a,b~@x~")
is(show(P.parts("=== a.description ===\nwhat\n\n=== a.input ===\n1\n", "function")), "a.description=what~~ | a.input=1~")
is(show(P.parts("% note\n# A/B\nx = 1\n# C\ny = 2", "formulas")), "00 start.formulas=% note~ | 01 A-B.formulas=# A/B~x = 1~ | 02 C.formulas=# C~y = 2~")
is(show(P.parts('{"type":"action"}\n{"n":1,"do":"go"}\n', "action")), '01 action.json={"type":"action"}~ | 02 go.json={"n":1,"do":"go"}~')
is(show(P.parts("# T\n## One\n```\n## no\n```\n## Two\n", "snapshot")), "00 start.md=# T~ | 01 One.md=## One~```~## no~```~ | 02 Two.md=## Two~")
is(show(P.parts("snapshot: 1\nstated:\n  - a\nopen:\n- b\n", "snapshot")), "01 snapshot.yaml=snapshot: 1~ | 02 stated.yaml=stated:~  - a~ | 03 open.yaml=open:~- b~")
is(show(P.parts("just text\n", "prompt")), "none")
is(show(P.parts("a\0b", "record")), "none")
is(show(P.parts('---record\ntype: masterRecord\n---\n{"path":"/a/b.music","did":"create"}\n{"path":"/a/c \\"x\\".md"}\n{"path":"/a/b.music","did":"write"}\n', "record")),
    'header.yaml=type: masterRecord~ | body/a/b.music.json={"path":"/a/b.music","did":"create"}~{"path":"/a/b.music","did":"write"}~ | body/a/c "x".md.json={"path":"/a/c \\"x\\".md"}~')
-- nothing is lost: the parts one after the other are the text
for _, c in ipairs{ { "snapshot", "x\n# A\na\r\n\n# B\nb" }, { "formulas", "%a\n# A\n1\n# B\n2\n" }, { "action", '{"do":"a"}\n{"do":"b"}\n' } } do
    local all = ""
    for _, p in ipairs(P.parts(c[2], c[1])) do all = all .. p.text end
    is((all:gsub("\n$", "")), (c[2]:gsub("\n$", "")))
end

is(P.safe("a/b.txt"), "a/b.txt")
is(P.safe("/etc//x"), "etc/x")
is(P.safe("a/../../x"), nil)
is(P.safe("..\\x"), nil)
is(P.safe("./"), nil)
is(P.safe("a:b?.txt"), "a_b_.txt")
local seen = {}
is(P.safe("d/A.txt", seen), "d/A.txt")
is(P.safe("d/a.txt", seen), "d/a (2).txt")
is(P.safe("d/a.TXT", seen), "d/a (3).TXT")
print("packages: " .. n .. " ok")
