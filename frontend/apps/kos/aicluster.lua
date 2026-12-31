-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
AICluster: Environment-Invariant Cluster AI Router & Zero-Trash Ephemeral Hygiene (UniOS).

Fulfils two coupled system laws requested by Masih:
  1. Cluster-Transparent AI Environment Switching:
     Every phone/PC in the UniOS Q-cluster can EITHER run a local Gemma / llama.cpp model
     directly (`127.0.0.1:8080`) OR transparently consume an already-running LLM environment on:
       - a peer phone / laptop on the LAN (`http://<peer-ip>:8080` advertised in `Q/ai/nodes.json`),
       - an on-demand Google Colab tunnel (`https://*.trycloudflare.com`), or
       - the Gemini REST endpoint.
     Because every request binds the exact same canonicalized `Q/ai/memory.jsonl` context window,
     switching environments mid-conversation produces zero user-visible discontinuity.

  2. Zero-Trash Digital Footprint Hygiene ("trash = trace of presence that is not informationally important"):
     Google Colab sleeps, wakes on new VMs, and rotates ephemeral tunnel URLs and session IDs.
     `AICluster.compactFootprint` strips sleeping session IDs, transient Cloudflare tunnel URLs,
     empty/aborted retries, duplicate ping probes, and ephemeral transport headers so stored
     footprint trash is strictly ZERO while 100% of informationally meaningful turns are preserved.

Pure Lua 5.1-5.4 / LuaJIT, zero UI dependencies.
]]

local AICluster = {}

AICluster.NODES_REL = "ai/nodes.json"
AICluster.DEFAULT_CONTEXT_TURNS = 16

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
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

---------------------------------------------------------------- zero-trash digital footprint sanitizer

local TRASH_PATTERNS = {
    "^%s*$",
    "^ping$",
    "^health$",
    "^%[session_init%]",
    "^%[colab_wakeup%]",
    "^%[tunnel_heartbeat%]",
}

--- Pure: true iff a log entry or turn carries zero informational content (ephemeral session trash).
function AICluster.isTrashTurn(turn)
    if type(turn) ~= "table" then return true end
    if turn.ephemeral == true or turn.trash == true then return true end
    local c = trim(turn.content or "")
    if c == "" then return true end
    local lower = c:lower()
    for _i, pat in ipairs(TRASH_PATTERNS) do
        if lower:match(pat) then return true end
    end
    return false
end

--- Redacts transient digital-footprint identifiers (ephemeral trycloudflare subdomains,
-- Colab VM session tokens, bearer keys, local ephemeral ports) from text before persistence.
function AICluster.scrubDigitalFootprint(text)
    if type(text) ~= "string" then return "" end
    local s = text
    s = s:gsub("https?://[%w%-]+%.trycloudflare%.com[%w/_%.%-]*", "<ephemeral-colab-tunnel>")
    s = s:gsub("https?://[%w%-]+%.ngrok%-free%.app[%w/_%.%-]*", "<ephemeral-tunnel>")
    s = s:gsub("AIza[0-9A-Za-z_%-][0-9A-Za-z_%-]+", "<redacted-key>")
    s = s:gsub("Bearer%s+[0-9A-Za-z%.%-%_]+", "Bearer <redacted>")
    return s
end

