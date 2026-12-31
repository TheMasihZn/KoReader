-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Finds what an IDE built: Android apps, jars, KOReader plugins, scripts and reports, in a few folders.

Pure Lua (lfs passed in), tested on a desktop:

    Outputs.scan(roots, lfs [, max_depth])  --> list of { path, name, kind, size, mtime, root }, newest first
    Outputs.kind(path, mode)                --> "apk" | "jar" | "koplugin" | "zip" | "lua" | "report" | nil

Skipped: hidden folders, intermediates (build/intermediates, build/tmp, .gradle, node_modules), and
anything below a found .koplugin folder (its own files are not separate outputs).
]]

local Outputs = {}

local SKIP_DIRS = {
    [".git"] = true, [".gradle"] = true, [".idea"] = true, ["node_modules"] = true,
    ["intermediates"] = true, ["tmp"] = true, ["generated"] = true, ["kotlin"] = true,
    ["kotlin-classes"] = true, ["javac"] = true, ["classes"] = true, [".cxx"] = true,
}

local REPORT = { txt = true, md = true, html = true, log = true, json = true, csv = true }

function Outputs.kind(path, mode)
    local name = path:match("([^/]+)$") or path
    if mode == "directory" then
        if name:match("%.koplugin$") then return "koplugin" end
        return nil
    end
    local ext = (name:match("%.([^.]+)$") or ""):lower()
    if ext == "apk" then return "apk" end
    if ext == "jar" then return "jar" end
    if ext == "zip" then return name:lower():match("koplugin") and "koplugin" or "zip" end
    if ext == "lua" then return "lua" end
    if REPORT[ext] then return "report" end
    return nil
end

local ORDER = { apk = 1, koplugin = 2, jar = 3, lua = 4, zip = 5, report = 6 }

function Outputs.scan(roots, lfs, max_depth)
    max_depth = max_depth or 6
    local found, seen = {}, {}
    local function walk(dir, depth, root)
        if depth > max_depth then return end
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, state do
            if name:sub(1, 1) ~= "." then -- also skips "." and ".."
                local path = dir .. "/" .. name
                local attr = lfs.attributes(path)
                local mode = attr and attr.mode
                local kind = attr and Outputs.kind(path, mode)
                if kind and not seen[path] then
                    seen[path] = true
                    found[#found + 1] = { path = path, name = name, kind = kind, root = root,
                        size = attr.size or 0, mtime = attr.modification or 0 }
                elseif mode == "directory" and not SKIP_DIRS[name] then
                    walk(path, depth + 1, root)
                end
            end
        end
    end
    for _, root in ipairs(roots) do
        if lfs.attributes(root, "mode") == "directory" then walk(root, 1, root) end
    end
    table.sort(found, function(a, b)
        if a.mtime ~= b.mtime then return a.mtime > b.mtime end
        return a.path < b.path
    end)
    return found
end

--- Groups a scan by kind, in a fixed order, for menus.
function Outputs.byKind(list)
    local groups, index = {}, {}
    for _, item in ipairs(list) do
        local g = index[item.kind]
        if not g then
            g = { kind = item.kind, items = {} }
            index[item.kind] = g
            groups[#groups + 1] = g
        end
        g.items[#g.items + 1] = item
    end
    table.sort(groups, function(a, b) return (ORDER[a.kind] or 9) < (ORDER[b.kind] or 9) end)
    return groups
end

return Outputs
