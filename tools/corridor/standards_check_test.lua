-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for tools/corridor/standards_check.lua.  Run: texlua tools/corridor/standards_check_test.lua
package.path = "tools/corridor/?.lua;" .. package.path
local C = require("standards_check")
local failures, count = 0, 0
local function check(cond, msg) count = count + 1; if not cond then failures = failures + 1; print("FAIL: " .. msg) end end
local function rules(name) local r = {} for _, p in ipairs(C.name(name)) do r[#r + 1] = p.rule end return table.concat(r, ",") end
check(rules("fridge.1.latex") == "", "a good name passes")
check(rules("my_file.record") == "noUnderscore", "underscore caught")
check(rules("0003.record") == "noZeroPadding", "zero padding caught")
check(rules("0000.record") == "", "the initial state 0000 is allowed")
check(rules(".0000.record") == "", "a shadow file's leading dot is not a problem")
check(rules("notes.ToListen") == "camelCaseSuffix", "suffix must start lowercase")
check(rules("face.png") == "fullWordSuffix", "abbreviation warned")
check(rules("notes.toListen.2") == "", "version numbers after the suffix are fine")
print(string.format("standards_check: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
