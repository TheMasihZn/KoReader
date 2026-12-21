-- level.q: container round trip, CSV, names with prompts, level index (in-memory fs)
local QF = dofile("frontend/apps/kos/qfile.lua")
local F = dofile("frontend/apps/kos/qfractal.lua")
-- CSV
local rows = QF.parseCsv('a,b,c\n1,"x, y","say ""hi""\nline2"\n')
assert(#rows == 2 and rows[2][2] == "x, y" and rows[2][3] == 'say "hi"\nline2')
assert(QF.csvLine({ "a,b", 'q"', 3, nil }) == '"a,b","q""",3')
-- container round trip, "@" escaping, all section types
local doc = { label = "Q2", header = { phi = 2, sealed = "no", clock = "2026-12-21 14:10" }, sections = {
    { type = "prompt", body = "read me\n@not a section" },
    { type = "csv", name = "index", body = "address,path\nQ2.a.md,Q/Q/a.md" },
    { type = "tsv", name = "span", body = "2\topen\tx\ty" },
    { type = "latex", body = "\\phi_2" },
    { type = "md", body = "# Title\n\n- item" },
} }
local text = QF.write(doc)
assert(text:match("^#!q 1 Q2 clock=2026%-12%-21_14:10 phi=2 sealed=no\n"), text)
local back = assert(QF.parse(text))
assert(back.label == "Q2" and back.header.phi == "2" and #back.sections == 5)
assert(QF.section(back, "prompt").body == "read me\n@not a section")
assert(QF.section(back, "csv", "index").body == "address,path\nQ2.a.md,Q/Q/a.md")
assert(QF.section(back, "tsv").body == "2\topen\tx\ty" and QF.section(back, "md").body == "# Title\n\n- item")
assert(QF.write(back) == text:gsub("clock=2026%-12%-21_14:10", "clock=2026-12-21_14:10"))
assert(QF.parse("hello") == nil)
-- names
local i = QF.nameInfo("!summarize this level.fa.md")
assert(i.deferred == "task" and i.prompt == "summarize this level" and i.lang == "fa" and i.ext == "md")
assert(QF.nameInfo("=summarize this level.fa.md").deferred == "answer")
assert(QF.nameInfo("notes.it.md").lang == "it" and QF.nameInfo("notes.md").lang == nil)
assert(QF.nameInfo("report.xx.md").lang == nil)
assert(QF.answerName("!x.md") == "=x.md")
-- level index
local files, dirs = {}, {}
local fs = {}
function fs.kind(p) return dirs[p] and "directory" or (files[p] and "file") or nil end
function fs.mkdir(p) dirs[p] = true end
function fs.read(p) return files[p] end
function fs.write(p, s) files[p] = s end
function fs.append(p, s) files[p] = (files[p] or "") .. s end
function fs.size(p) return files[p] and #files[p] end
function fs.list(d)
    local out, seen = {}, {}
    for _, t in ipairs({ files, dirs }) do
        for p in pairs(t) do
            local name = p:sub(#d + 2):match("^([^/]+)")
            if p:sub(1, #d + 1) == d .. "/" and name and not seen[name] then seen[name] = true; out[#out + 1] = name end
        end
    end
    table.sort(out); return out
end
local root = "/k/Q"; dirs[root] = true
files[root .. "/plan.md"] = "p"
F.descend(fs, root, "2026-12-21", "one")
files[root .. "/Q/!summarize in Persian.fa.md"] = "summarize level 1"
files[root .. "/Q/!done task.md"] = "x"
files[root .. "/Q/=done task.md"] = "answer"
dirs[root .. "/Q/Notes"] = true; files[root .. "/Q/Notes/a, b.md"] = "comma"
local res = QF.refresh(fs, root, F.levels(fs, root), "2026-12-21T14:10Z")
assert(res[0].entries >= 2 and res[1].pending == 1, "one pending task in φ1")
local l1 = QF.parse(files[root .. "/Q/level.q"])
assert(l1.label == "Q1" and l1.header.sealed == "no" and l1.header.pending == "1")
local recs = QF.records(QF.section(l1, "csv", "index").body)
local by = {}
for _, r in ipairs(recs) do by[r.path] = r end
assert(by["Q/!summarize in Persian.fa.md"].deferred == "pending" and by["Q/!summarize in Persian.fa.md"].lang == "fa")
assert(by["Q/!done task.md"].deferred == "done" and by["Q/=done task.md"].deferred == "answer")
assert(by["Q/Notes/a, b.md"].address == "Q1.Notes.a, b.md" and by["Q/Notes"].kind == "dir")
assert(by["Q/level.q"] == nil and by["Q/span.tsv"])
local l0 = QF.parse(files[root .. "/level.q"])
assert(l0.header.sealed == "yes" and QF.section(l0, "prompt").body:find("sealed, append%-only"))
for _, r in ipairs(QF.records(QF.section(l0, "csv", "index").body)) do assert(r.path:sub(1, 2) ~= "Q/", "deeper levels not listed in φ0") end
assert(F.canChange(fs, root, "level.q", "write"), "generated level.q may be rewritten on a sealed level")
print("q file ok")
