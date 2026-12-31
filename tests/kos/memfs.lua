-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- In-memory file system for the Q tests: kind, list, read, write, append, mkdir, rmdir, rename, size.
return function()
    local files, dirs = {}, {}
    local fs = { files = files, dirs = dirs }
    function fs.kind(p) return dirs[p] and "directory" or (files[p] and "file") or nil end
    function fs.mkdir(p)
        local acc = ""
        for seg in p:gmatch("[^/]+") do acc = acc .. "/" .. seg; if not files[acc] then dirs[acc] = true end end
        return true
    end
    function fs.rmdir(p) dirs[p] = nil; return true end
    function fs.read(p) return files[p] end
    function fs.write(p, s) fs.mkdir(p:match("^(.*)/[^/]*$")); files[p] = s; return true end
    function fs.append(p, s) fs.mkdir(p:match("^(.*)/[^/]*$")); files[p] = (files[p] or "") .. s; return true end
    function fs.size(p) return files[p] and #files[p] end
    function fs.list(d)
        local out, seen = {}, {}
        for _, t in ipairs({ files, dirs }) do
            for p in pairs(t) do
                if p:sub(1, #d + 1) == d .. "/" then
                    local name = p:sub(#d + 2):match("^([^/]+)")
                    if name and not seen[name] then seen[name] = true; out[#out + 1] = name end
                end
            end
        end
        table.sort(out); return out
    end
    function fs.rename(a, b)
        if not fs.kind(a) then return nil, "missing " .. a end
        if fs.kind(b) then return nil, "exists " .. b end
        local moves = {}
        for _, t in ipairs({ files, dirs }) do
            for p in pairs(t) do
                if p == a or p:sub(1, #a + 1) == a .. "/" then moves[#moves + 1] = { t, p } end
            end
        end
        for _, m in ipairs(moves) do
            local t, p = m[1], m[2]
            local v = t[p]; t[p] = nil; t[b .. p:sub(#a + 1)] = v
        end
        fs.mkdir(b:match("^(.*)/[^/]*$"))
        return true
    end
    return fs
end
