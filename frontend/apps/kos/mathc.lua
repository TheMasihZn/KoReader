-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Math compiler for UniOS (.formulas files).

Pure Lua (Lua 5.1-5.4 / LuaJIT), no UI dependencies, no load()/loadstring().
Compiles human-readable formula systems into:
  * ASTs (keeping parentheses for faithful rendering)
  * Closure-based evaluators in topological order
  * LaTeX source (converting ·(1/x) -> \frac{1}{x}, escaping multi-char names in \mathrm{...})
  * Readable Unicode text
  * Self-similar subsystems: Mathc.subsystem(sys, name) returns the closed subset of definitions
    that `name` depends on, so every derived variable opens the exact same kind of formula page.

Labels ([KNOWN PHYSICS], [MASIH HYPOTHESIS], [GUESS], ...) are parsed and preserved verbatim.
Computing a formula evaluates what the formula says; it never proves a hypothesis.
]]

local Mathc = {}

---------------------------------------------------------------------------
-- Built-in physical & mathematical constants (labelled KNOWN PHYSICS)
---------------------------------------------------------------------------

Mathc.CONSTANTS = {
    -- SI-2019 exact defining constants
    k_B = { value = 1.380649e-23,   unit = "J/K",          label = "KNOWN PHYSICS", source = "SI-2019 exact" },
    h   = { value = 6.62607015e-34, unit = "J·s",          label = "KNOWN PHYSICS", source = "SI-2019 exact" },
    c   = { value = 299792458,      unit = "m/s",          label = "KNOWN PHYSICS", source = "SI-2019 exact" },
    e   = { value = 1.602176634e-19, unit = "C",           label = "KNOWN PHYSICS", source = "SI-2019 exact" },
    N_A = { value = 6.02214076e23,  unit = "1/mol",        label = "KNOWN PHYSICS", source = "SI-2019 exact" },
    -- CODATA measured constant
    G   = { value = 6.67430e-11,    unit = "m³/(kg·s²)",   label = "KNOWN PHYSICS", source = "CODATA measured" },
    -- Mathematical constant
    ["π"] = { value = math.pi,      unit = "1",            label = "KNOWN PHYSICS", source = "exact" },
    pi    = { value = math.pi,      unit = "1",            label = "KNOWN PHYSICS", source = "exact" },
    -- Readable aliases matching master-plan descriptive names
    Boltzmann_constant = { value = 1.380649e-23,   unit = "J/K",        label = "KNOWN PHYSICS", source = "SI-2019 exact (k_B)" },
    Planck_constant    = { value = 6.62607015e-34, unit = "J·s",        label = "KNOWN PHYSICS", source = "SI-2019 exact (h)" },
    Speed_of_light     = { value = 299792458,      unit = "m/s",        label = "KNOWN PHYSICS", source = "SI-2019 exact (c)" },
    Elementary_charge  = { value = 1.602176634e-19, unit = "C",         label = "KNOWN PHYSICS", source = "SI-2019 exact (e)" },
    Avogadro_constant  = { value = 6.02214076e23,  unit = "1/mol",      label = "KNOWN PHYSICS", source = "SI-2019 exact (N_A)" },
    Gravitational_constant = { value = 6.67430e-11, unit = "m³/(kg·s²)", label = "KNOWN PHYSICS", source = "CODATA measured (G)" },
}

---------------------------------------------------------------------------
-- Built-in functions
---------------------------------------------------------------------------

local LOG10 = math.log(10)
local LOG2 = math.log(2)

local FUNCTIONS = {
    log10 = { arity = 1, fn = function(x) return math.log(x) / LOG10 end },
    ["log₁₀"] = { arity = 1, fn = function(x) return math.log(x) / LOG10 end },
    ln    = { arity = 1, fn = math.log },
    log2  = { arity = 1, fn = function(x) return math.log(x) / LOG2 end },
    ["log₂"] = { arity = 1, fn = function(x) return math.log(x) / LOG2 end },
    exp   = { arity = 1, fn = math.exp },
    sqrt  = { arity = 1, fn = math.sqrt },
    floor = { arity = 1, fn = math.floor },
    ceil  = { arity = 1, fn = math.ceil },
    abs   = { arity = 1, fn = math.abs },
    min   = { arity = -1, fn = math.min }, -- 1+ args
    max   = { arity = -1, fn = math.max }, -- 1+ args
    sin   = { arity = 1, fn = math.sin },
    cos   = { arity = 1, fn = math.cos },
    tan   = { arity = 1, fn = math.tan },
    tanh  = { arity = 1, fn = function(x) return 1 - 2 / (math.exp(2 * x) + 1) end },
    atan2 = { arity = 2, fn = math.atan2 or math.atan },
    sign  = { arity = 1, fn = function(x) return x > 0 and 1 or x < 0 and -1 or 0 end },
    mod   = { arity = 2, fn = function(a, b) return a % b end },
    ["if"] = { arity = 3, fn = function(yes, a, b) if yes ~= 0 then return a end return b end }, -- if(a < b, this, otherwise)
}
Mathc.FUNCTIONS = FUNCTIONS -- a name here is a function in every formula (apps/kos/formulafield.lua uses them too)

