-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Services: every background service of kos is a switch.

Rule (Masih, 2026-12-15): anything that is a service (listening microphone, the LLM, local servers,
error capture, wireless debugging, ...) can be switched off from Quick settings. Each service has one
setting key, `kos_service_<id>`, and the code that runs the service asks `Services.enabled(id)` first.

Pure module: no UI. Quick settings gets one bool tile per service from `Services.tiles()`.
Another plugin adds its own service with `Services.register{ id = ..., title = ..., help = ... }`.

    local Services = require("apps/kos/services")
    if not Services.enabled("mic") then return end
]]

local Services = {}

--- Built-in services. `default` is the state before the user ever touched the switch.
Services.LIST = {
    { id = "mic", title = "Microphone", icon = "kos.qs.plugin", default = true,
      on_label = "Can listen", off_label = "Muted",
      help = "Lets kos listen (voice pills, live transcription backdrop, voice commands). Off: nothing opens the microphone." },
    { id = "llm", title = "LLM", icon = "kos.qs.plugin", default = true,
      event = "KosServiceLlmChanged", on_label = "Answers", off_label = "Paused",
      help = "Lets the LLM plugins (ALM, Colab AI) send questions. Off: nothing is sent to any model, and the model on this phone stops." },
    { id = "colab_server", title = "Micro-app server", icon = "kos.qs.plugin", default = true,
      event = "KosServiceColabServerChanged",
      help = "The 127.0.0.1 micro-app server of Colab AI. Off: the server stops and its 0.25 s polling stops with it." },
    { id = "telegram", title = "Telegram", icon = "kos.qs.plugin", default = false,
      event = "KosServiceTelegramChanged", on_label = "Listening", off_label = "Off",
      help = "Your Telegram bots: messages from your own Telegram account work UniOS. Off: the phone doesn't ask Telegram for anything." },
    { id = "error_capture", title = "Error inbox", icon = "kos.qs.plugin", default = true,
      on_label = "Catching", off_label = "Off",
      help = "Errors raised while you tap or while an app handles an event are caught, written to Q/errors/inbox.jsonl and shown instead of crashing UniOS." },
    { id = "wireless_debug", title = "Wireless debugging", icon = "kos.qs.plugin", default = false,
      event = "KosWirelessDebugChanged", needs = "android",
      help = "Android's wireless debugging. Needs WRITE_SECURE_SETTINGS, granted once with adb (see the Error inbox help)." },
}

local registered = {}

function Services.key(id) return "kos_service_" .. id end

local function find(id)
    for _, s in ipairs(Services.LIST) do if s.id == id then return s end end
    for _, s in ipairs(registered) do if s.id == id then return s end end
end

--- Adds a service (a plugin's own). Same fields as Services.LIST.
function Services.register(desc)
    if type(desc) ~= "table" or not desc.id or find(desc.id) then return false end
    if desc.default == nil then desc.default = true end
    registered[#registered + 1] = desc
    return true
end

--- On or off. `read` is optional (for tests); default reads G_reader_settings.
function Services.enabled(id, read)
    local s = find(id)
    local v
    if read then
        v = read(Services.key(id))
    elseif G_reader_settings then
        v = G_reader_settings:readSetting(Services.key(id))
    end
    if v == nil then return s == nil or s.default ~= false end
    return v == true
end

--- One Quick settings tile per service.
function Services.tiles()
    local out = {}
    local function add(s)
        out[#out + 1] = {
            id = "service:" .. s.id,
            title = s.title,
            icon = s.icon or "kos.qs.plugin",
            kind = "bool",
            key = Services.key(s.id),
            default = s.default ~= false,
            event = s.event,
            needs = s.needs,
            on_label = s.on_label,
            off_label = s.off_label,
            help = s.help,
        }
    end
    for _, s in ipairs(Services.LIST) do add(s) end
    for _, s in ipairs(registered) do add(s) end
    return out
end

return Services
