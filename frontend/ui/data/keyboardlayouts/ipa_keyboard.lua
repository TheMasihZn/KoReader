-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- IPA keyboard: the alphabet linguists use for speech, UniOS's official script (Masih, 2026-12-19).
-- Built on the English layout: numbers, Shift, Backspace, space and the symbol layer stay; the letter keys
-- carry IPA. Four layers per key, as in every KOReader layout: R (Shift), r (normal), S and s (symbol layers).
--   normal  vowels on row 2, the common consonants on rows 3 and 4 (Persian, English, Italian, Arabic, Turkish first)
--   Shift   the other common sounds: l r ɾ j w h ŋ, ç ɣ χ ʁ ħ ʕ, θ ð …
--   S / s   rarer sounds and the marks: ː (long) ˈ ˌ (stress) ʰ ʲ ʷ and combining marks
local ipa = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
local keys = ipa.keys

local function row(r, first, layers)
    for i, k in ipairs(layers) do keys[r][first + i - 1] = k end
end

-- Row 2 (10 keys)            R(Shift) r(normal) S     s
row(2, 1, {
    { "l",  "i",  "ɪ",  "ː" },
    { "r",  "e",  "ʏ",  "ˈ" },
    { "ɾ",  "æ",  "ɘ",  "ˌ" },
    { "j",  "a",  "ɵ",  "ʰ" },
    { "w",  "ɒ",  "ɜ",  "ʲ" },
    { "h",  "ɑ",  "ɞ",  "ʷ" },
    { "ŋ",  "o",  "ɶ",  "̃" },
    { "y",  "u",  "ʉ",  "̥" },
    { "ø",  "ə",  "ɯ",  "ˑ" },
    { "œ",  "ɛ",  "ɤ",  "ɚ" },
})
-- Row 3 (9 letter keys, the 10th stays)
row(3, 1, {
    { "tʃ", "p",  "ʈ",  "ɖ" },
    { "dʒ", "b",  "c",  "ɟ" },
    { "ç",  "t",  "ɢ",  "ɡ" },
    { "ɣ",  "d",  "ʡ",  "ɳ" },
    { "χ",  "k",  "ɲ",  "ɱ" },
    { "ʁ",  "g",  "ɴ",  "ʙ" },
    { "ħ",  "q",  "ʀ",  "ⱱ" },
    { "ʕ",  "ʔ",  "ɽ",  "ʜ" },
    { "ɔ",  "m",  "ʢ",  "ɕ" },
})
-- Row 4 (7 letter keys between Shift and Backspace)
row(4, 2, {
    { "θ",  "n",  "ʑ",  "ɧ" },
    { "ð",  "f",  "ɺ",  "ɥ" },
    { "ɸ",  "v",  "ɰ",  "ʍ" },
    { "β",  "s",  "ɬ",  "ɮ" },
    { "ʌ",  "z",  "ʎ",  "ʟ" },
    { "ɨ",  "ʃ",  "ʂ",  "ʐ" },
    { "ʊ",  "ʒ",  "x",  "ɦ" },
})

return ipa