-- Operators parsed into the AST that explicitly report "not yet" on evaluation.
local UNIMPLEMENTED_OPS = {
    ["ð_t"] = "ð_t needs a time series / list: not yet",
    ["ðₜ"]  = "ð_t needs a time series / list: not yet",
    ["Σ"]   = "Σ needs a time series / list: not yet",
}

---------------------------------------------------------------------------
-- UTF-8 helpers & superscript/subscript tables
---------------------------------------------------------------------------

local SUP_TO_ASCII = {
    ["⁰"] = "0", ["¹"] = "1", ["²"] = "2", ["³"] = "3", ["⁴"] = "4",
    ["⁵"] = "5", ["⁶"] = "6", ["⁷"] = "7", ["⁸"] = "8", ["⁹"] = "9",
    ["⁺"] = "+", ["⁻"] = "-",
}

local ASCII_TO_SUP = {
    ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴",
    ["5"] = "⁵", ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹",
    ["+"] = "⁺", ["-"] = "⁻",
}

local SUB_CHARS = {
    ["₀"] = true, ["₁"] = true, ["₂"] = true, ["₃"] = true, ["₄"] = true,
    ["₅"] = true, ["₆"] = true, ["₇"] = true, ["₈"] = true, ["₉"] = true,
    ["₊"] = true, ["₋"] = true, ["ᵢ"] = true, ["ⱼ"] = true, ["ₙ"] = true,
    ["ₓ"] = true, ["ₜ"] = true,
}

--- Return the UTF-8 character starting at byte index i, and the next byte index.
local function utf8Next(s, i)
    local b = s:byte(i)
    if not b then return nil, i end
    local len = 1
    if b >= 0xF0 then len = 4
    elseif b >= 0xE0 then len = 3
    elseif b >= 0xC0 then len = 2
    end
    return s:sub(i, i + len - 1), i + len
end

local function isSpace(ch)
    return ch == " " or ch == "\t" or ch == "\r" or ch == "\n" or ch == "\194\160"
end

local function isAsciiDigit(ch)
    return #ch == 1 and ch >= "0" and ch <= "9"
end

local function isAsciiLetter(ch)
    return #ch == 1 and ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z"))
end

-- Non-ASCII UTF-8 letters (Greek, ð, Σ, etc.), excluding operators, superscripts, and √.
local SPECIAL_NON_IDENT = {
    ["−"] = true, -- U+2212 minus
    ["·"] = true, -- U+00B7 middle dot
    ["×"] = true, -- U+00D7 multiplication sign
    ["√"] = true, -- U+221A square root
    ["÷"] = true, -- U+00F7 division
}

local function isIdentStart(ch)
    if not ch then return false end
    if isAsciiLetter(ch) or ch == "_" then return true end
    if #ch > 1 then
        if SPECIAL_NON_IDENT[ch] or SUP_TO_ASCII[ch] or SUB_CHARS[ch] then return false end
        return true
    end
    return false
end

local function isIdentPart(ch)
    if not ch then return false end
    if isIdentStart(ch) or isAsciiDigit(ch) or SUB_CHARS[ch] then return true end
    return false
end

---------------------------------------------------------------------------
-- Tokenizer
---------------------------------------------------------------------------

