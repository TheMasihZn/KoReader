-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/arabicroot_test.lua   (run from the koreader-kos root)
local R = dofile("frontend/apps/kos/arabicroot.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

-- normalization
check("arabic ya/kaf", table.concat(R.normalize("كتابي")) == "کتابی")
check("diacritics, tatweel, ZWNJ", table.concat(R.normalize("سَـلام‌ها")) == "سلامها")
check("hamza seats", table.concat(R.normalize("سؤال")) == "سءال" and table.concat(R.normalize("مسائل")) == "مساءل")
check("ta marbuta", table.concat(R.normalize("مقالة")) == "مقاله")

-- families: every word of a row has the row's root hash (best reading)
local families = {
    { "ک-ت-ب", { "کتب", "كتاب", "کاتب", "مکتوب", "مکتب", "کتابت", "مكاتبه", "کتابها" } },
    { "ع-ل-م", { "علم", "عالم", "معلوم", "تعلیم", "معلم", "علما", "اعلام", "استعلام" } },
    { "س-ل-م", { "سلام", "اسلام", "تسلیم", "مسلمان", "سالم", "مسلم" } },
    { "ن-ظ-ر", { "نظر", "ناظر", "منظور", "منظره", "انتظار", "نظارت" } },
    { "ص-ل-ح", { "صلح", "اصلاح", "اصطلاح", "مصلحت", "صالح" } },
    { "ق-و-ل", { "قول", "قال", "مقاله", "اقوال", "قائل" } },
    { "ح-ق-ق", { "حق", "حقوق", "تحقیق", "محقق", "حقیقت" } },
    { "ح-ب-ب", { "محبت", "حبیب" } },
    { "ز-و-ج", { "زوج", "ازدواج" } },
    { "و-ص-ل", { "اتصال", "وصل", "متصل" } },
    { "ء-م-ر", { "امر", "آمر", "اوامر" } },
    { "س-ء-ل", { "سؤال", "مسئله", "سائل" } },
    { "ف-ع-ل", { "فعل", "فاعل", "مفعول", "افعال", "تفعیل" } },
    { "ر-ح-م", { "رحمت", "رحیم", "رحمان" } },
    { "ز-ل-ز-ل", { "زلزله", "زلزال" } },
}
for _, fam in ipairs(families) do
    for _, w in ipairs(fam[2]) do
        local tops = R.topHashes(w)
        check(w .. " is " .. fam[1] .. " (got " .. tostring(R.hash(w)) .. ")", tops[fam[1]] == true)
    end
    for i = 2, #fam[2] do
        check(fam[2][1] .. " ~ " .. fam[2][i], R.sameFamily(fam[2][1], fam[2][i]))
    end
end

-- non-families
local apart = {
    { "کتاب", "کباب" }, { "علم", "عمل" }, { "سلام", "سلامت" == nil and "سالن" or "قلم" },
    { "نظر", "نذر" }, { "قول", "قلب" }, { "حق", "حکم" }, { "امر", "عمر" }, { "زوج", "زجر" },
    { "مکتوب", "مقلوب" }, { "تعلیم", "تسلیم" }, { "سکوت", "سکه" },
}
for _, pair in ipairs(apart) do
    check(pair[1] .. " !~ " .. pair[2], not R.sameFamily(pair[1], pair[2]))
end

-- patterns and search
check("pattern named", R.candidates("مکتوب")[1].pattern == "مفعول")
check("اصطلاح is افتعال with ط", R.candidates("اصطلاح")[1].pattern == "افتعال (ط)")
check("text has family", R.textHasFamily("این مقاله درباره‌ی تعلیم است", "عالم"))
check("text without family", not R.textHasFamily("این مقاله درباره‌ی کتاب است", "عالم"))
check("non-Arabic word gives nothing useful", R.hash("x") == nil)

-- search: "~word" finds the same root
package.path = "frontend/?.lua;" .. package.path
package.loaded["apps/kos/arabicroot"] = R
local Search = dofile("frontend/apps/kos/usearch.lua")
local items = { { name = "تعلیم و تربیت.pdf" }, { name = "کتاب قانون.pdf" }, { name = "عالم.txt" } }
local got = Search.match(items, "~علم", 8)
check("~علم finds two", #got == 2)
check("plain علم finds none", #Search.match(items, "علم", 8) == 0)
check("~ with a literal hit", #Search.match(items, "~کتاب", 8) == 1)

print(string.format("arabicroot: %d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
