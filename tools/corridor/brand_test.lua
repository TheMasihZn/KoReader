-- The name people read (apps/kos/brand.lua): luajit tools/corridor/brand_test.lua
package.path = "frontend/?.lua;" .. package.path
local Brand = require("apps/kos/brand")
local failures, checks = 0, 0
local function is(text, want)
    checks = checks + 1
    local got = Brand.text(text)
    if got ~= want then failures = failures + 1; print("FAIL", text, got, want) end
end
is("Restart KOReader", "Restart UniOS")
is("KOReader and KOReader's fonts", "UniOS and UniOS's fonts")
is("KOReader", "Explorer")
is("\226\129\166KOReader\226\129\169", "\226\129\166Explorer\226\129\169")
is("خروج از KOReader؟", "خروج از UniOS؟")
is("Logged in to KOReader server.", "Logged in to KOReader server.")
is("KOReader %1\n\nLicensed under Affero GPL v3.", "KOReader %1\n\nLicensed under Affero GPL v3.")
is("Files", "Files")
is(nil, nil)
print(checks .. " brand checks, " .. failures .. " failures")
return failures == 0 or os.exit(1)