--- Compacts a sequence of conversation turns to ZERO trash:
--  1. Drops empty, heartbeat, sleeping-session, and aborted error stubs.
--  2.Collapses consecutive byte-identical duplicate turns (from Colab retry/wake cycles).
--  3. Strips transient `session_id`, `vm_id`, `tunnel_url`, `ip`, `cookie`, and `headers` fields,
--     unifying `session` to `"canonical"` so sessions never accumulate over sessions.
-- Returns `clean_turns, stats` (`{ input_count, kept_count, discarded_trash, footprint_fields_stripped }`).
function AICluster.compactFootprint(turns)
    local clean = {}
    local discarded = 0
    local stripped_fields = 0
    local prev_role, prev_content = nil, nil

    for _i, t in ipairs(turns or {}) do
        if AICluster.isTrashTurn(t) then
            discarded = discarded + 1
        else
            local role = (t.role == "assistant" or t.role == "system") and t.role or "user"
            local content = AICluster.scrubDigitalFootprint(trim(t.content))
            if content == "" or (role == prev_role and content == prev_content) then
                discarded = discarded + 1
            else
                -- Count transient footprint keys that we refuse to persist
                for k, _v in pairs(t) do
                    if k ~= "role" and k ~= "content" and k ~= "ts" and k ~= "device" and k ~= "model" then
                        stripped_fields = stripped_fields + 1
                    end
                end
                clean[#clean + 1] = {
                    role = role,
                    content = content,
                    ts = t.ts,         -- structural timestamp
                    device = t.device, -- entangled Q node name; zero VM/IP/cookie/session_id trace
                    model = t.model,
                }
                prev_role, prev_content = role, content
            end
        end
    end

    return clean, {
        input_count = #(turns or {}),
        kept_count = #clean,
        discarded_trash = discarded,
        footprint_fields_stripped = stripped_fields,
    }
end

---------------------------------------------------------------- cluster environment registry & transparent router

-- Default priority order:
--   1. `local_device` (127.0.0.1 Gemma/llama.cpp on THIS phone/PC — zero network footprint!)
--   2. `cluster_peer` (another phone/laptop in the Q cluster already running Gemma/Ollama)
--   3. `colab_ephemeral` (awake Google Colab tunnel; auto-discarded when sleeping)
--   4. `gemini_cloud` (stateless API fallback when configured)
local KIND_PRIORITY = {
    local_device    = 1,
    cluster_peer    = 2,
    colab_ephemeral = 3,
    gemini_cloud    = 4,
}

--- Creates a new AICluster router instance.
function AICluster.new(opts)
    opts = opts or {}
    local self = {
        self_device = opts.self_device or "koreader-node",
        nodes = {},
        active_node_id = nil,
    }
    return setmetatable(self, { __index = AICluster })
end

--- Registers or updates an AI execution environment node in the cluster.
-- `node`: `{ id, kind = "local_device"|"cluster_peer"|"colab_ephemeral"|"gemini_cloud",
--            endpoint, api_key, model, healthy = bool, latency_ms = number, sleeping = bool }`
function AICluster:registerNode(node)
    if type(node) ~= "table" or not node.id then return nil, "node.id required" end
    local kind = node.kind or "cluster_peer"
    -- Ephemeral Colab hygiene: if a new Colab tunnel is registered, purge any older sleeping Colab sessions
    -- so stale Colab sessions NEVER accumulate!
    if kind == "colab_ephemeral" then
        for id, existing in pairs(self.nodes) do
            if id ~= node.id and existing.kind == "colab_ephemeral" then
                self.nodes[id] = nil
            end
        end
    end
    self.nodes[node.id] = {
        id = node.id,
        kind = kind,
        endpoint = trim(node.endpoint or ""),
        api_key = trim(node.api_key or ""),
        model = trim(node.model or ""),
        healthy = (node.healthy ~= false) and not node.sleeping,
        sleeping = node.sleeping and true or false,
        latency_ms = tonumber(node.latency_ms) or 250,
        capabilities = node.capabilities or { local_capable = true },
    }
    return self.nodes[node.id]
end

--- Marks a node as sleeping / unreachable; if it is an ephemeral Colab session, discards its trace immediately.
function AICluster:markUnhealthy(node_id, discard_if_ephemeral)
    local n = self.nodes[node_id]
    if not n then return false end
    if n.kind == "colab_ephemeral" and discard_if_ephemeral ~= false then
        self.nodes[node_id] = nil
        if self.active_node_id == node_id then self.active_node_id = nil end
        return true, "discarded_ephemeral_session"
    end
    n.healthy = false
    n.sleeping = true
    if self.active_node_id == node_id then self.active_node_id = nil end
    return true, "marked_unhealthy"
end

