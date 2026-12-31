-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Exports all custom UniOS Lua applications, math/LaTeX/Q-Script dictionaries,
formulas, and architecture docs into a clean, reproducible JSONL fine-tuning corpus
for training/fine-tuning a local Gemma model (e.g. via Google Colab LoRA -> .gguf
stored in Q/ai/models/).

Usage (from D:\koreader-kos):
    lua tools/corridor/export_training_corpus.lua D:\Q\ai\training\koreader-lua-corpus.jsonl
]]

local out_path = arg[1] or "koreader-lua-corpus.jsonl"

local function jsonEscape(s)
    local map = {
        ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b',
        ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
    }
    return '"' .. tostring(s or ""):gsub('[%z\1-\31"\\]', function(c)
        return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function listFiles(cmd)
    local p = io.popen(cmd)
    if not p then return {} end
    local files = {}
    for line in p:lines() do
        line = line:gsub("\r$", "")
        if line ~= "" then files[#files + 1] = line end
    end
    p:close()
    table.sort(files)
    return files
end

local function isIncluded(path)
    if path:match("%.sdr") or path:match("%.png$") or path:match("%.ttf$") or path:match("%.otf$") then
        return false
    end
    if path:match("^frontend/apps/kos/.*%.lua$") then return true end
    if path:match("^plugins/[^/]+%.koplugin/.*%.lua$") then return true end
    if path:match("^plugins/formulas%.koplugin/.*%.formulas$") then return true end
    if path:match("^frontend/ui/data/keyboardlayouts/thumb_keyboard%.lua$") then return true end
    if path:match("^frontend/ui/data/keyboardlayouts/qk_keyboard%.lua$") then return true end
    if path:match("^frontend/ui/dock%.lua$") then return true end
    if path:match("^doc/corridor/.*%.md$") then return true end
    return false
end

local function classify(path)
    if path:match("latex") or path:match("thumbkbd") or path:match("magiccharset") or path:match("formulas") then
        return "dictionary_and_notation"
    elseif path:match("^doc/corridor/") then
        return "architecture_doc"
    elseif path:match("^plugins/") then
        return "koreader_plugin"
    end
    return "kos_core_module"
end

-- Collect tracked + untracked source files in this checkout
local all = listFiles("git ls-files")
local seen = {}
local targets = {}
for _, p in ipairs(all) do
    if isIncluded(p) and not seen[p] then
        seen[p] = true
        targets[#targets + 1] = p
    end
end
table.sort(targets)

local out, err = io.open(out_path, "wb")
assert(out, "Could not open output " .. tostring(out_path) .. ": " .. tostring(err))

local count = 0
local total_bytes = 0
for _, path in ipairs(targets) do
    local content = readFile(path)
    if content and #content > 0 and #content <= 65536 then
        local category = classify(path)
        local instruction = string.format(
            "Provide the UniOS %s implementation for `%s` following the lean Lua architecture, zero-overlap UI, and lossless Q storage rules.",
            category, path
        )
        local line = string.format(
            '{"instruction":%s,"input":%s,"output":%s,"metadata":{"path":%s,"category":%s,"bytes":%d}}\n',
            jsonEscape(instruction),
            jsonEscape(path),
            jsonEscape(content),
            jsonEscape(path),
            jsonEscape(category),
            #content
        )
        out:write(line)
        count = count + 1
        total_bytes = total_bytes + #content
    end
end
out:close()

print(string.format("export_training_corpus: wrote %d records (%d source bytes) to %s", count, total_bytes, out_path))
