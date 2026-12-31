-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
FourierSeed: Fourier-domain signal processing used strictly as a generative seed
for low-pixel-budget artistic motion in UniOS [KNOWN SIGNAL PROCESSING].

Never renders raw engineering spectrum bars; instead, transforms time-domain samples
(or VoiceMeter bands / Q/voice/fourier-seed.json from the sandboxed librosa worker)
through a Hann-windowed Cooley-Tukey radix-2 FFT into smooth perceptual invariants:
  * spectral centroid (brightness -> petal curvature & tonal warmth)
  * spectral flux     (onset energy -> 6th-power pulse envelope)
  * harmonic ratio    (tonality -> Lissajous integer frequency lock vs drift)
  * eigen-phase       (continuous phase seed -> zero-jump orbital continuity)
]]

local FourierSeed = {}

local PI = math.pi
local TWO_PI = 2 * math.pi

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

--- Smallest power of two >= n (clamped >= 2).
local function nextPow2(n)
    local p = 2
    while p < n do p = p * 2 end
    return p
end

--- Hann window w[k] for 0-based index k in 0..N-1.
function FourierSeed.hann(k, n)
    if n <= 1 then return 1 end
    return 0.5 * (1 - math.cos(TWO_PI * k / (n - 1)))
end

--- In-place radix-2 Cooley-Tukey FFT on 1-based arrays `re`, `im` of length N = 2^m.
function FourierSeed.fft(re, im)
    local n = #re
    -- Bit-reversal permutation
    local j = 1
    for i = 1, n - 1 do
        if i < j then
            re[i], re[j] = re[j], re[i]
            im[i], im[j] = im[j], im[i]
        end
        local half = math.floor(n / 2)
        while half >= 1 and j > half do
            j = j - half
            half = math.floor(half / 2)
        end
        j = j + half
    end
    -- Butterfly stages
    local step = 2
    while step <= n do
        local half = math.floor(step / 2)
        local theta = -TWO_PI / step
        local w_step_re = math.cos(theta)
        local w_step_im = math.sin(theta)
        for group = 1, n, step do
            local wr, wi = 1.0, 0.0
            for pair = 0, half - 1 do
                local i1 = group + pair
                local i2 = i1 + half
                local tr = wr * re[i2] - wi * im[i2]
                local ti = wr * im[i2] + wi * re[i2]
                re[i2] = re[i1] - tr
                im[i2] = im[i1] - ti
                re[i1] = re[i1] + tr
                im[i1] = im[i1] + ti
                local nwr = wr * w_step_re - wi * w_step_im
                wi = wr * w_step_im + wi * w_step_re
                wr = nwr
            end
        end
        step = step * 2
    end
    return re, im
end

--- Computes one-sided magnitude & phase spectrum from real time-domain `samples`.
function FourierSeed.spectrum(samples)
    local raw_n = #(samples or {})
    if raw_n == 0 then return { mags = { 0 }, phases = { 0 }, n = 2 } end
    local n = nextPow2(math.max(4, raw_n))
    local re, im = {}, {}
    for i = 1, n do
        local s = samples[i] or 0
        local w = (i <= raw_n) and FourierSeed.hann(i - 1, raw_n) or 0
        re[i] = s * w
        im[i] = 0
    end
    FourierSeed.fft(re, im)
    local bins = math.floor(n / 2)
    local mags, phases = {}, {}
    local inv = 2 / n
    for k = 1, bins do
        local r, m = re[k], im[k]
        mags[k] = math.sqrt(r * r + m * m) * inv
        phases[k] = math.atan2 and math.atan2(m, r) or math.atan(m / (r == 0 and 1e-12 or r))
    end
    return { mags = mags, phases = phases, n = n }
end

