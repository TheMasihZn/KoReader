-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
TouchCache: pre-rendered immediate-touch optimistic frame cache for UniOS.

Rule (Masih):
  At least one touch layer must be pre-rendered ahead of time for declared touch
  zones. The instant the user touches a registered zone, the cached frame is
  presented IMMEDIATELY (0-latency optimistic render), and any dynamic/async
  details patch over it afterward the moment live data arrives.

Pure + Blitbuffer compatible:
  * Works with off-screen KOReader `Blitbuffer` snapshots in live UI AND pure
    frame tables in desktop Lua unit tests (`tools/corridor/kos_ui_test.lua`).
]]

local TouchCache = {}

function TouchCache.new(max_entries)
    return setmetatable({
        max_entries = math.max(2, max_entries or 16),
        zones = {},      -- id -> { id, rect, cached_frame, prerender_fn, live_fn, hits, seq }
        order = {},      -- LRU array of ids
        seq = 0,
    }, { __index = TouchCache })
end

-- Shared OS-wide touch layer cache
TouchCache.global = TouchCache.new(20)

local function touchLru(cache, id)
    for i = #cache.order, 1, -1 do
        if cache.order[i] == id then table.remove(cache.order, i) end
    end
    cache.order[#cache.order + 1] = id
    while #cache.order > cache.max_entries do
        local victim_id = table.remove(cache.order, 1)
        local victim = cache.zones[victim_id]
        if victim and type(victim.cached_frame) == "userdata" and victim.cached_frame.free then
            pcall(victim.cached_frame.free, victim.cached_frame)
        end
        cache.zones[victim_id] = nil
    end
end

--- Declares a likely touch target `{ x, y, w, h }` and immediately pre-renders its cached layer!
-- `prerender_fn(rect)` returns a cached frame (Blitbuffer or lightweight widget/data snapshot).
-- `live_fn(rect, done_cb)` computes the authoritative update asynchronously or synchronously.
function TouchCache.registerZone(cache, id, rect, prerender_fn, live_fn)
    cache = cache or TouchCache.global
    assert(id and rect, "TouchCache.registerZone: id and rect required")
    local existing = cache.zones[id]
    if existing and type(existing.cached_frame) == "userdata" and existing.cached_frame.free then
        pcall(existing.cached_frame.free, existing.cached_frame)
    end
    cache.seq = cache.seq + 1
    local cached_frame = nil
    if type(prerender_fn) == "function" then
        local ok, frame = pcall(prerender_fn, rect)
        if ok then cached_frame = frame end
    end
    cache.zones[id] = {
        id = id,
        rect = { x = rect.x or 0, y = rect.y or 0, w = rect.w or 0, h = rect.h or 0 },
        cached_frame = cached_frame,
        prerender_fn = prerender_fn,
        live_fn = live_fn,
        hits = existing and existing.hits or 0,
        seq = cache.seq,
    }
    touchLru(cache, id)
    return cache.zones[id]
end

--- Hit-tests `(px, py)` against all registered pre-rendered touch zones (topmost/latest first).
function TouchCache.hitZone(cache, px, py)
    cache = cache or TouchCache.global
    if type(px) ~= "number" or type(py) ~= "number" then return nil end
    for i = #cache.order, 1, -1 do
        local z = cache.zones[cache.order[i]]
        if z and z.rect then
            local r = z.rect
            if px >= r.x and px < (r.x + r.w) and py >= r.y and py < (r.y + r.h) then
                return z
            end
        end
    end
    return nil
end

--- Two-stage optimistic touch execution:
-- Stage 1 (IMMEDIATE, synchronous): invokes `present_fn(cached_frame, "cached", zone)` at once!
-- Stage 2 (LIVE UPDATE, when ready): invokes `live_fn`, updates `zone.cached_frame`, and calls
--         `present_fn(live_frame, "live", zone)` so dynamic fields settle seamlessly.
function TouchCache.triggerTouch(cache, id_or_zone, present_fn)
    cache = cache or TouchCache.global
    local zone = (type(id_or_zone) == "table") and id_or_zone or cache.zones[id_or_zone]
    if not zone then return false, "unknown zone" end
    zone.hits = (zone.hits or 0) + 1
    touchLru(cache, zone.id)

    -- Ensure pre-rendered frame exists
    if zone.cached_frame == nil and type(zone.prerender_fn) == "function" then
        local ok, frame = pcall(zone.prerender_fn, zone.rect)
        if ok then zone.cached_frame = frame end
    end

    -- Stage 1: Immediate optimistic cached frame!
    if zone.cached_frame ~= nil and type(present_fn) == "function" then
        present_fn(zone.cached_frame, "cached", zone)
    end

    -- Stage 2: Authoritative live frame update once data arrives
    if type(zone.live_fn) == "function" then
        local delivered = false
        local function finishLive(live_frame)
            if delivered or live_frame == nil then return end
            delivered = true
            if type(zone.cached_frame) == "userdata" and zone.cached_frame ~= live_frame and zone.cached_frame.free then
                pcall(zone.cached_frame.free, zone.cached_frame)
            end
            zone.cached_frame = live_frame
            if type(present_fn) == "function" then
                present_fn(live_frame, "live", zone)
            end
        end
        local ok, ret = pcall(zone.live_fn, zone.rect, finishLive)
        if ok and ret ~= nil and not delivered then
            finishLive(ret)
        end
    end
    return true
end

--- Convenience method: primes/caches an immediate-touch snapshot value for `id` (OOP or functional).
function TouchCache:primeZone(id, snapshot, rect)
    return TouchCache.registerZone(self, id, rect or { x = 0, y = 0, w = 1, h = 1 }, function()
        return snapshot
    end)
end

--- Convenience method: commits an immediate touch against `id` and returns the cached optimistic frame.
function TouchCache:commitTouch(id, present_fn)
    local optimistic = nil
    TouchCache.triggerTouch(self, id, function(frame, stage, zone)
        if stage == "cached" then optimistic = frame end
        if type(present_fn) == "function" then present_fn(frame, stage, zone) end
    end)
    return optimistic
end

--- Convenience method: reconciles `id`'s cached layer once authoritative live data arrives.
function TouchCache:reconcile(id, live_frame, present_fn)
    local z = self and self.zones and self.zones[id]
    if not z then
        z = TouchCache.registerZone(self, id, { x = 0, y = 0, w = 1, h = 1 }, function() return live_frame end)
    else
        if type(z.cached_frame) == "userdata" and z.cached_frame ~= live_frame and z.cached_frame.free then
            pcall(z.cached_frame.free, z.cached_frame)
        end
        z.cached_frame = live_frame
    end
    if type(present_fn) == "function" then
        present_fn(live_frame, "live", z)
    end
    return z
end

return TouchCache
