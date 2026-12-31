-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Energy: one account in joules for charging, work, chargers that only wait, and what optimizations save
(functions/energyAccount.function). Pure, tested by tests/kos/energytest.lua; only Energy.battery() asks the phone.

    local e = Energy.new{ wall_w = 12, share = 0.54, … }   -- a phone on a charger in a room; e:advance(60) = one more minute
    e:account()                 -- where every joule from the wall went; `open` is what the account can't explain: 0
    Energy.sum(jobs, price)     -- jobs { device =, joules = or watts =, seconds =, measured = } as joules, Wh and euros
    Energy.left(parts)          -- several optimizations as one number: what is left of the energy, 0 … 1
    Energy.battery()            -- { at =, uah =, volts =, plugged = } from Android, or nil

Lost energy is not gone: it is heat, first in the room, then outside.
]]

local Energy = {}
Energy.__index = Energy

Energy.WH, Energy.KWH = 3600, 3.6e6 -- joules
Energy.ROOM_K = 293.15
Energy.BIT = 1.380649e-23 * Energy.ROOM_K * math.log(2) -- the least heat for erasing one bit (Landauer), 20 °C

-- What of the wall's energy ends up in the battery. Measured by iFixit in 2024 with an iPhone of 12.7 Wh: 18.25, 23.33 and
-- 33.93 Wh from the wall (ifixit.com/News/94409). Another phone, so for masih's Galaxy it is an assumption.
Energy.SHARES = { cable = 12.7 / 18.25, wireless = 12.7 / 23.33, shifted = 12.7 / 33.93 }

Energy.DEFAULTS = { wall_w = 12, share = Energy.SHARES.wireless, mah = 5000, volts = 3.85, from = 0.2, work_w = 0, idle = 1, idle_w = 0.2, room_h = 3 }

local FULL_POWER_TILL = 0.8 -- above it a charger gives less and less, down to a tenth

function Energy.new(o)
    local self = setmetatable({ t = 0, wall = 0, lost = 0, work = 0, waiting = 0, room = 0, outside = 0, full_at = false }, Energy)
    for k, v in pairs(Energy.DEFAULTS) do self[k] = o and o[k] or v end
    self.capacity = self.mah / 1000 * self.volts * Energy.WH
    self.battery = self.capacity * self.from
    self.start = self.battery
    return self
end

--- `seconds` more. Work is fed first; what is left goes into the battery, and the battery helps out when it is too little.
function Energy:advance(seconds)
    local soc = self.battery / self.capacity
    local want = soc < FULL_POWER_TILL and 1 or math.max(0.1, (1 - soc) / (1 - FULL_POWER_TILL))
    local wall = soc < 1 and self.wall_w * want or math.min(self.wall_w, self.work_w / self.share)
    local work = self.work_w * seconds
    local stored = wall * self.share * seconds - work
    if self.battery + stored > self.capacity then -- the last moment before it is full: only what still fits
        stored = self.capacity - self.battery
        wall = (stored + work) / self.share / seconds
    elseif self.battery + stored < 0 then -- empty: the phone does only what the charger feeds
        stored = -self.battery
        work = wall * self.share * seconds - stored
    end
    self.t = self.t + seconds
    self.battery = self.battery + stored
    if not self.full_at and self.battery >= self.capacity * (1 - 1e-9) then self.battery, self.full_at, self.used_till_full = self.capacity, self.t, self.capacity - self.start + self.work + work end
    local waiting = self.idle * self.idle_w * seconds
    local lost = wall * (1 - self.share) * seconds
    self.wall, self.lost, self.work, self.waiting = self.wall + wall * seconds + waiting, self.lost + lost, self.work + work, self.waiting + waiting
    -- every joule that isn't in the battery is heat, that of the work too; the room passes it on through its walls
    local heat = self.room + lost + work + waiting
    self.room = heat * math.exp(-seconds / (self.room_h * 3600))
    self.outside = self.outside + heat - self.room
end

function Energy:account()
    local stored = self.battery - self.start
    local a = { wall = self.wall, stored = stored, work = self.work, lost = self.lost, waiting = self.waiting, room = self.room, outside = self.outside }
    a.open = self.wall - stored - self.room - self.outside
    local charging = self.wall - self.waiting
    a.loss = charging > 0 and self.lost / charging or 0
    -- masih's way: the time it took to fill against the time it could have taken at the charger's full power
    local took, used = self.full_at or self.t, self.used_till_full or stored + self.work
    a.by_time = took > 0 and 1 - used / (self.wall_w * took) or 0
    return a
