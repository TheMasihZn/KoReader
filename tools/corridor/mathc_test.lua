-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Stand-alone tests for frontend/apps/kos/mathc.lua and plugins/formulas.koplugin/masterplan.formulas.
Runs on stock Lua 5.1-5.4 or LuaJIT without KOReader:

    lua tools/corridor/mathc_test.lua    (from D:\koreader-kos)
]]

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local function near(a, b, rel, msg)
    rel = rel or 1e-6
    local ok = type(a) == "number" and type(b) == "number"
        and (math.abs(a - b) <= rel * math.max(1e-300, math.abs(b)))
    check(ok, (msg or "near") .. string.format(" (got %s, expected %s)", tostring(a), tostring(b)))
end

local Mathc = dofile("frontend/apps/kos/mathc.lua")

-- 1. Parsing, precedence, unary minus, parentheses preservation ----------------
do
    local ast = assert(Mathc.parseExpr("2 + 3·4 − (1 + 1)²"))
    check(ast.kind == "binop" and ast.op == "-", "top op is minus")
    local sys = assert(Mathc.compile("x = 2 + 3·4 − (1 + 1)²"))
    local vals, errs = sys:eval()
    check(next(errs) == nil, "no eval errors")
    near(vals.x, 10, 1e-12, "2 + 3*4 - (1+1)^2 = 10")

    -- Right-associative power: 2^3^2 = 2^9 = 512
    local p = assert(Mathc.compile("y = 2^3^2"))
    near(p:eval().y, 512, 1e-12, "power right-associative")

    -- Unary minus binds looser than power: -3^2 = -9
    local u = assert(Mathc.compile("z = -3^2"))
    near(u:eval().z, -9, 1e-12, "-3^2 = -9")

    -- Parentheses kept in AST for faithful rendering
    local pa = assert(Mathc.parseExpr("(a + b) · c"))
    check(pa.left.kind == "paren", "parens kept in AST")
    check(Mathc.unicode(pa) == "(a + b)·c", "unicode preserves parens: " .. Mathc.unicode(pa))
end

-- 2. Unicode superscripts, √, functions, UTF-8 + subscript identifiers ---------
do
    local s = assert(Mathc.compile([[
        a₁ = 10⁻²¹ [GUESS]
        b = √(16) + sqrt(9) [KNOWN PHYSICS]
        l1 = log₁₀(1000) + log10(100) [KNOWN PHYSICS]
        l2 = log₂(8) + ln(exp(2)) [KNOWN PHYSICS]
        m = min(3, 1, 5) + max(2, 7) + abs(−4) + floor(2.9) + ceil(2.1) [KNOWN PHYSICS]
        t = sin(0) + cos(0) + tan(0) [KNOWN PHYSICS]
    ]]))
    local v, e = s:eval()
    check(next(e) == nil, "no errors on unicode/functions")
    near(v["a₁"], 1e-21, 1e-12, "10⁻²¹")
    near(v.b, 7, 1e-12, "√(16) + sqrt(9) = 7")
    near(v.l1, 5, 1e-12, "log₁₀(1000) + log10(100) = 5")
    near(v.l2, 5, 1e-12, "log₂(8) + ln(exp(2)) = 5")
    near(v.m, 1 + 7 + 4 + 2 + 3, 1e-12, "min/max/abs/floor/ceil")
    near(v.t, 1, 1e-12, "sin/cos/tan")
end

-- 3. ð_t and Σ parse cleanly and return clear "not yet" errors -----------------
do
    local s = assert(Mathc.compile([[
        x = 5 [GUESS]
        dx = ð_t(x) [MASIH HYPOTHESIS]
        tot = Σ(x) [MASIH HYPOTHESIS]
    ]]))
    local v, e = s:eval()
    check(v.dx == nil and e.dx and e.dx:find("not yet", 1, true), "ð_t reports not yet: " .. tostring(e.dx))
    check(v.tot == nil and e.tot and e.tot:find("not yet", 1, true), "Σ reports not yet: " .. tostring(e.tot))
    local tex = Mathc.systemLatex(s)
    check(tex:find("\\eth_t", 1, true) ~= nil, "ð_t renders to LaTeX")
    check(tex:find("\\sum", 1, true) ~= nil, "Σ renders to LaTeX")
end

-- 4. LaTeX rendering: ·(1/x) -> \frac{1}{x}, \mathrm with escaped _ ------------
do
    local ast = assert(Mathc.parseExpr("Energy_per_bit·(1/Speed_of_light²)"))
    local tex = Mathc.latex(ast)
    check(tex:find("\\frac{1}{", 1, true) ~= nil, "·(1/x) renders as \\frac{1}{...}: " .. tex)
    check(tex:find("\\mathrm{Energy\\_per\\_bit}", 1, true) ~= nil, "underscore escaped in \\mathrm: " .. tex)
    check(tex:find("\\mathrm{Speed\\_of\\_light}^{2}", 1, true) ~= nil, "superscript power in LaTeX: " .. tex)
end

