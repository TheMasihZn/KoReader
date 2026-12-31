-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Chat to app: paste any chat (ChatGPT, Gemini, Claude, …) that led to a program,
say what you want from it, and the OS's own LLM rebuilds that program to UniOS's
standards. The result is installed with Paste to install (apps/kos/pasteinstall):
into the menu, and into Q so every connected device gets it.

What goes to the LLM, in this order:
  1. UniOS's standards: how an app and a web micro-app are built, and the
     `unios-file:` marker every file must carry (so the reply installs itself);
  2. what this OS already has: the function packages in Q/functions (each a
     .zip of same-name files: .description, .functionality, code) and the
     apps already in Q/microapps (read first, so nothing is rebuilt that exists);
  3. the pasted chat, as reference;
  4. what you want from it.

This module only builds the messages and reads Q; sending is done by the LLM
app that is configured (Colab AI / Gemma / any OpenAI-compatible server).
]]

local ChatToApp = {}

ChatToApp.MAX_CONTEXT_CHARS = 12000   -- what this OS already has, kept small enough for one shot
ChatToApp.MAX_CHAT_CHARS = 60000

ChatToApp.STANDARDS = [[
You build apps for UniOS, an operating system built on KOReader that runs on Android phones, a Kindle and a laptop.

Reply ONLY with files, each in its own fenced code block, and the FIRST LINE of every block must be a comment that names the file:
  <!-- unios-file: <app>/<file> -->   for HTML
  -- unios-file: <app>/<file>         for Lua
  // unios-file: <app>/<file>         for JavaScript, /* unios-file: <app>/<file> */ for CSS
Paths are relative, letters, digits, . _ - and / only, never "..".

Two kinds of app:
  A. Web micro-app (preferred when the chat's program is a web page or a tool): folder <name>/ with a self-contained index.html
     (CSS and JS inline). It is stored in Q/microapps/<name>/, shared to every device and served at http://127.0.0.1:8790/<name>/.
     It must work offline: no external network calls, no CDN unless unavoidable.
  B. KOReader app: folder <name>.koplugin/ with _meta.lua and main.lua.
     _meta.lua returns { fullname = ..., description = ..., app = { icon = "appbar.tools" } }.
     main.lua: local Plugin = require("ui/widget/container/widgetcontainer"):extend{ name = "<name>" }
     with function Plugin:launchApp() that opens require("apps/kos/appwindow"):open{ title = ..., build = function(window, width, height) ... end }.
     Sizes are dp (Screen:scaleBySize), text is sp; lay out for exactly width x height; build is called again on resize.

Rules: name things so the name says what they do (camelCase). Keep every feature of the program in the chat unless asked otherwise.
Reuse a function this OS already has instead of rewriting it. Say nothing outside the code blocks except one short line at the end.
]]

local function trimTo(text, limit)
    text = tostring(text or "")
    if #text <= limit then return text end
    return text:sub(1, limit) .. "\n[… cut at " .. limit .. " characters]"
end

--- A function package is a .zip (so ordinary phones open it as a zip) holding files
-- with the same name: <name>.description, <name>.functionality, its code, …
-- Returns the first line of its .description, read without extracting.
local function zipDescription(path)
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok then return "" end
    local arc = Archiver.Reader:new()
    if not arc:open(path) then return "" end
    local text = ""
    for entry in arc:iterate() do
        if entry.mode == "file" and entry.path:match("%.description$") then
            text = (arc:extractToMemory(entry.path) or ""):match("([^\n]+)") or ""
            break
        end
    end
    arc:close()
    return text:sub(1, 160)
end

local function firstLine(path)
    local f = io.open(path, "rb")
    if not f then return "" end
    local head = f:read(400) or ""
    f:close()
    head = head:gsub("^%s*%-%-%[%[%-*", ""):gsub("^%s*[#/%-%*!<]+%s*", "")
    return (head:match("([^\n]+)") or ""):sub(1, 160)
end

--- What this OS already has, read from Q: registered functions and existing micro-apps.
function ChatToApp.osContext(qRoot, lfs)
    local lines = {}
    local functions = qRoot .. "/functions"
    if lfs.attributes(functions, "mode") == "directory" then
        local names = {}
        for entry in lfs.dir(functions) do
            if entry ~= "." and entry ~= ".." then names[#names + 1] = entry end
        end
        table.sort(names)
        if #names > 0 then lines[#lines + 1] = "Functions registered in Q/functions:" end
        for _, name in ipairs(names) do
            local path = functions .. "/" .. name
            local about = ""
            if name:match("%.zip$") then
                local ok, text = pcall(zipDescription, path)   -- [GUESS] Archiver API, untested on device
                about = ok and text or ""
            else
                about = firstLine(path)
            end
            lines[#lines + 1] = "- " .. name .. (about ~= "" and (": " .. about) or "")
        end
    end
    local microapps = qRoot .. "/microapps"
    if lfs.attributes(microapps, "mode") == "directory" then
        local names = {}
        for entry in lfs.dir(microapps) do
            if entry ~= "." and entry ~= ".." and not entry:match("%.installing$") and not entry:match("%.old$") then
                names[#names + 1] = entry
            end
        end
        table.sort(names)
        if #names > 0 then lines[#lines + 1] = "Web micro-apps already in Q/microapps: " .. table.concat(names, ", ") end
    end
    if #lines == 0 then return "" end
    return trimTo(table.concat(lines, "\n"), ChatToApp.MAX_CONTEXT_CHARS)
end

--- The messages for the LLM (OpenAI-style roles).
function ChatToApp.buildMessages(chatText, request, context)
    local system = ChatToApp.STANDARDS
    if context and context ~= "" then
        system = system .. "\nWhat this OS already has (use it, don't rebuild it):\n" .. context .. "\n"
    end
    request = tostring(request or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if request == "" then request = "Rebuild the program this chat ended with." end
    local user = "Here is a chat that led to a program. Use it as the reference.\n\n<chat>\n"
        .. trimTo(chatText, ChatToApp.MAX_CHAT_CHARS) .. "\n</chat>\n\nWhat I want: " .. request
    return {
        { role = "system", content = system },
        { role = "user", content = user },
    }
end

--- One block of text with everything, for pasting into any chat (Claude, ChatGPT, Gemini)
-- when no LLM is set up on this device: its reply can then be pasted back to install.
function ChatToApp.asOnePrompt(messages)
    local parts = {}
    for _, m in ipairs(messages) do parts[#parts + 1] = m.content end
    return table.concat(parts, "\n\n")
end

return ChatToApp
