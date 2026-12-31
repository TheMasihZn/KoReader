-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
LaTeX command -> Unicode symbol compiler. A port of Main.Stringer from src/Main.java.

    latexsym.compile("\\alpha \\leq \\beta")        --> "α ≤ β"
    latexsym.compile("\\linev\\lineh[3]\\ground")    --> "¦---⏚"

\name is replaced by its symbol; unknown commands are left as they are.
\space[n], \linev[n] and \lineh[n] repeat their symbol n times.
Pure Lua (5.1 / LuaJIT / 5.4).
]]

local M = {}

-- Same order and values as Main.Keywords.Symbols.
M.SYMBOLS = {
    { "leq", "≤" }, { "geq", "≥" }, { "neq", "≠" }, { "approx", "≈" }, { "times", "×" },
    { "div", "÷" }, { "pm", "±" }, { "cdot", "·" }, { "circ", "°" }, { "prime", "′" },
    { "cdots", "···" }, { "infty", "∞" }, { "neg", "¬" }, { "wedge", "∧" }, { "vee", "∨" },
    { "supset", "⊃" }, { "forall", "∀" }, { "in", "∈" }, { "rightarrow", "→" }, { "subset", "⊂" },
    { "exists", "∃" }, { "notin", "∉" }, { "Rightarrow", "⇒" }, { "cup", "∪" }, { "cap", "∩" },
    { "mid", "|" }, { "Leftrightarrow", "⇔" },
    { "dot a", "ȧ" }, { "hat a", "â" }, { "bar a", "ā" }, { "tilde a", "ã" },
    { "alpha", "α" }, { "beta", "β" }, { "gamma", "γ" }, { "delta", "δ" }, { "epsilon", "ε" },
    { "zeta", "ζ" }, { "eta", "η" }, { "varepsilon", "ε" }, { "theta", "θ" }, { "iota", "ι" },
    { "kappa", "κ" }, { "vartheta", "θ" }, { "lambda", "λ" }, { "mu", "μ" }, { "nu", "ν" },
    { "xi", "ξ" }, { "pi", "π" }, { "rho", "ρ" }, { "sigma", "σ" }, { "tau", "τ" },
    { "upsilon", "υ" }, { "phi", "φ" }, { "chi", "χ" }, { "psi", "ψ" }, { "omega", "ω" },
    { "Gamma", "Γ" }, { "Delta", "Δ" }, { "Theta", "Θ" }, { "Lambda", "Λ" }, { "Xi", "Ξ" },
    { "Pi", "Π" }, { "Sigma", "Σ" }, { "Upsilon", "Υ" }, { "Phi", "Φ" }, { "Psi", "Ψ" },
    { "Omega", "Ω" },
    { "resistance", "w" }, { "inductor", "ω" }, { "capacitor", "⊣⊢" }, { "vsource", "⏲" },
    { "ground", "⏚" }, { "voltmeter", "V" }, { "ammeter", "A" }, { "lineh", "-" },
    { "linev", "¦" }, { "diodel", "⭅" }, { "dioder", "⭆" }, { "space", " " },
}

M.LOOKUP = {}
for _, s in ipairs(M.SYMBOLS) do M.LOOKUP[s[1]] = s[2] end

local REPEATABLE = { space = true, linev = true, lineh = true }

--- Replaces every \command (optionally \command[n]) in input.
function M.compile(input)
    local out, pos = {}, 1
    while true do
        -- a backslash followed by ASCII letters only, so "\vsource\ground" is two commands
        local s, e, name = input:find("\\([A-Za-z]+)", pos)
        if not s then break end
        out[#out + 1] = input:sub(pos, s - 1)
        local count
        local cs, ce, digits = input:find("^%[(%d+)%]", e + 1)
        if cs then count = tonumber(digits); e = ce end
        local repl = M.LOOKUP[name]
        if count and REPEATABLE[name] then
            repl = string.rep(M.LOOKUP[name], count)
        end
        out[#out + 1] = repl or ("\\" .. name)
        pos = e + 1
    end
    out[#out + 1] = input:sub(pos)
    return table.concat(out)
end

--- Reference table "\name  symbol", one per line.
function M.cheatsheet()
    local lines = {}
    for _, s in ipairs(M.SYMBOLS) do
        if not s[1]:find(" ", 1, true) then
            lines[#lines + 1] = string.format("%-16s %s", "\\" .. s[1], s[2])
        end
    end
    return table.concat(lines, "\n")
end

return M