-- 5. Topological sort, redefinition error, cycle detection, non-finite ---------
do
    -- Defined out of order: C depends on B, B depends on A
    local s = assert(Mathc.compile([[
        C = B · 2
        B = A + 3
        A = 4
    ]]))
    check(s.order[1].name == "A" and s.order[2].name == "B" and s.order[3].name == "C", "topological order A -> B -> C")
    near(s:eval().C, 14, 1e-12, "out-of-order eval")

    -- Override input live
    near(s:eval({ A = 10 }).C, 26, 1e-12, "live override A=10 -> C=26")

    -- Cycle error
    local cyc, cerr = Mathc.compile("A = B + 1\nB = A + 1")
    check(cyc == nil and cerr and cerr:find("cycle", 1, true), "cycle detected: " .. tostring(cerr))

    -- Redefinition error
    local dup, derr = Mathc.compile("A = 1\nA = 2")
    check(dup == nil and derr and derr:find("redefinition", 1, true), "redefinition detected: " .. tostring(derr))

    -- Division by zero / non-finite reported
    local nf = assert(Mathc.compile("x = 0\ny = 1 / x\nz = ln(-1)"))
    local _, nfe = nf:eval()
    check(nfe.y and nfe.y:find("zero", 1, true), "division by zero reported")
    check(nfe.z and nfe.z:find("non-finite", 1, true), "ln(-1) non-finite reported")
end

-- 6. Inputs/outputs and fractal subsystem zoom ---------------------------------
do
    local sys = Mathc.parse([[
        a = 2 [GUESS]
        b = 3 [GUESS]
        unused = 99 [GUESS]
        sum_ab = a + b [KNOWN PHYSICS]
        doubled = sum_ab · 2 + free_x [KNOWN PHYSICS]
    ]])
    local ins = Mathc.inputs(sys)
    check(#ins == 4, "3 defined defaults + 1 free input, got " .. #ins)
    local found_free = false
    for _, inp in ipairs(ins) do
        if inp.name == "free_x" and inp.free then found_free = true end
    end
    check(found_free, "free_x detected as free input")

    local sub = assert(Mathc.subsystem(sys, "sum_ab"))
    check(sub.by_name.a and sub.by_name.b and sub.by_name.sum_ab, "subsystem keeps a, b, sum_ab")
    check(not sub.by_name.unused and not sub.by_name.doubled, "subsystem drops unrelated defs")
    local sc = assert(Mathc.compile(sub))
    near(sc:eval().sum_ab, 5, 1e-12, "subsystem evaluates cleanly")
end

-- 7. Landauer numbers & shipped masterplan.formulas ----------------------------
do
    local f = assert(io.open("plugins/formulas.koplugin/masterplan.formulas", "rb"))
    local src = f:read("*a")
    f:close()
    local doc = Mathc.parse(src)
    check(doc.sections and #doc.sections == 5, "masterplan.formulas has 5 sections, got " .. tostring(doc.sections and #doc.sections))

    -- Landauer section
    local landauer = assert(Mathc.compile(doc.sections[1]))
    local lv, le = landauer:eval()
    check(next(le) == nil, "Landauer has no errors")
    near(lv.Energy_per_bit, 2.87096e-21, 1e-3, "Landauer Energy_per_bit ≈ 2.9e-21 J at 300 K")
    near(lv.Mass_per_bit, 3.19438e-35, 1e-3, "Landauer Mass_per_bit ≈ 3.2e-35 g at 300 K")
    check(landauer.by_name.Temperature.label == "GUESS", "Temperature labelled GUESS")
    check(landauer.by_name.Energy_per_bit.label == "KNOWN PHYSICS", "Energy_per_bit labelled KNOWN PHYSICS")

    -- S1, S3, S4, S6 all compile and evaluate cleanly
    for i = 2, #doc.sections do
        local sec = doc.sections[i]
        local c, err = Mathc.compile(sec)
        check(c ~= nil, "section '" .. sec.title .. "' compiles: " .. tostring(err))
        if c then
            local vals, errs = c:eval()
            check(next(errs) == nil, "section '" .. sec.title .. "' evaluates without error")
            check(next(vals) ~= nil, "section '" .. sec.title .. "' produces values")
        end
    end

    -- The shipped formulas are the master plan's own (masterPlan.md v0.1, Level 3)
    local s1 = assert(Mathc.compile(doc.sections[2]))
    local s1v = s1:eval()
    near(s1v.Stored_fraction, (0.1 + 0.9 / 4) / 9, 1e-12, "S1: plan formula ((1−O)+O·(1/N))·(1/D)")
    check(s1.by_name.Stored_fraction.label == "MASIH HYPOTHESIS", "S1 model labelled MASIH HYPOTHESIS")
    check(s1.by_name.Overlap.label == "GUESS", "S1 example input labelled GUESS")

    -- S3: isotropic source, I = N·P/(4π r²); spreading the same power keeps the level
    local s3 = assert(Mathc.compile(doc.sections[3]))
    local s3v = s3:eval()
    local intensity = 2 * 0.0005 / (4 * math.pi * 9)
    near(s3v.Sound_level, 10 * math.log(intensity / 1e-12, 10), 1e-9, "S3: Sound_level from the plan formula")
    near(s3v.Sound_level_new, s3v.Sound_level, 1e-9, "S3: same total power over more speakers, same level")

    -- S4: floor of the available height over the scaled item height
    local s4v = assert(Mathc.compile(doc.sections[4])):eval()
    check(s4v.Items_per_page == math.floor(2176 / (90 * 40 / 30)), "S4: Items_per_page = floor(...) = 18")

    -- S6: Distance_to_limit = (Measured − Landauer)·(1/Landauer)
    local s6v = assert(Mathc.compile(doc.sections[5])):eval()
    local landauer_min = 8000000 * 1.380649e-23 * 300 * math.log(2)
    near(s6v.Distance_to_limit, (3.85 * 0.5 * 0.001 - landauer_min) / landauer_min, 1e-9, "S6: plan's Distance_to_limit")
end

print(string.format("mathc_test: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