end

function Energy.euros(joules, per_kwh) return joules / Energy.KWH * per_kwh end

--- All jobs of all devices in one sum. A job without joules or watts is counted in `unknown`, never guessed.
function Energy.sum(jobs, per_kwh)
    local s = { joules = 0, measured = 0, unknown = 0, devices = {} }
    for _i, job in ipairs(jobs) do
        local j = job.joules or job.watts and job.seconds and job.watts * job.seconds
        if j then
            s.joules = s.joules + j
            if job.measured then s.measured = s.measured + j end
            s.devices[job.device or "?"] = (s.devices[job.device or "?"] or 0) + j
        else
            s.unknown = s.unknown + 1
        end
    end
    s.wh = s.joules / Energy.WH
    s.euros = Energy.euros(s.joules, per_kwh or 0.3)
    return s
end

--- Several optimizations as one number. parts = { { share = 0.6, left = { 0.7, 0.8 } }, … }: a part is one piece of the old
-- consumption, `left` what each optimization of that same piece leaves of it. On the same piece they multiply; separate pieces
-- add up by their share; what no part names stays as it was. Only for optimizations that don't change each other's effect:
-- where they do, measure them together (functions/savings.function has a measured case that is off by a factor of ten).
function Energy.left(parts)
    local named, sum = 0, 0
    for _i, part in ipairs(parts) do
        local left = part.share
        for _j, factor in ipairs(part.left) do left = left * factor end
        named, sum = named + part.share, sum + left
    end
    assert(named <= 1 + 1e-9, "the shares are more than the whole")
    return sum + 1 - named
end

---------------------------------------------------------------- the phone

--- What is in the battery now. Android counts its charge in millionths of an ampere hour, the same on every make; the
-- current it also gives is not (some give thousandths), so energy is always the difference of two of these.
function Energy.battery()
    if Energy._device then return Energy._device() end
    local ok, android = pcall(require, "android")
    if not (ok and type(android) == "table" and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local int = function(n) return require("ffi").new("int32_t", n) end
        local env, activity = jni.env, android.app.activity.clazz
        local e = env[0]
        if e.PushLocalFrame(env, 32) ~= 0 then e.ExceptionClear(env) return nil end
        local function failed()
            if e.ExceptionCheck(env) == 0 then return false end
            e.ExceptionClear(env)
            return true
        end
        local function method(object, name, signature) return e.GetMethodID(env, e.GetObjectClass(env, object), name, signature) end
        local function read()
            local manager = e.CallObjectMethod(env, activity, method(activity, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;"), e.NewStringUTF(env, "batterymanager"))
            if failed() or manager == nil then return nil end
            local charge = tonumber(e.CallIntMethod(env, manager, method(manager, "getIntProperty", "(I)I"), int(1))) -- BATTERY_PROPERTY_CHARGE_COUNTER
            local class = e.FindClass(env, "android/content/IntentFilter")
            local filter = e.NewObject(env, class, e.GetMethodID(env, class, "<init>", "(Ljava/lang/String;)V"), e.NewStringUTF(env, "android.intent.action.BATTERY_CHANGED"))
            local state = e.CallObjectMethod(env, activity, method(activity, "registerReceiver",
                "(Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;"), nil, filter)
            if failed() or state == nil then return nil end
            local extra = method(state, "getIntExtra", "(Ljava/lang/String;I)I")
            local mv = tonumber(e.CallIntMethod(env, state, extra, e.NewStringUTF(env, "voltage"), int(0)))
            local plugged = tonumber(e.CallIntMethod(env, state, extra, e.NewStringUTF(env, "plugged"), int(0)))
            if failed() or charge <= 0 or mv <= 0 then return nil end -- this phone does not count
            if mv < 100 then mv = mv * 1000 end -- a few give whole volts
            return { at = os.time(), uah = charge, volts = mv / 1000, plugged = plugged == 4 and "wireless" or plugged ~= 0 and "cable" or "no" }
        end
        local done, answer = pcall(read)
        failed()
        e.PopLocalFrame(env, nil)
        return done and answer or nil
    end)
end

--- Between two looks at the battery: joules that went in (minus: came out), seconds, watts.
function Energy.between(a, b)
    local joules = (b.uah - a.uah) / 1e6 * (a.volts + b.volts) / 2 * Energy.WH
    local seconds = b.at - a.at
    return { joules = joules, seconds = seconds, watts = seconds > 0 and joules / seconds or 0, plugged = a.plugged == b.plugged and a.plugged or "changed" }
end

return Energy
