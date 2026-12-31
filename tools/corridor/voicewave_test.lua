-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Stand-alone tests for the voice wave (plugins/voicewave.koplugin/wave.lua) and the dock's bottom
reserve (Dock.reservePlan). Runs on stock Lua 5.1-5.4 or LuaJIT without KOReader:

    lua tools/corridor/voicewave_test.lua    (from D:\koreader-kos)
]]

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local Wave = dofile("plugins/voicewave.koplugin/wave.lua")
local Dock = dofile("frontend/ui/dock.lua")

local function run(st, db, seconds, dt)
    dt = dt or 1 / 15
    for _ = 1, math.floor(seconds / dt + 0.5) do Wave.step(st, db, nil, dt) end
    return st
end

-- 1. Silence and a steady room: nothing animates ------------------------------
do
    local st = run(Wave.new(), -70, 3)
    check(not st.talking and not st.active, "silence is not talking")
    check(st.amp < 0.01, "silence: amp ~0, got " .. st.amp)
    local fan = run(Wave.new(), -45, 10) -- a fan: loud but steady
    check(not fan.talking, "steady noise becomes the floor, not talking")
    check(fan.amp < 0.05, "steady noise: amp small, got " .. fan.amp)
    for _, h in ipairs(Wave.bars(st, 1.3)) do check(h == 0, "silent pills are dots") end
end

-- 2. A voice over a quiet room animates at once, and holds briefly after ------
do
    local st = run(Wave.new(), -65, 2)
    run(st, -30, 0.2)
    check(st.talking and st.active, "voice 35 dB above the floor is talking")
    check(st.amp > 0.5, "fast attack: amp > 0.5 after 0.2 s, got " .. st.amp)
    local any = false
    for _, h in ipairs(Wave.bars(st, 0.7)) do
        check(h >= 0 and h <= 1, "pill height in 0..1")
        if h > 0.2 then any = true end
    end
    check(any, "talking pills grow")
    run(st, -65, 0.6)
    check(st.active, "still shown 0.6 s after the voice stops (hold)")
    run(st, -65, 1.0)
    check(not st.active, "gone 1.6 s after the voice stops")
    check(st.amp < 0.1, "release: amp falls, got " .. st.amp)
end

-- 3. Louder voice, bigger wave; frame-rate independent -------------------------
do
    local soft = run(run(Wave.new(), -65, 2), -45, 0.5)
    local loud = run(run(Wave.new(), -65, 2), -25, 0.5)
    check(loud.amp > soft.amp, "louder voice moves more")
    local a = run(run(Wave.new(), -65, 2, 1 / 15), -35, 0.5, 1 / 15)
    local b = run(run(Wave.new(), -65, 2, 1 / 60), -35, 0.5, 1 / 60)
    check(math.abs(a.amp - b.amp) < 0.08, "15 vs 60 fps agree: " .. a.amp .. " vs " .. b.amp)
end

-- 4. Microphone off resets ----------------------------------------------------
do
    local st = run(run(Wave.new(), -65, 2), -30, 0.3)
    Wave.step(st, nil, nil, 0.1)
    check(st.amp == 0 and not st.active, "mic off: nothing shown")
end

-- 5. Layout: four pills centred, never outside the strip, round ends ---------
do
    for _, size in ipairs({ { 904, 140 }, { 1812, 140 }, { 300, 40 } }) do
        local w, h = size[1], size[2]
        for _, heights in ipairs({ { 0, 0, 0, 0 }, { 1, 1, 1, 1 }, { 0.2, 0.9, 0.5, 0.1 } }) do
            local rects = Wave.layout(w, h, heights, h * 0.2, h * 0.14)
            check(#rects == 4, "four pills")
            for i, r in ipairs(rects) do
                check(r.x >= 0 and r.y >= 0 and r.x + r.w <= w and r.y + r.h <= h,
                    string.format("pill %d inside %dx%d strip", i, w, h))
                check(r.h >= r.w, "a pill is at least a dot")
                if i > 1 then check(r.x > rects[i - 1].x + rects[i - 1].w - 1, "pills don't overlap") end
            end
            local left = rects[1].x
            local right = w - (rects[4].x + rects[4].w)
            check(math.abs(left - right) <= 1, "pills centred")
        end
    end
    check(Wave.pillInset(0, 20, 60) > 0, "top row of a pill is rounded")
    check(Wave.pillInset(30, 20, 60) == 0, "middle row is full width")
    check(Wave.pillInset(59, 20, 60) == Wave.pillInset(0, 20, 60), "round ends are symmetric")
end

-- 6. Dock reserve: the strip and the content tile the screen ------------------
do
    for _, case in ipairs({ { 904, 2316, 140 }, { 1812, 2176, 140 }, { 1812, 2176, 0 }, { 100, 50, 80 } }) do
        local w, h, r = case[1], case[2], case[3]
        local p = Dock.reservePlan(w, h, r)
        check(p.content.h + p.strip.h == h, "reserve tiles the height")
        check(not Dock.intersects(p.content, p.strip), "content and strip don't intersect")
        check(p.strip.y == p.content.h and p.strip.w == w, "strip at the bottom, full width")
        check(p.content.h >= 0, "content never negative")
    end
    -- the keyboard docks in what the reserve leaves
    local p = Dock.reservePlan(904, 2316, 140)
    local k = Dock.plan(p.content.w, p.content.h, 760, 0)
    check(k.keyboard.y + k.keyboard.h == p.strip.y, "keyboard sits right above the voice strip")
end

print(string.format("voicewave: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
