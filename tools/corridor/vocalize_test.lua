-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/vocalize_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
package.loaded["apps/kos/qtsv"] = dofile("frontend/apps/kos/qtsv.lua")
package.loaded["apps/kos/arabicroot"] = dofile("frontend/apps/kos/arabicroot.lua")
local QTsv = package.loaded["apps/kos/qtsv"]
local V = dofile("frontend/apps/kos/vocalize.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end
local function guess(w) local r = V.guess(w); return r.ipa, r.vocalized, r.source end

-- rules: consonants and long vowels from the letters, short vowels guessed
check("سلام", guess("سلام") == "sælɒːm")
check("vocalized script", select(2, guess("سلام")) == "سَلام")
check("خانه: final ه is e", guess("خانه") == "xɒːne")
check("خواب: silent و", guess("خواب") == "xɒːb")
check("دوست: و as uː", guess("دوست") == "duːst")
check("ایران: initial ا is a glottal stop", guess("ایران") == "ʔiːrɒːn")
check("آب", guess("آب") == "ʔɒːb")
check("پاییز: ی between vowels is j", guess("پاییز") == "pɒːjiːz")
check("وقت: initial و is v", (guess("وقت")):sub(1, 1) == "v")
check("Arabic letters normalized", V.guess("كتابي").word == "کتابی")

-- wazn: an Arabic pattern brings its vowels
local function wazn(w, ipa)
    local r = V.guess(w)
    check(w .. " = " .. ipa .. " (got " .. r.ipa .. ", " .. r.source .. ")", r.ipa == ipa and r.source:match("^wazn:"))
end
wazn("کاتب", "kɒːteb")
wazn("مکتوب", "mæktuːb")
check("کتاب: فعال is ambiguous, rules guess", V.guess("کتاب").source == "rules")
wazn("تعلیم", "tæʔliːm")
wazn("انتظار", "ʔentezɒːr")
wazn("اصطلاح", "ʔestelɒːh")
wazn("استخدام", "ʔestexdɒːm")
check("wazn vocalized script", V.guess("کاتب").vocalized == "کاتِب")
check("مکتوب script", V.guess("مکتوب").vocalized == "مَکْتوب" or V.guess("مکتوب").vocalized == "مَکتوب")

-- written harakat are kept
local w = V.guess("سِلام")
check("written harakat", w.ipa == "selɒːm" and w.status == "written")

-- heard: the IPA stream's vowels win when the consonants fit
local h = V.fromHeard("سلام", "salɒːm")
check("heard vowels", h and h.ipa == "salɒːm" and h.status == "heard")
check("heard script", h and h.vocalized == "سَلام") -- a is shown as fatha
local h2 = V.fromHeard("کتاب", "ketɒːb")
check("heard كتاب", h2 and h2.vocalized == "کِتاب")
check("wrong consonants refused", V.fromHeard("سلام", "kætɒːb") == nil)
check("skeleton folds θ", V.skeleton("θæbt") == V.skeleton("sæbt"))

-- one record per word in Q/voice/lexicon.tsv, best status wins
local tmp = os.tmpname(); os.remove(tmp)
QTsv.mkdirs(tmp)
local rec = V.get(tmp, "سلام")
check("stored as guessed", rec.status == "guessed" and V.load(tmp)["سلام"].ipa == "sælɒːm")
V.hear(tmp, "سلام", "salɒːm")
check("heard replaces guessed", V.load(tmp)["سلام"].status == "heard")
V.confirm(tmp, "سلام", "sælɒːm")
check("confirmed", V.load(tmp)["سلام"].status == "confirmed" and V.load(tmp)["سلام"].ipa == "sælɒːm")
V.hear(tmp, "سلام", "salɒːm")
check("heard does not replace confirmed", V.load(tmp)["سلام"].ipa == "sælɒːm")
check("recordText", V.recordText(tmp, "واج و هجا، سلام") == 2)
check("record has both", V.load(tmp)["هجا"] ~= nil and V.load(tmp)["واج"] ~= nil)
if package.config:sub(1, 1) == "\\" then os.execute('rmdir /s /q "' .. tmp:gsub("/", "\\") .. '"') else os.execute('rm -rf "' .. tmp .. '"') end

print(string.format("vocalize: %d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
