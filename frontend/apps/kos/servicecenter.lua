-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
ServiceCenter: adaptive ping-pong message cadence predictor + reusable one-tap
Service & Automation Hub (Google Colab background workers, Google Services/Actions,
local Gemma/LLM workflows, and one-liner scripts) for UniOS.

Pure Lua (Lua 5.1-5.4 / LuaJIT), zero UI dependencies — unit-tested directly
under desktop Lua (tools/corridor/kos_ui_test.lua).

Key concepts:
  1. PingPong cadence estimator:
     Records outgoing->incoming round-trip reply times for each conversation,
     computes arithmetic mean, EWMA, jitter, and total conversation span, and
     predicts the exact next check timestamp so the phone stays idle (0 Hz)
     until a reply is actually expected.
  2. Reusable Service Registry (Q/services/registry.json):
     Stores reusable one-tap Colab jobs, Google Services/Actions, local LLM
     prompts/scripts, and one-liners so nothing has to be rewritten twice.
  3. Append-only execution log (Q/services/runs.jsonl):
     Every service execution and cadence prediction is logged losslessly.
]]

local ServiceCenter = {}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function jsonEscape(s)
    s = tostring(s or "")
    local map = {
        ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b',
        ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
    }
    return '"' .. s:gsub('[%z\1-\31"\\]', function(c)
        return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

---------------------------------------------------------------- 1. Adaptive Ping-Pong Predictor

local PingPong = {
    DEFAULT_MIN_S = 15,       -- never poll faster than every 15 s
    DEFAULT_MAX_S = 3600,     -- cap sleep window at 1 hour
    DEFAULT_INIT_S = 90,      -- initial guess before any reply is observed
    DEFAULT_ALPHA = 0.35,     -- EWMA responsiveness (adapts quickly to live texting)
}
ServiceCenter.PingPong = PingPong

--- Creates a fresh conversation cadence tracker.
function PingPong.new(id, opts)
    opts = opts or {}
    return {
        id = tostring(id or "default"),
        alpha = clamp(opts.alpha or PingPong.DEFAULT_ALPHA, 0.05, 0.95),
        min_s = math.max(5, opts.min_s or PingPong.DEFAULT_MIN_S),
        max_s = math.max(60, opts.max_s or PingPong.DEFAULT_MAX_S),
        default_s = opts.default_s or PingPong.DEFAULT_INIT_S,
        samples = {},         -- array of reply latencies (seconds)
        ewma = nil,           -- exponentially weighted average latency (seconds)
        jitter = 0,           -- EWMA of |sample - ewma|
        mean = nil,           -- arithmetic mean latency (seconds)
        first_ts = nil,       -- timestamp when conversation started
        last_sent_ts = nil,   -- timestamp of our last outgoing message
        last_reply_ts = nil,  -- timestamp of their last incoming reply
        misses = 0,           -- consecutive checks with no reply yet
    }
end

--- Records an outgoing message sent at timestamp `ts` (epoch seconds).
function PingPong.recordSent(st, ts)
    ts = ts or os.time()
    if not st.first_ts then st.first_ts = ts end
    st.last_sent_ts = ts
    st.misses = 0
    return st
end

--- Records an incoming reply received at timestamp `ts` (epoch seconds).
-- Updates arithmetic mean, EWMA, jitter, and resets miss backoff.
-- Returns the measured reply latency in seconds (or nil if no prior outgoing message).
function PingPong.recordReply(st, ts)
    ts = ts or os.time()
    if not st.first_ts then st.first_ts = ts end
    st.last_reply_ts = ts
    st.misses = 0
    if not st.last_sent_ts or ts < st.last_sent_ts then
        return nil
    end
    local dt = ts - st.last_sent_ts
    st.samples[#st.samples + 1] = dt
    -- Keep last 64 samples bounded in memory
    if #st.samples > 64 then table.remove(st.samples, 1) end
    local sum = 0
    for _i, v in ipairs(st.samples) do sum = sum + v end
    st.mean = sum / #st.samples
    if not st.ewma then
        st.ewma = dt
        st.jitter = dt * 0.25
    else
        local diff = math.abs(dt - st.ewma)
        st.ewma = st.alpha * dt + (1 - st.alpha) * st.ewma
        st.jitter = st.alpha * diff + (1 - st.alpha) * st.jitter
    end
    return dt
end

--- Records a scheduled check that found NO new reply yet; widens next timeout smoothly.
function PingPong.recordMiss(st)
    st.misses = (st.misses or 0) + 1
    return st.misses
end

--- Predicts the optimal wait timeout (seconds) and next check timestamp.
-- Before a miss: wakes slightly early (0.85 * estimate) so replies feel snappy.
-- On consecutive misses: backs off by +jitter * misses (capped at max_s) to save radio/battery.
function PingPong.predictNextCheck(st, now_ts)
    now_ts = now_ts or os.time()
    local base = st.ewma or st.mean or st.default_s or PingPong.DEFAULT_INIT_S
    local jit = math.max(5, st.jitter or (base * 0.25))
    local misses = st.misses or 0

    local wait_s
    if misses == 0 then
        -- First check after sending: align to 85% of expected reply time from send timestamp
        local target_ts = (st.last_sent_ts or now_ts) + base * 0.85
        wait_s = target_ts - now_ts
        if wait_s < st.min_s then wait_s = clamp(base * 0.85, st.min_s, st.max_s) end
    else
        -- Adaptive backoff when reply is later than average
        wait_s = base * 0.5 + jit * (1.2 ^ math.min(misses, 8)) * misses
    end
    wait_s = math.floor(clamp(wait_s, st.min_s, st.max_s) + 0.5)

    local last_ev = math.max(st.last_sent_ts or 0, st.last_reply_ts or 0)
    local total_span = (st.first_ts and last_ev >= st.first_ts) and (last_ev - st.first_ts) or 0

    return {
        wait_s = wait_s,
        next_check_ts = now_ts + wait_s,
        expected_reply_s = math.floor(base + 0.5),
        mean_s = st.mean and math.floor(st.mean + 0.5) or nil,
        jitter_s = math.floor(jit + 0.5),
        sample_count = #st.samples,
        total_span_s = total_span,
        misses = misses,
    }
end

--- Formats seconds cleanly for human UI display ("45s", "3m 12s", "1h 05m").
function PingPong.formatDuration(sec)
    sec = math.max(0, math.floor((sec or 0) + 0.5))
    if sec < 60 then return string.format("%ds", sec) end
    if sec < 3600 then
        return string.format("%dm %02ds", math.floor(sec / 60), sec % 60)
    end
    return string.format("%dh %02dm", math.floor(sec / 3600), math.floor((sec % 3600) / 60))
end

---------------------------------------------------------------- 2. Reusable Service & Action Registry

ServiceCenter.KINDS = {
    colab_job     = "Colab Background Job",
    google_action = "Google Service / Action",
    local_llm     = "Local LLM / Gemma Workflow",
    pingpong      = "Adaptive Signal / Reply Check",
    oneliner      = "One-Liner Command",
}

--- Default reusable one-tap services shipped out of the box (editable & extendable in Q/services/registry.json).
function ServiceCenter.defaultServices()
    return {
        {
            id = "colab-pingpong",
            name = "Colab: Predict Reply Cadence",
            kind = "colab_job",
            target = "/run_job",
            payload = "summarize_cadence",
            description = "Runs background conversation cadence analysis on your connected Google Colab worker.",
            reusable = true,
        },
        {
            id = "colab-finetune-gemma",
            name = "Colab: Fine-Tune Local Gemma (LoRA)",
            kind = "colab_job",
            target = "/run_job",
            payload = "finetune_gemma_q_corpus",
            description = "Triggers background Gemma fine-tuning on Q/ai/training/koreader-lua-corpus.jsonl.",
            reusable = true,
        },
        {
            id = "google-colab-open",
            name = "Google Colab Notebook",
            kind = "google_action",
            target = "https://colab.research.google.com/",
            payload = "",
            description = "Opens Google Colab directly to wake or inspect background GPU notebooks.",
            reusable = true,
        },
        {
            id = "google-drive-q",
            name = "Google Drive (Q Folder)",
            kind = "google_action",
            target = "https://drive.google.com/drive/my-drive",
            payload = "",
            description = "Opens Google Drive to inspect synced Q files, snapshots, and update scripts.",
            reusable = true,
        },
        {
            id = "google-aistudio",
            name = "Google AI Studio",
            kind = "google_action",
            target = "https://aistudio.google.com/",
            payload = "",
            description = "Opens Google AI Studio for Gemini / Gemma API keys and prompt experiments.",
            reusable = true,
        },
        {
            id = "llm-codegen",
            name = "Local LLM: Generate Reusable Script",
            kind = "local_llm",
            target = "AskColabAI",
            payload = "Write a concise, reusable Lua or Python one-liner service for UniOS Service Center:",
            description = "Opens linked Local Gemma / Colab AI with a code-generation prompt.",
            reusable = true,
        },
        {
            id = "oneliner-q-sync",
            name = "One-Liner: Q Sync Async",
            kind = "oneliner",
            target = "/storage/emulated/0/Q/.q/bin/q-sync.sh",
            payload = "sync-async",
            description = "Uploads new Q files to Google Drive and downloads latest updates asynchronously.",
            reusable = true,
        },
        {
            id = "oneliner-apply-template",
            name = "One-Liner: Apply UniOS Template",
            kind = "oneliner",
            target = "/storage/emulated/0/Q/koreader-template/apply-template.sh",
            payload = "both",
            description = "Applies the Q/koreader-template settings & plugins losslessly on this phone.",
            reusable = true,
        },
    }
end

--- Validates and normalizes a new/edited service recipe.
function ServiceCenter.makeService(spec)
    if type(spec) ~= "table" then return nil, "service spec must be a table" end
    local name = tostring(spec.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, "service name is required" end
    local kind = tostring(spec.kind or "colab_job")
    if not ServiceCenter.KINDS[kind] then return nil, "unknown service kind: " .. kind end
    local id = tostring(spec.id or "")
    if id == "" then
        id = name:lower():gsub("[^a-z0-9]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
        if id == "" then id = "svc-" .. tostring(os.time()) end
    end
    return {
        id = id,
        name = name,
        kind = kind,
        target = tostring(spec.target or ""),
        payload = tostring(spec.payload or ""),
        description = tostring(spec.description or ""),
        reusable = true,
    }
end

--- Adds or replaces a service by `id` (deterministic, lossless update).
function ServiceCenter.upsert(list, spec)
    local svc, err = ServiceCenter.makeService(spec)
    if not svc then return nil, err end
    for i, cur in ipairs(list) do
        if cur.id == svc.id then
            list[i] = svc
            return svc, nil
        end
    end
    list[#list + 1] = svc
    return svc, nil
end

--- Serializes the service registry as deterministic pretty-printed JSON (2-space).
function ServiceCenter.encodeRegistry(list)
    local items = {}
    for _i, s in ipairs(list or {}) do
        items[#items + 1] = table.concat({
            "    {",
            '      "id": ' .. jsonEscape(s.id) .. ",",
            '      "name": ' .. jsonEscape(s.name) .. ",",
            '      "kind": ' .. jsonEscape(s.kind) .. ",",
            '      "target": ' .. jsonEscape(s.target) .. ",",
            '      "payload": ' .. jsonEscape(s.payload) .. ",",
            '      "description": ' .. jsonEscape(s.description) .. ",",
            '      "reusable": true',
            "    }",
        }, "\n")
    end
    return "{\n"
        .. '  "schema": "q-service-center/v1",\n'
        .. '  "services": [\n'
        .. table.concat(items, ",\n")
        .. "\n  ]\n}\n"
end

--- Parses a registry JSON string back into a list of services using JsonPretty.
function ServiceCenter.decodeRegistry(json_text)
    if type(json_text) ~= "string" or json_text == "" then return nil, "empty registry" end
    local ok_jp, JsonPretty = pcall(require, "apps/kos/jsonpretty")
    if not ok_jp then
        local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
        if ok2 then JsonPretty = jp2 end
    end
    if not JsonPretty then return nil, "JsonPretty unavailable" end
    local node, err = JsonPretty.parse(json_text)
    if not node or node.kind ~= "object" then return nil, err or "expected JSON object" end
    local svc_node
    for _i, e in ipairs(node.entries) do
        if e.key == "services" and e.value and e.value.kind == "array" then
            svc_node = e.value
            break
        end
    end
    if not svc_node then return nil, "missing services array" end
    local out = {}
    for _i, item in ipairs(svc_node.items) do
        if item.kind == "object" then
            local row = {}
            for _j, e in ipairs(item.entries) do
                if e.value and (e.value.kind == "string" or e.value.kind == "boolean" or e.value.kind == "number") then
                    row[e.key] = e.value.value
                end
            end
            local svc = ServiceCenter.makeService(row)
            if svc then out[#out + 1] = svc end
        end
    end
    return out
end

--- Formats one append-only JSONL execution record for Q/services/runs.jsonl.
function ServiceCenter.formatRunLog(entry)
    entry = entry or {}
    return string.format(
        '{"ts":%s,"service_id":%s,"kind":%s,"status":%s,"detail":%s}',
        jsonEscape(entry.ts or os.date("!%Y-%m-%dT%H:%M:%SZ")),
        jsonEscape(entry.service_id or "unknown"),
        jsonEscape(entry.kind or "colab_job"),
        jsonEscape(entry.status or "ok"),
        jsonEscape(entry.detail or "")
    )
end

return ServiceCenter