local function tokenize(src)
    local tokens = {}
    local i, n = 1, #src

    while i <= n do
        local ch, next_i = utf8Next(src, i)
        if isSpace(ch) then
            i = next_i
        elseif SUP_TO_ASCII[ch] then
            -- Collect contiguous Unicode superscript characters as one SUP token
            local buf = { SUP_TO_ASCII[ch] }
            local raw = { ch }
            i = next_i
            while i <= n do
                local c2, ni2 = utf8Next(src, i)
                if SUP_TO_ASCII[c2] then
                    buf[#buf + 1] = SUP_TO_ASCII[c2]
                    raw[#raw + 1] = c2
                    i = ni2
                else
                    break
                end
            end
            local num_str = table.concat(buf)
            local val = tonumber(num_str)
            if not val then
                return nil, "invalid superscript exponent '" .. table.concat(raw) .. "'"
            end
            tokens[#tokens + 1] = { type = "SUP", value = val, raw = table.concat(raw) }
        elseif isAsciiDigit(ch) or (ch == "." and i < n and isAsciiDigit(src:sub(i + 1, i + 1))) then
            local start = i
            while i <= n and isAsciiDigit(src:sub(i, i)) do i = i + 1 end
            if i <= n and src:sub(i, i) == "." then
                i = i + 1
                while i <= n and isAsciiDigit(src:sub(i, i)) do i = i + 1 end
            end
            if i <= n and (src:sub(i, i) == "e" or src:sub(i, i) == "E") then
                local save = i
                i = i + 1
                if i <= n and (src:sub(i, i) == "+" or src:sub(i, i) == "-") then i = i + 1 end
                local exp_start = i
                while i <= n and isAsciiDigit(src:sub(i, i)) do i = i + 1 end
                if i == exp_start then
                    i = save -- not actually scientific notation
                end
            end
            local raw = src:sub(start, i - 1)
            local val = tonumber(raw)
            if not val then return nil, "invalid number '" .. raw .. "'" end
            tokens[#tokens + 1] = { type = "NUM", value = val, raw = raw }
        elseif ch == "+" then
            tokens[#tokens + 1] = { type = "OP", op = "+", raw = "+" }
            i = next_i
        elseif ch == "-" or ch == "−" then
            tokens[#tokens + 1] = { type = "OP", op = "-", raw = ch }
            i = next_i
        elseif ch == "*" or ch == "·" or ch == "×" then
            tokens[#tokens + 1] = { type = "OP", op = "*", raw = ch }
            i = next_i
        elseif ch == "/" or ch == "÷" then
            tokens[#tokens + 1] = { type = "OP", op = "/", raw = ch }
            i = next_i
        elseif ch == "<" or ch == ">" then
            tokens[#tokens + 1] = { type = "OP", op = ch, raw = ch }
            i = next_i
        elseif ch == "^" then
            tokens[#tokens + 1] = { type = "OP", op = "^", raw = "^" }
            i = next_i
        elseif ch == "√" then
            tokens[#tokens + 1] = { type = "SQRT", raw = "√" }
            i = next_i
        elseif ch == "(" then
            tokens[#tokens + 1] = { type = "LPAREN", raw = "(" }
            i = next_i
        elseif ch == ")" then
            tokens[#tokens + 1] = { type = "RPAREN", raw = ")" }
            i = next_i
        elseif ch == "," then
            tokens[#tokens + 1] = { type = "COMMA", raw = "," }
            i = next_i
        elseif isIdentStart(ch) then
            local start = i
            i = next_i
            while i <= n do
                local c2, ni2 = utf8Next(src, i)
                if isIdentPart(c2) then
                    i = ni2
                else
                    break
                end
            end
            local name = src:sub(start, i - 1)
            tokens[#tokens + 1] = { type = "IDENT", name = name, raw = name }
        else
            return nil, "unexpected character '" .. ch .. "' at position " .. i
        end
    end
    tokens[#tokens + 1] = { type = "EOF" }
    return tokens
end

---------------------------------------------------------------------------
-- Recursive-descent parser (parentheses preserved in AST)
---------------------------------------------------------------------------

function Mathc.parseExpr(src)
    local tokens, err = tokenize(src)
    if not tokens then return nil, err end
    local pos = 1

    local function peek() return tokens[pos] end
    local function consume()
        local t = tokens[pos]
        pos = pos + 1
        return t
    end

    local parseAdd

    local function parsePrimary()
        local t = peek()
        if t.type == "NUM" then
            consume()
            return { kind = "num", value = t.value, raw = t.raw }
        elseif t.type == "LPAREN" then
            consume()
            local inner, e = parseAdd()
            if not inner then return nil, e end
            if peek().type ~= "RPAREN" then
                return nil, "expected ')'"
            end
            consume()
            return { kind = "paren", expr = inner }
        elseif t.type == "SQRT" then
            consume()
            local arg, e
            if peek().type == "LPAREN" then
                consume()
                arg, e = parseAdd()
                if not arg then return nil, e end
                if peek().type ~= "RPAREN" then return nil, "expected ')' after √(" end
                consume()
            else
                -- Tight binding for √x or √2
                arg, e = parsePrimary()
                if not arg then return nil, e end
            end
            return { kind = "call", name = "sqrt", raw_name = "√", args = { arg } }
        elseif t.type == "IDENT" then
            consume()
            if peek().type == "LPAREN" then
                consume()
                local args = {}
                if peek().type ~= "RPAREN" then
                    while true do
                        local arg, e = parseAdd()
                        if not arg then return nil, e end
                        args[#args + 1] = arg
                        if peek().type == "COMMA" then
                            consume()
                        else
                            break
                        end
                    end
                end
                if peek().type ~= "RPAREN" then
                    return nil, "expected ')' after arguments to " .. t.name
                end
                consume()
                return { kind = "call", name = t.name, raw_name = t.name, args = args }
            elseif UNIMPLEMENTED_OPS[t.name] then
                -- Bare Σ or ð_t followed by an expression (e.g., Σ x) or standalone
                local nxt = peek()
                if nxt.type == "IDENT" or nxt.type == "NUM" or nxt.type == "SQRT" then
                    local arg, e = parsePrimary()
                    if not arg then return nil, e end
                    return { kind = "call", name = t.name, raw_name = t.name, args = { arg } }
                end
                return { kind = "call", name = t.name, raw_name = t.name, args = {} }
            end
            return { kind = "var", name = t.name }
        else
            return nil, "unexpected token '" .. tostring(t.raw or t.type) .. "'"
        end
    end

    local function parsePower()
        local base, e = parsePrimary()
        if not base then return nil, e end
        -- Postfix Unicode superscripts (e.g., x², 10⁻²¹)
        while peek().type == "SUP" do
            local sup = consume()
            base = {
                kind = "binop",
                op = "^",
                raw_op = sup.raw,
                superscript = true,
                left = base,
                right = { kind = "num", value = sup.value, raw = tostring(sup.value) },
            }
        end
        -- Right-associative caret power: a ^ b ^ c = a ^ (b ^ c)
        if peek().type == "OP" and peek().op == "^" then
            local tok = consume()
            local exp_node, e2
            if peek().type == "OP" and (peek().op == "-" or peek().op == "+") then
                local utok = consume()
                local sub, e3 = parsePower()
                if not sub then return nil, e3 end
                exp_node = { kind = "unary", op = utok.op, raw_op = utok.raw, expr = sub }
            else
                exp_node, e2 = parsePower()
                if not exp_node then return nil, e2 end
            end
            return { kind = "binop", op = "^", raw_op = tok.raw, left = base, right = exp_node }
        end
        return base
    end

    local function parseUnary()
        local t = peek()
        if t.type == "OP" and (t.op == "-" or t.op == "+") then
            consume()
            local expr, e = parseUnary()
            if not expr then return nil, e end
            return { kind = "unary", op = t.op, raw_op = t.raw, expr = expr }
        end
        return parsePower()
    end

    local function parseMul()
        local left, e = parseUnary()
        if not left then return nil, e end
        while peek().type == "OP" and (peek().op == "*" or peek().op == "/") do
            local tok = consume()
            local right, e2 = parseUnary()
            if not right then return nil, e2 end
            left = { kind = "binop", op = tok.op, raw_op = tok.raw, left = left, right = right }
        end
        return left
    end

    local parseSum
    parseAdd = function() -- a < b and a > b are 1 or 0
        local left, e = parseSum()
        if not left then return nil, e end
        if peek().type == "OP" and (peek().op == "<" or peek().op == ">") then
            local tok = consume()
            local right, e2 = parseSum()
            if not right then return nil, e2 end
            left = { kind = "binop", op = tok.op, raw_op = tok.raw, left = left, right = right }
        end
        return left
    end

    parseSum = function()
        local left, e = parseMul()
        if not left then return nil, e end
        while peek().type == "OP" and (peek().op == "+" or peek().op == "-") do
            local tok = consume()
            local right, e2 = parseMul()
            if not right then return nil, e2 end
            left = { kind = "binop", op = tok.op, raw_op = tok.raw, left = left, right = right }
        end
        return left
    end

    local ast, perr = parseAdd()
    if not ast then return nil, perr end
    if peek().type ~= "EOF" then
        return nil, "unexpected trailing token '" .. tostring(peek().raw or peek().type) .. "'"
    end
    return ast
end

---------------------------------------------------------------------------
-- Plain number detection (inputs with defaults) & dependency extraction
---------------------------------------------------------------------------

--- Returns the numeric value if `ast` is a plain number literal (or unary -/+ on one).
function Mathc.plainNumber(ast)
    if not ast then return nil end
    if ast.kind == "num" then return ast.value end
    if ast.kind == "unary" and ast.expr and ast.expr.kind == "num" then
        return ast.op == "-" and -ast.expr.value or ast.expr.value
    end
    return nil
end

--- Collects variable names referenced in `ast` (in order of first appearance).
function Mathc.deps(ast)
    local seen, list = {}, {}
    local function walk(node)
        if not node then return end
        if node.kind == "var" then
            if not seen[node.name] then
                seen[node.name] = true
                list[#list + 1] = node.name
            end
        elseif node.kind == "paren" or node.kind == "unary" then
            walk(node.expr)
        elseif node.kind == "binop" then
            walk(node.left)
            walk(node.right)
        elseif node.kind == "call" and node.name ~= "last" then -- last(u) is u of the frame before: no circle
            for _, arg in ipairs(node.args) do walk(arg) end
        end
    end
    walk(ast)
    return list
end

---------------------------------------------------------------------------
-- Document parser (.formulas file -> sections & systems)
---------------------------------------------------------------------------

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Strip `% ...` comment from a line.
local function stripComment(line)
    local p = line:find("%%")
    if p then return line:sub(1, p - 1) end
    return line
end

--- Parse a `.formulas` string into a system (or list of systems when `# Section` is used).
-- Returns `doc = { sections = { sys1, ... }, all = merged_sys, errors = { ... } }`.
-- Also `Mathc.parse(text)` returns a single system (for single-section or whole-document use),
-- with `sys.sections` attached if sections were present.
function Mathc.parse(text)
    -- Strip optional lossless `---record ... ---` header (keeping metadata on the parsed system)
    local record_header
    local ok_rh, RH = pcall(require, "apps/kos/recordheader")
    if not ok_rh then ok_rh, RH = pcall(dofile, "frontend/apps/kos/recordheader.lua") end
    if ok_rh and RH and RH.split then
        local h, body = RH.split(text)
        if h then
            record_header = h
            text = body
        end
    end
    local sections = {}
    local current = nil
    local all_defs = {}
    local all_by_name = {}
    local errors = {}

    local function ensureSection(title)
        local sec = {
            title = title or "System",
            defs = {},
            by_name = {},
            notes = {},
            errors = {},
        }
        sections[#sections + 1] = sec
        current = sec
        return sec
    end

    local header_notes = {}
    local line_no = 0
    for raw_line in (text .. "\n"):gmatch("(.-)\r?\n") do
        line_no = line_no + 1
        local trimmed = trim(raw_line)
        if trimmed == "" then
            -- blank line
        elseif trimmed:sub(1, 1) == "%" then
            local note = trim(trimmed:sub(2))
            if note ~= "" then
                if current then
                    current.notes[#current.notes + 1] = note
                else
                    header_notes[#header_notes + 1] = note
                end
            end
        elseif trimmed:sub(1, 1) == "#" then
            local title = trim(trimmed:sub(2))
            ensureSection(title ~= "" and title or ("Section " .. (#sections + 1)))
        else
            if not current then ensureSection("System") end
            local code = trim(stripComment(raw_line))
            if code ~= "" then
                local eq = code:find("=", 1, true)
                if not eq then
                    local msg = string.format("line %d: expected 'Name = expr'", line_no)
                    current.errors[#current.errors + 1] = msg
                    errors[#errors + 1] = msg
                else
                    local lhs = trim(code:sub(1, eq - 1))
                    local rhs = trim(code:sub(eq + 1))
                    -- Extract optional trailing [LABEL] (and optional unit comment)
                    local label
                    local expr_part, lbl = rhs:match("^(.-)%s*%[([^%]]+)%]%s*$")
                    if lbl then
                        rhs = trim(expr_part)
                        label = trim(lbl)
                    end
                    -- Validate identifier name
                    local lhs_toks, lerr = tokenize(lhs)
                    if not lhs_toks or #lhs_toks ~= 2 or lhs_toks[1].type ~= "IDENT" then
                        local msg = string.format("line %d: invalid variable name '%s'%s", line_no, lhs, lerr and (" (" .. lerr .. ")") or "")
                        current.errors[#current.errors + 1] = msg
                        errors[#errors + 1] = msg
                    else
                        local name = lhs_toks[1].name
                        local ast, perr = Mathc.parseExpr(rhs)
                        if not ast then
                            local msg = string.format("line %d (%s): %s", line_no, name, perr)
                            current.errors[#current.errors + 1] = msg
                            errors[#errors + 1] = msg
                        else
                            local def = {
                                name = name,
                                expr_src = rhs,
                                ast = ast,
                                label = label,
                                line = line_no,
                                section = current.title,
                                default = Mathc.plainNumber(ast),
                                deps = Mathc.deps(ast),
                            }
                            if current.by_name[name] then
                                local msg = string.format("line %d: redefinition of '%s' (previously defined at line %d)",
                                    line_no, name, current.by_name[name].line)
                                current.errors[#current.errors + 1] = msg
                                errors[#errors + 1] = msg
                            else
                                current.defs[#current.defs + 1] = def
                                current.by_name[name] = def
                            end
                            if not all_by_name[name] then
                                all_defs[#all_defs + 1] = def
                                all_by_name[name] = def
                            end
                        end
                    end
                end
            end
        end
    end

    if #sections == 0 then ensureSection("System") end

    -- If there is only one section, return it directly with .sections = { self }.
    if #sections == 1 then
        local sys = sections[1]
        sys.sections = sections
        return sys
    end

    -- Multi-section document: return merged root system with .sections list
    return {
        title = sections[1].title,
        defs = all_defs,
        by_name = all_by_name,
        sections = sections,
        errors = errors,
    }
end

---------------------------------------------------------------------------
-- Inputs, outputs, and fractal subsystem zoom
---------------------------------------------------------------------------

--- Lists all inputs of a system: plain-number definitions (with defaults) AND free names.
function Mathc.inputs(sys)
    local list = {}
    local seen = {}
    -- 1) Defined plain-number inputs (in source order)
    for _, def in ipairs(sys.defs or {}) do
        if def.default ~= nil then
            seen[def.name] = true
            list[#list + 1] = {
                name = def.name,
                default = def.default,
                label = def.label,
                free = false,
                line = def.line,
            }
        end
    end
    -- 2) Free variables (referenced, not defined in system, not a known constant)
    for _, def in ipairs(sys.defs or {}) do
        for _, dep in ipairs(def.deps) do
            if not seen[dep] and not (sys.by_name and sys.by_name[dep]) and not Mathc.CONSTANTS[dep] then
                seen[dep] = true
                list[#list + 1] = {
                    name = dep,
                    default = nil,
                    label = nil,
                    free = true,
                }
            end
        end
    end
    return list
end

--- Lists all derived (non-plain-number) definitions of a system.
-- If compiled, returns them in topological order; otherwise in source order.
function Mathc.outputs(sys)
    local out = {}
    local defs = sys.order or sys.defs or {}
    for _, def in ipairs(defs) do
        if def.default == nil then
            out[#out + 1] = def
        end
    end
    return out
end

--- Fractal zoom: returns a new system containing only `name` and all transitive definitions it depends on.
function Mathc.subsystem(sys, name)
    if not sys or not sys.by_name or not sys.by_name[name] then
        return nil, "unknown variable '" .. tostring(name) .. "'"
    end
    local needed = {}
    local visiting = {}
    local function mark(v)
        if needed[v] or visiting[v] then return end
        local d = sys.by_name[v]
        if not d then return end
        visiting[v] = true
        for _, dep in ipairs(d.deps) do
            mark(dep)
        end
        visiting[v] = nil
        needed[v] = true
    end
    mark(name)

    local sub = {
        title = name,
        root = name,
        defs = {},
        by_name = {},
        errors = {},
    }
    -- Preserve original definition order
    for _, def in ipairs(sys.defs or {}) do
        if needed[def.name] then
            sub.defs[#sub.defs + 1] = def
            sub.by_name[def.name] = def
        end
    end
    return sub
end

---------------------------------------------------------------------------
-- Compiler: topological sort, cycle detection, closure evaluator (no load)
---------------------------------------------------------------------------

local function isFinite(x)
    return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function compileNode(node)
    if node.kind == "num" then
        local v = node.value
        return function(_env) return v end
    elseif node.kind == "paren" then
        return compileNode(node.expr)
    elseif node.kind == "var" then
        local name = node.name
        return function(env)
            local v = env.values[name]
            if v ~= nil then return v end
            if env.errors[name] then return nil, env.errors[name] end
            local c = Mathc.CONSTANTS[name]
            if c then return c.value end
            return nil, "missing input '" .. name .. "'"
        end
    elseif node.kind == "unary" then
        local sub = compileNode(node.expr)
        if node.op == "-" then
            return function(env)
                local v, e = sub(env)
                if not v then return nil, e end
                return -v
            end
        else
            return sub
        end
    elseif node.kind == "binop" then
        local lhs = compileNode(node.left)
        local rhs = compileNode(node.right)
        local op = node.op
        return function(env)
            local a, e1 = lhs(env)
            if a == nil then return nil, e1 end
            local b, e2 = rhs(env)
            if b == nil then return nil, e2 end
            local res
            if op == "+" then res = a + b
            elseif op == "-" then res = a - b
            elseif op == "*" then res = a * b
            elseif op == "/" then
                if b == 0 then return nil, "division by zero" end
                res = a / b
            elseif op == "^" then
                res = a ^ b
            elseif op == "<" then res = a < b and 1 or 0
            elseif op == ">" then res = a > b and 1 or 0
            else
                return nil, "unknown operator '" .. tostring(op) .. "'"
            end
            if not isFinite(res) then
                return nil, "non-finite result (" .. tostring(res) .. ")"
            end
            return res
        end
    elseif node.kind == "call" then
        local name = node.name
        if UNIMPLEMENTED_OPS[name] then
            local msg = UNIMPLEMENTED_OPS[name]
            return function(_env) return nil, msg end
        end
        local spec = FUNCTIONS[name]
        if not spec then
            return function(_env) return nil, "unknown function '" .. name .. "'" end
        end
        if spec.arity > 0 and #node.args ~= spec.arity then
            local msg = string.format("function '%s' expects %d argument(s), got %d", name, spec.arity, #node.args)
            return function(_env) return nil, msg end
        end
        if spec.arity == -1 and #node.args < 1 then
            local msg = string.format("function '%s' expects at least 1 argument", name)
            return function(_env) return nil, msg end
        end
        local compiled_args = {}
        for i, arg in ipairs(node.args) do
            compiled_args[i] = compileNode(arg)
        end
        local fn = spec.fn
        if #compiled_args == 1 then
            local a1 = compiled_args[1]
            return function(env)
                local v1, e = a1(env)
                if v1 == nil then return nil, e end
                local res = fn(v1)
                if not isFinite(res) then
                    return nil, name .. "(" .. tostring(v1) .. ") is non-finite"
                end
                return res
            end
        else
            local unpack_fn = table.unpack or unpack
            return function(env)
                local vals = {}
                for i, ca in ipairs(compiled_args) do
                    local v, e = ca(env)
                    if v == nil then return nil, e end
                    vals[i] = v
                end
                local res = fn(unpack_fn(vals))
                if not isFinite(res) then
                    return nil, name .. "() is non-finite"
                end
                return res
            end
        end
    end
    return function(_env) return nil, "unsupported AST node '" .. tostring(node.kind) .. "'" end
end

--- Compiles a parsed system (or source string) into an executable system.
-- Returns `compiled` on success, or `nil, err` on parse/redefinition/cycle errors.
function Mathc.compile(sys_or_src)
    local sys = type(sys_or_src) == "string" and Mathc.parse(sys_or_src) or sys_or_src
    if not sys then return nil, "no system" end
    if sys.errors and #sys.errors > 0 then
        return nil, table.concat(sys.errors, "; ")
    end

    -- Check for duplicate definitions (in case a system table was constructed manually)
    local by_name = {}
    for _, def in ipairs(sys.defs or {}) do
        if by_name[def.name] then
            return nil, string.format("redefinition of '%s'", def.name)
        end
        by_name[def.name] = def
    end

    -- Topological sort with cycle detection (DFS 3-color)
    local state = {} -- 1 = visiting, 2 = visited
    local stack = {}
    local order = {}

    local function visit(name)
        if state[name] == 2 then return true end
        if state[name] == 1 then
            local cyc = { name }
            for i = #stack, 1, -1 do
                cyc[#cyc + 1] = stack[i]
                if stack[i] == name then break end
            end
            -- reverse for readable direction
            local rev = {}
            for i = #cyc, 1, -1 do rev[#rev + 1] = cyc[i] end
            return false, "cycle detected: " .. table.concat(rev, " -> ")
        end
        local def = by_name[name]
        if not def then return true end -- constant or free input
        state[name] = 1
        stack[#stack + 1] = name
        for _, dep in ipairs(def.deps) do
            local ok, err = visit(dep)
            if not ok then return false, err end
        end
        stack[#stack] = nil
        state[name] = 2
        order[#order + 1] = def
        return true
    end

    for _, def in ipairs(sys.defs or {}) do
        local ok, err = visit(def.name)
        if not ok then return nil, err end
    end

    -- Compile each definition to a closure
    local fns = {}
    for _, def in ipairs(order) do
        fns[def.name] = compileNode(def.ast)
    end

    local compiled = {
        title = sys.title,
        root = sys.root,
        defs = sys.defs,
        by_name = by_name,
        order = order,
        fns = fns,
        notes = sys.notes,
        sections = sys.sections,
    }

    function compiled:eval(overrides)
        local env = { values = {}, errors = {} }
        if overrides then
            for k, v in pairs(overrides) do
                if type(v) == "number" then
                    if isFinite(v) then
                        env.values[k] = v
                    else
                        env.errors[k] = "non-finite input"
                    end
                elseif v ~= nil then
                    local num = tonumber(v)
                    if num and isFinite(num) then
                        env.values[k] = num
                    else
                        env.errors[k] = "invalid number '" .. tostring(v) .. "'"
                    end
                end
            end
        end
        for _, def in ipairs(self.order) do
            if env.values[def.name] == nil and env.errors[def.name] == nil then
                local val, err = self.fns[def.name](env)
                if val ~= nil then
                    if isFinite(val) then
                        env.values[def.name] = val
                    else
                        env.errors[def.name] = "non-finite result"
                    end
                else
                    env.errors[def.name] = err or "evaluation failed"
                end
            end
        end
        return env.values, env.errors
    end

    return compiled
end

---------------------------------------------------------------------------
-- Renderers: LaTeX and Unicode
---------------------------------------------------------------------------

local LATEX_FUNCS = {
    log10 = "\\log_{10}", ["log₁₀"] = "\\log_{10}",
    log2  = "\\log_{2}",  ["log₂"]  = "\\log_{2}",
    ln    = "\\ln",
    exp   = "\\exp",
    floor = "\\lfloor ", -- handled specially below
    ceil  = "\\lceil ",
    abs   = "|",
    min   = "\\min",
    max   = "\\max",
    sin   = "\\sin",
    cos   = "\\cos",
    tan   = "\\tan",
    ["ð_t"] = "\\eth_t",
    ["ðₜ"]  = "\\eth_t",
    ["Σ"]   = "\\sum",
}

local LATEX_SYMBOLS = {
    ["π"] = "\\pi",
    ["α"] = "\\alpha", ["β"] = "\\beta", ["γ"] = "\\gamma", ["δ"] = "\\delta",
    ["ε"] = "\\varepsilon", ["θ"] = "\\theta", ["λ"] = "\\lambda", ["μ"] = "\\mu",
    ["ρ"] = "\\rho", ["σ"] = "\\sigma", ["τ"] = "\\tau", ["φ"] = "\\phi", ["ω"] = "\\omega",
    ["Δ"] = "\\Delta", ["Σ"] = "\\Sigma", ["Ω"] = "\\Omega",
    k_B = "k_{\\mathrm{B}}",
    N_A = "N_{\\mathrm{A}}",
}

local function latexName(name)
    if LATEX_SYMBOLS[name] then return LATEX_SYMBOLS[name] end
    if #name == 1 then return name end
    local escaped = name:gsub("_", "\\_")
    return "\\mathrm{" .. escaped .. "}"
end

--- Detects a reciprocal expression `(1/x)` or `1/x`. Returns `x` node or nil.
local function reciprocalDenom(node)
    local inner = node
    if inner and inner.kind == "paren" then inner = inner.expr end
    if inner and inner.kind == "binop" and inner.op == "/"
            and inner.left.kind == "num" and inner.left.value == 1 then
        return inner.right
    end
    return nil
end

function Mathc.latex(ast)
    if not ast then return "" end
    local k = ast.kind
    if k == "num" then
        return ast.raw or tostring(ast.value)
    elseif k == "var" then
        return latexName(ast.name)
    elseif k == "paren" then
        -- `(1/x)` renders cleanly as `\frac{1}{x}`
        local denom = reciprocalDenom(ast)
        if denom then
            return "\\frac{1}{" .. Mathc.latex(denom) .. "}"
        end
        return "\\left(" .. Mathc.latex(ast.expr) .. "\\right)"
    elseif k == "unary" then
        return (ast.op == "-" and "-" or "+") .. Mathc.latex(ast.expr)
    elseif k == "binop" then
        if ast.op == "*" then
            local denom = reciprocalDenom(ast.right)
            if denom then
                return Mathc.latex(ast.left) .. " \\cdot \\frac{1}{" .. Mathc.latex(denom) .. "}"
            end
            local sym = ast.raw_op == "×" and " \\times " or " \\cdot "
            return Mathc.latex(ast.left) .. sym .. Mathc.latex(ast.right)
        elseif ast.op == "/" then
            return "\\frac{" .. Mathc.latex(ast.left) .. "}{" .. Mathc.latex(ast.right) .. "}"
        elseif ast.op == "^" then
            return Mathc.latex(ast.left) .. "^{" .. Mathc.latex(ast.right) .. "}"
        elseif ast.op == "+" then
            return Mathc.latex(ast.left) .. " + " .. Mathc.latex(ast.right)
        elseif ast.op == "-" then
            return Mathc.latex(ast.left) .. " - " .. Mathc.latex(ast.right)
        elseif ast.op == "<" or ast.op == ">" then
            return Mathc.latex(ast.left) .. " " .. ast.op .. " " .. Mathc.latex(ast.right)
        end
    elseif k == "call" then
        local name = ast.name
        if name == "sqrt" then
            return "\\sqrt{" .. Mathc.latex(ast.args[1]) .. "}"
        elseif name == "abs" then
            return "\\left|" .. Mathc.latex(ast.args[1]) .. "\\right|"
        elseif name == "floor" then
            return "\\lfloor " .. Mathc.latex(ast.args[1]) .. " \\rfloor"
        elseif name == "ceil" then
            return "\\lceil " .. Mathc.latex(ast.args[1]) .. " \\rceil"
        elseif name == "last" and #ast.args == 1 then
            return Mathc.latex(ast.args[1]) .. "_{k-1}"
        elseif name == "laplace" and #ast.args == 1 then
            return "\\nabla^{2} " .. Mathc.latex(ast.args[1])
        end
        local rendered = {}
        for i, a in ipairs(ast.args) do rendered[i] = Mathc.latex(a) end
        local fn = LATEX_FUNCS[name] or latexName(name)
        if #rendered == 0 then return fn end
        return fn .. "\\left(" .. table.concat(rendered, ", ") .. "\\right)"
    end
    return ""
end

local function toSuperscript(s)
    local out = {}
    for i = 1, #s do
        local c = s:sub(i, i)
        if not ASCII_TO_SUP[c] then return nil end
        out[i] = ASCII_TO_SUP[c]
    end
    return table.concat(out)
end

local UNICODE_FUNCS = {
    log10 = "log₁₀", ["log₁₀"] = "log₁₀",
    log2  = "log₂",  ["log₂"]  = "log₂",
}

function Mathc.unicode(ast)
    if not ast then return "" end
    local k = ast.kind
    if k == "num" then
        return ast.raw or tostring(ast.value)
    elseif k == "var" then
        return ast.name
    elseif k == "paren" then
        return "(" .. Mathc.unicode(ast.expr) .. ")"
    elseif k == "unary" then
        return (ast.op == "-" and "−" or "+") .. Mathc.unicode(ast.expr)
    elseif k == "binop" then
        if ast.op == "+" then
            return Mathc.unicode(ast.left) .. " + " .. Mathc.unicode(ast.right)
        elseif ast.op == "-" then
            return Mathc.unicode(ast.left) .. " − " .. Mathc.unicode(ast.right)
        elseif ast.op == "<" or ast.op == ">" then
            return Mathc.unicode(ast.left) .. " " .. ast.op .. " " .. Mathc.unicode(ast.right)
        elseif ast.op == "*" then
            local sym = ast.raw_op == "×" and "×" or "·"
            return Mathc.unicode(ast.left) .. sym .. Mathc.unicode(ast.right)
        elseif ast.op == "/" then
            return Mathc.unicode(ast.left) .. "/" .. Mathc.unicode(ast.right)
        elseif ast.op == "^" then
            local r = Mathc.unicode(ast.right)
            local sup = toSuperscript(r:gsub("−", "-"))
            if sup then
                return Mathc.unicode(ast.left) .. sup
            end
            return Mathc.unicode(ast.left) .. "^" .. r
        end
    elseif k == "call" then
        local name = ast.name
        if name == "sqrt" then
            return "√(" .. Mathc.unicode(ast.args[1]) .. ")"
        end
        local rendered = {}
        for i, a in ipairs(ast.args) do rendered[i] = Mathc.unicode(a) end
        local fn = UNICODE_FUNCS[name] or name
        if #rendered == 0 then return fn end
        return fn .. "(" .. table.concat(rendered, ", ") .. ")"
    end
    return ""
end

--- Render a whole system (or subsystem) as LaTeX lines.
function Mathc.systemLatex(sys)
    local lines = { "% " .. (sys.title or "Formulas") }
    for _, def in ipairs(sys.defs or {}) do
        local tag = def.label and (" \\quad \\text{[" .. def.label .. "]}") or ""
        lines[#lines + 1] = latexName(def.name) .. " = " .. Mathc.latex(def.ast) .. tag
    end
    return table.concat(lines, "\n")
end

--- Format a number cleanly for display (scientific notation for very small/large values).
function Mathc.formatNumber(v)
    if type(v) ~= "number" then return tostring(v) end
    if v == 0 then return "0" end
    local a = math.abs(v)
    if a >= 1e-3 and a < 1e6 then
        local s = string.format("%.6g", v)
        return s
    end
    return string.format("%.4e", v)
end

return Mathc