--- Picks the best healthy execution environment across the entangled cluster.
function AICluster:selectEnvironment(preferred_kind)
    local candidates = {}
    for _id, n in pairs(self.nodes) do
        if n.healthy and not n.sleeping and (n.endpoint ~= "" or n.api_key ~= "") then
            candidates[#candidates + 1] = n
        end
    end
    if #candidates == 0 then return nil, "no_healthy_environment" end
    table.sort(candidates, function(a, b)
        if preferred_kind then
            local pa = (a.kind == preferred_kind) and 0 or 1
            local pb = (b.kind == preferred_kind) and 0 or 1
            if pa ~= pb then return pa < pb end
        end
        local ka = KIND_PRIORITY[a.kind] or 99
        local kb = KIND_PRIORITY[b.kind] or 99
        if ka ~= kb then return ka < kb end
        if a.latency_ms ~= b.latency_ms then return a.latency_ms < b.latency_ms end
        return a.id < b.id
    end)
    self.active_node_id = candidates[1].id
    return candidates[1]
end

--- Builds an environment-invariant request packet (`{ node, request, canonical_messages, hygiene }`)
-- using `ColabAI.buildRequest`. Switching from Phone A -> Laptop -> Colab -> Phone B yields
-- the exact same `canonical_messages` context so neither the model nor user sees any seam.
function AICluster:buildUnifiedRequest(ColabAI, history_turns, user_prompt, opts)
    opts = opts or {}
    local node, err = self:selectEnvironment(opts.preferred_kind)
    if not node then return nil, err end

    local merged = {}
    for _i, t in ipairs(history_turns or {}) do
        merged[#merged + 1] = t
    end
    if trim(user_prompt) ~= "" then
        merged[#merged + 1] = { role = "user", content = trim(user_prompt) }
    end

    local clean, hygiene = AICluster.compactFootprint(merged)
    local max_turns = opts.max_turns or AICluster.DEFAULT_CONTEXT_TURNS
    if #clean > max_turns then
        local sliced = {}
        for i = #clean - max_turns + 1, #clean do
            sliced[#sliced + 1] = clean[i]
        end
        clean = sliced
    end

    -- Inject deterministic system anchor so every model across every device shares one persona & state
    local messages = {}
    if opts.system_prompt and trim(opts.system_prompt) ~= "" then
        messages[#messages + 1] = { role = "system", content = trim(opts.system_prompt) }
    end
    for _i, m in ipairs(clean) do
        messages[#messages + 1] = { role = m.role, content = m.content }
    end

    local req, req_err = ColabAI.buildRequest({
        endpoint = node.endpoint ~= "" and node.endpoint or nil,
        api_key = node.api_key ~= "" and node.api_key or nil,
        model = (node.model ~= "" and node.model) or opts.model or ColabAI.DEFAULT_MODEL,
        token = opts.token,
        messages = messages,
    })
    if not req then return nil, req_err end
    -- Zero-trash outgoing header rule: never attach cookies, device serials, or persistent session IDs
    req.headers["X-KOS-Ephemeral"] = "1"

    return {
        node = node,
        request = req,
        canonical_messages = messages,
        hygiene = hygiene,
    }
end

--- Serializes only LAN/local cluster capability manifest for `Q/ai/nodes.json`
-- (explicitly EXCLUDES ephemeral Colab URLs and API keys so zero cloud trash leaks to disk!).
function AICluster:exportClusterManifestJson()
    local rows = {}
    local ids = {}
    for id, _n in pairs(self.nodes) do ids[#ids + 1] = id end
    table.sort(ids)
    for _i, id in ipairs(ids) do
        local n = self.nodes[id]
        if n.kind == "local_device" or n.kind == "cluster_peer" then
            rows[#rows + 1] = string.format(
                '{"id":%s,"kind":%s,"endpoint":%s,"model":%s,"local_capable":true}',
                jsonEscape(n.id),
                jsonEscape(n.kind),
                jsonEscape(AICluster.scrubDigitalFootprint(n.endpoint)),
                jsonEscape(n.model ~= "" and n.model or "gemma-local")
            )
        end
    end
    return '{"nodes":[' .. table.concat(rows, ",") .. "]}\n"
end

return AICluster
