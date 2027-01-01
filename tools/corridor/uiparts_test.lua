-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for UniOS's controls (apps/kos/ui). Run by tools/corridor/test.lua, or alone from the repository root:
    luajit tools/corridor/uiparts_test.lua
What a control does with its numbers is tested by the examples of functions/uiControls.function.
]]
local function run(check)
    package.path = "frontend/?.lua;" .. package.path
    local f = assert(io.open("frontend/apps/kos/ui/tokens.json"))
    check(f:read("*a") == assert(loadfile("tools/uiTokens.lua"))("text"), "tokens.json has winstyle's colours (else: luajit tools/uiTokens.lua)")
    f:close()

    local flow = require("apps/kos/ui/values").flow
    local at, h = flow({ { w = 50, h = 10 }, { w = 40, h = 30 }, { w = 60, h = 20 } }, 110, 10)
    check(at[2].x == 60 and at[2].y == 0 and at[1].h == 30, "two fit in the first row, as high as the higher one")
    check(at[3].x == 0 and at[3].y == 30 and h == 50, "the third goes below")
    at, h = flow({ { w = 500, h = 10 } }, 110, 10)
    check(at[1].x == 0 and h == 10, "one that is too wide still gets a row")
    at, h = flow({}, 110, 10)
    check(#at == 0 and h == 0, "nothing takes no room")

    local Loading = require("apps/kos/ui/loading")
    local ffi, w, h = require("ffi"), 9, 7
    local ink = ffi.new("uint8_t[?]", w * h)
    ink[3 * w + 4] = 255
    local edge = Loading.edge(ink, w, h, 2)
    check(edge[3 * w + 4] == 0 and edge[3 * w + 5] == 170 and edge[3 * w + 6] == 85 and edge[3 * w + 7] == 0, "the line goes round the letter, less the further away")
    check(edge[2 * w + 4] == edge[4 * w + 4] and edge[2 * w + 5] == edge[4 * w + 3], "the same on all sides")
    local map, side = Loading.map(7)
    check(side == 128 and Loading.map(7 + 64) == map and Loading.map(8) ~= map, "64 frames, then from the beginning")
    check(Loading.says("Loading…") and Loading.says("Thinking… (tap to stop)") and not Loading.says("Done."), "a text that says that it waits")

    local LatexArt = require("apps/kos/latexart")
    check(LatexArt.unicode("$\\mathrm{two\\ slits}$") == "two slits", "\\mathrm keeps only its text")
    check(LatexArt.unicode("$t = 1\\,s, \\quad E = 2$") == "t = 1 s,    E = 2", "spaces of LaTeX are spaces: " .. LatexArt.unicode("$t = 1\\,s, \\quad E = 2$"))
    local s = LatexArt.scene{ xmin = -1, xmax = 1, ymin = -1, ymax = 1, equal = true }
    local x, y = s:toPixel(1, 1, 400, 200)
    check(x == 300 and y == 0, "an equal scene is not stretched")
end

if arg and arg[0] and arg[0]:find("uiparts_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
