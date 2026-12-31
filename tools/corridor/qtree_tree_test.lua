-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for QTree.pathTree / treeRows / treeDirs (Q lists shown as a folder tree).
Run by tools/corridor/test.lua:  dofile("tools/corridor/qtree_tree_test.lua")(check)
]]
return function(check)
    local QTree = dofile("plugins/q.koplugin/qtree.lua")
    local entries = {
        { path = "books/sci/b.pdf" }, { path = "books/sci/a.pdf" }, { path = "books/novel.epub" },
        { path = "notes.txt" }, { path = "code/proj/src/main/App.kt" }, { path = "Alpha/x.md" },
    }
    local tree = QTree.pathTree(entries)
    check(tree.count == 6, "root counts every file")
    local names = {}
    for i, d in ipairs(tree.dirs) do names[i] = d.name end
    check(table.concat(names, ",") == "Alpha,books,code/proj/src/main", "folders sorted, single-folder chain joined: " .. table.concat(names, ","))
    check(tree.files[1].name == "notes.txt", "root file stays at the root")

    -- closed: only the top level shows, folders before files
    local rows = QTree.treeRows(tree, {})
    check(#rows == 4 and rows[1].kind == "dir" and rows[4].kind == "file", "closed tree: 3 folders then 1 file")
    check(rows[2].name == "books" and rows[2].count == 3 and not rows[2].open, "books folder counts 3 files, closed")

    -- open books: its subfolder first, then its file, one level deeper
    rows = QTree.treeRows(tree, { books = true })
    check(rows[3].kind == "dir" and rows[3].name == "sci" and rows[3].depth == 1, "open books: sci folder inside")
    check(rows[4].kind == "file" and rows[4].name == "novel.epub" and rows[4].path == "books/novel.epub", "then books' own file, full path kept")
    rows = QTree.treeRows(tree, { books = true, ["books/sci"] = true })
    check(rows[4].name == "a.pdf" and rows[4].depth == 2 and rows[5].name == "b.pdf", "open sci: files sorted, depth 2")

    -- open all
    local all = QTree.treeDirs(tree)
    local exp = {}
    for _, d in ipairs(all) do exp[d] = true end
    check(#QTree.treeRows(tree, exp) == 6 + #all, "open all: every folder and file shows")
    check(exp["code/proj/src/main"], "joined folder keeps its real path")

    -- group folders are never joined with what they hold
    local g = QTree.pathTree({ { path = "Partial/only/one/file.txt" } }, { keep_top = true })
    check(g.dirs[1].name == "Partial" and g.dirs[1].dirs[1].name == "only/one", "keep_top: group stays its own folder")
    check(#QTree.treeRows(QTree.pathTree({}), {}) == 0, "empty list: no rows")
end
