-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q-Thumb ("qt"): 3-row jagged/offset thumb-arc keyboard + Q-Script writing system.

Geometry (solved live by apps/kos/thumbkbd.lua):
  * Strictly 3 rows with jagged/staggered offsets (row 1 +0.35u, row 2 0.0u home, row 3 +0.55u).
  * 8 thumb keys per row (4 left thumb + 4 right thumb = 24 keys total) — fits strictly
    inside the comfortable reach envelope of both thumbs, splitting open at the dead center
    on wide screens (unfolded Fold / tablet) and meeting seamlessly on narrow phones.
  * Every key supports 4-way swipes (N/E/S/W) and hold popups so all 26 Latin letters,
    digits, math symbols, and the Q-Script v1 geometric writing system are reachable in
    one single thumb motion without leaving the 3-row thumb envelope.

Layers:
  1 = Shift (UPPERCASE Latin-Thumb)
  2 = Default (lowercase Latin-Thumb, frequency-ordered around the home thumb arc)
  3 = Q-Script + Math Symbols (Shift)
  4 = Q-Script Writing System (24 geometric-phonetic thumb primitives)
]]

local function k(tap, n, e, s, w, alt)
    return {
        tap,
        label = tap,
        alt_label = alt or n,
        north = n,
        east = e,
        south = s,
        west = w,
    }
end

return {
    thumb_arc = true,
    min_layer = 1,
    max_layer = 4,
    shiftmode_keys = { [""] = true, [""] = true },
    symbolmode_keys = { ["◈"] = true, ["ABC"] = true },
    utf8mode_keys = { ["🌐"] = true },
    umlautmode_keys = {},

    keys = {
        -- Row 1: Upper outer thumb arc (jagged stagger +0.35u) — 4 left + 4 right
        {
            offset = 0.35,
            split_after = 4,
            -- Left thumb outer arc (c, d, l, m + swipes for p, b, f, g, k, v, w, y)
            { k("C","1","P","F","B","p"), k("c","1","p","f","b","p"), k("⌒","1","⌢","◱","◰","1"), k("⌒","1","⌢","◱","◰","1") },
            { k("D","2","G","K","Q","g"), k("d","2","g","k","q","g"), k("⌝","2","⌞","⌜","◳","2"), k("⌝","2","⌞","⌜","◳","2") },
            { k("L","3","H","W","V","h"), k("l","3","h","w","v","h"), k("△","3","▽","◇","◆","3"), k("△","3","▽","◇","◆","3") },
            { k("M","4","Y","X","J","y"), k("m","4","y","x","j","y"), k("◡","4","⋎","✕","◲","4"), k("◡","4","⋎","✕","◲","4") },
            -- Right thumb outer arc (u, h, p, Backspace + digits 5-0)
            { k("U","5","K","W","Z","5"), k("u","5","k","w","z","5"), k("◉","5","⌜","◇","⚡","5"), k("◉","5","⌜","◇","⚡","5") },
            { k("H","6","B","V","G","6"), k("h","6","b","v","g","6"), k("▽","6","⌢","◆","⌞","6"), k("▽","6","⌢","◆","⌞","6") },
            { k("P","7","F","J","8","7"), k("p","7","f","j","8","7"), k("⌜","7","∑","√","8","7"), k("⌜","7","∑","√","8","7") },
            { label = "", "", "", "", "" }, -- Backspace (supports swipe-west word delete)
        },

        -- Row 2: Home thumb resting arc (offset 0.0u — ZERO STRETCH!) — 4 vowels left + 4 coronals right
        {
            offset = 0.0,
            split_after = 4,
            -- Left thumb home arc: A, E, I, O (zero-stretch vowel nuclei + Q-Script rings)
            { k("A","9","@","/","-","@"), k("a","9","@","/","-","@"), k("○","α","∞","−","(","α"), k("○","α","∞","−","(","α") },
            { k("E","0","=","+","_","="), k("e","0","=","+","_","="), k("◌","β","≡","+","=","β"), k("◌","β","≡","+","=","β") },
            { k("I","(","[","{","\\","\\"), k("i","(","[","{","\\","\\"), k("●","γ","≤","\\","^","\\"), k("●","γ","≤","\\","^","\\") },
            { k("O",")","]","}","^","^"), k("o",")","]","}","^","^"), k("◎","π","≥","_",")","π"), k("◎","π","≥","_",")","π") },
            -- Right thumb home arc: T, N, S, R (highest-frequency consonants + Q-Script flow strokes)
            { k("T","W","B","D","K","w"), k("t","w","b","d","k","w"), k("│","→","×","·","←","→"), k("│","→","×","·","←","→") },
            { k("N","G","M","L","Y","g"), k("n","g","m","l","y","g"), k("╲","∂","∫","∇","∑","∂"), k("╲","∂","∫","∇","∑","∂") },
            { k("S","Z","C","X","Q","z"), k("s","z","c","x","q","z"), k("─","±","≠","≈","÷","±"), k("─","±","≠","≈","÷","±") },
            { k("R","F","V","J","?","?"), k("r","f","v","j","?","?"), k("╱","²","³","⁻¹","√","²"), k("╱","²","³","⁻¹","√","²") },
        },

        -- Row 3: Lower inner thumb tuck arc (jagged honeycomb valley +0.55u) — 4 left + 4 right
        {
            offset = 0.55,
            split_after = 4,
            -- Left thumb lower arc: Shift, Q-Script toggle, Globe, Left-Space
            { label = "", "", "", "", "" },
            { label = "◈", "◈", "◈", "ABC", "ABC" },
            { label = "🌐", "🌐", "🌐", "🌐", "🌐" },
            { { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 } },
            -- Right thumb lower arc: Right-Space, Punctuation/Math, Arrows, Enter
            { { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 }, { " ", label = "␣", width = 1.25 } },
            { k(".",",",":",";","!","."), k(".",",",":",";","!","."), k("·",".",",",":","≡","·"), k("·",".",",",":","≡","·") },
            { label = "←", "←", "←", "→", "→" },
            { { "\n", label = "↵" }, { "\n", label = "↵" }, { "\n", label = "↵" }, { "\n", label = "↵" } },
        },
    },
}
