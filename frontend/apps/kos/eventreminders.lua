-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Event-driven reminders ("entropic" or frame reminders): a reminder fires when something happens, not at a time.

    local list = {}
    EventReminders.add(list, { text = "Drink water", on = "resume" })               -- every time you come back
    EventReminders.add(list, { text = "Plug in", on = "notcharging", once = true })  -- only the first time
    EventReminders.add(list, { text = "Stretch", on = "pages", every = 20 })        -- every 20 page turns
    EventReminders.add(list, { text = "Note it", on = "app", arg = "kosFrames" })    -- when that app opens
    local due = EventReminders.feed(list, "resume")                                  -- reminders to show now

A reminder: { id, text, on, arg, every, once, count, fired, done }
  on     one of EventReminders.EVENTS (keys)
  arg    narrows the event (an app id for "app"; ignored otherwise)
  every  fire on every n-th occurrence (default 1)
  once   fire one time, then it is done (kept in the list, never deleted by itself)
  count  how many times the event was seen;  fired  how many times it fired

Pure Lua: no KOReader needed. The plugin (plugins/reminders.koplugin) feeds it KOReader's events.
]]

local EventReminders = {}

-- event key -> what it means (shown in the app)
EventReminders.EVENTS = {
    resume = "you come back (the device wakes)",
    suspend = "the device goes to sleep",
    charging = "the charger is plugged in",
    notcharging = "the charger is unplugged",
    online = "the network connects",
    offline = "the network disconnects",
    book = "a document opens",
    pages = "pages turn (counts each turn)",
    home = "Home opens",
    app = "a chosen app opens",
}

EventReminders.ORDER = { "resume", "suspend", "charging", "notcharging", "online", "offline", "book", "pages", "home", "app" }

local function nextId(list)
    local m = 0
    for _, r in ipairs(list) do if (r.id or 0) > m then m = r.id end end
    return m + 1
end

function EventReminders.add(list, t)
    if not t or not t.text or t.text == "" then return nil, "a reminder needs text" end
    if not EventReminders.EVENTS[t.on or ""] then return nil, "unknown event: " .. tostring(t.on) end
    local r = {
        id = nextId(list), text = t.text, on = t.on, arg = t.arg,
        every = math.max(1, math.floor(tonumber(t.every) or 1)),
        once = t.once and true or false, count = 0, fired = 0, done = false,
    }
    list[#list + 1] = r
    return r
end

function EventReminders.remove(list, id)
    for i, r in ipairs(list) do
        if r.id == id then table.remove(list, i) return true end
    end
    return false
end

--- One occurrence of `event` (with optional arg). Updates counts; returns the reminders that fire now.
function EventReminders.feed(list, event, arg)
    local due = {}
    for _, r in ipairs(list) do
        if not r.done and r.on == event and (r.on ~= "app" or r.arg == nil or r.arg == arg) then
            r.count = (r.count or 0) + 1
            if r.count % (r.every or 1) == 0 then
                r.fired = (r.fired or 0) + 1
                if r.once then r.done = true end
                due[#due + 1] = r
            end
        end
    end
    return due
end

function EventReminders.describe(r)
    local what = EventReminders.EVENTS[r.on] or r.on
    if r.on == "app" and r.arg then what = "the app " .. r.arg .. " opens" end
    local s = "when " .. what
    if (r.every or 1) > 1 then s = s .. ", every " .. r.every .. " times" end
    if r.once then s = s .. ", once" end
    if r.done then s = s .. " (done)" end
    return s
end

return EventReminders
