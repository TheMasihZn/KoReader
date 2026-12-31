-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Biological Core Information Factorizer CLI for D:\Q (`q_infocore.lua`).
-- Scans informational text/markdown/json/q documents in D:\Q (excluding binary snapshots/zips),
-- runs InfoCore multi-pass biological convergence until delta == 0, writes:
--   D:\Q\.q\core-dna.embedded   (partial inverse of integral of information)
--   D:\Q\.q\core-dna.partial    (partial of information)
-- and proves 100% byte-exact reconstruction: Raw == InfoCore.reconstruct(Embedded, Partial).

package.path = "frontend/?.lua;D:/koreader-kos/frontend/?.lua;" .. package.path
local InfoCore = require("apps/kos/infocore")

local q_root = arg[1] or "D:/Q"

local function readBinary(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local d = f:read("*a")
    f:close()
    return d
end

local function writeBinary(path, data)
    local f, err = io.open(path, "wb")
    if not f then error("cannot write " .. tostring(path) .. ": " .. tostring(err)) end
    f:write(data)
    f:close()
end

-- List top-level informational documents in D:\Q deterministically
local is_win = package.config:sub(1, 1) == "\\"
local files = {}
if is_win then
    local win_root = q_root:gsub("/", "\\")
    local p = io.popen('cmd /c dir /b /a-d "' .. win_root .. '" 2>nul')
    if p then
        for line in p:lines() do
            local name = line:gsub("\r$", "")
            local lower = name:lower()
            if lower:match("%.md$") or lower:match("%.q$") or lower:match("%.txt$") or lower:match("%.json$") then
                files[#files + 1] = name
            end
        end
        p:close()
    end
else
    local p = io.popen('ls -1 "' .. q_root .. '" 2>/dev/null')
    if p then
        for line in p:lines() do
            local lower = line:lower()
            if lower:match("%.md$") or lower:match("%.q$") or lower:match("%.txt$") or lower:match("%.json$") then
                files[#files + 1] = line
            end
        end
        p:close()
    end
end
table.sort(files)

local segments = {}
for _i, name in ipairs(files) do
    local body = readBinary(q_root .. "/" .. name)
    if body and #body > 0 then
        segments[#segments + 1] = string.format("=== FILE: %s (%d bytes) ===\n%s\n", name, #body, body)
    end
end

local corpus = table.concat(segments, "\n")
assert(#corpus > 0, "D:/Q corpus must not be empty")

local embedded, partial = InfoCore.converge(corpus, { max_passes = 1024, min_pair_count = 5 })
local emb_bytes = InfoCore.encodeEmbedded(embedded)
local part_bytes = InfoCore.encodePartial(partial)

-- Verify lossless algebraic identity from serialized on-disk strings: Raw == Embedded (x) Partial
local restored, err = InfoCore.reconstruct(emb_bytes, part_bytes)
assert(restored ~= nil, "InfoCore reconstruction failed: " .. tostring(err))
assert(restored == corpus, "InfoCore byte-exact mismatch!")

-- Ensure D:\Q\.q exists and persist core-dna.{embedded,partial}
if is_win then
    os.execute('cmd /c if not exist "' .. q_root:gsub("/", "\\") .. '\\.q" mkdir "' .. q_root:gsub("/", "\\") .. '\\.q"')
else
    os.execute('mkdir -p "' .. q_root .. '/.q"')
end

local emb_path = q_root .. "/.q/core-dna.embedded"
local part_path = q_root .. "/.q/core-dna.partial"
writeBinary(emb_path, emb_bytes)
writeBinary(part_path, part_bytes)

print(string.format(
    "InfoCore converged on %d D:\\Q files (%d raw bytes, FNV1a=%s): unique_words=%d, unique_tokens=%d, motifs=%d, passes=%d, converged=%s, stream_symbols=%d (from %d), byte_exact=PASS",
    #files,
    embedded.raw_bytes,
    embedded.raw_fnv1a,
    embedded.unique_words,
    embedded.unique_tokens,
    #embedded.merges,
    embedded.passes,
    tostring(embedded.converged),
    #partial.stream,
    embedded.total_initial_tokens
))
