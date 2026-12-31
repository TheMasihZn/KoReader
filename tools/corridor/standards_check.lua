-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Checks file and folder names against Masih's naming standards (doc/standards/).
-- Run on anything in Q:  texlua tools/corridor/standards_check.lua <path> [<path> …]
-- Prints one line per problem and exits 1 if there were any. Works with LuaJIT too.
--
--   noUnderscore      "_" is a reserved placeholder, never a word separator
--   noZeroPadding     records numbered 1, 2, 3 … never 0003 (the initial state 0000 is allowed)
--   camelCaseSuffix   suffixes are camelCase words: .toListen, never .to_listen or .ToListen
--   fullWordSuffix    suffixes are whole words (.picture, .formula), not abbreviations (.png, .txt) — warning only

local ok, lfs = pcall(require, "lfs")
if not ok then ok, lfs = pcall(require, "libs/libkoreader-lfs") end

local Check = {}

Check.ABBREVIATIONS = { png = "picture", jpg = "picture", jpeg = "picture", txt = "text", doc = "document",
    cfg = "configuration", img = "image", vid = "video", pic = "picture", tmp = "temporary", msg = "message" }

--- Problems with one name (no path). Returns a list of { rule, text, warning }.
function Check.name(name)
    local out = {}
    local shown = name
    local bare = name:gsub("^%.+", "")                    -- leading dots: shadow files, not part of the name
    if bare:find("_", 1, true) then
        out[#out + 1] = { rule = "noUnderscore", text = shown .. ": '_' is the placeholder, use camelCase" }
    end
    for digits in bare:gmatch("%d+") do
        if #digits > 1 and digits:sub(1, 1) == "0" and not digits:match("^0+$") then
            out[#out + 1] = { rule = "noZeroPadding", text = shown .. ": '" .. digits .. "' is zero-padded, write " .. tonumber(digits) }
        end
    end
    local parts = {}
    for p in bare:gmatch("[^%.]+") do parts[#parts + 1] = p end
    for i = 2, #parts do
        local suffix = parts[i]
        if not suffix:match("^%d+$") then
            if suffix:match("^%u") and not suffix:match("^%u+$") then
                out[#out + 1] = { rule = "camelCaseSuffix", text = shown .. ": suffix '." .. suffix .. "' should start lowercase" }
            end
            local word = Check.ABBREVIATIONS[suffix:lower()]
            if word then
                out[#out + 1] = { rule = "fullWordSuffix", warning = true,
                    text = shown .. ": '." .. suffix .. "' is an abbreviation (full word: ." .. word .. ")" }
            end
        end
    end
    return out
end

--- Walks a path (file or folder) and checks every name under it.
function Check.walk(path, out)
    out = out or {}
    local name = path:match("([^/]+)/*$") or path
    for _, p in ipairs(Check.name(name)) do p.path = path; out[#out + 1] = p end
    if lfs and lfs.attributes(path, "mode") == "directory" then
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then Check.walk(path .. "/" .. entry, out) end
        end
    end
    return out
end

if arg and arg[0] and arg[0]:match("standards_check%.lua$") then
    if #arg == 0 then print("usage: standards_check.lua <path> [<path> …]"); os.exit(2) end
    local problems, errors = {}, 0
    for _, p in ipairs(arg) do Check.walk(p, problems) end
    for _, p in ipairs(problems) do
        print((p.warning and "warning " or "problem ") .. p.rule .. "  " .. p.text)
        if not p.warning then errors = errors + 1 end
    end
    print(string.format("%d problems, %d warnings", errors, #problems - errors))
    os.exit(errors == 0 and 0 or 1)
end

return Check