--- Extracts normalized Librosa-style perceptual features -> generative artistic seed.
-- `prev_mags` is optional (for spectral flux across consecutive frames).
function FourierSeed.fromSamples(samples, prev_mags)
    local sp = FourierSeed.spectrum(samples)
    local mags = sp.mags
    local bins = #mags
    local total_e, weighted_k, peak_mag, peak_k, flux = 0, 0, 0, 1, 0
    local log_sum = 0
    for k = 1, bins do
        local m = mags[k]
        total_e = total_e + m
        weighted_k = weighted_k + (k - 1) * m
        log_sum = log_sum + math.log(math.max(m, 1e-9))
        if m > peak_mag then
            peak_mag = m
            peak_k = k
        end
        if prev_mags and prev_mags[k] then
            local d = m - prev_mags[k]
            if d > 0 then flux = flux + d end
        end
    end
    local centroid = (total_e > 1e-9 and bins > 1) and clamp(weighted_k / (total_e * (bins - 1)), 0, 1) or 0
    local mean_mag = total_e / math.max(1, bins)
    local geom_mag = math.exp(log_sum / math.max(1, bins))
    local flatness = (mean_mag > 1e-9) and clamp(geom_mag / mean_mag, 0, 1) or 1
    local harmonic_ratio = clamp(1 - flatness, 0, 1)
    local energy = clamp(mean_mag * 6, 0, 1)
    -- 6th-power elegance law: suppress background micro-noise, bloom smoothly on true signal
    local bloom6 = 1 - (1 - energy) ^ 6
    return {
        energy = energy,
        bloom6 = bloom6,
        centroid = centroid,
        flux = clamp(flux, 0, 1),
        harmonic = harmonic_ratio,
        phase = sp.phases[peak_k] or 0,
        dominant_bin = peak_k,
        mags = mags,
    }
end

--- Builds an artistic seed directly from VoiceMeter's 3 bands {low, mid, high} + amp (0..1).
function FourierSeed.fromBands(amp, bands, prev_seed, dt)
    amp = clamp(amp or 0, 0, 1)
    dt = clamp(dt or 0.05, 0.001, 0.5)
    local b1 = clamp(bands and bands[1] or 0.5, 0, 1)
    local b2 = clamp(bands and bands[2] or 0.5, 0, 1)
    local b3 = clamp(bands and bands[3] or 0.5, 0, 1)
    local sum = math.max(1e-6, b1 + b2 + b3)
    local centroid = clamp((0.15 * b1 + 0.50 * b2 + 0.90 * b3) / sum, 0, 1)
    local peak = math.max(b1, b2, b3)
    local harmonic = clamp((peak - sum / 3) * 2.2, 0, 1)
    local prev_e = prev_seed and prev_seed.energy or 0
    local flux = clamp(math.max(0, amp - prev_e) * 2.5, 0, 1)
    local bloom6 = 1 - (1 - amp) ^ 6
    local base_phase = (prev_seed and prev_seed.phase or 0) + dt * (1.4 + 3.2 * centroid) * (0.4 + 0.6 * bloom6)
    return {
        energy = amp,
        bloom6 = bloom6,
        centroid = centroid,
        flux = flux,
        harmonic = harmonic,
        phase = base_phase % TWO_PI,
    }
end

--- Generates a sparse, minimal-pixel artistic Lissajous-Fourier ribbon (`count` control points)
-- inside a `w x h` box. Uses the Fourier seed as generative parameters (NOT a bar chart),
-- touching at most `count` tiny pixel nodes so total updated pixels stay minimal!
function FourierSeed.artisticRibbon(seed, w, h, count)
    seed = seed or { bloom6 = 0, centroid = 0.3, harmonic = 0.5, phase = 0, flux = 0 }
    count = math.max(4, math.min(count or 16, 48))
    local cx, cy = w * 0.5, h * 0.5
    local rx = w * (0.14 + 0.24 * (0.3 + 0.7 * seed.bloom6))
    local ry = h * (0.08 + 0.28 * seed.bloom6)
    -- Harmonic ratio locks Lissajous frequency ratio smoothly between 1:2 and 2:3
    local freq_x = 1 + math.floor(seed.harmonic * 1.5 + 0.5)
    local freq_y = freq_x + 1
    local ph = seed.phase or 0
    local twist = (seed.centroid or 0) * PI * 0.75
    local pts = {}
    for i = 0, count - 1 do
        local u = i / count
        local ang = TWO_PI * u
        -- 6th-power envelope tapers ends smoothly so no harsh endpoints appear
        local env = 1 - (math.abs(2 * u - 1)) ^ 6
        local px = cx + rx * math.cos(freq_x * ang + ph) * (0.7 + 0.3 * env)
        local py = cy + ry * math.sin(freq_y * ang + ph * 0.7 + twist) * env
        pts[i + 1] = {
            x = math.floor(clamp(px, 0, math.max(0, w - 1)) + 0.5),
            y = math.floor(clamp(py, 0, math.max(0, h - 1)) + 0.5),
            intensity = clamp(0.25 + 0.75 * env * (0.35 + 0.65 * seed.bloom6), 0, 1),
        }
    end
    return pts
end

return FourierSeed
