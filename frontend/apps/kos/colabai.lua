-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
ColabAI: pure-Lua core for on-demand Google Colab AI chats directly from the main
Overview search bar, plus a lightweight embedded local HTTP micro-app router
(127.0.0.1) and append-only JSONL execution/chat log (reproducible from zero).

Zero external UI dependencies: unit-tested under stock Lua 5.1-5.4 and LuaJIT
(tools/corridor/kos_ui_test.lua).
]]

local ColabAI = {}

ColabAI.COLAB_URL = "https://colab.research.google.com/"
ColabAI.DEFAULT_MODEL = "gemini-2.5-flash"
ColabAI.DEFAULT_LOCAL_GEMMA_URL = "http://127.0.0.1:8080/v1/chat/completions"
ColabAI.DEFAULT_MICROAPP_PORT = 8790
ColabAI.SHARED_MEMORY_REL = "ai/memory.jsonl"
ColabAI.MODELS_DIR_REL = "ai/models"
ColabAI.TRAINING_CORPUS_REL = "ai/training/koreader-lua-corpus.jsonl"

---------------------------------------------------------------- pure URL & JSON helpers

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

--- Normalizes a user-entered Colab endpoint URL (strips trailing slashes, validates scheme).
function ColabAI.normalizeEndpoint(url)
    url = trim(url)
    if url == "" then return nil end
    if not url:match("^https?://") then
        url = "https://" .. url
    end
    url = url:gsub("/+$", "")
    if not url:match("^https?://[%w%.%-_:%[%]%%]+") then
        return nil, "invalid URL"
    end
    return url
end

--- Detects backend mode from endpoint URL and optional Gemini API key.
-- Returns: "colab_openai" | "colab_chat" | "gemini_api" | "colab_web"
function ColabAI.detectMode(endpoint, api_key)
    local ep = ColabAI.normalizeEndpoint(endpoint)
    if ep then
        if ep:match("/v1/chat/completions$") or ep:match("/chat/completions$") then
            return "colab_openai", ep
        end
        return "colab_chat", ep
    end
    if trim(api_key) ~= "" then
        return "gemini_api", "https://generativelanguage.googleapis.com/v1beta"
    end
    return "colab_web", ColabAI.COLAB_URL
end

--- Builds the HTTP request spec { url, method, headers, body } for a multi-turn conversation.
-- messages: array of { role = "user"|"assistant"|"system", content = "..." }
function ColabAI.buildRequest(opts)
    opts = opts or {}
    local mode, base = ColabAI.detectMode(opts.endpoint, opts.api_key)
    local model = trim(opts.model)
    if model == "" then model = ColabAI.DEFAULT_MODEL end
    local messages = opts.messages or {}
    local token = trim(opts.token)

    if mode == "colab_web" then
        return nil, "no_endpoint"
    end

    if mode == "gemini_api" then
        local key = trim(opts.api_key)
        local contents = {}
        for _i, m in ipairs(messages) do
            local role = (m.role == "assistant") and "model" or "user"
            contents[#contents + 1] = string.format(
                '{"role":%s,"parts":[{"text":%s}]}',
                jsonEscape(role), jsonEscape(m.content)
            )
        end
        local body = '{"contents":[' .. table.concat(contents, ",") .. ']}'
        return {
            mode = mode,
            url = string.format("%s/models/%s:generateContent?key=%s", base, model, key),
            method = "POST",
            headers = {
                ["Content-Type"] = "application/json",
                ["Content-Length"] = tostring(#body),
            },
            body = body,
        }
    end

    -- Colab tunnel endpoint: OpenAI-compatible or simple /chat JSON
    local msg_json = {}
    local last_user = ""
    for _i, m in ipairs(messages) do
        msg_json[#msg_json + 1] = string.format(
            '{"role":%s,"content":%s}',
            jsonEscape(m.role or "user"), jsonEscape(m.content or "")
        )
        if m.role == "user" then last_user = m.content or "" end
    end

    local url = base
    if mode == "colab_chat" and not url:match("/chat$") and not url:match("/api/chat$") then
        url = url .. "/chat"
    end
    local body = string.format(
        '{"model":%s,"prompt":%s,"messages":[%s],"stream":false}',
        jsonEscape(model), jsonEscape(last_user), table.concat(msg_json, ",")
    )
    local headers = {
        ["Content-Type"] = "application/json",
        ["Content-Length"] = tostring(#body),
    }
    if token ~= "" then
        headers["Authorization"] = "Bearer " .. token
    end
    return {
        mode = mode,
        url = url,
        method = "POST",
        headers = headers,
        body = body,
    }
end

--- Extracts assistant reply text from Colab / OpenAI / Ollama / Gemini JSON payloads.
-- Accepts either a decoded Lua table or a raw JSON string (parsed with JsonPretty).
function ColabAI.extractReply(decoded_or_raw)
    local data = decoded_or_raw
    if type(data) == "string" then
        local ok_jp, JsonPretty = pcall(require, "apps/kos/jsonpretty")
        if not ok_jp then
            local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
            if ok2 then JsonPretty = jp2 end
        end
        if not JsonPretty then return nil, "no JSON parser" end
        local node, err = JsonPretty.parse(data)
        if not node then return nil, err end
        -- Convert AST node to plain Lua value
        local function toLua(n)
            if n.kind == "string" or n.kind == "number" or n.kind == "boolean" then return n.value
            elseif n.kind == "null" then return nil
            elseif n.kind == "array" then
                local arr = {}
                for i, item in ipairs(n.items) do arr[i] = toLua(item) end
                return arr
            elseif n.kind == "object" then
                local obj = {}
                for _i, e in ipairs(n.entries) do obj[e.key] = toLua(e.value) end
                return obj
            end
        end
        data = toLua(node)
    end
    if type(data) ~= "table" then return nil, "empty response" end

    -- 1. Simple Colab /chat: { "reply": "..." } or { "response": "..." } or { "text": "..." }
    if type(data.reply) == "string" then return data.reply end
    if type(data.response) == "string" then return data.response end
    if type(data.text) == "string" then return data.text end

    -- 2. Ollama /api/chat: { "message": { "content": "..." } }
    if type(data.message) == "table" and type(data.message.content) == "string" then
        return data.message.content
    end

    -- 3. OpenAI /v1/chat/completions: { "choices": [ { "message": { "content": "..." } } ] }
    if type(data.choices) == "table" and type(data.choices[1]) == "table" then
        local c1 = data.choices[1]
        if type(c1.message) == "table" and type(c1.message.content) == "string" then
            return c1.message.content
        end
        if type(c1.text) == "string" then return c1.text end
    end

    -- 4. Gemini API: { "candidates": [ { "content": { "parts": [ { "text": "..." } ] } } ] }
    if type(data.candidates) == "table" and type(data.candidates[1]) == "table" then
        local content = data.candidates[1].content
        if type(content) == "table" and type(content.parts) == "table" then
            local parts = {}
            for _i, p in ipairs(content.parts) do
                if type(p.text) == "string" then parts[#parts + 1] = p.text end
            end
            if #parts > 0 then return table.concat(parts, "\n") end
        end
    end

    -- 5. API error message
    if type(data.error) == "table" and type(data.error.message) == "string" then
        return nil, data.error.message
    elseif type(data.error) == "string" then
        return nil, data.error
    end

    return nil, "unrecognized reply shape"
end

--- Formats one append-only JSONL log line for reproducible shared LLM memory ("RAM" / CoT).
-- Stored in Q/ai/memory.jsonl so every entangled device shares the unified LLM context.
-- Enforces AICluster zero-trash hygiene: returns nil for empty/heartbeat trash turns and
-- scrubs ephemeral Colab tunnel URLs / sleeping session IDs so digital footprint trash = 0.
function ColabAI.formatLogLine(entry)
    entry = entry or {}
    local ok_ac, AICluster = pcall(require, "apps/kos/aicluster")
    if not ok_ac then
        local ok2, ac2 = pcall(dofile, "frontend/apps/kos/aicluster.lua")
        if ok2 then AICluster = ac2 end
    end
    local content = tostring(entry.content or "")
    if AICluster then
        if AICluster.isTrashTurn({ role = entry.role, content = content, ephemeral = entry.ephemeral }) then
            return nil, "discarded_zero_info_trash"
        end
        content = AICluster.scrubDigitalFootprint(content)
    end
    return string.format(
        '{"ts":%s,"device":%s,"session":%s,"mode":%s,"model":%s,"role":%s,"content":%s}',
        jsonEscape(entry.ts or os.date("!%Y-%m-%dT%H:%M:%SZ")),
        jsonEscape(entry.device or "koreader"),
        jsonEscape("canonical"), -- zero session-over-session accumulation
        jsonEscape(entry.mode or "cluster"),
        jsonEscape(entry.model or ColabAI.DEFAULT_MODEL),
        jsonEscape(entry.role or "user"),
        jsonEscape(content)
    )
end

--- Parses recent turns from an append-only Q/ai/memory.jsonl string for cross-device LLM continuity.
function ColabAI.parseSharedMemory(jsonl_text, max_turns)
    max_turns = max_turns or 24
    if type(jsonl_text) ~= "string" or jsonl_text == "" then return {} end
    local ok_jp, JsonPretty = pcall(require, "apps/kos/jsonpretty")
    if not ok_jp then
        local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
        if ok2 then JsonPretty = jp2 end
    end
    if not JsonPretty then return {} end
    local turns = {}
    for line in (jsonl_text .. "\n"):gmatch("(.-)\n") do
        local t = trim(line)
        if t ~= "" then
            local node = JsonPretty.parse(t)
            if node and node.kind == "object" then
                local row = {}
                for _i, e in ipairs(node.entries) do
                    if e.value and (e.value.kind == "string" or e.value.kind == "number" or e.value.kind == "boolean") then
                        row[e.key] = e.value.value
                    end
                end
                if row.role and row.content then
                    turns[#turns + 1] = row
                end
            end
        end
    end
    local ok_ac, AICluster = pcall(require, "apps/kos/aicluster")
    if not ok_ac then
        local ok2, ac2 = pcall(dofile, "frontend/apps/kos/aicluster.lua")
        if ok2 then AICluster = ac2 end
    end
    if AICluster and AICluster.compactFootprint then
        turns = AICluster.compactFootprint(turns)
    end
    if #turns > max_turns then
        local sliced = {}
        for i = #turns - max_turns + 1, #turns do
            sliced[#sliced + 1] = turns[i]
        end
        return sliced
    end
    return turns
end

---------------------------------------------------------------- ready-to-run Colab notebook (.ipynb)

--- Generates a self-contained Google Colab notebook JSON that starts an on-demand
-- `/chat` server with `google.colab.ai` + Cloudflare Quick Tunnel (no API key needed).
function ColabAI.notebookJson()
    local cell_lines = {
        "# UniOS — On-Demand Google Colab AI Bridge\n",
        "# Click Runtime -> Run All, then paste the printed https://*.trycloudflare.com URL\n",
        "# into UniOS -> Colab AI -> Setup.\n",
        "!pip -q install fastapi uvicorn nest-asyncio\n",
        "!wget -q https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -O /usr/local/bin/cloudflared && chmod +x /usr/local/bin/cloudflared\n",
        "import re, subprocess, threading, time\n",
        "import nest_asyncio, uvicorn\n",
        "from fastapi import FastAPI, Request\n",
        "from google.colab import ai as colab_ai\n",
        "\n",
        "app = FastAPI()\n",
        "\n",
        "@app.get('/health')\n",
        "def health():\n",
        "    return {'ok': True, 'runtime': 'google-colab-ai'}\n",
        "\n",
        "@app.post('/chat')\n",
        "async def chat(req: Request):\n",
        "    body = await req.json()\n",
        "    msgs = body.get('messages') or []\n",
        "    prompt = body.get('prompt') or ''\n",
        "    if msgs:\n",
        "        convo = '\\n'.join(f\"{m.get('role','user')}: {m.get('content','')}\" for m in msgs[-12:])\n",
        "    else:\n",
        "        convo = prompt\n",
        "    reply = colab_ai.generate_text(convo)\n",
        "    return {'reply': str(reply)}\n",
        "\n",
        "@app.post('/run_job')\n",
        "async def run_job(req: Request):\n",
        "    body = await req.json()\n",
        "    job = body.get('job') or 'custom'\n",
        "    payload = body.get('payload') or ''\n",
        "    prompt = f'Execute reusable UniOS background job {job}. Input: {payload}'\n",
        "    reply = colab_ai.generate_text(prompt)\n",
        "    return {'ok': True, 'job': job, 'reply': str(reply)}\n",
        "\n",
        "nest_asyncio.apply()\n",
        "threading.Thread(target=lambda: uvicorn.run(app, host='127.0.0.1', port=8000, log_level='warning'), daemon=True).start()\n",
        "proc = subprocess.Popen(['cloudflared', 'tunnel', '--url', 'http://127.0.0.1:8000'], stderr=subprocess.PIPE, text=True)\n",
        "for line in proc.stderr:\n",
        "    m = re.search(r'https://[a-z0-9-]+\\.trycloudflare\\.com', line)\n",
        "    if m:\n",
        "        print('\\n=== PASTE THIS URL INTO KOREADER COLAB AI ===')\n",
        "        print(m.group(0))\n",
        "        break\n",
    }
    local quoted = {}
    for i, line in ipairs(cell_lines) do
        quoted[i] = "        " .. jsonEscape(line)
    end
    return table.concat({
        '{',
        '  "nbformat": 4,',
        '  "nbformat_minor": 0,',
        '  "metadata": {',
        '    "colab": { "name": "UniOS_Colab_AI.ipynb", "provenance": [] },',
        '    "kernelspec": { "name": "python3", "display_name": "Python 3" }',
        '  },',
        '  "cells": [',
        '    {',
        '      "cell_type": "code",',
        '      "execution_count": null,',
        '      "metadata": {},',
        '      "outputs": [],',
        '      "source": [',
        table.concat(quoted, ",\n"),
        '      ]',
        '    }',
        '  ]',
        '}',
    }, "\n") .. "\n"
end

---------------------------------------------------------------- embedded micro-app HTTP router (pure)

local MIME_TYPES = {
    html = "text/html; charset=utf-8",
    htm  = "text/html; charset=utf-8",
    js   = "application/javascript; charset=utf-8",
    css  = "text/css; charset=utf-8",
    json = "application/json; charset=utf-8",
    jsonl = "application/x-ndjson; charset=utf-8",
    svg  = "image/svg+xml",
    txt  = "text/plain; charset=utf-8",
    md   = "text/markdown; charset=utf-8",
}

function ColabAI.mimeFor(path)
    local ext = tostring(path or ""):match("%.([^/%.]+)$")
    return (ext and MIME_TYPES[ext:lower()]) or "application/octet-stream"
end

--- Safe relative path resolution under micro-apps root (blocks ../ traversal & hidden .sdr).
function ColabAI.safeMicroAppPath(url_path)
    local p = tostring(url_path or "/"):match("^([^?]+)") or "/"
    p = p:gsub("\\", "/")
    if p:find("..", 1, true) or p:find("\0", 1, true) then
        return nil, "path traversal refused"
    end
    p = p:gsub("^/+", "")
    if p == "" then return "" end
    if p:lower():match("%.sdr$") or p:lower():find(".sdr/", 1, true) then
        return nil, "hidden .sdr refused"
    end
    return p
end

--- Builds an HTTP/1.1 response string for the embedded 127.0.0.1 micro-app server.
function ColabAI.httpResponse(status, content_type, body)
    local reasons = { [200] = "OK", [400] = "Bad Request", [403] = "Forbidden", [404] = "Not Found", [405] = "Method Not Allowed", [500] = "Internal Server Error" }
    body = tostring(body or "")
    return string.format(
        "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n%s",
        status, reasons[status] or "OK", content_type or "text/plain; charset=utf-8", #body, body
    )
end

--- Pure micro-app HTTP request handler (pass `fs = { listApps(), readFile(rel), readLog() }`).
function ColabAI.handleMicroAppRequest(raw_http, fs)
    local head = tostring(raw_http or ""):match("^(.-)\r?\n") or ""
    local method, path = head:match("^(%u+)%s+(%S+)%s+HTTP/")
    if not method then
        return ColabAI.httpResponse(400, "application/json", '{"error":"bad request"}')
    end
    if method ~= "GET" and method ~= "HEAD" then
        return ColabAI.httpResponse(405, "application/json", '{"error":"method not allowed"}')
    end
    local rel, err = ColabAI.safeMicroAppPath(path)
    if not rel then
        return ColabAI.httpResponse(403, "application/json", '{"error":' .. jsonEscape(err) .. '}')
    end
    if rel == "api/health" then
        return ColabAI.httpResponse(200, "application/json", '{"ok":true,"host":"koreader-os-microapps"}')
    end
    if rel == "api/apps" then
        local apps = (fs and fs.listApps and fs.listApps()) or {}
        local items = {}
        for i, name in ipairs(apps) do items[i] = jsonEscape(name) end
        return ColabAI.httpResponse(200, "application/json", '{"apps":[' .. table.concat(items, ",") .. ']}')
    end
    if rel == "api/log" then
        local log_text = (fs and fs.readLog and fs.readLog()) or ""
        return ColabAI.httpResponse(200, "application/x-ndjson; charset=utf-8", log_text)
    end
    if rel == "" then
        local apps = (fs and fs.listApps and fs.listApps()) or {}
        local links = {}
        for _i, name in ipairs(apps) do
            links[#links + 1] = string.format('<li><a href="/%s/">%s</a></li>', name, name)
        end
        local html = "<!doctype html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>"
            .. "<title>UniOS Micro-Apps</title><style>body{background:#12151a;color:#dce1e8;font-family:system-ui,sans-serif;padding:24px;}"
            .. "a{color:#8ab4f8;text-decoration:none}li{margin:10px 0}</style></head><body>"
            .. "<h2>UniOS Micro-Apps</h2><p>Folder: <code>Q/microapps/</code></p><ul>"
            .. (#links > 0 and table.concat(links, "") or "<li>No micro-apps yet — drop any HTML/JS folder into <code>Q/microapps/</code>.</li>")
            .. "</ul><p><a href='/api/apps'>/api/apps</a> · <a href='/api/log'>/api/log</a> · <a href='https://colab.research.google.com/'>Google Colab</a></p></body></html>"
        return ColabAI.httpResponse(200, "text/html; charset=utf-8", html)
    end
    -- Static micro-app file lookup (auto-append index.html for directory paths)
    local target = rel
    if target:sub(-1) == "/" then target = target .. "index.html" end
    local content = fs and fs.readFile and fs.readFile(target)
    if not content and not target:find("%.[^/]+$") then
        target = target .. "/index.html"
        content = fs and fs.readFile and fs.readFile(target)
    end
    if content then
        return ColabAI.httpResponse(200, ColabAI.mimeFor(target), content)
    end
    return ColabAI.httpResponse(404, "application/json", '{"error":"not found"}')
end

return ColabAI
